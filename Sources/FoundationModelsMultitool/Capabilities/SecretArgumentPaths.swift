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
// variable value and a JSON object. A key or a parsed field names it in each
// spelling that the check reads: another case, other separators, the other
// number and one wrong letter (`header_secrets`, `HeaderSecret`,
// `headerSecrts`). A field
// whose value is null, an empty list or left out holds no value, and stays. The
// redaction hides the PLACE of each secret value: each other value becomes the
// text `mark`:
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
// document. It occurs too for a JSON text that is too deep to read, or that
// gives one key of an object two times (`JSONTextCheck`): a decoder keeps one
// of the two values, and the text holds both. And it occurs for a text with a
// zero byte, which a decoder reads as UTF-16 or UTF-32
// (`ModelSecretValueCheck.names`).
//
// A rule of a host cannot read what the mark replaced. A mark at secret
// settings under a key with the exact name of a field of a secret value hides
// only a secret value. Each other mark can hide a text that runs: a whole text,
// a literal in a text that is also read in another way (a shell command can be a
// GraphQL document), a value that a variable name of some text selects, or a
// value of another form. So the redaction says when it made such a mark
// (`SecretRedaction.hidesText`), and a rule that needs the text must refuse the
// call.
//
// A text that cannot be read names a field of a secret value as the doors read
// it (`ModelSecretValueCheck.names`): in any spelling, as one name or as two
// words, at any place of the text (`["header_secrets"]:`,
// `Object.fromEntries([["header_secrets", ...]])`), also with escapes and as
// joined string literals (`SecretNameReadings`). So each text that a door
// refuses for its name is hidden. One thing is not read: a bare shell variable
// reference of the whole name in another spelling than the exact one
// (`echo $ENV_SECRET`), after which comes only the end of the text or of the
// line, a `;`, another reference, or an operator of the shell, with no sign of
// a value, a member or an index after it (`bareShellReference`).
//
// A secret value can also be an argument with the name of such a field, with no
// input object (`addMCPServer(headerSecrets: ...)`). No schema has such an
// argument, so the engine refuses the call, but the caller wrote the value: the
// redaction removes it too.
//
// A limit: the redaction reads text, it does not run code. A `runCode` snippet
// that makes the name of a field of a secret value when it runs (a join of a
// list, `String.fromCharCode`, a part of the name in a variable) does not name
// the field, so its code stays. A call inside a snippet that gives a secret
// value is refused before a check of the host gets it
// (`ModelSecretValueCheck+HostChecks.swift`).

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

    /// True when the mark replaced something else than the secret settings under a key with the exact name of a
    /// field of a secret value (``SecretArgumentPaths/inputFieldNames``): a whole text whose secret value the
    /// redaction could not find, a part of a text, a value that a variable name selects, the value of a key with
    /// another spelling, or a value that does not have the form of the settings (one `{name, value}` object, or a list
    /// of them). A rule of a host cannot read what the mark replaced: a rule that needs it must refuse the call (fail
    /// closed).
    public let hidesText: Bool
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
        guard arguments.variables.values.allSatisfy(SecretValueRedaction.isReadable) else {
            return GraphQLArguments(query: mark)
        }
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

    /// Removes each secret value of a JSON value as `redact(_:)` of a `Map` does, and says if the mark hides a text.
    /// A host whose rules read the arguments of a call uses this function, and refuses a call whose text it needs and
    /// cannot read.
    ///
    /// - Parameter value: The value, for example the raw arguments of a tool call, as an object or as JSON text.
    /// - Returns: The redacted value, and whether the mark hides a text (``SecretRedaction/hidesText``).
    public static func redaction(of value: Map) -> SecretRedaction {
        guard SecretValueRedaction.isReadable(value) else {
            return SecretRedaction(value: .string(mark), hidesText: true)
        }
        let redaction = SecretValueRedaction(scanning: [value])
        return SecretRedaction(value: redaction.redact(value), hidesText: redaction.hidesText(of: value))
    }

    /// Removes each secret value of a JSON text, as ``redaction(of:)`` does: the arguments of a field that the check
    /// of a host gets (`GraphQLFieldWork.argumentsJSON`). A text with no secret value stays as it is.
    ///
    /// A check always gets a JSON object: when the redaction hides the whole text, the result is
    /// ``hiddenArgumentsJSON``.
    ///
    /// - Parameter text: The JSON text.
    /// - Returns: The text with ``mark`` in the place of each secret value, and whether it has a new mark.
    static func redaction(ofJSONText text: String) -> (text: String, hidesText: Bool) {
        let redacted = SecretValueRedaction(scanning: [.string(text)]).redact(text: text)
        return (redacted == mark ? hiddenArgumentsJSON : redacted, redacted != text)
    }

    /// The arguments that a check gets when the redaction hides all of them: a JSON object, as a check expects, with
    /// one key whose value is ``mark``. It keeps no key of the arguments, because a key can hold a text too.
    private static let hiddenArgumentsJSON = SecretValueRedaction.jsonText(.dictionary(["arguments": .string(mark)]))
}

