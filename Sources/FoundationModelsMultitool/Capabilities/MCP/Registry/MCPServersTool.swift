// `MCPServersTool` — the `mcpServers` tool: the model lists, shows, adds,
// edits, trashes, restores, and turns on or off one MCP server of the host at
// a time (D100: the agent can do what the UI can). It is an operation tool over the
// same `MCPServerRegistry` as the `mcpServers` GraphQL endpoint, and it gives
// that endpoint in its `graphQLEndpoints` and its group in `graphQLGroups`.
// This package reads the group; a host reads the endpoint, for example the
// GraphQL tunnel of FoundationModelsACPAgent.
//
// A rule keeps the user in control: an add, or an edit that changes the
// command, the args, the env, the url or the headers, makes the host run
// another program, run it with other settings, reach another server or send
// it other secrets. The tool asks the user to approve it, with each env value
// and each header reference, before it saves. A decline changes nothing.
//
// A secret stays in the Keychain: a header or an env value names a Keychain
// item as `keychain:<name>` and never holds the secret. A result shows the
// name of a header or of an env variable, never its value.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Operations
import ULID

/// Asks the user to approve a change of an MCP server.
///
/// - Parameter message: The change, in words that the user reads.
/// - Returns: True when the user approves it.
public typealias MCPServerApprover = @Sendable (_ message: String) async -> Bool

/// The `mcpServers` tool over one ``MCPServerRegistry``.
public struct MCPServersTool: Tool, OperationDescribing {
    /// The raw payload: an `op` and the fields of one operation.
    public typealias Arguments = GeneratedContent

    /// The answer of the operation, or a corrective text.
    public typealias Output = String

    /// The model-facing name of the tool.
    static let toolName = "mcpServers"

    /// The description that the model reads.
    static let toolDescription = """
        Manage the MCP servers of this Mac, one at a time: list, show, search, add, edit, trash, restore, enable, \
        disable, tag and untag, empty the Trash, and list diagnostics. The user approves each server that you add, \
        and each new command, args, env, url or headers. A secret is never in a field: a field that needs a secret names the item \
        of the Keychain as keychain:<name>.
        """

    /// The approver that asks the user through an elicitation of the
    /// current tool call: a form with no field, which the user accepts or
    /// declines. With no tool call, or with no answer, the change is not
    /// approved. The source of the question is the tool `mcpServers`, also
    /// when the context of the call is the context of another tool.
    public static let askTheUser: MCPServerApprover = { message in
        guard let context = ToolContext.current else {
            return false
        }
        let request = ElicitationRequest(
            message: message, elicitationId: ULID(), requestedSchema: ElicitationRequestedSchema(properties: [:]),
            source: .tool(toolName))
        guard let answer = try? await context.elicit(request) else {
            return false
        }
        return answer.action == .accept
    }

    /// The tool that resolves and dispatches each call.
    let operationTool: OperationTool<MCPServersToolContext>

    /// The endpoint over the same registry.
    private let endpoint: MCPServersGraph

    /// Makes the tool over a registry.
    ///
    /// - Parameters:
    ///   - registry: The registry. Give the same registry to each tool and
    ///     endpoint of one host, so each client sees one change log.
    ///   - approve: Asks the user to approve an add, or a change of the
    ///     transport of a server. The default is ``askTheUser``.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    public init(registry: MCPServerRegistry, approve: @escaping MCPServerApprover = askTheUser) throws {
        operationTool = try Self.makeOperationTool(
            context: MCPServersToolContext(registry: registry, approve: approve))
        endpoint = MCPServersGraph.endpoint(of: registry, approve: approve)
    }

    /// Makes the tool that resolves and dispatches each call of the
    /// `mcpServers` tool over a context. The tool and the marks of the
    /// `mcpServers` group (``MCPServersGraph/describedMarks()``) make it in
    /// the same way, so the marks read the declarations of the real
    /// operations.
    ///
    /// - Parameter context: The context of each operation.
    /// - Returns: The tool.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    static func makeOperationTool(context: MCPServersToolContext) throws -> OperationTool<MCPServersToolContext> {
        try OperationTool(
            name: toolName,
            description: toolDescription,
            context: context,
            operations: [
                AnyOperation(ListMCPServers.self),
                AnyOperation(ShowMCPServer.self),
                AnyOperation(SearchMCPServers.self),
                AnyOperation(AddMCPServer.self),
                AnyOperation(EditMCPServer.self),
                AnyOperation(TrashMCPServer.self),
                AnyOperation(RestoreMCPServer.self),
                AnyOperation(EmptyMCPServersTrash.self),
                AnyOperation(EnableMCPServer.self),
                AnyOperation(DisableMCPServer.self),
                AnyOperation(TagMCPServer.self),
                AnyOperation(UntagMCPServer.self),
                AnyOperation(ListMCPServerDiagnostics.self),
            ],
            resolver: OperationResolver(nouns: MCPServerNames.tables),
            // Only Extras 8571cd8 and later has this argument: an older Extras, whose schema has false texts, does not
            // compile.
            namesOperationsInTexts: true)
    }

    /// The model-facing name of the tool: `mcpServers`.
    public var name: String {
        operationTool.name
    }

    /// The description that the model reads.
    public var description: String {
        operationTool.description
    }

    /// The fused schema of the operations.
    public var parameters: GenerationSchema {
        operationTool.parameters
    }

    /// Whether FoundationModels puts ``parameters`` into the prompt.
    public var includesSchemaInInstructions: Bool {
        operationTool.includesSchemaInInstructions
    }

    /// One descriptor for each operation, in tool order.
    public var operationDescriptors: [OperationDescriptor] {
        operationTool.operationDescriptors
    }

    /// The descriptor of the operation that ``call(arguments:)`` runs for
    /// `arguments`: the answer of the operation tool, which reads the short
    /// form, the verb synonyms and the verb families.
    ///
    /// - Parameter arguments: The payload of the model call.
    /// - Returns: The descriptor, or `nil` when the call runs no operation.
    public func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
        operationTool.operationDescriptor(for: arguments)
    }

    /// Resolves `arguments` to one operation and dispatches it.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The plain-text answer, or a corrective text.
    /// - Throws: The error of `OperationTool.call(arguments:)`.
    public func call(arguments: GeneratedContent) async throws -> String {
        if let corrective = Self.removedSecretInputCorrective(of: arguments) {
            return corrective
        }
        return OperationToolAnswer.plainText(of: try await operationTool.call(arguments: arguments))
    }

    /// Dispatches one operation for a host, as a `runCode` verb does.
    ///
    /// - Parameter arguments: The payload with the `op` key and the fields.
    /// - Returns: The plain-text answer, or a corrective text.
    /// - Throws: The refusal of `OperationTool.perform(_:)`.
    public func perform(_ arguments: GeneratedContent) async throws -> String {
        if let corrective = Self.removedSecretInputCorrective(of: arguments) {
            return corrective
        }
        return OperationToolAnswer.plainText(of: try await operationTool.perform(arguments))
    }

    /// The inputs that gave a secret before a secret became a `keychain:<name>` reference.
    private static let removedSecretInputs: Set<String> = [
        "headerSecrets", "envSecrets", "secretHeaderNames", "secretEnvNames",
    ]

    /// The corrective for a call that gives a removed secret input, or `nil` for each other call.
    ///
    /// The operation tool drops a key that an operation does not have, and the call would then add a server without
    /// its secret and look done. This is no guard against the caller: it tells a caller of an older shape what to
    /// send now.
    ///
    /// - Parameter arguments: The payload of the call.
    /// - Returns: The corrective, or `nil`.
    private static func removedSecretInputCorrective(of arguments: GeneratedContent) -> String? {
        guard case .structure(let properties, _) = arguments.kind,
            let removed = removedSecretInputs.intersection(properties.keys).sorted().first
        else {
            return nil
        }
        return "\(removed) is gone, and nothing changed. A secret is the name of an item of the Keychain: give "
            + "\(MCPKeychainReference.prefix)<name> as the value in headers (NAME=keychain:<name>) or in env "
            + "(NAME=keychain:<name>). The item is made in the app or in Keychain Access, never in this conversation."
    }
}

