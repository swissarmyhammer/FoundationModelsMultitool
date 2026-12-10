// `MCPSecretValueRefusalTests` — only a person gives the secret value of an
// MCP server (the user's D100 (d): "No secret value goes through the endpoint
// or the tool: the user types a secret in the Settings scene, and the agent
// asks the user with an elicitation").
//
// A person is a viewer with the trust `.userDevice`, for example the Settings
// scene of the app. A call with no viewer (a model) and a call of a viewer
// with the trust `.external` may not give a secret value: each GraphQL door
// refuses it with `SECRET_VALUE_REFUSED`, and the value goes to no Keychain
// item, no stored server and no answer. The GraphQL doors are `execute` and
// `subscribe` of the `mcpServers` endpoint and of the composed endpoint, the
// `graphql` tool and `tools.graphql`.
//
// The `mcpServers` tool has no viewer: each call is a call of the agent. It
// has no input for a secret value, and it must say so: it refuses
// `headerSecrets` and `envSecrets` in each spelling, in a wrapper and in JSON
// text, and it asks the person nothing.
//
// Each case uses its own registry. No case reads a clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the refusal of a secret value of an MCP server from a call that may not give one.
@Suite("MCPSecretValueRefusalTests", .timeLimit(.minutes(1)))
struct MCPSecretValueRefusalTests {

    // MARK: - Fixtures

    /// The secret value of each change. No answer and no stored server may hold it.
    static let token = "s3cr3t-t0ken-value"

    /// The code of the refusal.
    static let refusalCode = "SECRET_VALUE_REFUSED"

    /// The stdio server that each registry holds first.
    static let github = MCPServerEntry(
        name: "github", transport: .stdio(command: "/usr/local/bin/github-mcp", args: [], env: [:]))

    /// The name of the http server that an add adds.
    static let remoteName = "remote"

    /// The url of the http server that an add adds.
    static let remoteURL = "https://example.com/mcp"

    /// A client that is not a device of the user.
    static let externalViewer = GraphQLViewer(clientId: "client-external", trust: .external)

    /// A device of the user, for example the Mac app.
    static let userDeviceViewer = GraphQLViewer(clientId: "client-device", trust: .userDevice)

    /// Each caller that may not give a secret value: a model, and a client that is not a device of the user.
    static let untrustedViewers: [GraphQLViewer?] = [nil, externalViewer]

    /// The count of the times that the tool asked the person to approve a change.
    final class ApprovalCount: Sendable {
        /// The count.
        private let count = Mutex(0)

        /// The count now.
        var value: Int {
            count.withLock { $0 }
        }

        /// Counts one question, and approves the change.
        ///
        /// - Returns: True.
        func approve() -> Bool {
            count.withLock { $0 += 1 }
            return true
        }
    }

    /// The registry, its Keychain port and its tool, for one case.
    struct Setup {
        /// The storage.
        let storage = InMemoryMCPServerStorage([MCPSecretValueRefusalTests.github])

        /// The Keychain port.
        let secrets = MCPServerSecretsTests.RecordingSecrets()

        /// The questions to the person.
        let approvals = ApprovalCount()

        /// The registry.
        let registry: MCPServerRegistry

        /// The `mcpServers` tool, whose approver approves each change.
        let tool: MCPServersTool

        /// The registry of `runCode` and of the session tools, with the `mcpServers` tool.
        let session: MultiTool.Registry

        /// Makes a setup whose storage holds ``MCPSecretValueRefusalTests/github``.
        ///
        /// - Throws: An error of the tool or of the registry.
        init() throws {
            registry = MCPServerRegistry(storage: storage, secrets: secrets)
            let approvals = approvals
            tool = try MCPServersTool(registry: registry) { _ in approvals.approve() }
            session = try MultiTool.Builder(mode: .open).withOperationTool(noun: tool.name, tool: tool)
                .buildRegistry()
        }

        /// The `mcpServers` endpoint of the registry.
        var graph: MCPServersGraph {
            MCPServersGraph.endpoint(of: registry)
        }