/// The redaction of the secret values of one call: the names to redact, and the fail-closed state.
struct SecretValueRedaction {
    /// The names of the keys whose given value becomes the mark: the input fields of a secret value, and each
    /// variable that a field of a secret value names in a document of the call.
    let keys: Set<String>

    /// True when the redaction cannot read a text of the call that can hold a secret value: then each text, number
    /// and Boolean becomes the mark. That is a text that names a field of a secret value and is neither JSON text
    /// nor an executable document that parses; a text that looks like JSON or a document but is neither, or a
    /// `variables` value that is no JSON object, while a document names a variable in a place of a secret value; or a
    /// JSON text that is too deep to read or that gives one key of an object two times (``JSONTextCheck``). A document
    /// over a limit (``GraphQLDocumentLimits``) is not parsed, so it is a text that cannot be read. A text with a zero
    /// byte that is no document counts as one that names such a field (``ModelSecretValueCheck/names(_:)``).
    let failsClosed: Bool

    /// The mark as a GraphQL string literal.
    private static let markLiteral = Array("\"\(SecretArgumentPaths.mark)\"".utf8)

    /// The text that starts and ends a Markdown code fence, which Extras takes off a `variables` text.
    private static let fence = "```"

    /// The key of the values of the variables in the arguments of a GraphQL tool.
    private static let variablesKey = "variables"

    /// The first characters of a text that can be JSON or a document: an object, a list or a code fence.
    private static let containerStarts: Set<Unicode.Scalar> = ["{", "[", "`"]

    /// The characters that a reader of JSON text skips before it: the white space that Extras trims off a
    /// `variables` text (with the zero width space), and the byte order mark that the decoder of Foundation skips.
    private static let skippedBeforeJSON = CharacterSet.whitespacesAndNewlines.union(
        CharacterSet(charactersIn: "\u{FEFF}\u{200B}"))

    /// Makes the redaction of a call from each text that its values hold.
    ///
    /// - Parameter values: The values of the call.
    init(scanning values: [Map]) {
        var keys = SecretArgumentPaths.inputFieldNames
        var failsClosed = false
        var unread = false
        var namesVariable = false
        // Each value with the count of the containers around it, also through the texts that hold JSON: the
        // redaction calls itself for each of them.
        var pending = values.map { value in (value: value, outer: 0) }
        while let (value, outer) = pending.popLast() {
            switch value {
            case .dictionary, .array:
                guard outer < GraphQLDocumentLimits.mostJSONDepth else {
                    failsClosed = true
                    continue
                }
                unread = unread || Self.holdsUnreadVariables(value)
                let items = value.dictionary.map { fields in Array(fields.values) } ?? value.array ?? []
                pending += items.map { item in (value: item, outer: outer + 1) }
            case .string(let text):
                if let json = Self.json(text) {
                    pending.append((value: json, outer: outer))
                } else if let document = ModelSecretValueCheck.executableDocument(text) {
                    let variables = Self.secretValues(in: document)
                        .flatMap { value in SecretFieldWalk.variableNames(of: value) }
                    keys.formUnion(variables)
                    namesVariable = namesVariable || !variables.isEmpty
                } else {
                    // A JSON text that is too deep, or with a duplicate key, is not read, and its keys can be escaped.
                    let isNotRead = Self.looksLikeAContainer(text) && JSONTextCheck.refusal(ofJSONText: text) != nil
                    failsClosed = failsClosed || isNotRead || Self.names(text)
                    unread = unread || Self.looksLikeAContainer(text)
                }
            case .undefined, .null, .bool, .number:
                break
            }
        }
        self.keys = keys
        self.failsClosed = failsClosed || (unread && namesVariable)
    }

    /// Tells if a value is an object whose `variables` are no JSON object: a list, a number, a Boolean, or a text that
    /// is not blank and holds no JSON object. The variable of a document cannot be found in such a value.
    ///
    /// - Parameter value: The value.
    /// - Returns: True when it is.
    private static func holdsUnreadVariables(_ value: Map) -> Bool {
        switch value.dictionary?[variablesKey] {
        case nil, .undefined?, .null?, .dictionary?:
            false
        case .string(let text)?:
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && json(text)?.dictionary == nil
        case .bool?, .number?, .array?:
            true
        }
    }

