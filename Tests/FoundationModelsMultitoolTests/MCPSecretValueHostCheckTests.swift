// `MCPSecretValueHostCheckTests` — no check of the host receives the secret
// value of an MCP server (card ^jbvd57m). A check of a host can be a rule
// judge or a log, so it must not hold a secret.
//
// A host has two checks: the check of each call inside a `runCode` snippet
// (`InnerCallCheck`) and the checks of each GraphQL field
// (`GraphQLFieldCheck`). The first one gets the arguments with each secret
// value removed. A `GraphQLTool` of Extras gives its arguments to its own
// field checks, so a call of it that gives a secret value is refused before it
// runs. A call of a device of the user runs, and the field checks of the
// composed endpoint get its arguments with no secret value.
//
// The fixtures are those of `MCPSecretValueRefusalTests`. No case reads a
// clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests that no check of the host receives a secret value of an MCP server.
@Suite("MCPSecretValueHostCheckTests")
struct MCPSecretValueHostCheckTests {

    // MARK: - Fixtures

    /// The fixtures of the refusal of a secret value.
    typealias Fixtures = MCPSecretValueRefusalTests

    /// The changes that give a secret value.
    static let changes: [MCPSecretValueRefusalTests.Change] = [
        .addHeader, .updateEnv, .addHeaderInVariables, .unparsedAddHeader, .plainAddThenAddHeader,
        .addHeaderFromVariableDefault,
    ]

    /// The name of the `GraphQLTool` of Extras that a host adds.
    static let extrasToolName = "servers"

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

