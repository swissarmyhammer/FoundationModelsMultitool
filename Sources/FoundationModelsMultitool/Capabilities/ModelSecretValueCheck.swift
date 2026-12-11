// The check of a secret value from a model at each GraphQL door of this
// package (the user's D100 (d): "No secret value goes through the endpoint or
// the tool: the user types a secret in the Settings scene, and the agent asks
// the user with an elicitation").
//
// Only a viewer of a device of the user gives a secret value. A call with no
// viewer (a model) and a call of a viewer with the trust `.external` (a client
// that is not a device of the user) may not give one.
//
// The resolvers of `addMCPServer` and `updateMCPServer` refuse a secret value
// of such a call. But a document runs other steps before a
// resolver: the gate gives the arguments to each field check of the host, the
// gate refuses a value of a wrong type with an error that shows the value, the
// engine refuses a variable of a wrong type with an error that shows the whole
// value, and the parser refuses a bad document with an error that shows the
// text. So each door runs this check first, on the raw document and the raw
// variables, before the gate, the checks of the host and the engine.
//
// The check reads each input object of the parsed document: in an argument of
// a field, in an argument of a directive, in a default of a variable and in a
// fragment. It also reads the variables at each depth. A field of a secret
// value gives a value when it is not null and not an empty list. A variable in
// such a field gives one when the call sets it to a value, or when its default
// holds one: the caller wrote the default, also when the call sets the
// variable to null and the engine does not use it. A document that does not
// parse, or that has a definition of a type, cannot be
// read, so the check fails closed: such a document of a call that may not
// give a secret value is refused when its text names a field of a secret
// value, with any separators between its words (`header-secrets`), also with
// escapes and as joined string literals (`SecretNameReadings`).
//
// The name of a field of a secret value is read in each spelling that the name
// rewrite of a GraphQL door reads as the same name (`NameMatcher` of Extras):
// another case, other separators, the other number and one wrong letter
// (`header_secrets`, `HeaderSecret`, `headerSecrts`). The rewrite keeps such a
// key as it is when the object has the true name too, so the check reads the
// spelling itself. The rewrite also repairs a document, so each door runs the
// check on the document as the caller sent it, and again on the document after
// the rewrite.
//
// The `mcpServers` tool has no input for a secret value. It must not drop such
// a key silently, because the model then thinks that the secret was stored. So
// the tool refuses it (`givesSecretValue(toolArguments:)`).
//
// The doors of the `mcpServers` endpoint and of the composed endpoint run the
// check. No other endpoint of this package has such a field. A call inside a
// `runCode` snippet is refused before a check of the host gets it
// (`ModelSecretValueCheck+HostChecks.swift`).

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL

/// The check of a secret value from a call that may not give one (a model, or an `.external` viewer), on the raw
/// document and variables of a GraphQL call, and on the arguments of the `mcpServers` tool.
enum ModelSecretValueCheck {
    /// The input fields of this package that take a secret value. Only a person gives them. The names come from the
    /// public list of the paths (``SecretArgumentPaths/inputFieldNames``), so the check and the list are the same.
    static let fieldNames = SecretArgumentPaths.inputFieldNames

    /// The fields of a secret value, as the names that ``isSecretFieldName(_:)`` matches.
    private static let fieldCandidates = fieldNames.sorted().map { field in CanonicalName(name: field, aliases: []) }

    /// Tells if a name is the name of a field of a secret value, in any spelling that the name rewrite of a door
    /// reads as the same name: another case, other separators, the other number, or one wrong letter.
    ///
    /// - Parameter name: The name, as the caller wrote it.
    /// - Returns: True when it names such a field.
    static func isSecretFieldName(_ name: String) -> Bool {
        NameMatcher.match(for: name, among: fieldCandidates, at: .anyOther) != .notFound
    }

    /// Tells if the arguments of the `mcpServers` tool give a field of a secret value with a value, at any depth: in
    /// the object, in a wrapper object, in a list, and in a text that holds a JSON object or list, as the tool reads
    /// its arguments (`ParameterReader.payload(of:)` of Extras).
    ///
    /// - Parameter content: The arguments, as the caller sent them.
    /// - Returns: True when they give such a field.
    static func givesSecretValue(toolArguments content: GeneratedContent) -> Bool {
        switch content.kind {
        case .structure(let properties, _):
            properties.contains { name, value in
                (isSecretFieldName(name) && isGiven(value)) || givesSecretValue(toolArguments: value)
            }
        case .array(let items):
            items.contains { item in givesSecretValue(toolArguments: item) }
        case .string(let text):
            // A JSON text that is too deep to read, or that gives one key of an object two times, gives one (fail
            // closed): its keys can be escaped. Another text that cannot be read gives one when it names such a field.
            JSONTextCheck.refusal(ofJSONText: text) == nil
                ? jsonContainer(in: text).map { value in givesSecretValue(toolArguments: value) } ?? false
                : SecretValueRedaction.looksLikeAContainer(text) || names(text)
        default:
            false
        }
    }