    /// Tells if the redaction of the arguments of a call puts the mark in the place of something else than the secret
    /// settings under a key with the exact name of a field of a secret value. The arguments can be one JSON text: its
    /// keys are then the keys of the arguments.
    ///
    /// - Parameter arguments: The arguments.
    /// - Returns: True when a mark can hide a text that a rule needs.
    func hidesText(of arguments: Map) -> Bool {
        if failsClosed {
            return true
        }
        if case .string(let text) = arguments, let json = Self.json(text) {
            return marksMoreThanSecretKeys(in: json)
        }
        return marksMoreThanSecretKeys(in: arguments)
    }

    /// Tells if the redaction of a value changes something else than the secret settings under a key with the exact
    /// name of a field of a secret value: a text, the value of another key, or a value of another form.
    ///
    /// - Parameter value: The value.
    /// - Returns: True when it does.
    private func marksMoreThanSecretKeys(in value: Map) -> Bool {
        switch value {
        case .dictionary(let fields):
            fields.contains { name, field in
                marks(key: name, value: field)
                    ? !Self.isSecretPlace(key: name, value: field) : marksMoreThanSecretKeys(in: field)
            }
        case .array(let items):
            items.contains { item in marksMoreThanSecretKeys(in: item) }
        case .string(let text):
            redact(text: text) != text
        case .undefined, .null, .bool, .number:
            false
        }
    }

    /// Tells if a key and its value are the place of secret settings: the key has the exact name of a field of a
    /// secret value, and the value is one setting or a list of settings. A rule needs no such value.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - value: The value.
    /// - Returns: True when they are.
    private static func isSecretPlace(key: String, value: Map) -> Bool {
        guard SecretArgumentPaths.inputFieldNames.contains(key) else {
            return false
        }
        if case .array(let items) = value {
            return items.allSatisfy(isSetting)
        }
        return isSetting(value)
    }

    /// The keys of one setting, as the input type `MCPServerSettingInput` has them.
    private static let settingKeys: Set<String> = ["name", "value"]

    /// Tells if a value is one setting: an object whose keys are keys of a setting and whose values are texts.
    ///
    /// - Parameter value: The value.
    /// - Returns: True when it is.
    private static func isSetting(_ value: Map) -> Bool {
        guard case .dictionary(let fields) = value else {
            return false
        }
        return fields.allSatisfy { name, field in settingKeys.contains(name) && field.string != nil }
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
        marks(key: key, value: value) ? .string(SecretArgumentPaths.mark) : redact(value)
    }

    /// Tells if the value of a key becomes the mark.
    ///
    /// - Parameters:
    ///   - key: The key, or the name of the variable.
    ///   - value: The value.
    /// - Returns: True when it does.
    private func marks(key: String, value: Map) -> Bool {
        (keys.contains(key) || ModelSecretValueCheck.isSecretFieldName(key)) && ModelSecretValueCheck.isGiven(value)
    }

    /// Gives a text with the mark in the place of each secret value: in the values of JSON text, in the literals of
    /// a document, or the whole text when the redaction fails closed. JSON text with no secret value stays as it is.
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
        guard let document = ModelSecretValueCheck.executableDocument(text) else {
            return Self.names(text) ? SecretArgumentPaths.mark : text
        }
        guard let ranges = ranges(in: document) else {
            return SecretArgumentPaths.mark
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
        for value in (Self.secretValues(in: document) + defaults) where SecretFieldWalk.isGivenLiteral(value) {
            guard let range = Self.range(of: value) else {
                return nil
            }
            ranges.append(range)
        }
        return Self.outermost(ranges)
    }

