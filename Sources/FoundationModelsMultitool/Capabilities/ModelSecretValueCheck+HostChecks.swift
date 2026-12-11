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
//   decorator of one. The value can be in an input field, in an argument with
//   the name of such a field (`addMCPServer(headerSecrets: ...)`), or in a
//   variable of such a place. The variables are also read on their own,
//   whatever the document is and whatever their type is. When the variables
//   cannot be read, a document with a variable in such a place is refused
//   (fail closed).
// - The composed endpoint refuses a model before its field checks. A call of a
//   device of the user can give a secret value, so the field checks of a group
//   that can take one get the arguments with each secret value removed
//   (`SecretFreeArgumentsCheck`), by the full redaction of
//   `SecretArgumentPaths`: also a secret value that a text of an argument
//   holds. A field check cannot see that the redaction hid a text
//   (`GraphQLFieldWork` has no such flag), and a deny rule would find nothing
//   in the mark. So when the redaction hides a text of a call that is not of a
//   device of the user, the call is refused (fail closed). When it hides all of
//   the arguments, the check of a call of a device of the user gets a JSON
//   object with the mark.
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
    static func decoratorLevels(of tool: any Tool) -> [any Tool] {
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
    /// are read as the endpoint reads them: a text in a variable is a text, also when it holds JSON. They are read on
    /// their own too, so that a call with no document text does not hide them. Variables that cannot be read give a
    /// secret value when a document puts a variable in a place of one (fail closed).
    ///
    /// - Parameters:
    ///   - content: The arguments of the call.
    ///   - tool: The tool.
    /// - Returns: True when they give one.
    private static func givesSecretValue(_ content: GeneratedContent, to tool: any Tool) -> Bool {
        guard !isMCPServersTool(tool), case .structure(var properties, let keys) = content.kind else {
            return givesSecretValue(toolArguments: content)
        }
        // Arguments over a document limit, or with a variables text that `JSONTextCheck` refuses, are not decoded.
        // Each text of them is then read below. Such a text that starts as JSON gives a secret value. Each other such
        // text is read for its names.
        let arguments =
            GraphQLDocumentLimits.refusal(ofArguments: content) == nil ? try? GraphQLArguments(content) : nil
        let readsVariables = arguments.map { decoded in decoded.variablesError == nil } ?? false
        let hasUnreadVariables = !readsVariables && properties[variablesKey] != nil
        if let arguments {
            if let variables = properties[variablesKey], givesSecretValue(variables: variables, of: arguments) {
                return true
            }
            properties[variablesKey] = nil
        }
        let others = GeneratedContent(
            kind: .structure(properties: properties, orderedKeys: keys.filter { key in properties[key] != nil }))
        return givesSecretValue(toolArguments: others)
            || documentTexts(in: others).contains { document in
                (hasUnreadVariables && namesSecretVariable(query: document))
                    || givesSecretValue(
                        document: GraphQLArguments(
                            query: document, variables: arguments?.variables ?? [:],
                            operationName: arguments?.operationName),
                        to: tool)
            }
    }

    /// Tells if the `variables` of a call give a secret value, with no look at a document. Variables that decode are
    /// read as the endpoint reads them. Variables that do not decode, for example a list, are read for each key, and
    /// for the names in each text.
    ///
    /// - Parameters:
    ///   - variables: The `variables` value, as the caller sent it.
    ///   - arguments: The decoded arguments of the call.
    /// - Returns: True when they give one.
    private static func givesSecretValue(variables: GeneratedContent, of arguments: GraphQLArguments) -> Bool {
        guard arguments.variablesError != nil else {
            return variablesGiveSecretValue(arguments.variables)
        }
        if case .string(let text) = variables.kind, names(text) {
            return true
        }
        return givesSecretValue(toolArguments: variables) || documentTexts(in: variables).contains(where: names)
    }

    /// Each text of a value, at any depth, that can be a GraphQL document: each text that is not a complete JSON
    /// object or list. A text that is one is read for the texts in it. A text that only starts as one, which
    /// `GeneratedContent` also reads, is a document text.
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
            completeJSONContainer(in: text).map { value in documentTexts(in: value) } ?? [text]
        default:
            []
        }
    }

    /// The JSON object or list that a text holds as a whole, or `nil` for each other text, also for a text that is
    /// not complete.
    ///
    /// - Parameter text: The text.
    /// - Returns: The value.
    private static func completeJSONContainer(in text: String) -> GeneratedContent? {
        // `jsonContainer` checks the text first (`JSONTextCheck`), so the strict reader gets no text that is too deep.
        guard let container = jsonContainer(in: text),
            (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil
        else {
            return nil
        }
        return container
    }

    /// Tells if a document with its variables gives a secret value to a tool: as the model wrote it, also in an
    /// argument with the name of a field of a secret value, or after the name rewrite of an endpoint of the tool.
    ///
    /// - Parameters:
    ///   - document: The document and its variables.
    ///   - tool: The tool.
    /// - Returns: True when they give one.
    private static func givesSecretValue(document: GraphQLArguments, to tool: any Tool) -> Bool {
        refusal(query: document.query, variables: document.variables, viewer: nil) != nil
            || givesSecretArgument(query: document.query, variables: document.variables)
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
                viewer: nil, schema: try endpoint.schemaOfDoor(), rules: endpoint.nameRules) != nil
        } catch {
            return true
        }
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
