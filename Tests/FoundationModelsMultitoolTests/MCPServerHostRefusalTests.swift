// `MCPServerHostRefusalTests` — a refusal of the host keeps its code through
// each door of the MCP servers: the `mcpServers` endpoint, the composed `sah`
// endpoint and the `mcpServers` tool.
//
// A host refuses a change from its Keychain port (`MCPServerSecrets`) or from
// its storage (`MCPServerStorage`) with an Extras `CodedError`: a code, a
// message for a person and a correction for a model. ACPAgent refuses a
// secret that names the Keychain item of another key in this way. Each door
// gives that code, and not `INTERNAL`. A plain Swift error of the host is a
// fault, and the endpoints give `INTERNAL` for it.
//
// Each case uses its own registry. No case reads a clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for a refusal of the host through the doors of the MCP
/// servers.
@Suite("MCPServerHostRefusalTests")
struct MCPServerHostRefusalTests {

    // MARK: - Fixtures

    /// A refusal of the host, with the code, the message and the correction
    /// that ACPAgent gives for a secret that names the item of another key.
    struct HostRefusal: CodedError {
        /// The code.
        let code = "SECRET_NOT_OWN_ITEM"

        /// The text for a person.
        let message = "This secret belongs to another setting."

        /// The text for a model.
        let correction: String? =
            "Give the secret of this server under its own Keychain item, then send the change again."
    }

    /// A fault of the host that is not a `CodedError`.
    struct HostFault: Error {}

    /// A Keychain port that throws one error for each value.
    struct RefusingSecrets: MCPServerSecrets {
        /// The error of each call.
        let error: any Error

        /// Throws ``error``.
        func store(_ value: String, server: String, key: MCPSecretKey) async throws -> String {
            throw error
        }

        /// Throws ``error``.
        func request(server: String, key: MCPSecretKey) async throws -> String? {
            throw error
        }
    }

    /// A storage that gives its servers, and throws one error for each save.
    struct RefusingStorage: MCPServerStorage {
        /// The servers that each load gives.
        let servers: [MCPServerEntry]

        /// The error of each save.
        let error: any Error

        /// Gives ``servers``.
        func loadServers() async throws -> [MCPServerEntry] {
            servers
        }

        /// Throws ``error``.
        func saveServers(_ servers: [MCPServerEntry]) async throws {
            throw error
        }
    }

    /// The stdio server that each registry holds first.
    private static let github = MCPServerEntry(
        name: "github", transport: .stdio(command: "/usr/local/bin/github-mcp", args: [], env: [:]))

    /// The secret value of each change.
    private static let token = "s3cr3t-t0ken-value"

    /// The code of a fault of the endpoint.
    private static let internalCode = GraphQLToolkitError.internalFailure(detail: "").code

    /// The start of the answer of the tool for a fault.
    private static let toolFaultPrefix = "The change of the MCP servers failed:"

    /// The port of the host that refuses the change.
    enum RefusingPort: CaseIterable, CustomTestStringConvertible {
        /// The Keychain port refuses the secret value.
        case keychain

