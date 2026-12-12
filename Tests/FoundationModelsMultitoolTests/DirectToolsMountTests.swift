import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Tests for the direct tools that `MultiTool.Registry.makeSessionTools(selection:embedder:sample:)` mounts after
/// the three doors: the tool of each noun that the host registered with `withOperationTool(noun:tool:)` (also
/// `withSessions(_:)` and `withAsk(_:)`) and that has at least one operation with tool exposure.
@Suite("DirectToolsMountTests")
struct DirectToolsMountTests {
    /// The names of the three doors, in mount order.
    static let doorNames = ["searchTools", "runCode", "graphql"]

    /// The names of the three doors in direct mode, in mount order.
    private static let directModeDoorNames = ["runCode", "graphql"]

    /// The noun that the fixture tool of the host has in the tests.
    private static let noun = "things"

    /// The op of the fixture that the checks of the tests read.
    private static let checkedOp = ExposureOperationTool.bothOp

    /// The tools of the host that the tests register, in the order they are registered. The order is neither the
    /// alphabetical order nor the reverse of it.
    private static func builderWithTheToolsOfTheHost() throws -> MultiTool.Builder {
        let mcpServers = try MCPServersTool(registry: MCPServerRegistry(storage: InMemoryMCPServerStorage([]))) { _ in
            true
        }
        return MultiTool.Builder(mode: .open)
            .withSessions(try SessionsTool(directory: SessionsToolFixtures.directoryWithLauncher()))
            .withAsk(try AskTool())
            .withOperationTool(noun: mcpServers.name, tool: mcpServers)
    }

    /// The names of the tools that a registry mounts.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The names, in mount order.
    /// - Throws: What the mount throws.
    private static func mountedNames(of registry: MultiTool.Registry) throws -> [String] {
        try registry.makeSessionTools(selection: nil).map(\.name)
    }

    // MARK: - Which nouns

    @Test("sessions, ask and mcpServers are direct tools after the three doors, in registration order")
    func hostNounsAreDirectToolsAfterTheDoors() throws {
        let registry = try Self.builderWithTheToolsOfTheHost().buildRegistry()

        #expect(try Self.mountedNames(of: registry) == Self.doorNames + ["sessions", "ask", "mcpServers"])
    }

    @Test("a noun whose operations all state graphQL adds no direct tool")
    func graphQLOnlyNounAddsNoDirectTool() throws {
        let graphQLOnly = ExposureOperationTool(operationDescriptors: ExposureOperationTool.graphQLOnlyDescriptors)
        let registry = try MultiTool.Builder(mode: .open)
            .withOperationTool(noun: Self.noun, tool: graphQLOnly)
            .withSessions(try SessionsTool(directory: SessionsToolFixtures.directoryWithLauncher()))
            .buildRegistry()

        #expect(try Self.mountedNames(of: registry) == Self.doorNames + ["sessions"])
    }

    @Test("a registry with no noun tool mounts the three doors alone")
    func noNounToolMountsTheDoorsAlone() throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(CitiesTool()).buildRegistry()

