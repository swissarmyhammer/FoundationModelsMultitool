// The public list of the argument paths of this package that carry a secret
// value, and the redaction of their values, for a host that records the
// arguments of a call: for example the hooks, the transcript and the telemetry
// of ACPAgent (the user's D100 (d): "No secret value goes through the endpoint
// or the tool").
//
// The list comes from the names of the `mcpServers` schema
// (`MCPServersGraph.secretValueMutations` and
// `MCPServersGraph.secretValueFields`), and the check of the doors
// (`ModelSecretValueCheck`) reads its field names from this list. So a host
// that reads the list or calls `redact` applies the rule of this package, and
// keeps no copy of it.
//
// The redaction reads the values as the check reads them. A field of a secret
// value is found by its name, at each depth of an input object, a list, a
// variable value and a JSON object. A field whose value is null, an empty list
// or left out holds no value, and stays. Each other value becomes the text
// `mark`:
// - in a document: each literal value of such a field, in an argument of a
//   field or of a directive, in a fragment and in a default of a variable;
// - each variable that such a field names, in the variables and in the
//   default of the variable in the document;
// - in a JSON object, at each depth: the value of a key with the name of such
//   a field or of such a variable, and each text that holds a document or a
//   JSON object or list.
// The redaction fails closed: when a text names a field of a secret value and
// is neither a document that parses nor a JSON object or list (for example a
// `runCode` snippet, or a document that does not parse), that text becomes the
// mark, and so does each other text, number and Boolean of the value, because
// the redaction cannot know which variable such a text names.

import Foundation
import FoundationModelsExtras
import GraphQL

/// One argument path of a GraphQL endpoint of this package that carries a secret value: an input field of the input
/// object of an argument of a mutation. Only a person on a device of the user gives a value at such a path.
public struct SecretArgumentPath: Hashable, Sendable {
    /// The name of the endpoint, for example `mcpServers`. The group of the same name in the composed endpoint
    /// delegates to the same mutations, with the same input objects.
    public let endpoint: String

    /// The name of the mutation field, for example `addMCPServer`.
    public let mutation: String

    /// The name of the argument of the mutation that holds the input object, for example `input`.
    public let argument: String

    /// The name of the input field that takes the secret value, for example `headerSecrets`.
    public let inputField: String

    /// Makes a path.
    ///
    /// - Parameters:
    ///   - endpoint: The name of the endpoint.
    ///   - mutation: The name of the mutation field.
    ///   - argument: The name of the argument that holds the input object.
    ///   - inputField: The name of the input field that takes the secret value.
    public init(endpoint: String, mutation: String, argument: String, inputField: String) {
        self.endpoint = endpoint
        self.mutation = mutation
        self.argument = argument
        self.inputField = inputField
    }
}

/// The argument paths of this package that carry a secret value, and the redaction of their values. The doors of
/// this package refuse a value at these paths from a model and from an `.external` viewer with
/// `SECRET_VALUE_REFUSED`, by the same list.
public enum SecretArgumentPaths {
    /// Each argument path that carries a secret value, in a fixed order: by mutation, then by input field.
    public static let paths: [SecretArgumentPath] = MCPServersGraph.secretValueMutations.flatMap { mutation in
        MCPServersGraph.secretValueFields.sorted().map { inputField in
            SecretArgumentPath(
                endpoint: MCPServersGraph.endpointName, mutation: mutation,
                argument: MCPServersGraph.mutationInputArgument, inputField: inputField)
        }
    }

    /// The names of the input fields of ``paths``. The redaction and the check find a field of a secret value by
    /// one of these names, at any depth.
    public static let inputFieldNames = Set(paths.map(\.inputField))

    /// The text that takes the place of a secret value. In a document it is a GraphQL string literal.
    public static let mark = "[secret value removed]"

    /// Removes each secret value of the arguments of a GraphQL call: in the literals of its document, in the
    /// defaults of its variables and in its variables. The operation name stays.
    ///
    /// - Parameter arguments: The arguments, as the caller sent them.
    /// - Returns: The arguments with ``mark`` in the place of each secret value.
    public static func redact(_ arguments: GraphQLArguments) -> GraphQLArguments {
        let redaction = SecretValueRedaction(scanning: [.string(arguments.query)] + arguments.variables.values)
        let variables = Dictionary(
            uniqueKeysWithValues: arguments.variables.map { name, value in
                (name, redaction.redact(key: name, value: value))
            })
        return GraphQLArguments(
            query: redaction.redact(text: arguments.query), variables: variables,
            operationName: arguments.operationName)
    }