    /// The JSON object or list that a text holds, or `nil` for each other text, also for a text that no reader may
    /// read (``JSONTextCheck``), which is not parsed.
    ///
    /// - Parameter text: The text.
    /// - Returns: The value.
    static func jsonContainer(in text: String) -> GeneratedContent? {
        guard JSONTextCheck.refusal(ofJSONText: text) == nil,
            let content = try? GeneratedContent(json: text)
        else {
            return nil
        }
        switch content.kind {
        case .structure, .array:
            return content
        default:
            return nil
        }
    }

    /// Tells if a value of the arguments of a tool gives a value: it is not null and not an empty list.
    ///
    /// - Parameter content: The value.
    /// - Returns: True when it gives a value.
    private static func isGiven(_ content: GeneratedContent) -> Bool {
        switch content.kind {
        case .null:
            false
        case .array(let items):
            !items.isEmpty
        default:
            true
        }
    }

    /// Gives the refusal of a call that gives a secret value and may not give one, or `nil` when the call can go on.
    ///
    /// - Parameters:
    ///   - query: The document, as the caller sent it.
    ///   - variables: The values of the variables, as the caller sent them.
    ///   - viewer: The client of the call, or `nil` for a model.
    /// - Returns: `SECRET_VALUE_REFUSED` for a call that gives a field of a secret value, when its viewer may not
    ///   give one (``mayGiveSecretValue(_:)``); else `nil`.
    static func refusal(query: String, variables: [String: Map], viewer: GraphQLViewer?) -> MCPServersRefusal? {
        guard !mayGiveSecretValue(viewer), givesSecretValue(query: query, variables: variables) else {
            return nil
        }
        return .secretValueRefused
    }

    /// Gives the refusal of a call at a GraphQL door that rewrites names: the check runs on the document and the
    /// variables as the caller sent them, and again on them after the name rewrite of the door, which reads a wrong
    /// spelling as the name of the field.
    ///
    /// - Parameters:
    ///   - query: The document, as the caller sent it.
    ///   - variables: The values of the variables, as the caller sent them.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil` for a model.
    ///   - schema: The schema of the door.
    ///   - rules: The name rules of the door.
    /// - Returns: `SECRET_VALUE_REFUSED`, or `nil` when the call can go on. A document that the rewrite cannot
    ///   parse, or that ``GraphQLDocumentLimits`` refuses (over a limit, or with a definition of the type system),
    ///   gives the answer of the first check: the engine does not run it.
    /// - Throws: An error of the schema from the rewrite.
    static func refusal(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?,
        schema: GraphQLSchema, rules: GraphQLNameRules
    ) throws -> MCPServersRefusal? {
        if let refusal = refusal(query: query, variables: variables, viewer: viewer) {
            return refusal
        }
        do {
            let rewritten = try GraphQLDocumentLimits.rewrittenQuery(
                by: DocumentRewriter(for: schema, rules: rules), from: query, variables: variables,
                operationName: operationName)
            return refusal(query: rewritten.text, variables: rewritten.variables, viewer: viewer)
        } catch is GraphQLError {
            return nil
        } catch is DocumentLimitRefusal {
            return nil
        } catch is FoundationModelsExtras.GraphQLDocumentRefusal {
            // The rewrite of Extras refuses the document, and the engine gives that refusal: nothing runs.
            return nil
        }
    }

    /// Tells if the client of a call may give a secret value. Only a person may give one (`isPerson` of the viewer):
    /// a model and a client that is not a device of the user may not.
    ///
    /// - Parameter viewer: The client of the call, or `nil` for a model.
    /// - Returns: True only for a viewer of a device of the user.
    static func mayGiveSecretValue(_ viewer: GraphQLViewer?) -> Bool {
        viewer.isPerson
    }

