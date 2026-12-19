// `RootToolGroupResolutionTests` — a snippet call of a root-level tool with an op, `tools.<root>({ op, ... })`, is
// the direct call of the tool (card ^5m91f20): the same instance's own `call(arguments:)` with the payload. The tool
// resolves the op itself, so the answer, the corrective and the synonyms are those of a direct call.
//
// The root-level tools of the package have the resolver of Extras: the verb aliases (`create` is `add`), the aliases
// of a whole op (`unshare session` of the `sessions` tool is `remove share`), and the inference of the op from the
// keys. A tool of the host can resolve in its own way (``SynonymOperationTool``). Each test sends one payload both
// ways, and expects one answer.

import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// A tool whose own `call` takes the verb synonym `begin` for its one operation `start thing`, and refuses each other
/// op with a corrective of its own. It keeps the descriptor lookup of the protocol, which matches the declared op only,
/// so any lookup apart from its `call` disagrees with the call on `begin thing`.
final class SynonymOperationTool: OperationDescribing, Sendable {
    /// The name of the tool.
    static let toolName = "things"

    /// The declared op of the one operation.
    static let startOp = "start thing"

    /// The op that `call` takes for ``startOp``, and that the descriptor lookup does not know.
    static let synonymOp = "begin thing"

    /// The answer of a run of the operation.
    static let started = "started"

    /// The number of runs of the operation.
    private let runCount = Mutex(0)

    /// The number of runs of the operation.
    var runs: Int { runCount.withLock { $0 } }

    let name = toolName

    let description = "Starts things."

    let operationDescriptors = [
        OperationDescriptor(
            verb: "start", noun: "thing", opString: startOp, description: "Starts a thing.", parameters: [])
    ]

    /// Runs the operation for its declared op and for the synonym, and refuses each other op.
    ///
    /// - Parameter arguments: The payload of the call.
    /// - Returns: The answer of the run, or the refusal.
    /// - Throws: The error of a payload with no `op` text.
    func call(arguments: GeneratedContent) async throws -> String {
        let op = try arguments.value(String.self, forProperty: OperationVerbTool.opKey)
        guard [Self.startOp, Self.synonymOp].contains(op) else { return "No operation \(op)." }
        return try await perform(GeneratedContent(properties: [OperationVerbTool.opKey: Self.startOp]))
    }

    /// Runs the operation, and counts the run.
    ///
    /// - Parameter arguments: The payload of the operation.
    /// - Returns: ``started``.
    func perform(_ arguments: GeneratedContent) async throws -> String {
        runCount.withLock { $0 += 1 }
        return Self.started
    }
}

/// The tests of a snippet call of a root-level tool with an op: each one is the direct call of the tool.
@Suite("RootToolGroupResolutionTests")
struct RootToolGroupResolutionTests {
    /// A root-level tool, and a snippet surface whose root-level tool is that same tool.
    private struct Setup<Root: OperationDescribing> where Root.Arguments == GeneratedContent, Root.Output == String {
        /// The tool that both calls reach.
        let tool: Root

        /// The registry with ``tool`` as the direct tool of its noun.
        let registry: MultiTool.Registry

        /// Makes the surface of `tool`.
        ///
        /// - Parameter tool: The root-level tool.
        /// - Throws: An error of the build of the registry.
        init(_ tool: Root) throws {
            self.tool = tool
            registry = try MultiTool.Builder(mode: .open).withOperationTool(noun: tool.name, tool: tool)
                .buildRegistry()
        }

        /// The answer of a direct call of the tool with `payload`.
        ///
        /// - Parameter payload: The JSON text of the payload.
        /// - Returns: The answer text.
        /// - Throws: An error of the payload or of the call.
        func directAnswer(to payload: String) async throws -> String {
            try await tool.call(arguments: try GeneratedContent(json: payload))
        }

        /// The value that `tools.<root>(payload)` gives in a snippet.
        ///
        /// - Parameter payload: The JSON text of the payload, which is also a JS object literal.
        /// - Returns: The value, decoded as a string.
        /// - Throws: An error of the run, or of the decode of its output.
        func snippetAnswer(to payload: String) async throws -> String {
            try await SnippetRun.returnedText(of: "return await \(call(with: payload));", over: registry)
        }

        /// The output of a snippet that reads a field of the value of `tools.<root>(payload)` with no `await`, and
        /// returns the message of the error of the read, or ``RootToolGroupResolutionTests/ranText`` when the read
        /// threw nothing. The snippet waits for the call before it ends, so no call outlives it.
        ///
        /// - Parameter payload: The JS object literal of the payload.
        /// - Returns: The output.
        /// - Throws: An error of the run.
        func forgottenAwaitOutput(of payload: String) async throws -> String {
            try await SnippetRun.output(
                of: """
                    let pending; try { pending = \(call(with: payload)); pending.id; \
                    return "\(RootToolGroupResolutionTests.ranText)"; } \
                    catch (e) { return String(e.message); } finally { try { await pending; } catch (_) {} }
                    """,
                over: registry)
        }

