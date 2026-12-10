// `MCPSecretHostCheckTests` — no check of the host receives the secret value
// of an MCP server (card ^jbvd57m). A check of a host can be a rule judge or a
// log, so it must not hold a secret.
//
// A host has two checks: the check of each call inside a `runCode` snippet
// (`InnerCallCheck`) and the checks of each GraphQL field (`GraphQLFieldCheck`).
// A call of a model that gives a secret value is refused before each one, for
// `tools.graphql`, for a whole `mcpServers` tool that the host adds, also in a
// decorator, and for a `GraphQLTool` of Extras over the `mcpServers` endpoint. A call of a device
// of the user runs, and the field check gets its arguments with no secret
// value.
//
// Each case uses its own registry. No case reads a clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests that no check of the host receives a secret value of an MCP server.
@Suite("MCPSecretHostCheckTests", .timeLimit(.minutes(1)))
struct MCPSecretHostCheckTests {

    // MARK: - Fixtures

    /// The fixtures of the refusal tests: the token, the registry and the changes.
    private typealias Refusal = MCPSecretValueRefusalTests

    /// A check of the host that records everything that it receives, and allows each call.
    final class RecordingHostCheck: GraphQLFieldCheck {
        /// What each call of the check received, as text.
        private let received = Mutex<[String]>([])

        /// What each call of the check received.
        var seen: [String] {
            received.withLock { $0 }
        }

        /// The check of each call inside a snippet.
        var innerCallCheck: InnerCallCheck {
            { call in
                self.record(call)
                return .allow
            }
        }

        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            record(work)
            return nil
        }

