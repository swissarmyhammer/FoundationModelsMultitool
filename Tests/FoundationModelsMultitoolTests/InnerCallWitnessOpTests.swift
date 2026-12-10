import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID
import os

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The `(tool, op)` pair a `ToolCallWitness` sees for each inner `tools.*`
/// call of one `runCode` snippet.
///
/// FoundationModelsRouter counts the file edits and the code reads of a root
/// session through `ToolCallWitness`, and its default matchers key on the op
/// of each inner call. Router does not depend on this package, so it cannot
/// read the real strings itself. This suite pins them.
///
/// ## How the pair is formed
///
/// `MultiTool.makeLiveTools(for:)` gives each live verb the
/// `APISurface.Entry.journalOp` of its entry, `"<verb> <group>"`. The binding
/// of a `tools.*` call mounts the verb through `ToolContext.mount(_:op:as:)`
/// with that op, and the site of that mount reports the start of the call to
/// the witness of the session: `tool` is the bare `Tool.name` of the verb, and
/// `op` is the op of the mount.
///
/// ## The mount
///
/// The witness stands on the `MountSite` of the session, and the outer
/// `MultiTool` is mounted on that site through `ToolMounting.makeWrapped`, as
/// a Router session mounts it. A site never reports its own outer calls, so
/// the outer `runCode` call is not among the witnessed calls.
///
/// `MultiTool` declares a background mount, so the outer call waits only for
/// its settle period. A period of `0` sends the snippet to the background at
/// once on every machine. The test then waits on the run plane for the end of
/// the run, and reads the witness after it.
@Suite("InnerCallWitnessOp", .ownsTemporaryDirectories)
struct InnerCallWitnessOpTests {

    /// Owns the temporary directories this test makes, so they go away when the
    /// test ends rather than collecting in `$TMPDIR`.
    private let scratch = TestScratch()

    /// The name prefix of the temporary directory of one test, so a leaked
    /// directory is traceable to this suite.
    private static let testDirectoryNamePrefix = "inner-call-witness-op-tests"

    /// The group the stub code-reading verb registers under, the name the
    /// Router expects a code-context host to register.
    private static let codeContextGroup = "code_context"

    /// The `Tool.name` of the stub code-reading verb.
    private static let getSymbolVerb = "getSymbol"

    /// The `(tool, op)` pairs the witness must see, in call order: the bare
    /// verb, and the `"<verb> <group>"` op of its registration.
    private static let expectedPairs: [WitnessedPair] = [
        WitnessedPair(tool: "read", op: "read files"),
        WitnessedPair(tool: "edit", op: "edit files"),
        WitnessedPair(tool: "getSymbol", op: "getSymbol code_context"),
    ]

    /// The seeded file of the snippets, which `NounVerbCallFixtures` owns.
    private typealias Seed = NounVerbCallFixtures

    @Test("a witness sees each inner tools.* call of a runCode snippet as its bare verb and its \"<verb> <group>\" op")
    func aWitnessSeesEachInnerCallAsItsVerbAndOp() async throws {
        let root = try makeSeededRoot()
        let session = WitnessedSession(workingDirectory: root)
        let terminal = try await session.run(Self.snippet(), over: try makeRegistry(root: root))

        #expect(terminal.kind == .completed, "the run ended with: \(terminal.detail)")
        let calls = session.witness.calls
        #expect(calls.map { WitnessedPair(tool: $0.tool, op: $0.op) } == Self.expectedPairs)
        #expect(calls.allSatisfy { $0.sessionID == session.sessionID })
    }

    /// The short op of `edit file` in the `files` tool, as a model or a
    /// snippet writes it.
    private static let shortEditOp = "edit"

    /// The declared name of the operation that ``shortEditOp`` resolves to.
    private static let declaredEditOp = "edit file"

    @Test("a witness over an inner call of an operation tool sees the operation that the call resolves to")
    func aWitnessSeesTheResolvedOperationOfAnInnerCall() async throws {
        let root = try makeSeededRoot()
        let session = WitnessedSession(workingDirectory: root)
        let files = try FilesTool(root: root, deniedPaths: .none)
        let edit = GeneratedContent(
            properties: [
                "op": Self.shortEditOp, "path": Seed.seededFileName, "find": Seed.findText,
                "replace": Seed.replacementText,
            ])

        _ = try await RunBinding(context: try await session.makeContext()).invoke(files, arguments: edit)

        #expect(session.witness.calls.map { $0.operation?.opString } == [Self.declaredEditOp])
    }

    @Test(
        "a witness over a tools.<noun>.<verb> call of a runCode snippet sees the declared operation of the verb",
        arguments: NounVerbCallFixtures.calls)
    func aWitnessSeesTheOperationOfAVerbCall(_ call: NounVerbCall) async throws {
        let root = TestSupport.makeTemporaryDirectory(named: NounVerbCallFixtures.directoryName)
        let session = WitnessedSession(workingDirectory: root)
        let registry = try NounVerbCallFixtures.makeBuilder(root: root).buildRegistry()
        try #require(registry.tools[call.path] is OperationVerbTool, "paths: \(registry.tools.keys.sorted())")

        let terminal = try await session.run(call.snippet, over: registry)

        #expect(terminal.kind == .completed, "the run ended with: \(terminal.detail)")
        #expect(session.witness.calls.map { $0.operation?.opString } == [call.operation])
    }

    // MARK: - The ground of one test

