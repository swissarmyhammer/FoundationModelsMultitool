// No check of the host receives a secret value (card ^jbvd57m). A check of a
// host can be a rule judge or a log, so it must not hold a secret.
//
// A host has two checks: the check of each call inside a `runCode` snippet
// (`InnerCallCheck`) and the checks of each GraphQL field (`GraphQLFieldCheck`).
//
// - A call inside a snippet is a call of a model, which gives no secret value.
//   A call of a tool that can take one is refused before the check of the host
//   gets its arguments, and before the tool runs: a `GraphQLTool` of Extras
//   gives its arguments to its own field checks first. Such a tool is the
//   `graphql` tool, a tool that gives an endpoint whose schema has a field of a
//   secret value (a whole `mcpServers` tool, a `GraphQLTool` over that
//   endpoint or over the composed endpoint), a verb of such a tool, or a
//   decorator of one.
// - The composed endpoint refuses a model before its field checks. A call of a
//   device of the user can give a secret value, so its field checks get the
//   arguments with each secret value removed (`SecretFreeArgumentsCheck`).
//
// A limit: a `GraphQLTool` of Extras that a host gives to a model itself, and a
// `GraphQLGate.check` that a host runs itself, call the field checks of the
// host with no code of this package between them. Extras has no step of an
// endpoint before the checks of the gate.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL

extension ModelSecretValueCheck {
    /// The text that takes the place of a secret value in the arguments that a field check gets.
    static let removedValueMark = "[secret value removed]"

    /// The key of the values of the variables in the arguments of a GraphQL tool.
    private static let variablesKey = "variables"

    /// Gives the refusal of a call inside a snippet that gives a secret value to a tool that can take one, or `nil`
    /// for each other call. The call is a call of a model.
    ///
    /// - Parameters:
    ///   - tool: The tool of the call.
    ///   - arguments: The arguments that the tool runs with.
    /// - Returns: `SECRET_VALUE_REFUSED`, or `nil`.
    static func refusal(ofSnippetCall tool: any Tool, arguments: GeneratedContent) -> MCPServersRefusal? {
        let doors = decoratorLevels(of: tool).filter(canTakeSecretValue)
        guard !doors.isEmpty else {
            return nil
        }
        let gives =
            givesSecretValue(toolArguments: arguments)
            || doors.contains { door in givesSecretValue(graphQLArguments: arguments, to: door) }
        return gives ? .secretValueRefused : nil
    }

    /// A tool and each tool beneath it, down its `ToolDecorator` chain.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The tool first, then each tool that it wraps.
    private static func decoratorLevels(of tool: any Tool) -> [any Tool] {
        let beneath = (tool as? any ToolDecorator)?.wrapped as? any Tool
        return [tool] + (beneath.map { wrapped in decoratorLevels(of: wrapped) } ?? [])
    }

    /// Tells if a tool can take a secret value: the `graphql` tool, a tool with an endpoint whose schema names a
    /// field of a secret value, or a verb of such a tool.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: True when it can take one.
    private static func canTakeSecretValue(_ tool: any Tool) -> Bool {
        if let verb = tool as? OperationVerbTool {
            return decoratorLevels(of: verb.parent).contains(where: canTakeSecretValue)
        }
        if tool is UnifiedGraphQLTool {
            return true
        }
        return endpoints(of: tool).contains { endpoint in
            let schema = endpoint.schema
            return fieldNames.contains { field in schema.contains(field) }
        }
    }

    /// The endpoints that a tool runs a document on.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The composed endpoint of the `graphql` tool, the endpoints of a `GraphQLEndpointTool`, or none.
    private static func endpoints(of tool: any Tool) -> [any GraphQLEndpoint] {
        if let unified = tool as? UnifiedGraphQLTool {
            return unified.composedEndpoint.map { endpoint in [endpoint] } ?? []
        }
        return (tool as? any GraphQLEndpointTool)?.graphQLEndpoints ?? []
    }

    /// Tells if a tool reads its arguments as one GraphQL document with its variables.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: True when its arguments are `GraphQLArguments`.
    private static func takesGraphQLArguments<T: Tool>(_ tool: T) -> Bool {
        T.Arguments.self == GraphQLArguments.self
    }