        /// The composed endpoint with the group `mcpServers`.
        ///
        /// - Returns: The endpoint.
        /// - Throws: When the tool gives no group, or an error of the composition.
        func composed() throws -> ComposedGraphQLEndpoint {
            try ComposedGraphQLEndpoint(groups: [try #require(tool.graphQLGroups.first)])
        }

        /// The `graphql` tool of the session.
        ///
        /// - Returns: The tool.
        /// - Throws: When the session has no such tool.
        func graphQLTool() throws -> UnifiedGraphQLTool {
            try #require(
                try session.makeSessionTools(selection: nil).compactMap { tool in tool as? UnifiedGraphQLTool }.first)
        }

        /// Runs a snippet with `runCode`.
        ///
        /// - Parameter code: The snippet.
        /// - Returns: The text of the answer.
        /// - Throws: What the call throws.
        func runCode(_ code: String) async throws -> String {
            try await MultiTool(registry: session).call(arguments: RunCodeArguments(code: code))
        }

        /// Tells that nothing changed: the storage has only the first server, and the Keychain has no item.
        ///
        /// - Returns: True when nothing changed.
        /// - Throws: An error of the storage.
        func changedNothing() async throws -> Bool {
            let servers = try await storage.loadServers()
            return servers == [MCPSecretValueRefusalTests.github] && secrets.stored.withLock { $0.isEmpty }
        }
    }

    // MARK: - The GraphQL changes

    /// A mutation that gives a secret value.
    enum Change: CaseIterable, CustomTestStringConvertible {
        /// An add of an http server with `headerSecrets` in the document.
        case addHeader

        /// An update of a stdio server with `envSecrets` in the document.
        case updateEnv

        /// An add with `headerSecrets` in a variable.
        case addHeaderInVariables

        /// An add with the name `header_secrets`, which the name rewrite of the endpoint reads as `headerSecrets`.
        case addSnakeCaseHeader

        /// An add with the key `header_secrets` in a variable, which the name rewrite reads as `headerSecrets`.
        case addSnakeCaseHeaderInVariables

        /// An add with `headerSecrets` in the default of a variable that the call leaves out.
        case addHeaderFromVariableDefault

        /// An add with `headerSecrets` in a document that does not parse.
        case unparsedAddHeader

        /// An add of a server with no secret, then an add with `headerSecrets`, in one mutation.
        case plainAddThenAddHeader

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .addHeader: "an add with headerSecrets"
            case .updateEnv: "an update with envSecrets"
            case .addHeaderInVariables: "an add with headerSecrets in a variable"
            case .addSnakeCaseHeader: "an add with header_secrets"
            case .addSnakeCaseHeaderInVariables: "an add with header_secrets in a variable"
            case .addHeaderFromVariableDefault: "an add with headerSecrets in the default of a left-out variable"
            case .unparsedAddHeader: "an add with headerSecrets in a document that does not parse"
            case .plainAddThenAddHeader: "an add with no secret, then an add with headerSecrets"
            }
        }

        /// The GraphQL list of one setting with the secret value.
        private static var secretList: String {
            "[{name: \"Authorization\", value: \"\(MCPSecretValueRefusalTests.token)\"}]"
        }

        /// The input object of an add of the http server, with the secret value in a field.
        ///
        /// - Parameter field: The name of the field, and its value.
        /// - Returns: The input object.
        private static func addInput(_ field: String) -> String {
            let test = MCPSecretValueRefusalTests.self
            return "{id: \"\(test.remoteName)\", url: \"\(test.remoteURL)\", \(field)}"
        }

        /// The input object of the change, or the variable `$input`.
        private var input: String {
            switch self {
            case .addHeader, .unparsedAddHeader, .plainAddThenAddHeader:
                Self.addInput("headerSecrets: \(Self.secretList)")
            case .addSnakeCaseHeader:
                Self.addInput("header_secrets: \(Self.secretList)")
            case .addHeaderFromVariableDefault:
                Self.addInput("headerSecrets: $secrets")
            case .updateEnv:
                "{id: \"\(MCPSecretValueRefusalTests.github.name)\", envSecrets: \(Self.secretList)}"
            case .addHeaderInVariables, .addSnakeCaseHeaderInVariables:
                "$input"
            }
        }