    /// Removes each secret value of a JSON value at any depth, for example the raw arguments of a tool call: the
    /// arguments of the `graphql` tool with their variables as an object or as JSON text, the code of a `runCode`
    /// snippet, or the arguments of the `mcpServers` tool.
    ///
    /// - Parameter value: The value.
    /// - Returns: The value with ``mark`` in the place of each secret value.
    public static func redact(_ value: Map) -> Map {
        SecretValueRedaction(scanning: [value]).redact(value)
    }
}

/// The redaction of the secret values of one call: the names to redact, and the fail-closed state.
struct SecretValueRedaction {
    /// The names of the keys whose given value becomes the mark: the input fields of a secret value, and each
    /// variable that a field of a secret value names in a document of the call.
    let keys: Set<String>

    /// True when a text of the call names a field of a secret value, but is neither a document that parses nor JSON
    /// text: then each text, number and Boolean becomes the mark.
    let failsClosed: Bool

    /// The mark as a GraphQL string literal.
    private static let markLiteral = Array("\"\(SecretArgumentPaths.mark)\"".utf8)

    /// Makes the redaction of a call from each text that its values hold.
    ///
    /// - Parameter values: The values of the call.
    init(scanning values: [Map]) {
        var keys = SecretArgumentPaths.inputFieldNames
        var failsClosed = false
        var texts = values.flatMap { value in Self.texts(of: value) }
        while let text = texts.popLast() {
            if let json = Self.json(text) {
                texts += Self.texts(of: json)
            } else if ModelSecretValueCheck.names(text) {
                if let document = try? parse(source: text) {
                    keys.formUnion(Self.variableNames(in: document))
                } else {
                    failsClosed = true
                }
            }
        }
        self.keys = keys
        self.failsClosed = failsClosed
    }

    /// Gives a value with the mark in the place of each secret value.
    ///
    /// - Parameter value: The value.
    /// - Returns: The redacted value.
    func redact(_ value: Map) -> Map {
        switch value {
        case .dictionary(let fields):
            var redacted = fields
            for (key, field) in fields {
                redacted[key] = redact(key: key, value: field)
            }
            return .dictionary(redacted)
        case .array(let items):
            return .array(items.map { item in redact(item) })
        case .string(let text):
            return .string(redact(text: text))
        case .bool, .number:
            return failsClosed ? .string(SecretArgumentPaths.mark) : value
        case .undefined, .null:
            return value
        }
    }

    /// Gives the value of a key of a JSON object, or of a variable: the mark when the key is one of ``keys`` and the
    /// value gives a value, else the redacted value.
    ///
    /// - Parameters:
    ///   - key: The key, or the name of the variable.
    ///   - value: The value.
    /// - Returns: The redacted value.
    func redact(key: String, value: Map) -> Map {
        keys.contains(key) && ModelSecretValueCheck.isGiven(value) ? .string(SecretArgumentPaths.mark) : redact(value)
    }

    /// Gives a text with the mark in the place of each secret value: in the values of JSON text, in the literals of
    /// a document, or the whole text when the redaction fails closed.
    ///
    /// - Parameter text: The text.
    /// - Returns: The redacted text.
    func redact(text: String) -> String {
        if failsClosed {
            return SecretArgumentPaths.mark
        }
        if let json = Self.json(text) {
            return Self.jsonText(redact(json)) ?? SecretArgumentPaths.mark
        }
        guard ModelSecretValueCheck.names(text) else {
            return text
        }
        guard let document = try? parse(source: text), let ranges = ranges(in: document) else {
            return SecretArgumentPaths.mark
        }
        return replacing(ranges, in: text)
    }