    /// Tells if a call gives a field of a secret value with a value: in its variables, as the name of a variable or
    /// as a key in a value, or in an input object of its document. A variable with such a name that the document does
    /// not read counts too: the engine drops it, and the caller would think that the secret was stored. A document
    /// that does not parse, that is over a limit (``GraphQLDocumentLimits``, then it is not parsed), or that has a
    /// definition of a type, gives one when its text names such a field. Variables that are too deep to read give one.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    /// - Returns: True when the call gives such a field.
    private static func givesSecretValue(query: String, variables: [String: Map]) -> Bool {
        if variablesGiveSecretValue(variables) {
            return true
        }
        guard let document = executableDocument(query) else {
            return names(query)
        }
        return DocumentScan(document: document, variables: variables).givesSecretValue(document)
    }

    /// Tells if the variables of a call give a field of a secret value with a value, whatever the document is: as the
    /// name of a variable, or as a key in a value, at any depth. Variables that are too deep to read give one.
    ///
    /// - Parameter variables: The values of the variables.
    /// - Returns: True when they give such a field.
    static func variablesGiveSecretValue(_ variables: [String: Map]) -> Bool {
        let areReadable = variables.values.allSatisfy { value in
            GraphQLDocumentLimits.isWithin(value, levels: GraphQLDocumentLimits.mostJSONDepth)
        }
        guard areReadable else {
            return true
        }
        return variables.contains { name, value in
            (isSecretFieldName(name) && isGiven(value)) || variableHoldsSecretValue(value)
        }
    }

    /// Tells if a variable value holds a field of a secret value with a value, at any depth.
    ///
    /// - Parameter value: The variable value.
    /// - Returns: True when it holds such a field.
    private static func variableHoldsSecretValue(_ value: Map) -> Bool {
        nestedValues(of: value).contains { nested in
            nested.dictionary?.contains { name, field in isSecretFieldName(name) && isGiven(field) } ?? false
        }
    }

    /// A value and each value in it, at any depth: the items of a list and the fields of an object.
    ///
    /// - Parameter value: The value.
    /// - Returns: The value first, then the values in it, depth first.
    static func nestedValues(of value: Map) -> [Map] {
        let children: [Map] =
            switch value {
            case .array(let items): items
            case .dictionary(let fields): Array(fields.values)
            case .undefined, .null, .bool, .number, .string: []
            }
        return [value] + children.flatMap { child in nestedValues(of: child) }
    }

    /// Tells if a variable value gives a value: it is not null, not left out and not an empty list.
    ///
    /// - Parameter value: The variable value.
    /// - Returns: True when it gives a value.
    static func isGiven(_ value: Map) -> Bool {
        switch value {
        case .undefined, .null:
            false
        case .array(let items):
            !items.isEmpty
        case .bool, .number, .string, .dictionary:
            true
        }
    }

    /// Tells if a text names a field of a secret value, in any spelling (``isSecretFieldName(_:)``): as one GraphQL
    /// name, or as two words with any separators between them (`header-secrets`, `env secrets`), which the name
    /// matcher reads as one name. It reads the text as it is written, and with its escapes decoded and its string
    /// literals joined (``SecretNameReadings``). The check reads a text that it cannot parse in this way.
    ///
    /// A text with a zero byte counts as one that names such a field (fail closed): no reading here can read it. A
    /// decoder of JSON reads such a text as UTF-16 or UTF-32, where a zero byte is between the letters of a name.
    ///
    /// - Parameter text: The text.
    /// - Returns: True when the text names such a field, or holds a zero byte.
    static func names(_ text: String) -> Bool {
        text.utf8.contains(0) || SecretNameReadings.text(text, spellsANameThat: isSecretFieldName)
    }

    /// Tells if a document gives a value in an argument with the name of a field of a secret value, with no input
    /// object (`addMCPServer(headerSecrets: ...)`). No schema of this package has such an argument, so the check of
    /// the doors does not read it: the engine does not run the document. But a tool of a host gives its arguments to
    /// its own field checks before that.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    /// - Returns: True when such an argument gives a value. A document that cannot be read gives false: its text is
    ///   read for its names (``names(_:)``).
    static func givesSecretArgument(query: String, variables: [String: Map]) -> Bool {
        guard let document = executableDocument(query) else {
            return false
        }
        let scan = DocumentScan(document: document, variables: variables)
        return SecretFieldWalk.secretArgumentValues(in: document).contains { value in scan.isGiven(value) }
    }