        /// The variable definitions of the operation.
        private var definitions: String {
            switch self {
            case .addHeaderInVariables, .addSnakeCaseHeaderInVariables:
                "($input: AddMCPServerInput!)"
            case .addHeaderFromVariableDefault:
                "($secrets: [MCPServerSettingInput!] = \(Self.secretList))"
            case .addHeader, .updateEnv, .addSnakeCaseHeader, .unparsedAddHeader, .plainAddThenAddHeader:
                ""
            }
        }

        /// The key of the secret values in the variable `$input`, or `nil` for a change with no variable.
        private var variableKey: String? {
            switch self {
            case .addHeaderInVariables: "headerSecrets"
            case .addSnakeCaseHeaderInVariables: "header_secrets"
            case .addHeader, .updateEnv, .addSnakeCaseHeader, .addHeaderFromVariableDefault, .unparsedAddHeader,
                .plainAddThenAddHeader:
                nil
            }
        }

        /// The values of the variables of the document.
        var variables: [String: Map] {
            guard let variableKey else {
                return [:]
            }
            let test = MCPSecretValueRefusalTests.self
            let secrets: Map = [["name": "Authorization", "value": .string(test.token)]]
            return ["input": ["id": .string(test.remoteName), "url": .string(test.remoteURL), variableKey: secrets]]
        }

        /// The JSON text of ``variables``, for a snippet.
        var variablesJSON: String {
            guard let variableKey else {
                return "{}"
            }
            let test = MCPSecretValueRefusalTests.self
            return "{\"input\": {\"id\": \"\(test.remoteName)\", \"url\": \"\(test.remoteURL)\", "
                + "\"\(variableKey)\": [{\"name\": \"Authorization\", \"value\": \"\(test.token)\"}]}}"
        }

        /// A mutation with these selections, cut at its end when the change has a document that does not parse.
        ///
        /// - Parameter selections: The selections of the mutation.
        /// - Returns: The document.
        private func mutation(_ selections: String) -> String {
            let document = "mutation\(definitions) { \(selections) }"
            return self == .unparsedAddHeader ? String(document.dropLast()) : document
        }

        /// The add of a server with no secret, which comes first in ``plainAddThenAddHeader``.
        private static let plainInput = "{id: \"plain\", command: \"/usr/local/bin/plain-mcp\"}"

        /// The mutation of the `mcpServers` endpoint.
        var endpointDocument: String {
            let field = self == .updateEnv ? "updateMCPServer" : "addMCPServer"
            guard self == .plainAddThenAddHeader else {
                return mutation("\(field)(input: \(input)) { name }")
            }
            return mutation(
                "plain: addMCPServer(input: \(Self.plainInput)) { name } secret: \(field)(input: \(input)) { name }")
        }

