import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The typed arguments of ``LabeledOperationTool/call(arguments:)``: the `op` key only.
@Generable
struct LabeledCallArguments {
    @Guide(description: "The operation to do, for example `start thing`.")
    var op: String
}

/// The cancelers that ran, by the label of the tool that gave each one, in order.
final class CancelLog: Sendable {
    /// The labels, in order of the cancels.
    private let labels = Mutex<[String]>([])

    /// The labels of the cancelers that ran.
    var ran: [String] { labels.withLock { $0 } }

    /// Notes that the canceler of the tool `label` ran.
    func note(_ label: String) {
        labels.withLock { $0.append(label) }
    }
}

/// The context of the operations whose resolver finds the op of a call of ``LabeledOperationTool``: none.
struct ThingResolutionContext: Sendable {}

/// `start thing`, as the resolver of ``LabeledOperationTool`` knows it.
@Generable
@Operation(verb: "start", noun: "thing", description: "Starts a thing.", exposure: .both)
struct StartThing {}

extension StartThing {
    /// Answers its op: the fixture runs its own answer, and resolves its op only here.
    ///
    /// - Parameter context: The context, which holds nothing.
    /// - Returns: The op.
    func execute(in context: ThingResolutionContext) async throws -> String {
        Self.opString
    }
}

/// `list thing`, as the resolver of ``LabeledOperationTool`` knows it.
@Generable
@Operation(verb: "list", noun: "thing", description: "Lists the things.", isReadOnly: true, exposure: .both)
struct ListThing {}

extension ListThing {
    /// Answers its op: the fixture runs its own answer, and resolves its op only here.
    ///
    /// - Parameter context: The context, which holds nothing.
    /// - Returns: The op.
    func execute(in context: ThingResolutionContext) async throws -> String {
        Self.opString
    }
}

/// An `OperationDescribing` tool whose answer names the tool that gave it: `<label>:<op>`.
///
/// It resolves the op of a call with the default resolver of Extras over the operations of its model view, as each
/// root-level tool of the package does: the short form (`start`), and the case and the separators of an op. A call
/// whose op it does not resolve gets the corrective of that resolver, and runs nothing.
///
/// Two instances with one name and two labels show which instance a call reached, as an agents tool that a session
/// surface builds again for each grant does. The label is also in the description of the tool and of its
/// operations, so a text that leaks shows which tool leaked. The tool is a `BackgroundTool` that declares a background mount,
/// as the tool that starts an agent does, and its canceler notes the label in ``cancelLog``.
struct LabeledOperationTool: OperationDescribing, BackgroundTool {
    /// The name that the tools of the tests share.
    static let toolName = "things"

    /// The op of the operation that states tool exposure.
    static let startOp = "start thing"

    /// The op of the operation that states `.graphQL`.
    static let graphQLOp = "list thing"

    /// The name of the tool.
    let name: String

    /// The text that each answer, description and operation description holds.
    let label: String

    /// The operations of the tool.
    let operationDescriptors: [OperationDescriptor]

    /// Where the canceler of a run notes the label, or `nil` for a tool with no canceler.
    let cancelLog: CancelLog?

    /// The ops that the schema of the tool offers for `op`, or `nil` for the schema of ``LabeledCallArguments``.
    let schemaOps: [String]?

    /// The tool of Extras whose resolver finds the operation of a call: the operations of the model view of the
    /// fixture, and no other.
    private let resolver: OperationTool<ThingResolutionContext>

    var description: String { "Starts things. The tool \(label)." }

    /// The schema of the tool: the one of its arguments, or the same object with `op` limited to ``schemaOps``.
    var parameters: GenerationSchema {
        guard let schemaOps else { return LabeledCallArguments.generationSchema }
        let op = DynamicGenerationSchema.Property(
            name: "op", description: "The operation to do.", schema: DynamicGenerationSchema(name: "op", anyOf: schemaOps))
        let root = DynamicGenerationSchema(name: "LabeledCallArguments", properties: [op])
        do {
            return try GenerationSchema(root: root, dependencies: [])
        } catch {
            preconditionFailure("The schema of the fixture tool is invalid: \(error)")
        }
    }

    /// The descriptor of one operation of the tool.
    ///
    /// - Parameters:
    ///   - opString: The op of the operation.
    ///   - label: The label that its description holds.
    ///   - exposure: The exposure that it states.
    /// - Returns: The descriptor.
    static func descriptor(_ opString: String, label: String, exposure: OperationExposure) -> OperationDescriptor {
        OperationDescriptor(
            verb: opString.split(separator: " ").first.map(String.init) ?? opString, noun: "thing",
            opString: opString, description: "The operation \(opString) of \(label).", parameters: [],
            exposure: exposure, statesExposure: true)
    }

