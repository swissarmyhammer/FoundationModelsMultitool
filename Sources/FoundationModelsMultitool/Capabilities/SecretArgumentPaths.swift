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
// value is found by its name, in each spelling that the check reads
// (`header_secrets`, `HeaderSecret`), at each depth of an input object, a list,
// a variable value and a JSON object. A field whose value is null, an empty
// list or left out holds no value, and stays. The redaction hides the PLACE of
// each secret value: each other value becomes the text `mark`:
// - in a document: each literal value of such a field, in an argument of a
//   field or of a directive, in a fragment and in a default of a variable;
// - each variable that such a field names, in the variables and in the
//   default of the variable in the document;
// - in a JSON object, at each depth: the value of a key with the name of such
//   a field or of such a variable, and each text that holds a document or a
//   JSON object or list.
// - in a JSON text in a Markdown code fence, as Extras decodes a `variables`
//   text.
// The redaction fails closed: when a text names a field of a secret value and
// is neither JSON text nor an executable document that parses (for example a
// `runCode` snippet, a document that does not parse, or a document with a
// definition of a type), the redaction cannot find the place of the value. So
// that text becomes the mark, and so does each other text, number and Boolean
// of the value, because the redaction cannot know which variable such a text
// names. The same occurs when a document names a variable in a field of a
// secret value, and a text that looks like JSON is neither JSON nor a
// document.
//
// A rule of a host cannot read a text that the mark replaced. So the
// redaction says when it replaced a whole text (`SecretRedaction.hidesWholeText`
// and `InnerCall.hidesWholeText`), and a rule that needs the text must refuse
// the call.
//
// A call of a built-in verb of this package (a shell command, a file, a
// repository, the web) takes no secret value of this package. So the inner
// call check of a host gets its text as it is, also when the text names such a
// field: only a place that the redaction can find gets the mark.
//
// A limit: the redaction reads text, not code. A `runCode` snippet that builds
// the name of a field of a secret value (for example `"header" + "Secrets"`)
// does not name the field, so its code stays. The inner call check of a host
// (`InnerCall.argumentsJSON`) gets the arguments of each call of the snippet
// with each secret value removed: a host reads those.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL

/// One argument path of a GraphQL endpoint of this package that carries a secret value: an input field of the input
/// object of an argument of a mutation. Only a person on a device of the user gives a value at such a path. The
/// fields `add` and `update` of the composed group of the endpoint take the same input objects.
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

/// What the redaction of the arguments of a call gives (``SecretArgumentPaths/redaction(of:)``).
public struct SecretRedaction: Sendable, Equatable {
    /// The arguments, with ``SecretArgumentPaths/mark`` in the place of each secret value.
    public let value: Map

    /// True when the redaction could not find the place of a secret value, so the mark replaced a whole text of the
    /// arguments, and each text, number and Boolean that can hold a part of the value. A rule of a host cannot read
    /// what the mark replaced: a rule that needs the text must refuse the call (fail closed).
    public let hidesWholeText: Bool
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
    /// defaults of its variables and in its variables. The operation name stays, unless the redaction fails closed.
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
            operationName: arguments.operationName.map { name in redaction.redact(text: name) })
    }

    /// Removes each secret value of a JSON value at any depth, for example the raw arguments of a tool call: the
    /// arguments of the `graphql` tool with their variables as an object or as JSON text, the code of a `runCode`
    /// snippet, or the arguments of the `mcpServers` tool.
    ///
    /// - Parameter value: The value.
    /// - Returns: The value with ``mark`` in the place of each secret value.
    public static func redact(_ value: Map) -> Map {
        redaction(of: value).value
    }

    /// Removes each secret value of a JSON value as `redact(_:)` of a `Map` does, and says if the mark replaced a whole
    /// text. A host whose rules read the arguments of a call uses this function, and refuses a call whose text it
    /// needs and cannot read.
    ///
    /// - Parameter value: The value, for example the raw arguments of a tool call.
    /// - Returns: The redacted value, and whether the mark replaced a whole text.
    public static func redaction(of value: Map) -> SecretRedaction {
        let redaction = SecretValueRedaction(scanning: [value])
        return SecretRedaction(value: redaction.redact(value), hidesWholeText: redaction.hidesWholeText)
    }

    /// Removes each secret value of a JSON text: the arguments of a call inside a `runCode` snippet that the check
    /// of a host gets (`InnerCall.argumentsJSON`). A text with no secret value stays as it is.
    ///
    /// - Parameters:
    ///   - text: The JSON text.
    ///   - takesSecretValues: False for a call that takes no secret value of this package (a built-in verb). Then a
    ///     text whose place the redaction cannot find stays as it is, and only a place that it finds gets ``mark``.
    /// - Returns: The text with ``mark`` in the place of each secret value, and whether the mark replaced a whole
    ///   text.
    static func redaction(ofJSONText text: String, takesSecretValues: Bool) -> (text: String, hidesWholeText: Bool) {
        let redaction = SecretValueRedaction(scanning: [.string(text)], hidesUnreadTexts: takesSecretValues)
        return (redaction.redact(text: text), redaction.hidesWholeText)
    }
}