        /// The JS call of the tool with `payload`.
        ///
        /// - Parameter payload: The JS object literal of the payload.
        /// - Returns: The call expression.
        private func call(with payload: String) -> String {
            "tools.\(tool.name)(\(payload))"
        }
    }

    /// What a snippet returns when the statement under test threw nothing.
    static let ranText = "ran"

    /// The text of the error that a read of a value that the snippet did not await throws.
    private static let forgottenAwait = "did you forget `await`?"

    /// A payload of the `books` tool whose op is a verb synonym: `create` for `add`.
    private static let createPayload = #"{"op": "create book", "title": "Dune"}"#

    /// A payload of the `books` tool with no op, whose keys fit one operation: `title` is a name of `add book` only.
    private static let inferredPayload = #"{"title": "Dune"}"#

    /// A payload whose op is an alias of a whole op: `unshare session` is `remove share`, an operation of GraphQL.
    private static let unsharePayload = #"{"op": "unshare session"}"#

    /// A payload whose op names no operation of the `sessions` tool.
    private static let unknownPayload = #"{"op": "explode session"}"#

    /// A payload of ``SynonymOperationTool`` whose op only its own `call` knows.
    private static let synonymPayload = #"{"op": "\#(SynonymOperationTool.synonymOp)"}"#

    /// A payload of ``SynonymOperationTool`` whose op its own `call` refuses.
    private static let refusedPayload = #"{"op": "explode thing"}"#

    @Test("a verb synonym of an op gives in a snippet the answer of a direct call")
    func verbSynonymRunsAsDirectly() async throws {
        let setup = try Setup(try BooksOperationTool.make())

        let snippet = try await setup.snippetAnswer(to: Self.createPayload)

        #expect(snippet == (try await setup.directAnswer(to: Self.createPayload)))
    }

    @Test("an op inferred from the keys gives in a snippet the answer of a direct call")
    func inferredOpRunsAsDirectly() async throws {
        let setup = try Setup(try BooksOperationTool.make())

        let snippet = try await setup.snippetAnswer(to: Self.inferredPayload)

        #expect(snippet == (try await setup.directAnswer(to: Self.inferredPayload)))
    }

    @Test("an alias of a whole op gives in a snippet the answer of a direct call")
    func aliasOfAWholeOpAnswersAsDirectly() async throws {
        let setup = try Setup(try SessionsTool(directory: InMemorySessionDirectory()))

        let snippet = try await setup.snippetAnswer(to: Self.unsharePayload)

        #expect(snippet == (try await setup.directAnswer(to: Self.unsharePayload)))
    }

    @Test("an unknown op gives in a snippet the answer of a direct call")
    func unknownOpAnswersAsDirectly() async throws {
        let setup = try Setup(try SessionsTool(directory: InMemorySessionDirectory()))

        let snippet = try await setup.snippetAnswer(to: Self.unknownPayload)

        #expect(snippet == (try await setup.directAnswer(to: Self.unknownPayload)))
    }

    @Test("a synonym that only the call of the tool knows gives in a snippet the answer of a direct call")
    func callSynonymAnswersAsDirectly() async throws {
        let setup = try Setup(SynonymOperationTool())

        let snippet = try await setup.snippetAnswer(to: Self.synonymPayload)

        #expect(snippet == (try await setup.directAnswer(to: Self.synonymPayload)))
    }

    @Test("a synonym that only the call of the tool knows runs the operation once in a snippet")
    func callSynonymRunsOnce() async throws {
        let tool = SynonymOperationTool()
        let setup = try Setup(tool)

        _ = try await setup.snippetAnswer(to: Self.synonymPayload)

        #expect(tool.runs == 1)
    }

    @Test("an op that the call of the tool refuses gives in a snippet the corrective of a direct call")
    func refusedOpAnswersAsDirectly() async throws {
        let setup = try Setup(SynonymOperationTool())

        let snippet = try await setup.snippetAnswer(to: Self.refusedPayload)

        #expect(snippet == (try await setup.directAnswer(to: Self.refusedPayload)))
    }

    @Test("an op that the call of the tool refuses runs nothing in a snippet")
    func refusedOpRunsNothing() async throws {
        let tool = SynonymOperationTool()
        let setup = try Setup(tool)

        _ = try await setup.snippetAnswer(to: Self.refusedPayload)

        #expect(tool.runs == 0)
    }

    @Test("a call of the tool with an op that is not awaited warns as a bound tool call that is not awaited")
    func forgottenAwaitWarnsAsAVerbCall() async throws {
        let setup = try Setup(try BooksOperationTool.make())

        let output = try await setup.forgottenAwaitOutput(of: Self.createPayload)

        #expect(output.contains(Self.forgottenAwait), "output: \(output)")
    }
}
