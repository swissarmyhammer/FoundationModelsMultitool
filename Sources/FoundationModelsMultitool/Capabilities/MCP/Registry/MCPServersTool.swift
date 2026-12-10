// `MCPServersTool` — the `mcpServers` tool: the model lists, shows, adds,
// edits, trashes, restores, and turns on or off one MCP server of the host at
// a time (D100: the agent can do what the UI can). It is an operation tool over the
// same `MCPServerRegistry` as the `mcpServers` GraphQL endpoint, and it gives
// that endpoint in its `graphQLEndpoints` and its group in `graphQLGroups`.
//
// Two rules keep the user in control:
//
// - An add, or an edit that changes the command, the args or the url, makes
//   the host run another program or reach another server. The tool asks the
//   user to approve it before it saves. A decline changes nothing.
// - The model never gives a secret value. It names the header or the env
//   variable that needs a secret, and the Keychain port of the host asks the
//   user for the value outside the transcript. A result shows the name of a
//   secret, never its value. A call that gives `headerSecrets` or `envSecrets`
//   gets `SECRET_VALUE_REFUSED`.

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
        and each new command, args or url. Never put a secret in a field, and never ask the user to type a secret \
        in this conversation: name the header or env variable in secretHeaderNames or secretEnvNames. When the \
        host cannot ask for the value, make the change with no secret, and ask the user to add the secret to the \
        MCP server in the app.
        """

    /// The approver that asks the user through an elicitation of the
    /// current tool call: a form with no field, which the user accepts or
    /// declines. With no tool call, or with no answer, the change is not
    /// approved.
    public static let askTheUser: MCPServerApprover = { message in
        guard let context = ToolContext.current else {
            return false
        }
        let request = ElicitationRequest(
            message: message, elicitationId: ULID(), requestedSchema: ElicitationRequestedSchema(properties: [:]),
            source: toolName)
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
    ///   - approve: Asks the user to approve a change that runs another
    ///     program or reaches another server. The default is
    ///     ``askTheUser``.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    public init(registry: MCPServerRegistry, approve: @escaping MCPServerApprover = askTheUser) throws {
        endpoint = MCPServersGraph.endpoint(of: registry)
        operationTool = try OperationTool(
            name: Self.toolName,
            description: Self.toolDescription,
            context: MCPServersToolContext(registry: registry, approve: approve),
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
    /// - Returns: The plain-text answer, or a corrective text:
    ///   `SECRET_VALUE_REFUSED` for arguments that give a secret value.
    /// - Throws: The error of `OperationTool.call(arguments:)`.
    public func call(arguments: GeneratedContent) async throws -> String {
        if let refusal = Self.secretValueRefusal(of: arguments) {
            return refusal
        }
        return OperationToolAnswer.plainText(of: try await operationTool.call(arguments: arguments))
    }

    /// Dispatches one operation for a host, as a `runCode` verb does.
    ///
    /// - Parameter arguments: The payload with the `op` key and the fields.
    /// - Returns: The plain-text answer, or a corrective text:
    ///   `SECRET_VALUE_REFUSED` for arguments that give a secret value.
    /// - Throws: The refusal of `OperationTool.perform(_:)`.
    public func perform(_ arguments: GeneratedContent) async throws -> String {
        if let refusal = Self.secretValueRefusal(of: arguments) {
            return refusal
        }
        return OperationToolAnswer.plainText(of: try await operationTool.perform(arguments))
    }

    /// The answer for a call of a verb of this tool in a `runCode` snippet whose values give a secret value, or
    /// `nil` for each other call. A snippet can give more values than the verb reads, for example a second object, and
    /// the call drops them. A secret value there is refused too, so the model does not think that it was stored.
    ///
    /// - Parameters:
    ///   - tool: The tool of the call.
    ///   - values: Each value that the snippet gave to the call.
    /// - Returns: The code and the correction of the refusal, or `nil`.
    static func secretValueRefusal(ofSnippetCall tool: any Tool, values: [InterpreterValue]) -> String? {
        guard let verb = tool as? OperationVerbTool, verb.parent is MCPServersTool else {
            return nil
        }
        return secretValueRefusal(ofValues: values)
    }

    /// The answer for values of a snippet that give a secret value, or `nil` for each other values.
    ///
    /// - Parameter values: The values.
    /// - Returns: The code and the correction of the refusal, or `nil`.
    static func secretValueRefusal(ofValues values: [InterpreterValue]) -> String? {
        guard let content = try? ArgumentMarshaler.marshalArguments(.object([snippetValuesKey: .array(values)]))
        else {
            return nil
        }
        return secretValueRefusal(of: content)
    }

    /// The key under which ``secretValueRefusal(ofValues:)`` reads the values of a call as one object.
    private static let snippetValuesKey = "values"

    /// The answer for arguments that give a secret value, or `nil` for each other arguments.
    ///
    /// No operation of the tool has an input for a secret value, and the tool has no viewer: each call is a call of
    /// the agent (the user's D100 (d)). The operation tool drops a key that an operation does not have, so the model
    /// would think that the secret was stored. So the tool refuses the whole call before it resolves an operation:
    /// it asks the user nothing and changes nothing.
    ///
    /// - Parameter arguments: The payload of the call.
    /// - Returns: The code and the correction of ``MCPServersRefusal/secretValueRefused``, or `nil`.
    private static func secretValueRefusal(of arguments: GeneratedContent) -> String? {
        guard ModelSecretValueCheck.givesSecretValue(toolArguments: arguments) else {
            return nil
        }
        let refusal = MCPServersRefusal.secretValueRefused
        return "\(refusal.code): \(refusal.correction ?? refusal.message)"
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
        } catch let refusal as MCPServerRegistryError {
            // A host with no Trash gives the shared code of the noun, as the endpoint does.
            return refusal == .noTrash ? "\(MCPServersRefusal.Kind.unavailable.code): \(refusal)" : refusal.description
        } catch let refusal as MCPServersToolRefusal {
            return refusal.text
        } catch let refusal as any CodedError {
            // A refusal of a query, a page or a tag edit: `INVALID_QUERY`, `INVALID_CURSOR`, `INVALID_PAGE_SIZE`
            // or `INVALID_TAGS`. A model reads the correction of the error when it has one, and else its message.
            return "\(refusal.code): \(refusal.correction ?? refusal.message)"
        } catch {
            return "The change of the MCP servers failed: \(error.localizedDescription). Nothing changed."
        }
    }

    /// Asks the user to approve a change, and throws when the user declines.
    ///
    /// - Parameter message: The change, in words that the user reads.
    /// - Throws: ``MCPServersToolRefusal`` for a decline.
    func requireApproval(_ message: String) async throws {
        guard await approve(message) else {
            throw MCPServersToolRefusal(
                text: "The user did not approve the change. Nothing changed. Do not try again unless the user asks.")
        }
    }
}

/// A call that the `mcpServers` tool refuses, with its corrective text.
struct MCPServersToolRefusal: Error {
    /// The corrective text.
    let text: String
}