/// The redaction of the secret values of one call: the names to redact, and the fail-closed state.
struct SecretValueRedaction {
    /// The names of the keys whose given value becomes the mark: the input fields of a secret value, and each
    /// variable that a field of a secret value names in a document of the call.
    let keys: Set<String>

    /// True when the redaction cannot read a text of the call that can hold a secret value: then each text, number
    /// and Boolean becomes the mark. That is a text that names a field of a secret value and is neither JSON text
    /// nor an executable document that parses, or a text that looks like JSON or a document but is neither, while a
    /// document names a variable in a field of a secret value.
    let failsClosed: Bool

    /// True when a text whose place the redaction cannot find becomes the mark. It is false only for a call that
    /// takes no secret value of this package.
    private let hidesUnreadTexts: Bool

    /// Each text of the call, at any depth, also each text of a JSON text.
    private let scannedTexts: [String]

    /// True when the mark replaces a whole text of the call: the redaction fails closed, or it cannot find the place
    /// of a secret value in a text.
    var hidesWholeText: Bool {
        failsClosed
            || scannedTexts.contains { text in
                text != SecretArgumentPaths.mark && redact(text: text) == SecretArgumentPaths.mark
            }
    }

    /// The mark as a GraphQL string literal.
    private static let markLiteral = Array("\"\(SecretArgumentPaths.mark)\"".utf8)

    /// The text that starts and ends a Markdown code fence, which Extras takes off a `variables` text.
    private static let fence = "```"

    /// The first characters of a text that can be JSON or a document: an object, a list or a code fence.
    private static let containerStarts: Set<Character> = ["{", "[", "`"]