    /// Makes a tool.
    ///
    /// - Parameters:
    ///   - name: The name of the tool. The default is ``toolName``.
    ///   - label: The text that each answer starts with.
    ///   - exposures: The exposure of each operation: the first is `start thing`, the second `list thing`. The
    ///     default is one operation that states `.tool`.
    ///   - cancelLog: Where the canceler of a run notes the label. The default is none.
    ///   - schemaOps: The ops that the schema offers for `op`. The default is the schema of the arguments.
    init(
        name: String = Self.toolName, label: String, exposures: [OperationExposure] = [.tool],
        cancelLog: CancelLog? = nil, schemaOps: [String]? = nil
    ) {
        self.name = name
        self.label = label
        self.cancelLog = cancelLog
        self.schemaOps = schemaOps
        self.operationDescriptors = zip([Self.startOp, Self.graphQLOp], exposures).map {
            Self.descriptor($0, label: label, exposure: $1)
        }
        let operations = [AnyOperation(StartThing.self), AnyOperation(ListThing.self)]
        self.resolver = Self.resolver(named: name, of: zip(operations, exposures).filter(\.1.includesTool).map(\.0))
    }

    /// The tool of Extras whose resolver finds the operation of a call of a fixture with `operations` in its model
    /// view.
    ///
    /// - Parameters:
    ///   - name: The name of the fixture.
    ///   - operations: The operations of the model view of the fixture.
    /// - Returns: The tool.
    private static func resolver(
        named name: String, of operations: [AnyOperation<ThingResolutionContext>]
    ) -> OperationTool<ThingResolutionContext> {
        do {
            return try OperationTool(
                name: name, description: "Resolves the op of a call of the fixture.",
                context: ThingResolutionContext(), operations: operations)
        } catch {
            preconditionFailure("The resolver of the fixture tool is invalid: \(error)")
        }
    }

    var mount: ToolMount? { ToolMount(mode: .background) }

    /// Runs the operation of the model view that the resolver finds for the op of the call, or answers the
    /// corrective of the resolver, and runs nothing, when it finds none.
    func call(arguments: LabeledCallArguments) async throws -> String {
        let opString: String
        do {
            opString = try resolver.operation(for: arguments.generatedContent).opString
        } catch {
            return error.description
        }
        return try await perform(GeneratedContent(properties: [OperationVerbTool.opKey: opString]))
    }

    /// The operation of the model view of the fixture that the resolver finds for a call, or `nil` when it finds
    /// none.
    ///
    /// - Parameter arguments: The payload of the call.
    /// - Returns: The descriptor, or `nil`.
    func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
        let opString = resolver.operationDescriptor(for: arguments)?.opString
        return modelOperationDescriptors.first { $0.opString == opString }
    }

    func perform(_ arguments: GeneratedContent) async throws -> String {
        "\(label):\(try arguments.value(String.self, forProperty: "op"))"
    }

    func canceler(forCompletionToken completionToken: String) -> (@Sendable () async -> OperationOutcome)? {
        guard let cancelLog else { return nil }
        let label = label
        return {
            cancelLog.note(label)
            return .cancelled
        }
    }
}

/// Tests for `Builder.withDirectOnlyTool(_:)`: a tool that a model calls directly, that a snippet of `runCode` also
/// calls as `tools.<name>.<verb>` over the same instance, and that a registry staged on a live session replaces.
@Suite("DirectOnlyToolMountTests")
struct DirectOnlyToolMountTests {
    /// The payload of a direct call of the fixture tool.
    private static let payload = GeneratedContent(properties: ["op": LabeledOperationTool.startOp])

    /// The names of the three doors, in mount order.
    private static let doorNames = ["searchTools", "runCode", "graphql"]

    /// The text that only the tool of the tests has, so that its appearance shows a leak.
    private static let marker = "zanzibar"

    /// The tools of one mount, and the staging of it.
    private typealias Mount = (tools: [any Tool], staging: any RegistryStaging)

    /// A builder with the direct-only tool `tool`.
    private static func builder(with tool: LabeledOperationTool) -> MultiTool.Builder {
        MultiTool.Builder(mode: .open).addTool(CitiesTool()).withDirectOnlyTool(tool)
    }