    /// The snippet that reads the seeded file, edits it, and calls the stub
    /// code-reading verb, in that order. Each call waits for the one before
    /// it, so the witness sees them in that order.
    ///
    /// - Returns: The snippet source.
    private static func snippet() -> String {
        """
        const read = await tools.files.read({ path: "\(Seed.seededFileName)" });
        if (read.correction) { return read.correction; }
        const edited = await tools.files.edit({ path: "\(Seed.seededFileName)", find: "\(Seed.findText)", replace: "\(Seed.replacementText)" });
        if (edited.correction) { return edited.correction; }
        const symbol = await tools.\(codeContextGroup).\(getSymbolVerb)();
        return { status: edited.status, symbol };
        """
    }

    /// Builds a registry that holds the files capability over a temporary root
    /// with one seeded file, and the stub code-reading verb under its group.
    ///
    /// - Parameter root: The seeded root of the files capability.
    /// - Returns: The rendered catalog paired with the live verbs.
    /// - Throws: What `buildRegistry()` throws.
    private func makeRegistry(root: URL) throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open)
            .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .addGroup(named: Self.codeContextGroup, [AmbientRecordingTool(name: Self.getSymbolVerb)])
            .buildRegistry()
    }

    /// Makes a temporary root that holds the seeded file.
    ///
    /// - Returns: The root.
    /// - Throws: What `makeDirectory(prefix:)` or the seed write throws.
    private func makeSeededRoot() throws -> URL {
        let root = try scratch.makeDirectory(prefix: Self.testDirectoryNamePrefix)
        try Seed.seed(root)
        return root
    }
}

/// The two strings of one ``WitnessedToolCall`` that the Router keys on.
private struct WitnessedPair: Equatable, CustomStringConvertible {
    /// The name of the called tool.
    let tool: String

    /// The op of the mount of the call.
    let op: String

    /// The pair as `(tool, op)`, so a failed comparison reads plainly.
    var description: String {
        "(\(tool), \(op))"
    }
}

/// A `ToolCallWitness` that keeps each call it sees, in report order.
///
/// A locked class rather than an actor, because
/// `toolCallWillBegin(_:)` is a synchronous requirement that must return at
/// once.
private final class RecordingWitness: ToolCallWitness {
    /// Each call this witness saw, in report order.
    private let callsBox = OSAllocatedUnfairLock<[WitnessedToolCall]>(initialState: [])

    /// Each call this witness saw, in report order.
    var calls: [WitnessedToolCall] {
        callsBox.withLock { $0 }
    }

    /// Keeps `call`.
    ///
    /// - Parameter call: The call that begins.
    func toolCallWillBegin(_ call: WitnessedToolCall) {
        callsBox.withLock { $0.append(call) }
    }
}

/// One session that a test owns: its run plane, its sink, its witness, and
/// the mount site that carries the witness.
private struct WitnessedSession {
    /// The id of the session.
    let sessionID = ULID()

    /// The run plane of the session.
    let runPlane = RunPlane(userPresence: .interactive)

    /// The sink of the session.
    let sink = RecordingEventSink()

    /// The witness of each inner call of the session.
    let witness = RecordingWitness()

    /// The site each outer call of the session mounts on.
    let site: MountSite

    /// Makes the session, with ``witness`` on its site.
    ///
    /// - Parameter workingDirectory: The working directory of the session: the root folder of its tools.
    init(workingDirectory: URL?) {
        site = MountSite(
            sessionID: sessionID, runPlane: runPlane, sink: sink, inlineSettleGrace: FormerDefaults.inlineSettleGrace,
            correctiveRetryCap: nil, personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: workingDirectory,
            callWitness: witness)
    }

    /// Mounts a `MultiTool` over `registry` on ``site``, calls it once with
    /// `code`, and waits for the end of the run.
    ///
    /// - Parameters:
    ///   - code: The snippet to run.
    ///   - registry: The catalog the snippet's `tools.*` calls dispatch into.
    /// - Returns: The terminal event of the run.
    /// - Throws: When the mount is not a `runCode` tool, when the call does
    ///   not answer with a pending envelope, or when the run does not settle.
    func run(_ code: String, over registry: MultiTool.Registry) async throws -> OperationEvent {
        let multiTool = MultiTool(
            registry: registry, configuration: MultiToolConfiguration(inlineSettleGrace: 0))
        let mounted = try #require(
            ToolMounting.makeWrapped(tool: multiTool, site: site, configuration: .synchronous)
                as? any Tool<RunCodeArguments, String>)
        let output = try await mounted.call(arguments: RunCodeArguments(code: code))
        try #require(PendingRunEnvelope.isRendered(text: output), "answer was: \(output)")
        let token = try JSONDecoder().decode(PendingRunEnvelope.self, from: Data(output.utf8)).completionToken
        return try await TerminalDetail.settledEvent(of: token, on: runPlane)
    }

    /// Gives the context of one outer call on ``site``, as a `runCode` call
    /// reads it: each inner call that a binding over it mounts goes to
    /// ``witness``.
    ///
    /// - Returns: The context of the call.
    /// - Throws: When the mount is not the capture tool, or when the call read
    ///   no context.
    func makeContext() async throws -> ToolContext {
        let box = CapturedContextBox()
        let mounted = try #require(
            ToolMounting.makeWrapped(tool: ContextCaptureTool(box: box), site: site, configuration: .synchronous)
                as? any Tool<CaptureArguments, String>)
        _ = try await mounted.call(arguments: CaptureArguments(note: "outer"))
        return try #require(box.context, "the outer call read no context")
    }
}