        /// The storage refuses the save.
        case storage

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .keychain: "the Keychain port"
            case .storage: "the storage"
            }
        }

        /// A registry that holds ``github``, whose port throws `error`.
        ///
        /// - Parameter error: The error of the port.
        /// - Returns: The registry.
        func registry(throwing error: any Error) -> MCPServerRegistry {
            switch self {
            case .keychain:
                MCPServerRegistry(
                    storage: InMemoryMCPServerStorage([MCPServerHostRefusalTests.github]),
                    secrets: RefusingSecrets(error: error))
            case .storage:
                MCPServerRegistry(
                    storage: RefusingStorage(servers: [MCPServerHostRefusalTests.github], error: error),
                    secrets: MCPServerSecretsTests.RecordingSecrets())
            }
        }
    }

    /// A change with a secret, through each door.
    enum Change: CaseIterable, CustomTestStringConvertible {
        /// An add of an http server with a secret header.
        case add

        /// An update of ``github`` with a secret env variable.
        case update

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .add: "an add"
            case .update: "an update"
            }
        }

        /// The input of the mutation.
        private var input: String {
            switch self {
            case .add:
                "{id: \"remote\", url: \"https://example.com/mcp\", "
                    + "headerSecrets: [{name: \"Authorization\", value: \"\(MCPServerHostRefusalTests.token)\"}]}"
            case .update:
                "{id: \"github\", envSecrets: [{name: \"TOKEN\", value: \"\(MCPServerHostRefusalTests.token)\"}]}"
            }
        }

        /// The mutation of the `mcpServers` endpoint.
        var endpointDocument: String {
            switch self {
            case .add: "mutation { addMCPServer(input: \(input)) { name } }"
            case .update: "mutation { updateMCPServer(input: \(input)) { name } }"
            }
        }

        /// The mutation of the group `mcpServers` of the composed endpoint.
        var composedDocument: String {
            switch self {
            case .add: "mutation { mcpServers { add(input: \(input)) { id } } }"
            case .update: "mutation { mcpServers { update(input: \(input)) { id } } }"
            }
        }

        /// The op of the tool.
        var toolOp: String {
            switch self {
            case .add: "add mcp server"
            case .update: "edit mcp server"
            }
        }

        /// The fields of the tool call.
        var toolFields: [(String, any ConvertibleToGeneratedContent)] {
            switch self {
            case .add:
                [("name", "remote"), ("url", "https://example.com/mcp"), ("secretHeaderNames", ["Authorization"])]
            case .update: [("name", "github"), ("secretEnvNames", ["TOKEN"])]
            }
        }
    }

    /// The code, the message and the correction of each error of a reply.
    ///
    /// - Parameter reply: The reply.
    /// - Returns: The codes, the messages and the corrections.
    private static func refusal(of reply: GraphQLReply) -> [[String]] {
        [reply.codes, reply.messages, reply.corrections]
    }

    /// The code, the message and the correction of ``HostRefusal``, as
    /// ``refusal(of:)`` gives them for one error.
    private static let hostRefusal: [[String]] = {
        let refusal = HostRefusal()
        return [[refusal.code], [refusal.message], [refusal.correction ?? ""]]
    }()

    /// The answer of the tool for ``HostRefusal``: its code and its
    /// correction.
    private static let hostRefusalAnswer: String = {
        let refusal = HostRefusal()
        return "\(refusal.code): \(refusal.correction ?? "")"
    }()

    /// Runs a change on the composed endpoint over the group of a registry.
    ///
    /// - Parameters:
    ///   - change: The change.
    ///   - registry: The registry.
    /// - Returns: The reply.
    /// - Throws: What the endpoint throws.
    private static func composed(_ change: Change, on registry: MCPServerRegistry) async throws -> GraphQLReply {
        let endpoint = try ComposedGraphQLEndpoint(
            groups: [MCPServersGraph.endpoint(of: registry).catalogGroup], gate: .rootRunWithNoHostRule)
        return try await GraphQLReply.run(change.composedDocument, on: endpoint)
    }

    /// Runs a change through the tool of a registry, whose approver approves
    /// each change.
    ///
    /// - Parameters:
    ///   - change: The change.
    ///   - registry: The registry.
    /// - Returns: The answer.
    /// - Throws: What the tool throws.
    private static func tool(_ change: Change, on registry: MCPServerRegistry) async throws -> String {
        try await MCPServersTool(registry: registry) { _ in true }
            .call(arguments: SessionsToolFixtures.payload(change.toolOp, change.toolFields))
    }

    // MARK: - A coded refusal of the host

    @Test(
        "the mcpServers endpoint gives the code, the message and the correction of the host",
        arguments: RefusingPort.allCases, Change.allCases)
    func theEndpointKeepsTheRefusal(_ port: RefusingPort, _ change: Change) async throws {
        let registry = port.registry(throwing: HostRefusal())

        let reply = try await GraphQLReply.run(change.endpointDocument, on: MCPServersGraph.endpoint(of: registry))

        #expect(Self.refusal(of: reply) == Self.hostRefusal, "messages: \(reply.messages)")
    }

    @Test(
        "the composed sah endpoint gives the code, the message and the correction of the host",
        arguments: RefusingPort.allCases, Change.allCases)
    func theComposedEndpointKeepsTheRefusal(_ port: RefusingPort, _ change: Change) async throws {
        let reply = try await Self.composed(change, on: port.registry(throwing: HostRefusal()))

        #expect(Self.refusal(of: reply) == Self.hostRefusal, "messages: \(reply.messages)")
    }

    @Test(
        "the mcpServers tool answers with the code and the correction of the host",
        arguments: RefusingPort.allCases, Change.allCases)
    func theToolKeepsTheRefusal(_ port: RefusingPort, _ change: Change) async throws {
        let answer = try await Self.tool(change, on: port.registry(throwing: HostRefusal()))

        #expect(answer == Self.hostRefusalAnswer)
    }

    // MARK: - A plain fault of the host

    @Test("the mcpServers endpoint gives INTERNAL for a plain error of the host", arguments: RefusingPort.allCases)
    func theEndpointGivesInternalForAFault(_ port: RefusingPort) async throws {
        let registry = port.registry(throwing: HostFault())

        let reply = try await GraphQLReply.run(Change.add.endpointDocument, on: MCPServersGraph.endpoint(of: registry))

        #expect(reply.codes == [Self.internalCode], "messages: \(reply.messages)")
    }

    @Test("the composed sah endpoint gives INTERNAL for a plain error of the host", arguments: RefusingPort.allCases)
    func theComposedEndpointGivesInternalForAFault(_ port: RefusingPort) async throws {
        let reply = try await Self.composed(.add, on: port.registry(throwing: HostFault()))

        #expect(reply.codes == [Self.internalCode], "messages: \(reply.messages)")
    }

    @Test("the mcpServers tool answers that the change failed for a plain error of the host",
        arguments: RefusingPort.allCases)
    func theToolGivesTheFaultText(_ port: RefusingPort) async throws {
        let answer = try await Self.tool(.add, on: port.registry(throwing: HostFault()))

        #expect(answer.hasPrefix(Self.toolFaultPrefix), "answer: \(answer)")
    }
}