    /// The mounted tool of the name of the fixture, as an operation tool.
    private static func mountedTool(of tools: [any Tool]) throws -> any OperationDescribing {
        try #require(tools.first { $0.name == LabeledOperationTool.toolName } as? any OperationDescribing)
    }

    /// The tools of a registry with the tool labeled `label`, and the staging of it.
    private static func mount(labeled label: String, cancelLog: CancelLog? = nil) throws -> Mount {
        try builder(with: LabeledOperationTool(label: label, cancelLog: cancelLog)).buildRegistry()
            .makeSessionToolsAndStaging(selection: nil)
    }

    /// Stages a registry whose direct-only tool is labeled `label`, and runs the submission boundary of `mount`.
    private static func swap(_ mount: Mount, to label: String, cancelLog: CancelLog? = nil) async throws {
        mount.staging.stage(
            try builder(with: LabeledOperationTool(label: label, cancelLog: cancelLog)).buildRegistry())
        let runCode = try #require(mount.tools.first { $0.name == MultiTool.runCodePath } as? any SubmissionBoundaryTool)
        await runCode.submissionWillBegin()
    }

    // MARK: - Direct

    @Test("a direct-only tool is mounted after the doors and is called directly")
    func directOnlyToolIsCalledDirectly() async throws {
        let tool = try Self.mountedTool(of: try Self.mount(labeled: "first").tools)

        #expect(try await tool.perform(Self.payload) == "first:\(LabeledOperationTool.startOp)")
    }

    @Test("a direct-only tool is mounted after the doors")
    func directOnlyToolIsMountedAfterTheDoors() throws {
        let names = try Self.mount(labeled: "first").tools.map(\.name)

        #expect(names == Self.doorNames + [LabeledOperationTool.toolName])
    }

    @Test("a direct-only tool is mounted after the direct tool of a noun")
    func directOnlyToolIsMountedAfterTheNounTools() throws {
        let registry = try Self.builder(with: LabeledOperationTool(label: "first"))
            .withOperationTool(noun: "others", tool: LabeledOperationTool(name: "others", label: "noun"))
            .buildRegistry()

        let names = try registry.makeSessionTools(selection: nil).map(\.name)

        #expect(names == Self.doorNames + ["others", LabeledOperationTool.toolName])
    }

    @Test("a direct-only tool stays mounted in direct mode")
    func directOnlyToolStaysInDirectMode() throws {
        let registry = try Self.builder(with: LabeledOperationTool(label: "first")).buildRegistry().directMode()

        let names = try registry.makeSessionTools(selection: nil).map(\.name)

        #expect(names == ["runCode", "graphql", LabeledOperationTool.toolName])
    }

    @Test("affordances names the direct-only tool")
    func affordancesNameTheDirectOnlyTool() throws {
        let registry = try Self.builder(with: LabeledOperationTool(label: "first")).buildRegistry()

        #expect(registry.affordances == ["runCode", "searchTools", "graphql", LabeledOperationTool.toolName])
    }

    @Test("the host finds the operation of a direct call of the mounted tool")
    func hostFindsTheOperationOfADirectCall() throws {
        let tools = try Self.mount(labeled: "first").tools

        let answer = OperationLookup(tools: tools).operation(tool: LabeledOperationTool.toolName, arguments: Self.payload)

        #expect(answer.descriptor?.opString == LabeledOperationTool.startOp)
    }

    // MARK: - Also a verb of runCode (card ^xby99rh)
    //
    // default24c django__django-13710: `tools.agents.start({...})` in a snippet failed with "agents is a top-level
    // tool, not a runCode group", and the run ended with an empty patch. The rule of the user: each root-level tool
    // is also a function of `tools.*`, over the same instance.

    @Test("a direct-only tool is also a verb of the surface of tools.*, under its own name")
    func directOnlyToolIsAVerbOfTheSurface() throws {
        let registry = try Self.builder(with: LabeledOperationTool(label: "first")).buildRegistry()

        #expect(registry.surface.entries.map(\.path) == [CitiesTool().name, Self.verbPath])
    }

    /// The text that a catalog holds for a tool that is a verb: its path.
    private static let verbPath = "\(LabeledOperationTool.toolName).start"

    /// A registry with the direct-only tool of the tests.
    private static func directOnlyRegistry(exposures: [OperationExposure] = [.tool]) throws -> MultiTool.Registry {
        try builder(with: LabeledOperationTool(label: marker, exposures: exposures)).buildRegistry()
    }