    /// Each secret value of a document: the value of each field of a secret value, and of each argument with the
    /// name of such a field.
    ///
    /// - Parameter document: The document.
    /// - Returns: The values.
    private static func secretValues(in document: Document) -> [any GraphQL.Value] {
        SecretFieldWalk.values(in: document) + SecretFieldWalk.secretArgumentValues(in: document)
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

    /// A shell variable reference (`$name` or `${name}`), with the `:` or the `=` of a key after it, or not. The
    /// pattern is made at each use, because a `Regex` is not `Sendable`.
    private static var shellReference: Regex<(Substring, Substring, Substring?)> {
        /\$\{?([A-Za-z0-9_]+)\}?(["']*\s*[:=])?/
    }

    /// A bare shell variable reference (`$name` or `${name}`), which takes no value. After it, with one quote or not,
    /// comes only:
    /// - the end of the text, a `;`, or another reference;
    /// - an operator of the shell (`|`, `&`, `<`, `>`, `)`) after which no `=`, `:`, `.`, bracket, brace, backtick,
    ///   comment or assignment operator comes, so `||=`, `($name)["A"]` and `($name) %= x` are not bare;
    /// - the end of the line, when the next line does not start with an operator, a `.`, a `,`, a bracket, a brace or
    ///   a backtick.
    ///
    /// The pattern is made at each use, because a `Regex` is not `Sendable`.
    private static var bareShellReference: Regex<(Substring, Substring?, Substring?)> {
        #/
        \$ (?: \{ ([A-Za-z0-9_]+) \} | ([A-Za-z0-9_]+) )
        (?= ["']?
            (?: \s*$                                            # The end of the text.
              | \s+\$                                           # Another reference.
              | ;
              | \h* [|&<>)]+                                    # An operator of the shell.
                (?! [|&<>)]
                  | \s*[=:.\[\](){}`]
                  | \s*[?|&<>+\-*/%^]+=
                  | \s*/[*] )
              | \h* \R (?! \s*[=:.,\[\](){}`?|&<>+\-*/%^] )     # The end of the line.
            )
        )
        /#
    }

    /// Tells if a text that cannot be read names a field of a secret value: as the doors of this line read such a text
    /// (``ModelSecretValueCheck/names(_:)``), so each text that a door refuses for its name is hidden. One thing is
    /// not read: a bare reference (``bareShellReference``) of a whole name of such a field in another spelling than
    /// the exact one (`echo $ENV_SECRET`).
    ///
    /// The text is read two times: with each such bare reference taken out, so that each other `$` word stays as a
    /// part of a name (`$header.secrets = ...`); and with each reference that is no key and no exact name taken out
    /// (``shellReference``), so that the two words around it are one name (`header $x secrets`).
    ///
    /// - Parameter text: The text.
    /// - Returns: True when the text names such a field.
    private static func names(_ text: String) -> Bool {
        let withoutBareNames = text.replacing(bareShellReference) { match in
            let (written, braced, plain) = match.output
            let name = String(braced ?? plain ?? "")
            let isReference =
                ModelSecretValueCheck.isSecretFieldName(name) && !SecretArgumentPaths.inputFieldNames.contains(name)
            return isReference ? " " : String(written)
        }
        let withoutReferences = text.replacing(shellReference) { match in
            match.2 == nil && !SecretArgumentPaths.inputFieldNames.contains(String(match.1)) ? " " : String(match.0)
        }
        return [withoutBareNames, withoutReferences].contains(where: ModelSecretValueCheck.names)
    }

    /// Tells if the redaction can read a value: it is not deeper than ``GraphQLDocumentLimits/mostJSONDepth``.
    ///
    /// - Parameter value: The value.
    /// - Returns: True when it can.
    static func isReadable(_ value: Map) -> Bool {
        GraphQLDocumentLimits.isWithin(value, levels: GraphQLDocumentLimits.mostJSONDepth)
    }

    /// Tells if a text starts as JSON text or a fenced text does: with `{`, `[` or a code fence, after the
    /// characters that a reader skips (``skippedBeforeJSON``).
    ///
    /// - Parameter text: The text.
    /// - Returns: True when it starts so.
    static func looksLikeAContainer(_ text: String) -> Bool {
        text.unicodeScalars.first { scalar in !skippedBeforeJSON.contains(scalar) }.map(containerStarts.contains)
            ?? false
    }

    /// The JSON object or list that a text holds, or `nil` for each other text, also for a text that the redaction
    /// cannot read (``JSONTextCheck``), which is not parsed. A text in a Markdown code fence is decoded as Extras
    /// decodes a `variables` text (`GraphQLArguments`).
    ///
    /// - Parameter text: The text.
    /// - Returns: The value.
    private static func json(_ text: String) -> Map? {
        guard looksLikeAContainer(text), JSONTextCheck.refusal(ofJSONText: text) == nil else {
            return nil
        }
        if let value = try? Map.decodingJSON(Data(text.utf8)), value.isContainer {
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

    /// The JSON text of a value, in the form of the arguments of a call: the keys in order, and each `/` as it is, so
    /// that a rule of a host finds a path in it.
    ///
    /// - Parameter value: The value.
    /// - Returns: The text, or the mark when the value does not encode.
    static func jsonText(_ value: Map) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { data in String(decoding: data, as: UTF8.self) }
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