    /// Tells if a document puts a variable in a place of a secret value: in a field of one, or in an argument with
    /// the name of one. A call whose variables cannot be read can give a secret value in such a variable.
    ///
    /// - Parameter query: The document.
    /// - Returns: True when it does. A document that cannot be read gives false.
    static func namesSecretVariable(query: String) -> Bool {
        guard let document = executableDocument(query) else {
            return false
        }
        let places = SecretFieldWalk.values(in: document) + SecretFieldWalk.secretArgumentValues(in: document)
        return places.contains { value in !SecretFieldWalk.variableNames(of: value).isEmpty }
    }

    /// The executable document that a text holds: a document that parses and has only operations and fragments, as
    /// the engine runs it. A document with a definition of a type cannot run, and the walk does not read it. A text
    /// over a limit (``GraphQLDocumentLimits``) is not parsed.
    ///
    /// - Parameter text: The text.
    /// - Returns: The document, or `nil`.
    static func executableDocument(_ text: String) -> Document? {
        guard let document = try? GraphQLDocumentLimits.parse(text), SecretFieldWalk.isExecutable(document) else {
            return nil
        }
        return document
    }
}

/// The walk of a parsed document that finds the value of each field of a secret value: in an argument of a field,
/// in an argument of a directive, in a default of a variable and in a fragment, at any depth of an input object or a
/// list. The check (``DocumentScan``) and the redaction (``SecretValueRedaction``) read the same walk.
enum SecretFieldWalk {
    /// One value that a document writes in a place of its own: an argument of a field or of a directive, or a
    /// default of a variable.
    private struct Place {
        /// The name of the argument, or `nil` for a default.
        let argument: String?

        /// The value.
        let value: any GraphQL.Value
    }

    /// The value of each field of a secret value of a document, in the order of the document. A value in a field of
    /// a secret value that is in the value of another such field is in the list too.
    ///
    /// - Parameter document: The document.
    /// - Returns: The values.
    static func values(in document: Document) -> [any GraphQL.Value] {
        places(in: document).flatMap { place in valueValues(place.value) }
    }

    /// The value of each argument of a document, of a field or of a directive, with the name of a field of a secret
    /// value. No schema has such an argument. The redaction and the check of a call inside a snippet read these
    /// values; the check of the doors does not.
    ///
    /// - Parameter document: The document.
    /// - Returns: The values.
    static func secretArgumentValues(in document: Document) -> [any GraphQL.Value] {
        places(in: document)
            .filter { place in place.argument.map(ModelSecretValueCheck.isSecretFieldName) ?? false }
            .map(\.value)
    }

    /// Tells if a value of a document that is not a variable gives a value: it is not null and not an empty list.
    ///
    /// - Parameter value: The value.
    /// - Returns: True when it gives a value. A variable gives false.
    static func isGivenLiteral(_ value: any GraphQL.Value) -> Bool {
        if value is NullValue || value is GraphQL.Variable {
            return false
        }
        if let list = value as? ListValue {
            return !list.values.isEmpty
        }
        return true
    }

    /// The places of each definition of a document.
    ///
    /// - Parameter document: The document.
    /// - Returns: The places, in the order of the document.
    private static func places(in document: Document) -> [Place] {
        document.definitions.flatMap(definitionPlaces)
    }

    /// The places of a definition: the defaults of its variables, its directives and its selections.
    ///
    /// - Parameter definition: The definition.
    /// - Returns: The places.
    private static func definitionPlaces(_ definition: any GraphQL.Definition) -> [Place] {
        if let operation = definition as? OperationDefinition {
            let variables = operation.variableDefinitions.flatMap { variable in
                (variable.defaultValue.map { value in [Place(argument: nil, value: value)] } ?? [])
                    + directivePlaces(variable.directives)
            }
            return variables + directivePlaces(operation.directives) + selectionPlaces(operation.selectionSet)
        }
        if let fragment = definition as? FragmentDefinition {
            return directivePlaces(fragment.directives) + selectionPlaces(fragment.selectionSet)
        }
        return []
    }

    /// The places of a selection set: the arguments of its fields and of its directives, at any depth.
    ///
    /// - Parameter selectionSet: The selection set.
    /// - Returns: The places.
    private static func selectionPlaces(_ selectionSet: SelectionSet) -> [Place] {
        selectionSet.selections.flatMap { selection -> [Place] in
            if let field = selection as? GraphQL.Field {
                return argumentPlaces(field.arguments) + directivePlaces(field.directives)
                    + (field.selectionSet.map(selectionPlaces) ?? [])
            }
            if let fragment = selection as? InlineFragment {
                return directivePlaces(fragment.directives) + selectionPlaces(fragment.selectionSet)
            }
            if let spread = selection as? FragmentSpread {
                return directivePlaces(spread.directives)
            }
            return []
        }
    }