    /// The UTF-8 ranges of each secret literal of a document: each value of a field of a secret value that gives a
    /// value, and each default of a variable of ``keys`` that gives a value. A range in another range is left out.
    ///
    /// - Parameter document: The document.
    /// - Returns: The ranges, in the order of the text, or `nil` when the range of a literal is not known (then the
    ///   caller fails closed).
    private func ranges(in document: Document) -> [Range<Int>]? {
        let defaults = document.definitions.compactMap { definition in definition as? OperationDefinition }
            .flatMap(\.variableDefinitions)
            .filter { definition in keys.contains(definition.variable.name.value) }
            .compactMap(\.defaultValue)
        let values = (SecretFieldWalk.values(in: document) + defaults).filter(SecretFieldWalk.isGivenLiteral)
        let ranges = values.map { value in Self.range(of: value) }
        guard ranges.allSatisfy({ range in range != nil }) else {
            return nil
        }
        let sorted = ranges.compactMap { range in range }
            .sorted { first, second in first.lowerBound < second.lowerBound }
        return sorted.reduce(into: []) { outer, range in
            if let last = outer.last, last.upperBound >= range.upperBound {
                return
            }
            outer.append(range)
        }
    }

    /// The UTF-8 range of a value of a document: from the start of its first token to the end of the token that
    /// closes its first bracket or brace, or to the end of its first token for a value of one token. The parser of
    /// GraphQL 4.4.0 makes the location of a list before it reads the items, so the `end` of the location of a list
    /// is before its start: the range reads the tokens and not that `end`.
    ///
    /// - Parameter value: The value.
    /// - Returns: The range, or `nil` when the value has no location or its tokens do not close.
    private static func range(of value: any GraphQL.Value) -> Range<Int>? {
        guard let first = value.loc?.startToken else {
            return nil
        }
        var depth = 0
        var token: GraphQL.Token? = first
        while let current = token {
            switch current.kind {
            case .openingBracket, .openingBrace: depth += 1
            case .closingBracket, .closingBrace: depth -= 1
            default: break
            }
            if depth <= 0 {
                return first.start..<current.end
            }
            token = current.next
        }
        return nil
    }

    /// Replaces UTF-8 ranges of a text with the mark literal.
    ///
    /// - Parameters:
    ///   - ranges: The ranges, in the order of the text, with no overlap.
    ///   - text: The text.
    /// - Returns: The text with the mark literal in each range.
    private func replacing(_ ranges: [Range<Int>], in text: String) -> String {
        var bytes = Array(text.utf8)
        for range in ranges.reversed() {
            bytes.replaceSubrange(range, with: Self.markLiteral)
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The names of the variables that a field of a secret value of a document names, at any depth of its value.
    ///
    /// - Parameter document: The document.
    /// - Returns: The names.
    private static func variableNames(in document: Document) -> Set<String> {
        Set(SecretFieldWalk.values(in: document).flatMap { value in variableNames(of: value) })
    }

    /// The names of the variables of a value of a document, at any depth.
    ///
    /// - Parameter value: The value.
    /// - Returns: The names.
    private static func variableNames(of value: any GraphQL.Value) -> [String] {
        if let variable = value as? GraphQL.Variable {
            return [variable.name.value]
        }
        if let object = value as? ObjectValue {
            return object.fields.flatMap { field in variableNames(of: field.value) }
        }
        if let list = value as? ListValue {
            return list.values.flatMap { item in variableNames(of: item) }
        }
        return []
    }

    /// Each text of a value, at any depth.
    ///
    /// - Parameter value: The value.
    /// - Returns: The texts.
    private static func texts(of value: Map) -> [String] {
        switch value {
        case .string(let text): [text]
        case .array(let items): items.flatMap { item in texts(of: item) }
        case .dictionary(let fields): fields.values.flatMap { field in texts(of: field) }
        case .undefined, .null, .bool, .number: []
        }
    }

    /// The JSON object or list that a text holds, or `nil` for each other text.
    ///
    /// - Parameter text: The text.
    /// - Returns: The value.
    private static func json(_ text: String) -> Map? {
        guard let first = text.first(where: { character in !character.isWhitespace }), first == "{" || first == "["
        else {
            return nil
        }
        guard let value = try? JSONDecoder().decode(Map.self, from: Data(text.utf8)) else {
            return nil
        }
        switch value {
        case .dictionary, .array: return value
        case .undefined, .null, .bool, .number, .string: return nil
        }
    }

    /// The JSON text of a value.
    ///
    /// - Parameter value: The value.
    /// - Returns: The text, or `nil` when the value does not encode.
    private static func jsonText(_ value: Map) -> String? {
        (try? JSONEncoder().encode(value)).map { data in String(decoding: data, as: UTF8.self) }
    }
}
