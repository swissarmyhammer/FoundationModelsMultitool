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
//   device of the user can give a secret value, so the field checks of a group
//   that can take one get the arguments with each secret value removed
//   (`SecretFreeArgumentsCheck`).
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
    /// The text that takes the place of a secret value in the arguments that a field check gets: the mark of the
    /// public redaction (``SecretArgumentPaths/mark``).
    static let removedValueMark = SecretArgumentPaths.mark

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
        let gives = decoratorLevels(of: tool).contains { level in
            canTakeSecretValue(level) && givesSecretValue(arguments, to: level)
        }
        return gives ? .secretValueRefused : nil
    }

    /// Tells if an endpoint can take a secret value: its schema names a field of one.
    ///
    /// - Parameter endpoint: The endpoint.
    /// - Returns: True when it can take one.
    static func takesSecretValue(_ endpoint: any GraphQLEndpoint) -> Bool {
        let schema = endpoint.schema
        return fieldNames.contains { field in schema.contains(field) }
    }

    /// A tool and each tool beneath it, down its `ToolDecorator` chain.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The tool first, then each tool that it wraps.
    private static func decoratorLevels(of tool: any Tool) -> [any Tool] {
        let beneath = (tool as? any ToolDecorator)?.wrapped as? any Tool
        return [tool] + (beneath.map { wrapped in decoratorLevels(of: wrapped) } ?? [])
    }

    /// Tells if a tool can take a secret value: the `graphql` tool, a tool with an endpoint that can take one, or a
    /// verb of such a tool.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: True when it can take one.
    private static func canTakeSecretValue(_ tool: any Tool) -> Bool {
        if let verb = tool as? OperationVerbTool {
            return decoratorLevels(of: verb.parent).contains { level in canTakeSecretValue(level) }
        }
        return tool is UnifiedGraphQLTool || endpoints(of: tool).contains { endpoint in takesSecretValue(endpoint) }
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

    /// Tells if a tool is the `mcpServers` tool, a verb of it, or a verb of a decorator of it. A text of its
    /// arguments is not a GraphQL document, for example the words of a search.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: True for the `mcpServers` tool.
    private static func isMCPServersTool(_ tool: any Tool) -> Bool {
        if let verb = tool as? OperationVerbTool {
            return decoratorLevels(of: verb.parent).contains { level in level is MCPServersTool }
        }
        return tool is MCPServersTool
    }

    /// Tells if the arguments of a call give a secret value to a tool that can take one.
    ///
    /// The `mcpServers` tool reads keys and JSON texts. Each other such tool can read a text of its arguments as a
    /// GraphQL document, whatever the type of its arguments, so each text is read as a document too. Its `variables`
    /// are read as the endpoint reads them: a text in a variable is a text, also when it holds JSON.
    ///
    /// - Parameters:
    ///   - content: The arguments of the call.
    ///   - tool: The tool.
    /// - Returns: True when they give one.
    private static func givesSecretValue(_ content: GeneratedContent, to tool: any Tool) -> Bool {
        guard !isMCPServersTool(tool), case .structure(var properties, let keys) = content.kind else {
            return givesSecretValue(toolArguments: content)
        }
        let arguments = try? GraphQLArguments(content)
        if let arguments {
            if arguments.variablesError != nil, case .string(let text)? = properties[variablesKey]?.kind, names(text) {
                return true
            }
            properties[variablesKey] = nil
        }
        let others = GeneratedContent(
            kind: .structure(properties: properties, orderedKeys: keys.filter { key in properties[key] != nil }))
        return givesSecretValue(toolArguments: others)
            || documentTexts(in: others).contains { document in
                givesSecretValue(
                    document: GraphQLArguments(
                        query: document, variables: arguments?.variables ?? [:],
                        operationName: arguments?.operationName),
                    to: tool)
            }
    }

    /// Each text of a value, at any depth, that does not hold a JSON object or list: a text that can be a GraphQL
    /// document.
    ///
    /// - Parameter content: The value.
    /// - Returns: The texts.
    private static func documentTexts(in content: GeneratedContent) -> [String] {
        switch content.kind {
        case .structure(let properties, _):
            properties.values.flatMap { value in documentTexts(in: value) }
        case .array(let items):
            items.flatMap { item in documentTexts(in: item) }
        case .string(let text):
            jsonContainer(in: text) == nil ? [text] : []
        default:
            []
        }
    }

    /// Tells if a document with its variables gives a secret value to a tool: as the model wrote it, or after the
    /// name rewrite of an endpoint of the tool.
    ///
    /// - Parameters:
    ///   - document: The document and its variables.
    ///   - tool: The tool.
    /// - Returns: True when they give one.
    private static func givesSecretValue(document: GraphQLArguments, to tool: any Tool) -> Bool {
        refusal(query: document.query, variables: document.variables, viewer: nil) != nil
            || endpoints(of: tool).contains { endpoint in givesSecretValue(document, after: endpoint) }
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