    /// Makes the redaction of a call from each text that its values hold.
    ///
    /// - Parameters:
    ///   - values: The values of the call.
    ///   - hidesUnreadTexts: True when a text whose place the redaction cannot find becomes the mark. The default is
    ///     true.
    init(scanning values: [Map], hidesUnreadTexts: Bool = true) {
        var keys = SecretArgumentPaths.inputFieldNames
        var failsClosed = false
        var unread = false
        var scanned: [String] = []
        var texts = values.flatMap { value in Self.texts(of: value) }
        while let text = texts.popLast() {
            scanned.append(text)
            if let json = Self.json(text) {
                texts += Self.texts(of: json)
            } else if let document = Self.executableDocument(text) {
                keys.formUnion(
                    SecretFieldWalk.values(in: document).flatMap { value in SecretFieldWalk.variableNames(of: value) })
            } else {
                failsClosed = failsClosed || ModelSecretValueCheck.names(text)
                unread = unread || Self.looksLikeAContainer(text)
            }
        }
        self.keys = keys
        self.hidesUnreadTexts = hidesUnreadTexts
        scannedTexts = scanned
        self.failsClosed = hidesUnreadTexts && (failsClosed || (unread && keys != SecretArgumentPaths.inputFieldNames))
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

    /// Gives the value of a key of a JSON object, or of a variable: the mark when the key is one of ``keys``, or a
    /// spelling of a field of a secret value, and the value gives a value; else the redacted value.
    ///
    /// - Parameters:
    ///   - key: The key, or the name of the variable.
    ///   - value: The value.
    /// - Returns: The redacted value.
    func redact(key: String, value: Map) -> Map {
        let isSecret = keys.contains(key) || ModelSecretValueCheck.isSecretFieldName(key)
        return isSecret && ModelSecretValueCheck.isGiven(value) ? .string(SecretArgumentPaths.mark) : redact(value)
    }

    /// Gives a text with the mark in the place of each secret value: in the values of JSON text, in the literals of
    /// a document, or the whole text when the redaction fails closed or cannot find the place (then, for a call that
    /// takes no secret value, the text stays). JSON text with no secret value stays as it is.
    ///
    /// - Parameter text: The text.
    /// - Returns: The redacted text.
    func redact(text: String) -> String {
        if failsClosed {
            return SecretArgumentPaths.mark
        }
        if let json = Self.json(text) {
            let redacted = redact(json)
            return redacted == json ? text : Self.jsonText(redacted)
        }
        guard ModelSecretValueCheck.names(text) else {
            return text
        }
        guard let document = Self.executableDocument(text), let ranges = ranges(in: document) else {
            return hidesUnreadTexts ? SecretArgumentPaths.mark : text
        }
        return Self.replacing(ranges, in: text)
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
        var ranges: [Range<Int>] = []
        for value in (SecretFieldWalk.values(in: document) + defaults) where SecretFieldWalk.isGivenLiteral(value) {
            guard let range = Self.range(of: value) else {
                return nil
            }
            ranges.append(range)
        }
        return Self.outermost(ranges)
    }

    /// The ranges that are in no other range, in the order of the text. The ranges of the values of a document do
    /// not overlap: two ranges are apart, or one is in the other.
    ///
    /// - Parameter ranges: The ranges.
    /// - Returns: The outer ranges.
    private static func outermost(_ ranges: [Range<Int>]) -> [Range<Int>] {
        ranges.sorted { first, second in first.lowerBound < second.lowerBound }
            .reduce(into: []) { outer, range in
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
    private static func replacing(_ ranges: [Range<Int>], in text: String) -> String {
        var bytes = Array(text.utf8)
        for range in ranges.reversed() {
            bytes.replaceSubrange(range, with: markLiteral)
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The executable document that a text holds: a document that parses and has only operations and fragments, as
    /// the engine runs it. A document with a definition of a type cannot run, and the walk does not read it.
    ///
    /// - Parameter text: The text.
    /// - Returns: The document, or `nil`.
    private static func executableDocument(_ text: String) -> Document? {
        guard let document = try? parse(source: text), SecretFieldWalk.isExecutable(document) else {
            return nil
        }
        return document
    }

    /// Each text of a value, at any depth.
    ///
    /// - Parameter value: The value.
    /// - Returns: The texts.
    private static func texts(of value: Map) -> [String] {
        ModelSecretValueCheck.nestedValues(of: value).compactMap { nested in
            if case .string(let text) = nested {
                return text
            }
            return nil
        }
    }

    /// Tells if a text starts as JSON text or a fenced text does: with `{`, `[` or a code fence.
    ///
    /// - Parameter text: The text.
    /// - Returns: True when it starts so.
    private static func looksLikeAContainer(_ text: String) -> Bool {
        text.first { character in !character.isWhitespace }.map(containerStarts.contains) ?? false
    }

    /// The JSON object or list that a text holds, or `nil` for each other text. A text in a Markdown code fence is
    /// decoded as Extras decodes a `variables` text (`GraphQLArguments`).
    ///
    /// - Parameter text: The text.
    /// - Returns: The value.
    private static func json(_ text: String) -> Map? {
        guard looksLikeAContainer(text) else {
            return nil
        }
        if let value = try? JSONDecoder().decode(Map.self, from: Data(text.utf8)), value.isContainer {
            return value
        }
        return fencedVariables(text)
    }

    /// The variables that Extras decodes from a text in a Markdown code fence, or `nil` when the text is not in a
    /// fence or does not hold a JSON object.
    ///
    /// - Parameter text: The text.
    /// - Returns: The variables as a JSON object.
    private static func fencedVariables(_ text: String) -> Map? {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(fence),
            let content = try? GeneratedContent(json: jsonText(["query": "", "variables": .string(text)])),
            let arguments = try? GraphQLArguments(content), arguments.variablesError == nil,
            let variables = try? Map(arguments.variables)
        else {
            return nil
        }
        return variables
    }

    /// The JSON text of a value.
    ///
    /// - Parameter value: The value.
    /// - Returns: The text, or the mark when the value does not encode.
    private static func jsonText(_ value: Map) -> String {
        (try? JSONEncoder().encode(value)).map { data in String(decoding: data, as: UTF8.self) }
            ?? SecretArgumentPaths.mark
    }
}

extension Map {
    /// True for a JSON object or a JSON list.
    fileprivate var isContainer: Bool {
        switch self {
        case .dictionary, .array: true
        case .undefined, .null, .bool, .number, .string: false
        }
    }
}