    /// Tells if the document and the variables of a call give a secret value to a GraphQL tool: in the document as
    /// the model wrote it, in the document after the name rewrite of an endpoint of the tool, or in a `variables`
    /// text that is not JSON and names a field of a secret value.
    ///
    /// - Parameters:
    ///   - content: The arguments of the call.
    ///   - tool: The tool.
    /// - Returns: True when they give one. False for a tool whose arguments are not a GraphQL document.
    private static func givesSecretValue(graphQLArguments content: GeneratedContent, to tool: any Tool) -> Bool {
        guard takesGraphQLArguments(tool), let arguments = try? GraphQLArguments(content) else {
            return false
        }
        if arguments.variablesError != nil,
            let text = try? content.value(String.self, forProperty: variablesKey), names(text)
        {
            return true
        }
        if refusal(query: arguments.query, variables: arguments.variables, viewer: nil) != nil {
            return true
        }
        return endpoints(of: tool).contains { endpoint in givesSecretValue(arguments, after: endpoint) }
    }

    /// Tells if a document gives a secret value after the name rewrite of an endpoint, which reads another name as
    /// the name of a field. A schema that does not build, and a rewrite that fails, count as a secret value (fail
    /// closed).
    ///
    /// - Parameters:
    ///   - arguments: The document and its variables.
    ///   - endpoint: The endpoint.
    /// - Returns: True when it gives one.
    private static func givesSecretValue(_ arguments: GraphQLArguments, after endpoint: any GraphQLEndpoint) -> Bool {
        do {
            return try refusal(
                query: arguments.query, variables: arguments.variables, operationName: arguments.operationName,
                viewer: nil, schema: try buildSchema(source: endpoint.schema), rules: endpoint.nameRules) != nil
        } catch {
            return true
        }
    }

    /// Gives the arguments of a field, as JSON text, with ``removedValueMark`` in the place of each secret value.
    ///
    /// - Parameter argumentsJSON: The arguments as a JSON object.
    /// - Returns: The same text when it holds no secret value. An empty object for a text that is not JSON (fail
    ///   closed).
    static func removingSecretValues(from argumentsJSON: String) -> String {
        guard let arguments = try? JSONDecoder().decode(Map.self, from: Data(argumentsJSON.utf8)) else {
            return "{}"
        }
        let removed = removingSecretValues(of: arguments)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard removed != arguments else {
            return argumentsJSON
        }
        guard let data = try? encoder.encode(removed) else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Gives a value with ``removedValueMark`` in the place of the value of each field of a secret value, at any
    /// depth.
    ///
    /// - Parameter value: The value.
    /// - Returns: The value with no secret value.
    private static func removingSecretValues(of value: Map) -> Map {
        switch value {
        case .dictionary(var fields):
            for (name, field) in fields {
                fields[name] =
                    isSecretFieldName(name) && isGiven(field)
                    ? .string(removedValueMark) : removingSecretValues(of: field)
            }
            return .dictionary(fields)
        case .array(let items):
            return .array(items.map { item in removingSecretValues(of: item) })
        case .undefined, .null, .bool, .number, .string:
            return value
        }
    }
}

/// A check of the gate that gets the arguments of each field with no secret value.
struct SecretFreeArgumentsCheck: GraphQLFieldCheck {
    /// The check of the host.
    let hostCheck: any GraphQLFieldCheck

    /// Gives the host check the work of a field, with each secret value removed from its arguments.
    ///
    /// - Parameter work: The work that the gate gives.
    /// - Returns: The denial of the host check, or `nil`.
    func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
        await hostCheck.check(
            GraphQLFieldWork(
                endpoint: work.endpoint, field: work.field, operation: work.operation,
                argumentsJSON: ModelSecretValueCheck.removingSecretValues(from: work.argumentsJSON),
                viewer: work.viewer, groupPath: work.groupPath, otherOperations: Array(work.operations.dropFirst())))
    }

    /// Gives the host check a mutation with no operation, with each secret value removed from its arguments.
    ///
    /// - Parameter work: The field and its arguments.
    /// - Returns: The denial of the host check, or `nil`.
    func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
        await hostCheck.checkUnresolved(
            GraphQLUnresolvedFieldWork(
                endpoint: work.endpoint, field: work.field,
                argumentsJSON: ModelSecretValueCheck.removingSecretValues(from: work.argumentsJSON),
                viewer: work.viewer, groupPath: work.groupPath))
    }
}