extension MCPServersTool: GraphQLEndpointTool {
    /// One endpoint: ``MCPServersGraph`` over the registry of the tool.
    public var graphQLEndpoints: [any GraphQLEndpoint] {
        [endpoint]
    }
}

extension MCPServersTool: GraphQLCatalogGroupProviding {
    /// The group of the endpoint of the tool (``MCPServersGraph/catalogGroup``).
    public var graphQLGroups: [GraphQLCatalogGroup] {
        [endpoint.catalogGroup]
    }
}

/// The shared context of the operations of the `mcpServers` tool.
struct MCPServersToolContext: Sendable {
    /// The registry.
    let registry: MCPServerRegistry

    /// Asks the user to approve a change.
    let approve: MCPServerApprover

    /// Runs the work of an operation, and gives the text of a refusal as
    /// the answer.
    ///
    /// - Parameter work: The work.
    /// - Returns: The answer, or the corrective text of a refusal.
    func answer(_ work: () async throws -> String) async -> String {
        do {
            return try await work()
        } catch {
            return Self.refusalText(of: error)
        }
    }

    /// The corrective text of a work that failed.
    ///
    /// - Parameter error: The error of the work.
    /// - Returns: The text.
    private static func refusalText(of error: any Error) -> String {
        switch error {
        case let refusal as MCPServerRegistryError:
            // A host with no Trash gives the shared code of the noun, as the endpoint does.
            refusal == .noTrash ? "\(MCPServersRefusal.Kind.unavailable.code): \(refusal)" : refusal.description
        case let refusal as MCPServersToolRefusal:
            refusal.text
        case let refusal as any CodedError:
            // A refusal of a query, a page or a tag edit: `INVALID_QUERY`, `INVALID_CURSOR`, `INVALID_PAGE_SIZE`
            // or `INVALID_TAGS`. A model reads the correction of the error when it has one, and else its message.
            "\(refusal.code): \(refusal.correction ?? refusal.message)"
        default:
            "The change of the MCP servers failed: \(error.localizedDescription). Nothing changed."
        }
    }

    /// Notes a change of a server for the person (D78 (c)) after it is written. The tool has no viewer: each call is
    /// a call of the agent, so each change gives a notice, the same notice as the mutation of the endpoint gives.
    ///
    /// - Parameters:
    ///   - entry: The server after the change, or the server that the change deleted.
    ///   - kind: What the change did.
    func noteChange(of entry: MCPServerEntry, as kind: PersonNotice.Kind) {
        ResolverNotices.noteModelChange(viewer: nil, entry.personNotice(as: kind))
    }

    /// Asks the user to approve a change, and throws when the user declines.
    ///
    /// - Parameter message: The change, in words that the user reads.
    /// - Throws: The `MCP_SERVER_CHANGE_DECLINED` ``MCPServersRefusal`` for a decline.
    func requireApproval(_ message: String) async throws {
        guard await approve(message) else {
            throw MCPServersRefusal.declined
        }
    }
}

/// A call that the `mcpServers` tool refuses, with its corrective text.
struct MCPServersToolRefusal: Error {
    /// The corrective text.
    let text: String
}

