// No check of the host receives a secret value (card ^jbvd57m). A check of a
// host can be a rule judge or a log, so it must not hold a secret.
//
// A host has two checks: the check of each call inside a `runCode` snippet
// (`InnerCallCheck`), which gets the arguments with each secret value removed
// (`SecretArgumentPaths`), and the checks of each GraphQL field
// (`GraphQLFieldCheck`).
//
// - A GraphQL tool of a host, for example a `GraphQLTool` of Extras over the
//   `mcpServers` endpoint or over the composed endpoint, gives its arguments to
//   its own field checks before its endpoint refuses a secret value. So a call
//   of it inside a snippet that gives one is refused before it runs.
// - The composed endpoint refuses a model before its field checks. A call of a
//   device of the user can give a secret value, so the field checks of a group
//   that can take one get the arguments with each secret value removed
//   (`SecretFreeArgumentsCheck`). A field check cannot see that the redaction
//   hid a text (`GraphQLFieldWork` has no such flag), and a deny rule would
//   find nothing in the mark. So when the redaction hides a text of a call that
//   is not of a device of the user, the call is refused (fail closed).
//
// A limit: a `GraphQLTool` of Extras that a host gives to a model itself, and a
// `GraphQLGate.check` that a host runs itself, call the field checks of the
// host with no code of this package between them. Extras has no step of an
// endpoint before the checks of the gate.

import FoundationModels
import FoundationModelsExtras

extension ModelSecretValueCheck {
    /// Gives the refusal of a call inside a snippet that gives a secret value to a GraphQL tool of a host, or `nil`
    /// for each other call. The call is a call of a model.
    ///
    /// - Parameters:
    ///   - tool: The tool of the call.
    ///   - argumentsJSON: The arguments that the tool runs with, as JSON.
    /// - Returns: `SECRET_VALUE_REFUSED`, or `nil`.
    static func refusal(ofSnippetCall tool: any Tool, argumentsJSON: String) -> MCPServersRefusal? {
        guard isHostGraphQLToolOfASecret(tool),
            SecretArgumentPaths.redaction(ofJSONText: argumentsJSON).hidesText
        else {
            return nil
        }
        return .secretValueRefused
    }

    /// Tells if an endpoint can take a secret value: its schema names a field of one.
    ///
    /// - Parameter endpoint: The endpoint.
    /// - Returns: True when it can take one.
    static func takesSecretValue(_ endpoint: any GraphQLEndpoint) -> Bool {
        let schema = endpoint.schema
        return fieldNames.contains { field in schema.contains(field) }
    }

    /// Tells if a tool, a tool that it wraps, or the parent of a verb is a GraphQL tool with an endpoint that can
    /// take a secret value. The `mcpServers` tool is not one: it runs no field check, and it refuses a secret value
    /// itself.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: True for such a tool.
    private static func isHostGraphQLToolOfASecret(_ tool: any Tool) -> Bool {
        if let verb = tool as? OperationVerbTool {
            return isHostGraphQLToolOfASecret(verb.parent)
        }
        if !(tool is MCPServersTool), let endpointTool = tool as? any GraphQLEndpointTool,
            endpointTool.graphQLEndpoints.contains(where: { endpoint in takesSecretValue(endpoint) })
        {
            return true
        }
        guard let wrapped = (tool as? any ToolDecorator)?.wrapped as? any Tool else {
            return false
        }
        return isHostGraphQLToolOfASecret(wrapped)
    }
}

/// A check of the gate that gets the arguments of each field with no secret value. It refuses a field whose
/// arguments the redaction changes, unless the call is of a device of the user: the check of the host cannot read
/// what the mark replaced.
struct SecretFreeArgumentsCheck: GraphQLFieldCheck {
    /// The check of the host.
    let hostCheck: any GraphQLFieldCheck

    /// Gives the host check the work of a field, with each secret value removed from its arguments.
    ///
    /// - Parameter work: The work that the gate gives.
    /// - Returns: The refusal of hidden arguments, else the denial of the host check, or `nil`.
    func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
        let fieldRedaction = SecretArgumentPaths.redaction(ofJSONText: work.fieldArgumentsJSON)
        let rootRedaction = SecretArgumentPaths.redaction(ofJSONText: work.rootArgumentsJSON)
        if let denial = Self.denial(
            hidesText: fieldRedaction.hidesText || rootRedaction.hidesText, from: work.viewer)
        {
            return denial
        }
        return await hostCheck.check(
            GraphQLFieldWork(
                endpoint: work.endpoint, field: work.field, operation: work.operation,
                fieldArgumentsJSON: fieldRedaction.text, rootArgumentsJSON: rootRedaction.text, viewer: work.viewer,
                groupPath: work.groupPath, otherOperations: Array(work.operations.dropFirst())))
    }

    /// Gives the host check a mutation with no operation, with each secret value removed from its arguments.
    ///
    /// - Parameter work: The field and its arguments.
    /// - Returns: The refusal of hidden arguments, else the denial of the host check, or `nil`.
    func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
        let redaction = SecretArgumentPaths.redaction(ofJSONText: work.argumentsJSON)
        if let denial = Self.denial(hidesText: redaction.hidesText, from: work.viewer) {
            return denial
        }
        return await hostCheck.checkUnresolved(
            GraphQLUnresolvedFieldWork(
                endpoint: work.endpoint, field: work.field, argumentsJSON: redaction.text, viewer: work.viewer,
                groupPath: work.groupPath))
    }

    /// The refusal of a field whose arguments the redaction hides, for a client that may give no secret value
    /// (``ModelSecretValueCheck/mayGiveSecretValue(_:)``).
    ///
    /// - Parameters:
    ///   - hidesText: Whether the redaction of the arguments put a mark in them.
    ///   - viewer: The client of the call, or `nil` for a model.
    /// - Returns: `SECRET_VALUE_REFUSED`, or `nil` when the host check can decide.
    private static func denial(hidesText: Bool, from viewer: GraphQLViewer?) -> GraphQLFieldDenial? {
        guard hidesText, !ModelSecretValueCheck.mayGiveSecretValue(viewer) else {
            return nil
        }
        let refusal = MCPServersRefusal.secretValueRefused
        return GraphQLFieldDenial(code: refusal.code, message: refusal.correction ?? refusal.message)
    }
}