    /// The places of the arguments of directives.
    ///
    /// - Parameter directives: The directives.
    /// - Returns: The places.
    private static func directivePlaces(_ directives: [GraphQL.Directive]) -> [Place] {
        directives.flatMap { directive in argumentPlaces(directive.arguments) }
    }

    /// The places of arguments.
    ///
    /// - Parameter arguments: The arguments.
    /// - Returns: The places.
    private static func argumentPlaces(_ arguments: [GraphQL.Argument]) -> [Place] {
        arguments.map { argument in Place(argument: argument.name.value, value: argument.value) }
    }

    /// The values of the fields of a secret value of a value of a document, at any depth.
    ///
    /// - Parameter value: The value.
    /// - Returns: The values.
    private static func valueValues(_ value: any GraphQL.Value) -> [any GraphQL.Value] {
        nestedValues(of: value).compactMap { nested in nested as? ObjectValue }
            .flatMap(\.fields)
            .filter { field in ModelSecretValueCheck.isSecretFieldName(field.name.value) }
            .map(\.value)
    }

    /// The names of the variables of a value of a document, at any depth.
    ///
    /// - Parameter value: The value.
    /// - Returns: The names, in the order of the document.
    static func variableNames(of value: any GraphQL.Value) -> [String] {
        nestedValues(of: value).compactMap { nested in (nested as? GraphQL.Variable)?.name.value }
    }

    /// A value of a document and each value in it, at any depth: the items of a list and the fields of an object.
    ///
    /// - Parameter value: The value.
    /// - Returns: The value first, then the values in it, depth first.
    private static func nestedValues(of value: any GraphQL.Value) -> [any GraphQL.Value] {
        let children: [any GraphQL.Value] =
            if let object = value as? ObjectValue {
                object.fields.map(\.value)
            } else if let list = value as? ListValue {
                list.values
            } else {
                []
            }
        return [value] + children.flatMap { child in nestedValues(of: child) }
    }

    /// Tells if a document is executable: it has only operations and fragments. The engine refuses a document with
    /// a definition of a type, and the walk does not read such a definition.
    ///
    /// - Parameter document: The document.
    /// - Returns: True when each definition is an operation or a fragment.
    static func isExecutable(_ document: Document) -> Bool {
        document.definitions.allSatisfy { definition in
            definition is OperationDefinition || definition is FragmentDefinition
        }
    }
}

/// The scan of a parsed document for a field of a secret value with a value, with the variables of the call.
private struct DocumentScan {
    /// The values of the variables of the call.
    let variables: [String: Map]

    /// The defaults of each variable of the document, by the name of the variable: one for each operation that
    /// defines the variable with a default. The engine uses the default of the operation that runs for a variable
    /// that the call leaves out, so the scan reads each one.
    let defaults: [String: [any GraphQL.Value]]

    /// Makes the scan of a document.
    ///
    /// - Parameters:
    ///   - document: The document, whose defaults of the variables the scan reads.
    ///   - variables: The values of the variables of the call.
    init(document: Document, variables: [String: Map]) {
        self.variables = variables
        let definitions = document.definitions.compactMap { definition in definition as? OperationDefinition }
            .flatMap(\.variableDefinitions)
        defaults = Dictionary(
            grouping: definitions.compactMap { definition in
                definition.defaultValue.map { value in (name: definition.variable.name.value, value: value) }
            },
            by: { pair in pair.name }
        ).mapValues { pairs in pairs.map { pair in pair.value } }
    }

    /// Tells if a document gives a field of a secret value with a value.
    ///
    /// - Parameter document: The document.
    /// - Returns: True when it gives such a field.
    func givesSecretValue(_ document: Document) -> Bool {
        SecretFieldWalk.values(in: document).contains { value in isGiven(value) }
    }

    /// Tells if the value of a field of a secret value gives a value: it is not null and not an empty list. A
    /// variable gives one when the call sets it to a value, or when one of its defaults gives one.
    ///
    /// - Parameter value: The value of the field.
    /// - Returns: True when it gives a value.
    func isGiven(_ value: any GraphQL.Value) -> Bool {
        if let variable = value as? GraphQL.Variable {
            let name = variable.name.value
            return variables[name].map(ModelSecretValueCheck.isGiven) == true
                || defaults[name, default: []].contains { value in isGiven(value) }
        }
        return SecretFieldWalk.isGivenLiteral(value)
    }
}