        /// The mutation of the group `mcpServers` of the composed endpoint.
        var composedDocument: String {
            let field = self == .updateEnv ? "update" : "add"
            guard self == .plainAddThenAddHeader else {
                return mutation("mcpServers { \(field)(input: \(input)) { id } }")
            }
            return mutation(
                "mcpServers { plain: add(input: \(Self.plainInput)) { id } secret: \(field)(input: \(input)) { id } }")
        }
    }

    // MARK: - The GraphQL doors

    /// A GraphQL door that takes a viewer.
    enum ViewerDoor: CaseIterable, CustomTestStringConvertible {
        /// `execute` of the `mcpServers` endpoint.
        case endpointExecute

        /// `execute` of the composed endpoint.
        case composedExecute

        /// `subscribe` of the `mcpServers` endpoint.
        case endpointSubscribe

        /// `subscribe` of the composed endpoint.
        case composedSubscribe

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .endpointExecute: "execute of the mcpServers endpoint"
            case .composedExecute: "execute of the composed endpoint"
            case .endpointSubscribe: "subscribe of the mcpServers endpoint"
            case .composedSubscribe: "subscribe of the composed endpoint"
            }
        }

        /// Runs a change through this door.
        ///
        /// - Parameters:
        ///   - change: The change.
        ///   - setup: The registry and the tools.
        ///   - viewer: The viewer of the call, or `nil` for a model.
        /// - Returns: The text of the answer: the first response of a subscription.
        /// - Throws: What the door throws.
        func run(_ change: Change, on setup: Setup, viewer: GraphQLViewer?) async throws -> String {
            switch self {
            case .endpointExecute:
                try await setup.graph.execute(
                    query: change.endpointDocument, variables: change.variables, operationName: nil, viewer: viewer)
            case .composedExecute:
                try await setup.composed().execute(
                    query: change.composedDocument, variables: change.variables, operationName: nil, viewer: viewer)
            case .endpointSubscribe:
                try await Self.firstResponse(
                    of: try await setup.graph.subscribe(
                        query: change.endpointDocument, variables: change.variables, operationName: nil,
                        viewer: viewer))
            case .composedSubscribe:
                try await Self.firstResponse(
                    of: try await setup.composed().subscribe(
                        query: change.composedDocument, variables: change.variables, operationName: nil,
                        viewer: viewer))
            }
        }

        /// The first response of a stream, or an empty text when the stream ends with no response.
        ///
        /// - Parameter stream: The stream.
        /// - Returns: The first response.
        /// - Throws: The error of the stream.
        private static func firstResponse(of stream: AsyncThrowingStream<String, Error>) async throws -> String {
            for try await response in stream {
                return response
            }
            return ""
        }
    }

    /// A door of a model: it takes no viewer.
    enum ModelDoor: CaseIterable, CustomTestStringConvertible {
        /// The `graphql` tool of the session.
        case graphQLTool

        /// `tools.graphql` in a `runCode` snippet.
        case runCodeGraphQL

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .graphQLTool: "the graphql tool"
            case .runCodeGraphQL: "tools.graphql in runCode"
            }
        }

        /// Runs a change through this door.
        ///
        /// - Parameters:
        ///   - change: The change.
        ///   - setup: The registry and the tools.
        /// - Returns: The text of the answer.
        /// - Throws: What the door throws.
        func run(_ change: Change, on setup: Setup) async throws -> String {
            switch self {
            case .graphQLTool:
                try await setup.graphQLTool().call(
                    arguments: GraphQLArguments(query: change.composedDocument, variables: change.variables))
            case .runCodeGraphQL:
                try await setup.runCode(
                    "try { return await tools.graphql(`\(change.composedDocument)`, \(change.variablesJSON)); } "
                        + "catch (error) { return String(error); }")
            }
        }
    }

    // MARK: - A caller that may not give a secret value

    @Test(
        "a secret value of a model or an external viewer is refused at each viewer door and changes nothing",
        arguments: ViewerDoor.allCases, Change.allCases)
    func anUntrustedViewerIsRefused(_ door: ViewerDoor, _ change: Change) async throws {
        for viewer in Self.untrustedViewers {
            let setup = try Setup()

            let answer = try await door.run(change, on: setup, viewer: viewer)

            #expect(answer.contains(Self.refusalCode), "viewer \(String(describing: viewer?.trust)): \(answer)")
            #expect(!answer.contains(Self.token), "answer: \(answer)")
            #expect(try await setup.changedNothing(), "answer: \(answer)")
        }
    }

    @Test(
        "a secret value of a model is refused at each model door and changes nothing",
        arguments: ModelDoor.allCases, Change.allCases)
    func aModelDoorIsRefused(_ door: ModelDoor, _ change: Change) async throws {
        let setup = try Setup()

        let answer = try await door.run(change, on: setup)

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(!answer.contains(Self.token), "answer: \(answer)")
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    @Test(
        "a misspelled secret key beside an empty true field is refused, and no answer holds its value",
        arguments: [ViewerDoor.endpointExecute, .composedExecute])
    func aMisspelledKeyBesideTheFieldIsRefused(_ door: ViewerDoor) async throws {
        let setup = try Setup()
        let input: Map = [
            "id": .string(Self.remoteName), "url": .string(Self.remoteURL), "headerSecrets": nil,
            "headerSecrts": [["name": "Authorization", "value": .string(Self.token)]],
        ]
        let add = "mutation($input: AddMCPServerInput!) { addMCPServer(input: $input) { name } }"
        let composed = "mutation($input: AddMCPServerInput!) { mcpServers { add(input: $input) { id } } }"

        let answer =
            door == .endpointExecute
            ? try await setup.graph.execute(query: add, variables: ["input": input], operationName: nil, viewer: nil)
            : try await setup.composed().execute(
                query: composed, variables: ["input": input], operationName: nil, viewer: nil)

        #expect(answer.contains(Self.refusalCode) && !answer.contains(Self.token), "answer: \(answer)")
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    // MARK: - A device of the user

    @Test(
        "addMCPServer with headerSecrets of a user-device viewer stores the value in the Keychain",
        arguments: [ViewerDoor.endpointExecute, .composedExecute],
        [Change.addHeader, .addHeaderInVariables, .addSnakeCaseHeader])
    func aUserDeviceAddWorks(_ door: ViewerDoor, _ change: Change) async throws {
        let setup = try Setup()

        let answer = try await door.run(change, on: setup, viewer: Self.userDeviceViewer)
        let servers = try await setup.storage.loadServers()

        #expect(!answer.contains("\"errors\""), "answer: \(answer)")
        #expect(setup.secrets.stored.withLock { $0 } == ["mcp.remote.header.Authorization": Self.token])
        #expect(servers.map(\.name) == [Self.github.name, Self.remoteName])
    }

    @Test(
        "updateMCPServer with envSecrets of a user-device viewer stores the value in the Keychain",
        arguments: [ViewerDoor.endpointExecute, .composedExecute])
    func aUserDeviceUpdateWorks(_ door: ViewerDoor) async throws {
        let setup = try Setup()

        let answer = try await door.run(.updateEnv, on: setup, viewer: Self.userDeviceViewer)

        #expect(setup.secrets.stored.withLock { $0.values.contains(Self.token) }, "answer: \(answer)")
    }

    // MARK: - A call of a model with no secret value

    @Test(
        "a call of a model that names a field of a secret value, but gives no value, runs",
        arguments: [
            "headerSecrets: []", "headerSecrets: null", "tags: [\"headerSecrets\"]",
        ])
    func aCallWithNoSecretValueRuns(_ field: String) async throws {
        let setup = try Setup()

        let answer = try await setup.graph.execute(
            query: "mutation { addMCPServer(input: {id: \"\(Self.remoteName)\", url: \"\(Self.remoteURL)\", "
                + "\(field)}) { name } }",
            variables: [:], operationName: nil, viewer: nil)

        #expect(!answer.contains("\"errors\""), "answer: \(answer)")
    }

    // MARK: - The mcpServers tool

    /// A payload of the `mcpServers` tool that gives a secret value, as JSON text.
    static let toolPayloads: [String] = {
        let add = "\"id\": \"\(remoteName)\", \"url\": \"\(remoteURL)\""
        let list = "[{\"name\": \"Authorization\", \"value\": \"\(token)\"}]"
        let object = "{\"Authorization\": \"\(token)\"}"
        let escaped = "{\\\"headerSecrets\\\": {\\\"Authorization\\\": \\\"\(token)\\\"}}"
        return [
            "{\"op\": \"add mcp server\", \(add), \"headerSecrets\": \(list)}",
            "{\"op\": \"add mcp server\", \(add), \"header_secrets\": \(object)}",
            "{\"op\": \"add mcp server\", \(add), \"HeaderSecrets\": \"\(token)\"}",
            "{\"op\": \"add mcp server\", \(add), \"header-secrets\": \(list)}",
            "{\"op\": \"add mcp server\", \(add), \"headerSecret\": \(object)}",
            "{\"op\": \"add mcp server\", \(add), \"envSecrets\": \(list)}",
            "{\"op\": \"add mcp server\", \(add), \"env_secrets\": \(object)}",
            "{\"op\": \"add mcp server\", \(add), \"input\": {\"headerSecrets\": \(list)}}",
            "{\"op\": \"add mcp server\", \(add), \"input\": \"\(escaped)\"}",
            "{\"arguments\": {\"op\": \"add mcp server\", \(add), \"headerSecrets\": \(list)}}",
            "{\"op\": \"edit mcp server\", \"id\": \"\(github.name)\", \"envSecrets\": \(list)}",
            "{\"op\": \"list mcp servers\", \"headerSecrets\": \(list)}",
        ]
    }()

    @Test("the mcpServers tool refuses a secret value, asks the person nothing and changes nothing",
        arguments: toolPayloads)
    func theToolRefuses(_ json: String) async throws {
        let setup = try Setup()

        let answer = try await setup.tool.call(arguments: try GeneratedContent(json: json))

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(!answer.contains(Self.token), "answer: \(answer)")
        #expect(setup.approvals.value == 0)
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    @Test("the mcpServers tool refuses a secret value in arguments that are one JSON text")
    func theToolRefusesJSONText() async throws {
        let setup = try Setup()
        let json = Self.toolPayloads[0]

        let answer = try await setup.tool.call(arguments: GeneratedContent(json))

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(setup.approvals.value == 0)
    }

    @Test("perform of the mcpServers tool refuses a secret value", arguments: toolPayloads)
    func performRefuses(_ json: String) async throws {
        let setup = try Setup()

        let answer = try await setup.tool.perform(try GeneratedContent(json: json))

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(setup.approvals.value == 0)
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    @Test(
        "tools.mcpServers in runCode refuses a secret value",
        arguments: [
            "add({id: \"remote\", url: \"https://example.com/mcp\", headerSecrets: {Authorization: \"TOKEN\"}})",
            "add({id: \"remote\", url: \"https://example.com/mcp\", header_secrets: [\"TOKEN\"]})",
            "edit({id: \"github\", envSecrets: {API_TOKEN: \"TOKEN\"}})",
            "add({id: \"remote\", url: \"https://example.com/mcp\"}, {headerSecrets: {Authorization: \"TOKEN\"}})",
            "add(\"remote\", {url: \"https://example.com/mcp\"}, {envSecrets: [\"TOKEN\"]})",
        ])
    func runCodeToolRefuses(_ call: String) async throws {
        let setup = try Setup()
        let snippet = call.replacingOccurrences(of: "\"TOKEN\"", with: "\"\(Self.token)\"")

        let answer = try await setup.runCode(
            "try { return await tools.mcpServers.\(snippet); } catch (error) { return String(error); }")

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(setup.approvals.value == 0)
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    /// A `tools.graphql` call that gives a secret value in a place that the document does not read: a variable with
    /// the name of the field, a key beside the arguments, or a value that the call drops.
    static let unreadGraphQLCalls: [String] = {
        let add = "mutation { mcpServers { add(input: {id: \\\"remote\\\", url: \\\"https://example.com/mcp\\\"}) { id } } }"
        let secret = "{headerSecrets: [{name: \"Authorization\", value: \"\(token)\"}]}"
        return [
            "tools.graphql(\"\(add)\", \(secret))",
            "tools.graphql({query: \"\(add)\"}, \(secret))",
            "tools.graphql({query: \"\(add)\", headerSecrets: [\"\(token)\"]})",
            "tools.graphql(\"\(add)\", {}, null, \(secret))",
        ]
    }()

    @Test("tools.graphql refuses a secret value that the document does not read", arguments: unreadGraphQLCalls)
    func graphQLRefusesAnUnreadSecret(_ call: String) async throws {
        let setup = try Setup()

        let answer = try await setup.runCode("try { return await \(call); } catch (error) { return String(error); }")

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(!answer.contains(Self.token), "answer: \(answer)")
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    @Test("the mcpServers tool still asks the user for a secret that the call names")
    func theToolAsksForANamedSecret() async throws {
        let setup = try Setup()

        let answer = try await setup.tool.call(
            arguments: try GeneratedContent(
                json: "{\"op\": \"add mcp server\", \"id\": \"\(Self.remoteName)\", \"url\": \"\(Self.remoteURL)\", "
                    + "\"secretHeaderNames\": [\"Authorization\"], \"headerSecrets\": []}"))

        #expect(!answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(setup.approvals.value == 1)
        #expect(setup.secrets.stored.withLock { $0.keys.sorted() } == ["mcp.remote.header.Authorization"])
    }
}
