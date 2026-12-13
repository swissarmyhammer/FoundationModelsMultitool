// `MCPServerHostRefusalTests` — a refusal of the host keeps its code through
// each door of the MCP servers: the `mcpServers` endpoint, the composed `sah`
// endpoint and the `mcpServers` tool.
//
// A host refuses a change from its storage (`MCPServerStorage`) with an Extras
// `CodedError`: a code, a message for a person and a correction for a model,
// or no correction. A host that cannot write its settings file refuses in this
// way, for example with `STORAGE_READ_ONLY` or `STORAGE_LOCKED`. Each door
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

    /// A refusal of the host storage, with a correction for a model or with
    /// none.
    enum HostRefusal: CodedError, CaseIterable, CustomTestStringConvertible {
        /// `STORAGE_READ_ONLY`: the settings file cannot be written. This
        /// refusal has a correction for a model.
        case readOnly

        /// `STORAGE_LOCKED`: another process holds the settings file. This
        /// refusal has no correction, thus a model reads its message.
        case locked

        /// The code.
        var code: String {
            switch self {
            case .readOnly: "STORAGE_READ_ONLY"
            case .locked: "STORAGE_LOCKED"
            }
        }

        /// The text for a person.
        var message: String {
            switch self {
            case .readOnly: "The settings file cannot be written."
            case .locked: "Another process holds the settings file."
            }
        }

        /// The text for a model, or `nil` for none.
        var correction: String? {
            switch self {
            case .readOnly:
                "Ask the user to make the settings file writable, then send the change again."
            case .locked: nil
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

    /// The header of an add, whose value is a `keychain:` reference.
    private static let headerName = "Authorization"

    /// The env variable of an update, whose value is a `keychain:` reference.
    private static let envName = "TOKEN"

    /// The `keychain:` reference that each change gives.
    private static let reference = "keychain:remote-token"

    /// The field of the tool call that names the server.
    private static let nameField = "name"

    /// The code of a fault of the endpoint.
    private static let internalCode = GraphQLToolkitError.internalFailure(detail: "").code

    /// The start of the answer of the tool for a fault.
    private static let toolFaultPrefix = "The change of the MCP servers failed:"

    /// A registry that holds ``github``, whose storage throws `error` at each save.
    ///
    /// - Parameter error: The error of the storage.
    /// - Returns: The registry.
    private static func registry(throwing error: any Error) -> MCPServerRegistry {
        MCPServerRegistry(storage: FailingSaveStorage(servers: [github], error: error))
    }

    /// A change with a `keychain:` reference, through each door.
    enum Change: CaseIterable, CustomTestStringConvertible {
        /// An add of an http server with a header that holds a reference.
        case add

        /// An update of ``github`` with an env variable that holds a reference.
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
            let reference = MCPServerHostRefusalTests.reference
            return switch self {
            case .add:
                "{id: \"\(MCPServerHostRefusalTests.remoteName)\", url: \"\(MCPServerHostRefusalTests.remoteURL)\", "
                    + "headers: [{name: \"\(MCPServerHostRefusalTests.headerName)\", value: \"\(reference)\"}]}"
            case .update:
                "{id: \"\(MCPServerHostRefusalTests.github.name)\", "
                    + "env: [{name: \"\(MCPServerHostRefusalTests.envName)\", value: \"\(reference)\"}]}"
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
                [
                    (MCPServerHostRefusalTests.nameField, MCPServerHostRefusalTests.remoteName),
                    ("url", MCPServerHostRefusalTests.remoteURL),
                ]
            case .update:
                [
                    (MCPServerHostRefusalTests.nameField, MCPServerHostRefusalTests.github.name),
                    ("env", ["\(MCPServerHostRefusalTests.envName)=\(MCPServerHostRefusalTests.reference)"]),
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

        /// Runs a change of a person (a viewer) through this door on a registry.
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

    /// One refused change: the change and the refusal.
    typealias RefusedChange = (change: Change, refusal: HostRefusal)

    /// Each change with each refusal of the host.
    static let refusedChanges: [RefusedChange] = Change.allCases.flatMap { change in
        HostRefusal.allCases.map { refusal in (change, refusal) }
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
        let registry = Self.registry(throwing: refused.refusal)

        let reply = try await door.reply(to: refused.change, on: registry)

        #expect(Self.refusal(of: reply) == refused.refusal.reply, Self.messages(of: reply))
    }

    @Test(
        "the mcpServers tool answers with the code and the correction, or the message, of the host",
        arguments: refusedChanges)
    func theToolKeepsTheRefusal(_ refused: RefusedChange) async throws {
        let answer = try await Self.tool(refused.change, on: Self.registry(throwing: refused.refusal))

        #expect(answer == refused.refusal.toolAnswer)
    }

    // MARK: - A plain fault of the host

    @Test("each GraphQL door gives INTERNAL for a plain error of the host", arguments: GraphQLDoor.allCases)
    func theGraphQLDoorGivesInternalForAFault(_ door: GraphQLDoor) async throws {
        let reply = try await door.reply(to: .add, on: Self.registry(throwing: HostFault()))

        #expect(reply.codes == [Self.internalCode], Self.messages(of: reply))
    }

    @Test("the mcpServers tool answers that the change failed for a plain error of the host")
    func theToolGivesTheFaultText() async throws {
        let answer = try await Self.tool(.add, on: Self.registry(throwing: HostFault()))

        #expect(answer.hasPrefix(Self.toolFaultPrefix), "answer: \(answer)")
    }
}
