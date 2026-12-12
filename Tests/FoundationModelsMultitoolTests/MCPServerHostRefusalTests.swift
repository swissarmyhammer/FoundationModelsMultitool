// `MCPServerHostRefusalTests` — a refusal of the host keeps its code through
// each door of the MCP servers: the `mcpServers` endpoint, the composed `sah`
// endpoint and the `mcpServers` tool.
//
// A host refuses a change from its Keychain port (`MCPServerSecrets`) or from
// its storage (`MCPServerStorage`) with an Extras `CodedError`: a code, a
// message for a person and a correction for a model, or no correction.
// ACPAgent refuses a secret that names the Keychain item of another key
// (`SECRET_NOT_OWN_ITEM`) or an item that another key names
// (`SECRET_SHARED_ITEM`) in this way. Each door gives that code, and not
// `INTERNAL`. A plain Swift error of the host is a fault, and the endpoints
// give `INTERNAL` for it.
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

    /// A refusal of the host, with the codes of the secret refusals of
    /// ACPAgent.
    enum HostRefusal: CodedError, CaseIterable, CustomTestStringConvertible {
        /// `SECRET_NOT_OWN_ITEM`: the secret names the Keychain item of
        /// another key. This refusal has a correction for a model.
        case notOwnItem

        /// `SECRET_SHARED_ITEM`: the secret names a Keychain item that
        /// another key names. This refusal has no correction, thus a model
        /// reads its message.
        case sharedItem

        /// The code.
        var code: String {
            switch self {
            case .notOwnItem: "SECRET_NOT_OWN_ITEM"
            case .sharedItem: "SECRET_SHARED_ITEM"
            }
        }

        /// The text for a person.
        var message: String {
            switch self {
            case .notOwnItem: "This secret belongs to another setting."
            case .sharedItem: "Another setting uses this secret also."
            }
        }

        /// The text for a model, or `nil` for none.
        var correction: String? {
            switch self {
            case .notOwnItem:
                "Give the secret of this server under its own Keychain item, then send the change again."
            case .sharedItem: nil
            }
        }

        /// The name of the case in the test report.
        var testDescription: String {
            code
        }

        /// The code, the message and the correction of the refusal, as
        /// ``MCPServerHostRefusalTests/refusal(of:)`` gives them for one
        /// error. A refusal with no correction gives no correction.
        var reply: [[String]] {
            [[code], [message], correction.map { [$0] } ?? []]
        }

        /// The answer of the tool: the code, and the correction, or the
        /// message when the refusal has no correction.
        var toolAnswer: String {
            "\(code): \(correction ?? message)"
        }
    }

    /// A fault of the host that is not a `CodedError`.
    struct HostFault: Error {}

    /// The stdio server that each registry holds first.
    private static let github = MCPServerEntry(
        name: "github", transport: .stdio(command: "/usr/local/bin/github-mcp", args: [], env: [:]))

    /// The name of the http server that an add adds.
    private static let remoteName = "remote"

    /// The url of the http server that an add adds.
    private static let remoteURL = "https://example.com/mcp"

    /// The secret header of an add.
    private static let headerName = "Authorization"

    /// The secret env variable of an update.
    private static let envName = "TOKEN"

    /// The field of the tool call that names the server.
    private static let nameField = "name"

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
            let servers = [MCPServerHostRefusalTests.github]
            return switch self {
            case .keychain:
                MCPServerRegistry(
                    storage: InMemoryMCPServerStorage(servers),
                    secrets: MCPServerEditReconnectTests.FailingSecrets(error: error))
            case .storage:
                MCPServerRegistry(
                    storage: MCPSecretFixtures.FailingSaveStorage(servers: servers, error: error),
                    secrets: MCPSecretFixtures.RecordingSecrets())
            }
        }

        /// The answer of the tool for a refusal of this port. The Keychain
        /// port refuses before a write, so the answer is the answer of the
        /// refusal. The storage refuses after the write of the secret, so the
        /// answer also tells that the Keychain keeps the new value.
        ///
        /// - Parameters:
        ///   - refusal: The refusal.
        ///   - change: The change.
        /// - Returns: The answer.
        func toolAnswer(of refusal: HostRefusal, for change: Change) -> String {
            switch self {
            case .keychain:
                refusal.toolAnswer
            case .storage:
                "\(refusal.toolAnswer) The user gave \(change.writtenSecret) before the failure, and the Keychain "
                    + "keeps each new value now. If a server uses one of these secrets already, it uses the new value."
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
            let token = MCPServerHostRefusalTests.token
            return switch self {
            case .add:
                "{id: \"\(MCPServerHostRefusalTests.remoteName)\", url: \"\(MCPServerHostRefusalTests.remoteURL)\", "
                    + "headerSecrets: [{name: \"\(MCPServerHostRefusalTests.headerName)\", value: \"\(token)\"}]}"
            case .update:
                "{id: \"\(MCPServerHostRefusalTests.github.name)\", "
                    + "envSecrets: [{name: \"\(MCPServerHostRefusalTests.envName)\", value: \"\(token)\"}]}"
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

        /// The words of the secret that the change writes to the Keychain,
        /// as the answer of the tool names it.
        var writtenSecret: String {
            switch self {
            case .add: "the header Authorization of MCP server \"remote\""
            case .update: "the env TOKEN of MCP server \"github\""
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
                [
                    (MCPServerHostRefusalTests.nameField, MCPServerHostRefusalTests.remoteName),
                    ("url", MCPServerHostRefusalTests.remoteURL),
                    ("secretHeaderNames", [MCPServerHostRefusalTests.headerName]),
                ]
            case .update:
                [
                    (MCPServerHostRefusalTests.nameField, MCPServerHostRefusalTests.github.name),
                    ("secretEnvNames", [MCPServerHostRefusalTests.envName]),
                ]
            }
        }
    }

    /// A GraphQL door of the MCP servers.
    enum GraphQLDoor: CaseIterable, CustomTestStringConvertible {
        /// The `mcpServers` endpoint.
        case endpoint

        /// The composed `sah` endpoint, with the group `mcpServers`.
        case composed

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .endpoint: "the mcpServers endpoint"
            case .composed: "the composed sah endpoint"
            }
        }

        /// Runs a change of a person (a viewer) through this door on a registry: only a person gives a secret
        /// value (`MCPSecretValueRefusalTests`).
        ///
        /// - Parameters:
        ///   - change: The change.
        ///   - registry: The registry.
        /// - Returns: The reply.
        /// - Throws: What the endpoint throws.
        func reply(to change: Change, on registry: MCPServerRegistry) async throws -> GraphQLReply {
            let endpoint = MCPServersGraph.endpoint(of: registry)
            switch self {
            case .endpoint:
                return try await GraphQLReply.run(change.endpointDocument, viewer: .testClient, on: endpoint)
            case .composed:
                let composed = try ComposedGraphQLEndpoint(
                    groups: [endpoint.catalogGroup], gate: .rootRunWithNoHostRule)
                return try await GraphQLReply.run(change.composedDocument, viewer: .testClient, on: composed)
            }
        }
    }

    /// One refused change: the port that refuses, the change and the
    /// refusal.
    typealias RefusedChange = (port: RefusingPort, change: Change, refusal: HostRefusal)

    /// Each port with each change and each refusal of the host.
    static let refusedChanges: [RefusedChange] = RefusingPort.allCases.flatMap { port in
        Change.allCases.flatMap { change in HostRefusal.allCases.map { refusal in (port, change, refusal) } }
    }

    /// The code, the message and the correction of each error of a reply.
    ///
    /// - Parameter reply: The reply.
    /// - Returns: The codes, the messages and the corrections.
    private static func refusal(of reply: GraphQLReply) -> [[String]] {
        [reply.codes, reply.messages, reply.corrections]
    }

    /// The messages of a reply, as the comment of an expectation.
    ///
    /// - Parameter reply: The reply.
    /// - Returns: The comment.
    private static func messages(of reply: GraphQLReply) -> Comment {
        "messages: \(reply.messages)"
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
        "each GraphQL door gives the code, the message and the correction of the host",
        arguments: GraphQLDoor.allCases, refusedChanges)
    func theGraphQLDoorKeepsTheRefusal(_ door: GraphQLDoor, _ refused: RefusedChange) async throws {
        let registry = refused.port.registry(throwing: refused.refusal)

        let reply = try await door.reply(to: refused.change, on: registry)

        #expect(Self.refusal(of: reply) == refused.refusal.reply, Self.messages(of: reply))
    }

    @Test(
        "the mcpServers tool answers with the code and the correction, or the message, of the host",
        arguments: refusedChanges)
    func theToolKeepsTheRefusal(_ refused: RefusedChange) async throws {
        let answer = try await Self.tool(refused.change, on: refused.port.registry(throwing: refused.refusal))

        #expect(answer == refused.port.toolAnswer(of: refused.refusal, for: refused.change))
    }

    // MARK: - A plain fault of the host

    @Test(
        "each GraphQL door gives INTERNAL for a plain error of the host",
        arguments: GraphQLDoor.allCases, RefusingPort.allCases)
    func theGraphQLDoorGivesInternalForAFault(_ door: GraphQLDoor, _ port: RefusingPort) async throws {
        let reply = try await door.reply(to: .add, on: port.registry(throwing: HostFault()))

        #expect(reply.codes == [Self.internalCode], Self.messages(of: reply))
    }

    @Test(
        "the mcpServers tool answers that the change failed for a plain error of the host",
        arguments: RefusingPort.allCases)
    func theToolGivesTheFaultText(_ port: RefusingPort) async throws {
        let answer = try await Self.tool(.add, on: port.registry(throwing: HostFault()))

        #expect(answer.hasPrefix(Self.toolFaultPrefix), "answer: \(answer)")
    }
}