        func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
            record(work)
            return nil
        }

        /// Records a value that the check received, with each of its properties.
        ///
        /// - Parameter value: The value.
        private func record(_ value: Any) {
            received.withLock { $0.append(String(reflecting: value)) }
        }
    }

    /// A decorator of a host around the `mcpServers` tool, for example one that counts the calls.
    struct DecoratedServers: Tool, ToolDecorator {
        /// The tool beneath this decorator.
        let wrapped: MCPServersTool

        var name: String { wrapped.name }

        var description: String { wrapped.description }

        var parameters: GenerationSchema { wrapped.parameters }

        func call(arguments: GeneratedContent) async throws -> String {
            try await wrapped.call(arguments: arguments)
        }
    }

    /// A decorator of a host that also describes the operations, so the registry makes its verbs: the parent of
    /// each verb is the decorator.
    struct DecoratedOperations: OperationDescribing, ToolDecorator {
        /// The tool beneath this decorator.
        let wrapped: MCPServersTool

        var name: String { wrapped.name }

        var description: String { wrapped.description }

        var parameters: GenerationSchema { wrapped.parameters }

        var operationDescriptors: [OperationDescriptor] { wrapped.operationDescriptors }

        func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
            wrapped.operationDescriptor(for: arguments)
        }

        func call(arguments: GeneratedContent) async throws -> String {
            try await wrapped.call(arguments: arguments)
        }

        func perform(_ arguments: GeneratedContent) async throws -> String {
            try await wrapped.perform(arguments)
        }
    }

    /// The name of the `GraphQLTool` of Extras that a host adds.
    static let extrasToolName = "servers"

    /// Runs a snippet over a registry with both checks of the host, and gives its answer.
    ///
    /// - Parameters:
    ///   - call: The call of the snippet, for example `tools.graphql(…)`.
    ///   - check: The check of the host.
    ///   - register: Adds the tool of the case to the builder.
    /// - Returns: The text of the answer.
    /// - Throws: An error of the build or of the run.
    private static func run(
        _ call: String, checkedBy check: RecordingHostCheck,
        registering register: (MultiTool.Builder) -> MultiTool.Builder
    ) async throws -> String {
        let registry = try register(MultiTool.Builder(mode: .open))
            .withInnerCallCheck(check.innerCallCheck)
            .withGraphQLFieldChecks([check])
            .buildRegistry()
        return try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(
                code: "try { return await \(call); } catch (error) { return String(error); }"))
    }

    /// A text as a JavaScript string literal.
    ///
    /// - Parameter text: The text.
    /// - Returns: The literal.
    /// - Throws: An error of the JSON encoder.
    private static func literal(_ text: String) throws -> String {
        String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
    }

    /// Expects that the call was refused, that no check received the secret value, and that nothing changed.
    ///
    /// - Parameters:
    ///   - answer: The answer of the call.
    ///   - check: The check of the host.
    ///   - setup: The registry of the case.
    /// - Throws: An error of the storage.
    private static func expectRefusedBeforeEachCheck(
        _ answer: String, _ check: RecordingHostCheck, _ setup: MCPSecretValueRefusalTests.Setup
    ) async throws {
        #expect(answer.contains(Refusal.refusalCode), "answer: \(answer)")
        #expect(!check.seen.contains { $0.contains(Refusal.token) }, "the check received: \(check.seen)")
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    // MARK: - tools.graphql

    @Test(
        "no check of the host receives a secret value of tools.graphql",
        arguments: MCPSecretValueRefusalTests.Change.allCases)
    func graphQLBinding(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(
            "tools.graphql(\(try Self.literal(change.composedDocument)), \(change.variablesJSON))", checkedBy: check
        ) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    /// `variables` texts that give a secret value: JSON in a text, JSON in a code fence, and a text that is not JSON.
    static let variableTexts: [String] = {
        let json = MCPSecretValueRefusalTests.Change.addHeaderInVariables.variablesJSON
        return [json, "```json\n\(json)\n```", "headerSecrets = \(MCPSecretValueRefusalTests.token)"]
    }()

    @Test("no check of the host receives a secret value in the variables text of tools.graphql", arguments: variableTexts)
    func graphQLVariablesText(_ variables: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let document = MCPSecretValueRefusalTests.Change.addHeaderInVariables.composedDocument

        let answer = try await Self.run(
            "tools.graphql({query: \(try Self.literal(document)), variables: \(try Self.literal(variables))})",
            checkedBy: check
        ) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    // MARK: - A whole mcpServers tool

    /// Calls of a verb of a whole `mcpServers` tool that give a secret value.
    static let verbCalls: [String] = {
        let add = "add({id: \"remote\", url: \"https://example.com/mcp\", "
        let list = "[{name: \"Authorization\", value: \"\(MCPSecretValueRefusalTests.token)\"}]"
        return [
            "\(add)headerSecrets: \(list)})",
            "\(add)header_secrets: {Authorization: \"\(MCPSecretValueRefusalTests.token)\"}})",
            "edit({id: \"github\", envSecrets: \(list)})",
        ]
    }()

    @Test("no check of the host receives a secret value of a whole mcpServers tool", arguments: verbCalls)
    func wholeTool(_ call: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run("tools.mcpServers.\(call)", checkedBy: check) { builder in
            builder.addTool(setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
        #expect(setup.approvals.value == 0)
    }

    @Test("no check of the host receives a secret value of a verb of a decorated mcpServers tool", arguments: verbCalls)
    func verbOfADecoratedTool(_ call: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run("tools.mcpServers.\(call)", checkedBy: check) { builder in
            builder.addTool(DecoratedOperations(wrapped: setup.tool))
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
        #expect(setup.approvals.value == 0)
    }

    /// Arguments of a decorated `mcpServers` tool that give a secret value.
    static let decoratedToolArguments: [String] = {
        let add = "op: \"add mcp server\", id: \"remote\", url: \"https://example.com/mcp\""
        let list = "[{name: \"Authorization\", value: \"\(MCPSecretValueRefusalTests.token)\"}]"
        return [
            "{\(add), headerSecrets: \(list)}",
            "{\(add), header_secrets: {Authorization: \"\(MCPSecretValueRefusalTests.token)\"}}",
            "{\(add), input: {headerSecrets: \(list)}}",
            "{op: \"edit mcp server\", id: \"github\", envSecrets: \(list)}",
        ]
    }()

    @Test(
        "no check of the host receives a secret value of a decorated mcpServers tool",
        arguments: decoratedToolArguments)
    func decoratedTool(_ arguments: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run("tools.mcpServers(\(arguments))", checkedBy: check) { builder in
            builder.addTool(DecoratedServers(wrapped: setup.tool))
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    // MARK: - A GraphQLTool of Extras

    @Test(
        "no check of the host receives a secret value of a GraphQLTool over the mcpServers endpoint",
        arguments: MCPSecretValueRefusalTests.Change.allCases)
    func extrasToolOverTheEndpoint(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let tool = GraphQLTool(
            name: Self.extrasToolName, description: "The MCP servers.", endpoint: setup.graph, checks: [check])

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \(try Self.literal(change.endpointDocument)), "
                + "variables: \(change.variablesJSON)})",
            checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    @Test(
        "no check of the host receives a secret value of a GraphQLTool over the composed endpoint",
        arguments: MCPSecretValueRefusalTests.Change.allCases)
    func extrasToolOverTheComposedEndpoint(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let tool = GraphQLTool(
            name: Self.extrasToolName, description: "The MCP servers.", endpoint: try setup.composed(), checks: [check])

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \(try Self.literal(change.composedDocument)), "
                + "variables: \(change.variablesJSON)})",
            checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    // MARK: - A device of the user

    @Test(
        "a field check gets a change of a device of the user with no secret value, and the change runs",
        arguments: [
            MCPSecretValueRefusalTests.Change.addHeader, .updateEnv, .addHeaderInVariables, .addSnakeCaseHeader,
            .addSnakeCaseHeaderInVariables, .addHeaderFromVariableDefault, .plainAddThenAddHeader,
        ])
    func aUserDeviceChangeRuns(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let endpoint = try setup.composed().with(session: nil, gate: ComposedGraphQLGate(checks: [check]))

        let answer = try await endpoint.execute(
            query: change.composedDocument, variables: change.variables, operationName: nil,
            viewer: Refusal.userDeviceViewer)

        #expect(setup.secrets.stored.withLock { $0.values.contains(Refusal.token) }, "answer: \(answer)")
        #expect(!check.seen.isEmpty)
        #expect(!check.seen.contains { $0.contains(Refusal.token) }, "the check received: \(check.seen)")
    }

    // MARK: - A call with no secret value

    @Test("each check of the host still gets a call of tools.graphql with no secret value")
    func aPlainGraphQLCallIsChecked() async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let document = "mutation { mcpServers { add(input: {id: \"plain\", command: \"/usr/local/bin/plain-mcp\"}) "
            + "{ id } } }"

        let answer = try await Self.run("tools.graphql(\(try Self.literal(document)))", checkedBy: check) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        #expect(!answer.contains(Refusal.refusalCode), "answer: \(answer)")
        #expect(check.seen.contains { $0.contains("plain-mcp") }, "the check received: \(check.seen)")
    }

    @Test("a search of a decorated mcpServers tool for the word headerSecrets is not refused")
    func aSearchForTheNameIsNotRefused() async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(
            "tools.mcpServers({op: \"search mcp server\", query: \"headerSecrets\"})", checkedBy: check
        ) { builder in
            builder.addTool(DecoratedServers(wrapped: setup.tool))
        }

        #expect(!answer.contains(Refusal.refusalCode), "answer: \(answer)")
        #expect(!check.seen.isEmpty, "answer: \(answer)")
    }
}