    /// The answer of the tool of the tests to the op `start thing`, labeled `label`.
    private static func started(by label: String) -> String {
        "\(label):\(LabeledOperationTool.startOp)"
    }

    @Test("a snippet calls the direct-only tool as tools.<name>.<verb>, and reaches the same tool")
    func snippetCallOfTheDirectOnlyToolRuns() async throws {
        let output = try await SnippetRun.output(
            of: "return await tools.\(Self.verbPath)({});", over: Self.directOnlyRegistry())

        #expect(try RunOutput.decoded(String.self, from: output) == Self.started(by: Self.marker))
    }

    @Test(
        "a snippet calls the tool itself with an op, as a direct call names it",
        arguments: [
            "tools.things({ op: 'start thing' })", "tools.things({ op: 'start' })", "tools.things({ op: 'Start_Thing' })",
            "tools.things('start', {})", "tools.things('start thing')",
        ])
    func snippetCallsTheToolWithAnOp(call: String) async throws {
        let output = try await SnippetRun.output(of: "return await \(call);", over: Self.directOnlyRegistry())

        #expect(try RunOutput.decoded(String.self, from: output) == Self.started(by: Self.marker), "output: \(output)")
    }

    @Test("a verb call that also names its op runs the verb")
    func verbCallWithItsOpRuns() async throws {
        let output = try await SnippetRun.output(
            of: "return await tools.\(Self.verbPath)({ op: 'start thing' });", over: Self.directOnlyRegistry())

        #expect(try RunOutput.decoded(String.self, from: output) == Self.started(by: Self.marker), "output: \(output)")
    }

    @Test("a call of the tool with an op it does not have gives the answer of a direct call")
    func toolCallWithAnUnknownOpAnswersAsDirectly() async throws {
        let text = try await SnippetRun.returnedText(
            of: "return await tools.things({ op: 'explode' });", over: Self.directOnlyRegistry())

        let direct = try await LabeledOperationTool(label: Self.marker).call(arguments: LabeledCallArguments(op: "explode"))
        #expect(text == direct)
    }

    @Test("after a swap a snippet call reaches the replacement tool, as a direct call does")
    func swapMakesASnippetCallReachTheReplacement() async throws {
        let mount = try Self.mount(labeled: "first")
        try await Self.swap(mount, to: "second")
        let runCode = try #require(mount.tools.first { $0.name == MultiTool.runCodePath } as? MultiTool)

        let output = try await runCode.call(arguments: RunCodeArguments(code: "return await tools.\(Self.verbPath)({});"))

        #expect(try RunOutput.decoded(String.self, from: output) == Self.started(by: "second"))
    }

    @Test("the direct tool of a noun is callable with an op too")
    func nounToolIsCallableWithAnOp() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .withOperationTool(noun: LabeledOperationTool.toolName, tool: LabeledOperationTool(label: Self.marker))
            .buildRegistry()

        let output = try await SnippetRun.output(of: "return await tools.things({ op: 'start thing' });", over: registry)