        #expect(try Self.mountedNames(of: registry) == Self.doorNames)
    }

    @Test("a tool in a group is no direct tool: only withOperationTool registers a noun tool of the host")
    func groupedToolIsNoDirectTool() throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addGroup(named: Self.noun, [ExposureOperationTool()])
            .buildRegistry()

        #expect(try Self.mountedNames(of: registry) == Self.doorNames)
    }

    @Test("a tool in a capability is no direct tool: only withOperationTool registers a noun tool of the host")
    func capabilityToolIsNoDirectTool() throws {
        let registry = try MultiTool.Builder(mode: .open)
            .withCapability(FixtureCapability(noun: Self.noun, tools: [ExposureOperationTool()]))
            .buildRegistry()

        #expect(try Self.mountedNames(of: registry) == Self.doorNames)
    }

    // MARK: - The doors

    @Test("direct mode mounts runCode and graphql, then the direct tools")
    func directModeMountsDirectToolsAfterTheDoors() throws {
        let registry = try Self.builderWithTheToolsOfTheHost().buildRegistry().directMode()

        #expect(try Self.mountedNames(of: registry) == Self.directModeDoorNames + ["sessions", "ask", "mcpServers"])
    }

    @Test("affordances names the direct tools after the doors")
    func affordancesNameTheDirectTools() throws {
        let registry = try Self.builderWithTheToolsOfTheHost().buildRegistry()

        #expect(registry.affordances == ["runCode", "searchTools", "graphql", "sessions", "ask", "mcpServers"])
    }

    @Test("the direct tool is the instance of the host")
    func directToolIsTheInstanceOfTheHost() throws {
        let tool = ExposureOperationTool()
        let registry = try MultiTool.Builder(mode: .open).withOperationTool(noun: Self.noun, tool: tool).buildRegistry()

        let mounted = try registry.makeSessionTools(selection: nil)

        #expect(mounted.last is ExposureOperationTool)
    }

    @Test("the direct tool keeps the name of the tool, not the noun")
    func directToolKeepsTheNameOfTheTool() throws {
        let registry = try MultiTool.Builder(mode: .open)
            .withOperationTool(noun: Self.noun, tool: ExposureOperationTool())
            .buildRegistry()

        #expect(try Self.mountedNames(of: registry) == Self.doorNames + [ExposureOperationTool.defaultName])
    }

    // MARK: - A name that two tools would have

    @Test("a direct tool with the name of a door is a build error", arguments: doorNames)
    func directToolWithTheNameOfADoorFails(door: String) throws {
        let builder = MultiTool.Builder(mode: .open)
            .withOperationTool(noun: Self.noun, tool: ExposureOperationTool(name: door))

        #expect {
            try builder.buildRegistry()
        } throws: { error in
            guard let builderError = error as? MultiToolBuilderError else { return false }
            return builderError.kind == .duplicateName && builderError.name == door
        }
    }

    @Test("two direct tools with one name are a build error")
    func twoDirectToolsWithOneNameFail() throws {
        let builder = MultiTool.Builder(mode: .open)
            .withOperationTool(noun: Self.noun, tool: ExposureOperationTool())
            .withOperationTool(noun: "others", tool: ExposureOperationTool())

        #expect {
            try builder.buildRegistry()
        } throws: { error in
            guard let builderError = error as? MultiToolBuilderError else { return false }
            return builderError.kind == .duplicateName && builderError.name == ExposureOperationTool.defaultName
        }
    }

    @Test("two nouns whose tools state only graphQL operations and share a name are no error")
    func graphQLOnlyToolsWithOneNameAreNoError() throws {
        let graphQLOnly = ExposureOperationTool(operationDescriptors: ExposureOperationTool.graphQLOnlyDescriptors)
        let builder = MultiTool.Builder(mode: .open)
            .withOperationTool(noun: Self.noun, tool: graphQLOnly)
            .withOperationTool(noun: "others", tool: graphQLOnly)

        #expect(throws: Never.self) { try builder.buildRegistry() }
    }

    // MARK: - The check of the host

    /// The calls that a check of the host saw.
    private final class Recorder: Sendable {
        /// The calls, in order.
        private let calls = Mutex<[InnerCall]>([])

        /// The calls that the check saw.
        var seen: [InnerCall] {
            calls.withLock { $0 }
        }

        /// The check: records the call and allows it.
        var check: InnerCallCheck {
            { [self] call in
                calls.withLock { $0.append(call) }
                return .allow
            }
        }
    }

    /// A registry with the fixture tool of the host, and the check of `recorder`.
    ///
    /// - Parameter recorder: The recorder whose check the builder gets.
    /// - Returns: The registry.
    /// - Throws: What `buildRegistry()` throws.
    private static func registry(checkedBy recorder: Recorder) throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open)
            .withOperationTool(noun: noun, tool: ExposureOperationTool())
            .withInnerCallCheck(recorder.check)
            .buildRegistry()
    }

    /// The payload of a direct call of the fixture tool.
    private static let directPayload = GeneratedContent(properties: ["op": checkedOp])

    @Test("a direct call goes to the host as its own event, so the check of a snippet does not see it")
    func directCallAsksNoInnerCallCheck() async throws {
        let recorder = Recorder()
        let mounted = try Self.registry(checkedBy: recorder).makeSessionTools(selection: nil)
        let direct = try #require(mounted.compactMap { $0 as? ExposureOperationTool }.first)

        _ = try await direct.perform(Self.directPayload)

        #expect(recorder.seen.isEmpty)
    }

    @Test("a call of the same operation in a snippet is checked one time")
    func snippetCallIsCheckedOneTime() async throws {
        let recorder = Recorder()
        let registry = try Self.registry(checkedBy: recorder)
        let path = try #require(registry.surface.entries.first { $0.path.hasPrefix("\(Self.noun).get") }?.path)

        _ = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(code: "try { await tools.\(path)({}); } catch (error) {} return 1;"))

        #expect(recorder.seen.count == 1)
    }

    @Test("the host finds the same operation for a direct call and for a call of the same operation in a snippet")
    func directAndSnippetCallsHaveOneOperation() async throws {
        let recorder = Recorder()
        let registry = try Self.registry(checkedBy: recorder)
        let mounted = try registry.makeSessionTools(selection: nil)
        let path = try #require(registry.surface.entries.first { $0.path.hasPrefix("\(Self.noun).get") }?.path)

        _ = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(code: "try { await tools.\(path)({}); } catch (error) {} return 1;"))
        let inSnippet = try #require(recorder.seen.first?.operation)
        let direct = OperationLookup(tools: mounted).operation(
            tool: ExposureOperationTool.defaultName, arguments: Self.directPayload)

        #expect(direct.descriptor == inSnippet)
    }

    @Test("the host finds no operation for a graphQL operation in the direct tool")
    func graphQLOperationIsUnresolvedInTheDirectTool() throws {
        let registry = try Self.registry(checkedBy: Recorder())
        let mounted = try registry.makeSessionTools(selection: nil)

        let answer = OperationLookup(tools: mounted).operation(
            tool: ExposureOperationTool.defaultName,
            arguments: GeneratedContent(properties: ["op": ExposureOperationTool.graphQLOp]))

        #expect(answer == .unresolved)
    }
}