    /// Runs a snippet in a session over a registry with both checks of the host, and gives its answer.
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
        let tools = try register(MultiTool.Builder(mode: .open))
            .withInnerCallCheck(check.innerCallCheck)
            .withGraphQLFieldChecks([check])
            .buildRegistry().makeSessionTools(selection: nil)
        let runCode = try #require(tools.compactMap { tool in tool as? MultiTool }.first)
        let code = "try { return await \(call); } catch (error) { return String(error); }"
        return try await KeepingNoticeSink.withSession { _ in
            try await runCode.call(arguments: RunCodeArguments(code: code))
        }
    }

    /// A text as a JavaScript string literal.
    ///
    /// - Parameter text: The text.
    /// - Returns: The literal.
    /// - Throws: An error of the JSON encoder.
    private static func literal(_ text: String) throws -> String {
        String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
    }

    /// Expects that no check received the secret value, and that the change stored nothing.
    ///
    /// - Parameters:
    ///   - answer: The answer of the call.
    ///   - check: The check of the host.
    ///   - setup: The registry of the case.
    private static func expectNoSecretInTheChecks(
        _ answer: String, _ check: RecordingHostCheck, _ setup: MCPSecretValueRefusalTests.Setup
    ) {
        #expect(!check.seen.contains { $0.contains(Fixtures.token) }, "the check received: \(check.seen)")
        #expect(setup.keychain.isEmpty, "answer: \(answer)")
    }

    // MARK: - tools.graphql

    @Test("no check of the host receives a secret value of tools.graphql", arguments: changes)
    func graphQLBinding(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Fixtures.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(
            "tools.graphql(\(try Self.literal(change.composedDocument)), \(change.variablesJSON))", checkedBy: check
        ) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        Self.expectNoSecretInTheChecks(answer, check, setup)
    }

    /// Calls of `tools.graphql` whose text cannot be read and names a field of a secret value in another spelling:
    /// a document that does not parse, and a `variables` text that is not JSON.
    static let unreadableCalls: [String] = {
        let token = MCPSecretValueRefusalTests.token
        let documents = ["header_secrets", "HeaderSecrets", "header-secrets", "header secrets", "env.secrets"]
            .map { spelling in
                "tools.graphql(`mutation { mcpServers { add(input: {id: \"remote\", \(spelling): "
                    + "[{name: \"Authorization\", value: \"\(token)\"}]}) { id } }`)"
            }
        return documents + ["tools.graphql(`{ __typename }`, \"{'input': {'header-secrets': '\(token)'}}\")"]
    }()

    @Test(
        "no check of the host receives a secret value of a text that cannot be read, in any spelling",
        arguments: unreadableCalls)
    func unreadableText(_ call: String) async throws {
        let setup = try Fixtures.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(call, checkedBy: check) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        Self.expectNoSecretInTheChecks(answer, check, setup)
    }

    // MARK: - A whole mcpServers tool

    @Test(
        "no check of the host receives a secret value of a whole mcpServers tool",
        arguments: ["headerSecrets", "header_secrets"])
    func wholeTool(_ field: String) async throws {
        let setup = try Fixtures.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(
            "tools.mcpServers.add({id: \"remote\", url: \"https://example.com/mcp\", "
                + "\(field): [{name: \"Authorization\", value: \"\(Fixtures.token)\"}]})",
            checkedBy: check
        ) { builder in
            builder.addTool(setup.tool)
        }

        Self.expectNoSecretInTheChecks(answer, check, setup)
    }

    // MARK: - A GraphQLTool of Extras

    @Test("no check of the host receives a secret value of a GraphQLTool over the mcpServers endpoint",
        arguments: changes)
    func extrasToolOverTheEndpoint(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Fixtures.Setup()
        let check = RecordingHostCheck()
        let tool = GraphQLTool(
            name: Self.extrasToolName, description: "The MCP servers.", endpoint: setup.graph, checks: [check],
            nameHints: [:])

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \(try Self.literal(change.endpointDocument)), "
                + "variables: \(change.variablesJSON)})",
            checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        #expect(answer.contains(Fixtures.refusalCode), "answer: \(answer)")
        Self.expectNoSecretInTheChecks(answer, check, setup)
    }

    @Test("no check of the host receives a secret value of a GraphQLTool over the composed endpoint",
        arguments: changes)
    func extrasToolOverTheComposedEndpoint(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Fixtures.Setup()
        let check = RecordingHostCheck()
        let tool = GraphQLTool(
            name: Self.extrasToolName, description: "The MCP servers.", endpoint: try setup.composed(), checks: [check],
            nameHints: [:])

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \(try Self.literal(change.composedDocument)), "
                + "variables: \(change.variablesJSON)})",
            checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        #expect(answer.contains(Fixtures.refusalCode), "answer: \(answer)")
        Self.expectNoSecretInTheChecks(answer, check, setup)
    }

    @Test("a call of a GraphQLTool with no secret value is not refused")
    func aPlainCallIsNotRefused() async throws {
        let setup = try Fixtures.Setup()
        let check = RecordingHostCheck()
        let tool = GraphQLTool(
            name: Self.extrasToolName, description: "The MCP servers.", endpoint: setup.graph, checks: [check],
            nameHints: [:])

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \"{ __typename }\"})", checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        #expect(!answer.contains(Fixtures.refusalCode), "answer: \(answer)")
        #expect(!check.seen.isEmpty, "answer: \(answer)")
    }

    // MARK: - An argument with no input object

    /// A call that gives a secret value in an argument of a mutation of the `mcpServers` endpoint, with no input
    /// object.
    static let secretArgumentDocument =
        "mutation { addMCPServer(headerSecrets: \"\(MCPSecretValueRefusalTests.token)\") { name } }"

    @Test("no check of the host receives a secret argument of a GraphQLTool over the mcpServers endpoint")
    func extrasToolWithASecretArgument() async throws {
        let setup = try Fixtures.Setup()
        let check = RecordingHostCheck()
        let tool = GraphQLTool(
            name: Self.extrasToolName, description: "The MCP servers.", endpoint: setup.graph, checks: [check],
            nameHints: [:])

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \(try Self.literal(Self.secretArgumentDocument))})",
            checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        #expect(answer.contains(Fixtures.refusalCode), "answer: \(answer)")
        Self.expectNoSecretInTheChecks(answer, check, setup)
    }

    @Test("no field check of the composed endpoint receives a secret argument of a model")
    func aSecretArgumentAtTheComposedDoor() async throws {
        let setup = try Fixtures.Setup()
        let check = RecordingHostCheck()
        let endpoint = try setup.composed().with(session: nil, gate: .rootRun(checks: [check]))

        let answer = try await endpoint.execute(
            query: "mutation { mcpServers { add(headerSecrets: \"\(Fixtures.token)\") { id } } }", variables: [:],
            operationName: nil, viewer: nil)

        Self.expectNoSecretInTheChecks(answer, check, setup)
    }

    // MARK: - Arguments that the redaction hides

    /// An add of a model with no secret value, whose argument `--env-secrets` names a field of one: the redaction
    /// cannot find a place of a value in it, so it hides the arguments.
    static let hidingDocument = "mutation { mcpServers { add(input: {id: \"remote\", command: \"/usr/local/bin/x\", "
        + "args: [\"--env-secrets\"]}) { id } } }"

    /// The arguments of a field with a text that the redaction hides.
    static let hidingArguments = #"{"input":{"args":["--env-secrets"],"id":"remote"}}"#

    @Test("a field check cannot let a call of a model run whose arguments the redaction hides")
    func aModelCallWithHiddenArgumentsIsRefused() async throws {
        let setup = try Fixtures.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(
            "tools.graphql(\(try Self.literal(Self.hidingDocument)))", checkedBy: check
        ) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        #expect(answer.contains(Fixtures.refusalCode), "answer: \(answer)")
        #expect(try await setup.servers() == [Fixtures.github])
    }

    /// A check of the gate that records the arguments of each field, and allows it.
    final class ArgumentsCheck: GraphQLFieldCheck {
        /// The arguments of each question, in order.
        private let received = Mutex<[String]>([])

        /// The arguments of each question.
        var arguments: [String] {
            received.withLock { $0 }
        }

        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            received.withLock { $0.append(contentsOf: work.argumentTexts) }
            return nil
        }

        func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
            received.withLock { $0.append(work.argumentsJSON) }
            return nil
        }
    }

    /// The work of a mutation with no operation, with ``hidingArguments``.
    ///
    /// - Parameter viewer: The client of the call.
    /// - Returns: The work.
    private static func hidingWork(of viewer: GraphQLViewer?) -> GraphQLUnresolvedFieldWork {
        GraphQLUnresolvedFieldWork(
            endpoint: "mcpServers", field: "addMCPServer", argumentsJSON: hidingArguments, viewer: viewer)
    }

    @Test(
        "the field check wrapper denies hidden arguments of a call that is not of a device of the user",
        arguments: [nil, GraphQLViewer(clientId: "client-external", trust: .external)])
    func theWrapperDeniesHiddenArguments(_ viewer: GraphQLViewer?) async {
        let check = ArgumentsCheck()

        let denial = await SecretFreeArgumentsCheck(hostCheck: check).checkUnresolved(Self.hidingWork(of: viewer))

        #expect(denial?.code == Fixtures.refusalCode && check.arguments.isEmpty, "denial: \(String(describing: denial))")
    }

    @Test("the field check wrapper gives a call of a device of the user a JSON object with no hidden text")
    func theWrapperGivesAJSONObject() async throws {
        let check = ArgumentsCheck()
        let viewer = GraphQLViewer(clientId: "client-device", trust: .userDevice)

        let denial = await SecretFreeArgumentsCheck(hostCheck: check).checkUnresolved(Self.hidingWork(of: viewer))

        let received = try #require(check.arguments.first)
        let object = try JSONDecoder().decode([String: String].self, from: Data(received.utf8))
        #expect(denial == nil && object.values.allSatisfy { $0 == SecretArgumentPaths.mark }, "received: \(received)")
    }

    // MARK: - A device of the user

    @Test(
        "a field check gets a change of a device of the user with no secret value, and the change runs",
        arguments: [
            MCPSecretValueRefusalTests.Change.addHeader, .updateEnv, .addHeaderInVariables, .plainAddThenAddHeader,
        ])
    func aUserDeviceChangeRuns(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Fixtures.Setup()
        let check = RecordingHostCheck()
        let endpoint = try setup.composed().with(session: nil, gate: .rootRun(checks: [check]))

        let answer = try await endpoint.execute(
            query: change.composedDocument, variables: change.variables, operationName: nil,
            viewer: GraphQLViewer(clientId: "client-device", trust: .userDevice))

        #expect(setup.keychain.values.contains(Fixtures.token), "answer: \(answer)")
        #expect(!check.seen.isEmpty)
        #expect(!check.seen.contains { $0.contains(Fixtures.token) }, "the check received: \(check.seen)")
    }
}