        #expect(try RunOutput.decoded(String.self, from: output) == Self.started(by: Self.marker), "output: \(output)")
    }

    @Test("the direct tool of a noun of another name is also reached by the name of the tool")
    func nounToolIsReachedByItsToolName() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .withOperationTool(noun: "others", tool: LabeledOperationTool(label: Self.marker))
            .buildRegistry()

        let output = try await SnippetRun.output(
            of: "return [await tools.things.start({}), await tools.others.start({})];", over: registry)

        #expect(try RunOutput.decoded([String].self, from: output) == [Self.started(by: Self.marker), Self.started(by: Self.marker)])
    }

    @Test("a group that is no root tool stays a plain object")
    func groupThatIsNoRootToolStaysAnObject() async throws {
        let registry = try MultiTool.Builder(mode: .open).addGroup(named: "places", [CitiesTool()])
            .withDirectOnlyTool(LabeledOperationTool(label: Self.marker)).buildRegistry()

        let output = try await SnippetRun.output(of: "return [typeof tools.places, typeof tools.things];", over: registry)

        #expect(try RunOutput.decoded([String].self, from: output) == ["object", "function"])
    }

    @Test("default24c 13710: a mounted agents tool runs in a snippet, and no hint calls agents a top-level tool")
    func agentsToolInASnippetIsNoTopLevelTool() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(CitiesTool())
            .withDirectOnlyTool(LabeledOperationTool(name: "agents", label: Self.marker)).buildRegistry()

        // The op of the fixture is `start thing`, thus its verb under `agents` is `startThing`; the op form names it too.
        let started = try await SnippetRun.output(
            of: "return [await tools.agents.startThing({ name: 'planner' }), await tools.agents({ op: 'start thing', name: 'planner' })];",
            over: registry)
        let missing = try await SnippetRun.output(of: "return await tools.agents.explode({});", over: registry)

        #expect(try RunOutput.decoded([String].self, from: started) == [Self.started(by: Self.marker), Self.started(by: Self.marker)])
        #expect(!missing.contains("is a top-level tool"), "output: \(missing)")
    }

    @Test("help() of a snippet names the direct-only tool", arguments: [[OperationExposure.tool], [.both]])
    func helpNamesTheTool(exposures: [OperationExposure]) async throws {
        let output = try await SnippetRun.output(of: "return help();", over: Self.directOnlyRegistry(exposures: exposures))

        #expect(output.contains(Self.verbPath))
    }

    @Test("docs() of a snippet describes the direct-only tool", arguments: [[OperationExposure.tool], [.both]])
    func docsDescribesTheTool(exposures: [OperationExposure]) async throws {
        let output = try await SnippetRun.output(
            of: "return docs('\(Self.verbPath)');", over: Self.directOnlyRegistry(exposures: exposures))

        #expect(output.contains("declare function start"))
    }

    @Test("the description of runCode names the direct-only tool", arguments: [[OperationExposure.tool], [.both]])
    func directOnlyToolIsInTheDescriptionOfRunCode(exposures: [OperationExposure]) throws {
        let registry = try Self.directOnlyRegistry(exposures: exposures).directMode()

        #expect(MultiTool(registry: registry).description.contains(Self.verbPath))
    }

    /// The answer of `searchTools` over `registry` for a task that holds no word of the tool.
    private static func searchToolsAnswer(over registry: MultiTool.Registry) async throws -> String {
        let searchTools = try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? SearchToolsTool }.first)
        return try await searchTools.call(arguments: SearchToolsArguments(task: "start a thing"))
    }

    @Test("searchTools finds the direct-only tool", arguments: [[OperationExposure.tool], [.both]])
    func searchToolsFindsTheTool(exposures: [OperationExposure]) async throws {
        let found = try await Self.searchToolsAnswer(over: Self.directOnlyRegistry(exposures: exposures))

        #expect(found.contains(Self.verbPath))
    }

    @Test("a direct-only tool with the name of a group is a build error")
    func directOnlyToolWithTheNameOfAGroupFails() throws {
        let builder = MultiTool.Builder(mode: .open)
            .addGroup(named: LabeledOperationTool.toolName, [CitiesTool()])
            .withDirectOnlyTool(LabeledOperationTool(label: "first"))

        #expect {
            try builder.buildRegistry()
        } throws: { error in
            guard let builderError = error as? MultiToolBuilderError else { return false }
            return builderError.name == LabeledOperationTool.toolName
        }
    }

    @Test("the graphql door does not hold the direct-only tool", arguments: [[OperationExposure.tool], [.both]])
    func graphQLDoesNotHoldTheTool(exposures: [OperationExposure]) throws {
        let registry = try Self.directOnlyRegistry(exposures: exposures)
        let graphQL = try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)

        #expect(!graphQL.description.contains(LabeledOperationTool.toolName) && registry.graphQLGroups.isEmpty)
    }

    // MARK: - Names and operations

    @Test("a direct-only tool with the name of a door is a build error", arguments: doorNames)
    func directOnlyToolWithTheNameOfADoorFails(door: String) throws {
        let builder = Self.builder(with: LabeledOperationTool(name: door, label: "first"))

        #expect {
            try builder.buildRegistry()
        } throws: { error in
            guard let builderError = error as? MultiToolBuilderError else { return false }
            return builderError.kind == .duplicateName && builderError.name == door
        }
    }

    @Test("a direct-only tool with the name of the direct tool of a noun is a build error")
    func directOnlyToolWithTheNameOfANounToolFails() throws {
        let builder = Self.builder(with: LabeledOperationTool(label: "first"))
            .withOperationTool(noun: "others", tool: LabeledOperationTool(label: "noun"))

        #expect {
            try builder.buildRegistry()
        } throws: { error in
            guard let builderError = error as? MultiToolBuilderError else { return false }
            return builderError.kind == .duplicateName && builderError.name == LabeledOperationTool.toolName
        }
    }

    @Test("two direct-only tools with one name are a build error")
    func twoDirectOnlyToolsWithOneNameFail() throws {
        let builder = Self.builder(with: LabeledOperationTool(label: "first"))
            .withDirectOnlyTool(LabeledOperationTool(label: "second"))

        #expect {
            try builder.buildRegistry()
        } throws: { error in
            guard let builderError = error as? MultiToolBuilderError else { return false }
            return builderError.kind == .duplicateName && builderError.name == LabeledOperationTool.toolName
        }
    }

    @Test("a direct-only tool with no operation of tool exposure is a build error that names the tool")
    func directOnlyToolWithNoToolOperationFails() throws {
        let builder = Self.builder(with: LabeledOperationTool(label: "first", exposures: [.graphQL]))

        #expect {
            try builder.buildRegistry()
        } throws: { error in
            guard let builderError = error as? MultiToolBuilderError else { return false }
            return builderError.kind == .noModelOperation && builderError.name == LabeledOperationTool.toolName
                && builderError.message.contains("tool exposure")
        }
    }

    // MARK: - Replaceable

    @Test("a staged registry that is not applied yet leaves the call with the first tool")
    func stagedRegistryNotAppliedLeavesTheFirstTool() async throws {
        let mount = try Self.mount(labeled: "first")

        mount.staging.stage(try Self.builder(with: LabeledOperationTool(label: "second")).buildRegistry())

        #expect(
            try await Self.mountedTool(of: mount.tools).perform(Self.payload) == "first:\(LabeledOperationTool.startOp)")
    }

    @Test("after the swap a direct call reaches the replacement tool")
    func swapMakesADirectCallReachTheReplacement() async throws {
        let mount = try Self.mount(labeled: "first")

        try await Self.swap(mount, to: "second")

        #expect(
            try await Self.mountedTool(of: mount.tools).perform(Self.payload) == "second:\(LabeledOperationTool.startOp)")
    }

    @Test("the submission boundary of the direct-only mount applies the staged registry")
    func boundaryOfTheMountAppliesTheStagedRegistry() async throws {
        let mount = try Self.mount(labeled: "first")
        mount.staging.stage(try Self.builder(with: LabeledOperationTool(label: "second")).buildRegistry())
        let tool = try Self.mountedTool(of: mount.tools)

        let boundary = try #require(tool as? any SubmissionBoundaryTool)
        await boundary.submissionWillBegin()

        #expect(try await tool.perform(Self.payload) == "second:\(LabeledOperationTool.startOp)")
    }

    @Test("after the swap the host finds the operation of the replacement tool")
    func swapMakesTheLookupFindTheReplacementOperation() async throws {
        let mount = try Self.mount(labeled: "first")

        try await Self.swap(mount, to: "second")

        let answer = OperationLookup(tools: mount.tools).operation(
            tool: LabeledOperationTool.toolName, arguments: Self.payload)
        #expect(answer.descriptor?.description == "The operation start thing of second.")
    }

    /// The error that a call of the mounted tool throws after a swap, or `nil` when it does not throw.
    private static func thrownByCall(of tool: any OperationDescribing) async -> (any Error)? {
        do {
            _ = try await tool.perform(payload)
            return nil
        } catch {
            return error
        }
    }

    /// Stages a registry that holds no tool of the name, and runs the boundary.
    private static func swapToNoTool(_ mount: Mount) async throws {
        mount.staging.stage(try MultiTool.Builder(mode: .open).addTool(CitiesTool()).buildRegistry())
        let runCode = try #require(mount.tools.first { $0.name == MultiTool.runCodePath } as? any SubmissionBoundaryTool)
        await runCode.submissionWillBegin()
    }

    @Test("when the registry has no tool of the name, a call throws an error that names the tool")
    func callThrowsWhenTheSessionNoLongerOffersTheTool() async throws {
        let mount = try Self.mount(labeled: "first")
        try await Self.swapToNoTool(mount)

        let error = await Self.thrownByCall(of: try Self.mountedTool(of: mount.tools))

        let text = "\(try #require(error))"
        #expect(text.contains("\"\(LabeledOperationTool.toolName)\"") && text.contains("no longer offers"))
    }

    @Test("when the registry has no tool of the name, the host finds no operation")
    func lookupFindsNothingWhenTheSessionNoLongerOffersTheTool() async throws {
        let mount = try Self.mount(labeled: "first")
        try await Self.swapToNoTool(mount)

        let answer = OperationLookup(tools: mount.tools).operation(
            tool: LabeledOperationTool.toolName, arguments: Self.payload)

        #expect(answer == .unresolved)
    }

    /// A tool of another type with the name of the fixture.
    private struct OtherTypeTool: OperationDescribing {
        let name = LabeledOperationTool.toolName
        let description = "Another type."
        let operationDescriptors = [
            LabeledOperationTool.descriptor(LabeledOperationTool.startOp, label: "other", exposure: .tool)
        ]

        func call(arguments: LabeledCallArguments) async throws -> String { "other" }

        func perform(_ arguments: GeneratedContent) async throws -> String { "other" }
    }

    @Test("when the replacement is a tool of another type, a call throws an error that names both types")
    func callThrowsWhenTheReplacementHasAnotherType() async throws {
        let mount = try Self.mount(labeled: "first")
        mount.staging.stage(try MultiTool.Builder(mode: .open).withDirectOnlyTool(OtherTypeTool()).buildRegistry())
        let runCode = try #require(mount.tools.first { $0.name == MultiTool.runCodePath } as? any SubmissionBoundaryTool)
        await runCode.submissionWillBegin()

        let error = await Self.thrownByCall(of: try Self.mountedTool(of: mount.tools))

        let text = "\(try #require(error))"
        #expect(text.contains("OtherTypeTool") && text.contains("LabeledOperationTool"))
    }

    // MARK: - What the model reads

    /// The schema of `tool` as the model reads it, as sorted JSON.
    private static func schemaText(of tool: any Tool) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(tool.parameters), as: UTF8.self)
    }

    /// The schema of a fixture tool whose `op` is limited to `ops`, as the model reads it.
    private static func schemaText(offering ops: [String]) throws -> String {
        try schemaText(of: LabeledOperationTool(label: "reference", schemaOps: ops))
    }

    /// Stages a registry whose direct-only tool is labeled `label` and offers `ops`, and runs the boundary.
    private static func swap(_ mount: Mount, to label: String, offering ops: [String]) async throws {
        mount.staging.stage(
            try builder(with: LabeledOperationTool(label: label, schemaOps: ops)).buildRegistry())
        let runCode = try #require(mount.tools.first { $0.name == MultiTool.runCodePath } as? any SubmissionBoundaryTool)
        await runCode.submissionWillBegin()
    }

    @Test("after the swap the model reads the description of the replacement tool")
    func swapShowsTheModelTheReplacementDescription() async throws {
        let mount = try Self.mount(labeled: "first")

        try await Self.swap(mount, to: "second")

        #expect(try Self.mountedTool(of: mount.tools).description == "Starts things. The tool second.")
    }

    @Test("after the swap the model reads the schema of the replacement tool")
    func swapShowsTheModelTheReplacementSchema() async throws {
        let mount = try Self.mount(labeled: "first")

        try await Self.swap(mount, to: "second", offering: ["start other thing"])

        #expect(
            try Self.schemaText(of: try Self.mountedTool(of: mount.tools))
                == (try Self.schemaText(offering: ["start other thing"])))
    }

    @Test("after the swap the model reads the name of the first tool")
    func swapKeepsTheName() async throws {
        let mount = try Self.mount(labeled: "first")

        try await Self.swap(mount, to: "second")

        #expect(try Self.mountedTool(of: mount.tools).name == LabeledOperationTool.toolName)
    }

    @Test("a session that no swap reached still shows the first description and schema")
    func otherSessionShowsTheFirstText() async throws {
        let swapped = try Self.mount(labeled: "first")
        let untouched = try Self.mount(labeled: "first")

        try await Self.swap(swapped, to: "second", offering: ["start other thing"])

        let tool = try Self.mountedTool(of: untouched.tools)
        #expect(tool.description == "Starts things. The tool first.")
        #expect(try Self.schemaText(of: tool) == (try Self.schemaText(of: LabeledOperationTool(label: "first"))))
    }

    @Test("a staged registry that is not applied yet leaves the model the first description")
    func stagedRegistryNotAppliedLeavesTheFirstDescription() throws {
        let mount = try Self.mount(labeled: "first")

        mount.staging.stage(try Self.builder(with: LabeledOperationTool(label: "second")).buildRegistry())

        #expect(try Self.mountedTool(of: mount.tools).description == "Starts things. The tool first.")
    }

    @Test("after a swap to a schema of other ops a direct call reaches the replacement")
    func swapToAnotherSchemaKeepsTheCallWorking() async throws {
        let mount = try Self.mount(labeled: "first")

        try await Self.swap(mount, to: "second", offering: [LabeledOperationTool.startOp])

        #expect(
            try await Self.mountedTool(of: mount.tools).perform(Self.payload) == "second:\(LabeledOperationTool.startOp)")
    }

    @Test("when the registry has no tool of the name, the model reads that the tool is not offered")
    func noToolShowsThatTheToolIsNotOffered() async throws {
        let mount = try Self.mount(labeled: "first")
        try await Self.swapToNoTool(mount)

        let tool = try Self.mountedTool(of: mount.tools)
        #expect(tool.description == "The tool \"\(tool.name)\" is not offered in this session. Do not call it.")
    }

    // MARK: - A run that a swap leaves

    @Test("after a swap the canceler of a run goes to the tool that started the run")
    func cancelerOfARunGoesToTheToolThatStartedIt() async throws {
        let log = CancelLog()
        let mount = try Self.mount(labeled: "first", cancelLog: log)
        let background = try #require(try Self.mountedTool(of: mount.tools) as? any BackgroundTool)
        _ = background.collectInstruction(forCompletionToken: "run-1", describing: "start thing")

        try await Self.swap(mount, to: "second", cancelLog: log)
        _ = await background.canceler(forCompletionToken: "run-1")?()

        #expect(log.ran == ["first"])
    }

    @Test("after a swap the canceler of a run that started after it goes to the replacement")
    func cancelerOfALaterRunGoesToTheReplacement() async throws {
        let log = CancelLog()
        let mount = try Self.mount(labeled: "first", cancelLog: log)
        let background = try #require(try Self.mountedTool(of: mount.tools) as? any BackgroundTool)

        try await Self.swap(mount, to: "second", cancelLog: log)
        _ = await background.canceler(forCompletionToken: "run-2")?()

        #expect(log.ran == ["second"])
    }

    // MARK: - The event of a direct call

    /// The session that mounts the tools of a mount as a Router session does, over a sink that records each event.
    private struct HostSession {
        /// The run plane.
        let runPlane = RunPlane(userPresence: .interactive)

        /// The sink that records the events.
        let sink = RecordingEventSink()

        /// The site of the tools.
        let site: MountSite

        init() {
            site = MountSite(
                sessionID: ULID(), runPlane: runPlane, sink: sink, inlineSettleGrace: 0, correctiveRetryCap: nil,
                personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: nil)
        }

        /// Calls the direct-only tool of `tools` as the model does, through the mount of the host.
        ///
        /// - Returns: The terminal event of the run of the call.
        func callDirectOnlyTool(of tools: [any Tool]) async throws -> OperationEvent {
            let tool = try #require(tools.first { $0.name == LabeledOperationTool.toolName })
            let mounted = try #require(
                ToolMounting.makeWrapped(tool: tool, site: site, configuration: .synchronous)
                    as? any Tool<LabeledCallArguments, String>)
            let pending = try await mounted.call(arguments: LabeledCallArguments(op: LabeledOperationTool.startOp))
            let token = try JSONDecoder().decode(PendingRunEnvelope.self, from: Data(pending.utf8)).completionToken
            return try await TerminalDetail.settledEvent(of: token, on: runPlane)
        }

        /// The terminal events of the tool, which each run posts one time.
        var events: [OperationEvent] {
            get async {
                await sink.events.filter { $0.tool == LabeledOperationTool.toolName && $0.kind == .completed }
            }
        }
    }

    @Test("a direct call is one event of the tool, and the call reaches the first tool")
    func directCallIsOneEvent() async throws {
        let host = HostSession()

        let terminal = try await host.callDirectOnlyTool(of: try Self.mount(labeled: "first").tools)

        #expect(await host.events == [terminal])
        #expect(terminal.tool == LabeledOperationTool.toolName && terminal.detail == "first:\(LabeledOperationTool.startOp)")
    }

    @Test("after a swap a direct call is one event of the tool, and the call reaches the replacement")
    func directCallAfterASwapIsOneEvent() async throws {
        let host = HostSession()
        let mount = try Self.mount(labeled: "first")
        try await Self.swap(mount, to: "second")

        let terminal = try await host.callDirectOnlyTool(of: mount.tools)

        #expect(await host.events == [terminal])
        #expect(terminal.tool == LabeledOperationTool.toolName && terminal.detail == "second:\(LabeledOperationTool.startOp)")
    }
}
