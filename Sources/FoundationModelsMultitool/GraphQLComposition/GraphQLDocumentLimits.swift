// `GraphQLDocumentLimits` — the limits of a GraphQL document of a model or of
// a client, and the one parse of this package (card ^pv9dcj6).
//
// The parser of GraphQL 4.4.0 calls itself for each level of a document, and
// so do the name rewrite, the gate and the engine. A deep document overflows
// the stack, and that ends the process. Thus each door that takes a document
// checks its text BEFORE any parse, with a scan that does not call itself and
// does not use the parser, and refuses with the code `DOCUMENT_LIMIT`.
//
// Each parse of this package is in this file, so that a new parse takes the
// check (`GraphQLDocumentLimitDoorTests` reads the sources for this):
//
// - ``parse(_:)`` and ``rewrittenQuery(by:from:variables:operationName:)``
//   check first. Each text of a model or of a client goes through one of them.
// - ``parse(trusted:)`` does not check. It is for a text that this package
//   wrote from a checked document (the rewritten document and the package
//   documents), and for the SDL of a group of the host.
//
// Extras parses too, with no step of this package inside: in
// `GraphQLArguments.selectsSubscription`, `GraphQLRun.respond` and
// `GraphQLGate.check`. So the check runs before each call of them: at the
// `execute` and the `subscribe` of each endpoint, in the `graphql` tool, and
// in `ToolInvoker` for each tool that takes `GraphQLArguments`.
//
// A door that runs the engine also refuses a document in which a name selects
// no one definition (``GraphQLDefinitionNameCheck``): the validation of GraphQL
// 4.4.0 traps on equal operations. `ToolInvoker` refuses it for each tool that
// takes `GraphQLArguments`, also a tool of a host with no endpoint, which can
// run the engine itself.
//
// The scan also refuses a string that ends inside an escape: the lexer of
// GraphQL 4.4.0 reads the byte after a `\`, and the four bytes after `\u`,
// with no check of the end of the text, and traps.
//
// The scan also refuses a definition or an extension of the type system (card
// ^1g46jpr): GraphQL 4.4.0 gives each operation type of a `schema` definition
// the kind of an operation definition, and a rule of its validation then
// force-casts it, so the validation of `schema{query:A}` traps. No door runs
// such a definition, so the scan refuses each one, before any parse. It knows
// one by its keyword at the start of a definition and by the token after it:
// with another token, the parser stops with an error. So a text that is no
// document, for example the code `input.set(…)`, gets the answer of the check
// of a secret value.
//
// The scan also refuses a number that does not fit (card ^b3ak3h2): an integer
// that is not a 32-bit `Int` of GraphQL, and a float that is not finite. The
// reader of a value in Extras throws on such an integer, and the gate then gave
// no denial; a float that is not finite does not encode as JSON, and a check
// then got the arguments `{}`. The same holds for a number in the variables.
// `GraphQLGateVerdictCheck` refuses each other call that the gate cannot judge.
//
// A scan reads a text as the parser reads it: a bracket in a string, in a block
// string or in a comment does not count. A quoted string goes on past a raw
// line break, because the name rewrite of Extras repairs such a break before
// it parses. The scan of a text that is no document can count differently; the
// parser then stops with an error before it goes deeper than the scan counted.
//
// The check of a JSON text, which also refuses an object that gives one key two
// times, is `JSONTextCheck`; its depth scan is here. A document with one name
// two times needs no check: the redaction and the check of a secret value read
// each value of it, and the validation of the engine refuses it.
//
// Extras gets these limits later. Then this check goes, and each caller uses
// the check of Extras. Keep the limits in this one file.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL

/// The limits of a GraphQL document of a model or of a client, and the one parse of this package.
enum GraphQLDocumentLimits {
    /// The most tokens of one document, with each comment as one token.
    ///
    /// Source of the number: graphql-java, class `graphql.parser.ParserOptions`, the default
    /// `MAX_QUERY_TOKENS = 15_000`.
    ///
    /// Why comments count: the parser keeps a chain of a token for each one, and the release of the chain calls itself
    /// for each token. Measured by FoundationModelsACPAgent on Mac15,14 (Apple M3 Ultra), a task thread stack of
    /// 536,576 bytes, debug build: the release of 100,000 comments overflows the stack, and a document of 15,000 field
    /// tokens parses. The limit is under a sixth of the count that overflows. Measured for this package on the same
    /// path as ``mostSelectionDepth``: a call of 15,000 tokens (comments, fields or fragments) uses 37,184 bytes, the
    /// same as a call of 1,000.
    static let mostTokens = 15_000

    /// The deepest nesting of the selection sets of one document, also through its fragment spreads.
    ///
    /// What overflows first is the validation of the engine, not the parser: GraphQL 4.4.0 uses an operation node as a
    /// key of a dictionary (`getRecursivelyReferencedFragments`), and the `==` of its nodes calls itself for each
    /// level.
    ///
    /// Measured for this package on the Mac m3u1 (macOS 27.2, Swift 6.4.2), debug build, with the stack that one whole
    /// call uses (parse, name rewrite, validation, gate and execution): 10,400 bytes for each level of fields through
    /// the engine alone, 9,584 for each level of fragments through the composed endpoint, and 16,128 bytes before
    /// the first level. The smallest stack that a call runs on is the stack of a task thread, 536,576 bytes: it
    /// overflows at about 50 levels. At 30 levels a call uses 328,128 bytes, so 208,448 bytes (39 %) stay free for the
    /// frames of the caller. The introspection query of a client is 18 levels deep (`GraphQLDocumentLimitDoorTests`).
    ///
    /// The parser alone takes 140 levels and overflows at 166 (measured by FoundationModelsACPAgent on Mac15,14).
    static let mostSelectionDepth = 30

    /// The deepest nesting of one value: of the `[` and `{` of an argument, of a directive argument, of a variable
    /// default and of a variable type, and of the lists and objects of the value of a variable.
    ///
    /// On the same path and the same stack as ``mostSelectionDepth`` (measured for this package), a call with a value
    /// 10 levels deep, in the document or in its variables, uses at most 55,904 bytes.
    ///
    /// Measured by the security review of FoundationModelsExtras on the engine (GraphQL 4.4.0): a valid list 100 to
    /// 125 levels deep overflows the stack. The engine prints an invalid value in its error, and each level doubles
    /// the time: a document of 144 bytes with a value 22 levels deep takes 32 s. At 10 levels the time is some
    /// milliseconds, and the margin to the stack is 90 levels. The deepest value that a schema of this package takes
    /// is under half of the limit (`GraphQLDocumentLimitDoorTests`).
    static let mostValueDepth = 10

    /// The deepest nesting of JSON text that this package reads with code that calls itself for each level: the
    /// arguments of a call, and the redaction of a secret value. JSON of a call has no document limit, so the bound
    /// is the one measured bound of recursion here: ``mostSelectionDepth``, whose levels cost the most stack.
    static let mostJSONDepth = mostSelectionDepth

    /// The deepest nesting of the variables of a call: the object of the variables, then one value.
    private static let mostVariablesDepth = mostValueDepth + 1

    /// The key of the document in the arguments of a GraphQL tool.
    private static let queryKey = "query"

    /// The key of the values of the variables in the arguments of a GraphQL tool.
    private static let variablesKey = "variables"

    // MARK: - The check

    /// Checks the text of a document.
    ///
    /// - Parameter document: The text.
    /// - Returns: The refusal, or `nil` for a text in the limits with no definition of the type system and no number
    ///   that does not fit.
    static func refusal(ofDocument document: String) -> GraphQLDocumentRefusal? {
        var scan = DocumentTextScan(document)
        return scan.exceededLimit().map { limit in GraphQLDocumentRefusal(limit: limit) }
    }

    /// Checks a document and the values of its variables.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    /// - Returns: The refusal, or `nil` for a call in the limits.
    static func refusal(query: String, variables: [String: Map]) -> GraphQLDocumentRefusal? {
        if let refusal = refusal(ofDocument: query) {
            return refusal
        }
        guard variables.values.allSatisfy({ value in isWithin(value, levels: mostValueDepth) }) else {
            return GraphQLDocumentRefusal(limit: .valueDepth)
        }
        let fit = variables.values.allSatisfy(numbersFit(in:))
        return fit ? nil : GraphQLDocumentRefusal(limit: .numberOutOfRange)
    }

    /// Tells if each number of a value fits: it is finite, and an integer is a 32-bit `Int` of GraphQL. The value is
    /// in the value limit, so this calls itself only a few times.
    ///
    /// - Parameter value: The value.
    /// - Returns: True when each number fits.
    private static func numbersFit(in value: Map) -> Bool {
        switch value {
        case .number(let number):
            number.doubleValue.isFinite && (number.storageType != .int || Int32(exactly: number.intValue) != nil)
        case .array(let items):
            items.allSatisfy(numbersFit(in:))
        case .dictionary(let fields):
            fields.values.allSatisfy(numbersFit(in:))
        case .undefined, .null, .bool, .string:
            true
        }
    }

    /// Tells if the text of a number fits: a float (with a `.` or an exponent) must be finite, and an integer must be
    /// a 32-bit `Int` of GraphQL.
    ///
    /// - Parameter text: The text of the number.
    /// - Returns: True when it fits, and for a text with no digit, which is no number.
    static func numberFits(_ text: String) -> Bool {
        guard text.contains(where: \.isNumber) else {
            return true
        }
        guard text.contains(where: { character in ".eE".contains(character) }) else {
            return Int32(text) != nil
        }
        return Double(text)?.isFinite ?? false
    }

    /// Checks a call at a door that runs the engine: the limits, then a name that selects no one definition
    /// (``GraphQLDefinitionNameCheck``), then the value "" for an enum in the variables, on which the engine traps
    /// (``GraphQLEmptyEnumCheck``), then that the gate can judge the call (``GraphQLGateVerdictCheck``).
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation to run, or `nil`.
    ///   - rules: The name rules of the door.
    ///   - hostAsksTheGate: True at a door where a host asks the gate with the variables of the caller. The default is
    ///     false: the composed endpoint, which asks the gate with the values that its engine read.
    ///   - schema: Gives the schema of the door.
    /// - Returns: The refusal, or `nil` when the engine can run the call.
    static func refusal(
        query: String, variables: [String: Map], operationName: String?, rules: GraphQLNameRules,
        hostAsksTheGate: Bool = false, schema: () throws -> GraphQLSchema
    ) -> GraphQLDocumentRefusal? {
        if let refusal = refusal(query: query, variables: variables) {
            return refusal
        }
        guard !GraphQLDefinitionNameCheck.hasUnclearName(query: query) else {
            return GraphQLDocumentRefusal(limit: .unclearDefinitionName)
        }
        let givesEmptyEnum = GraphQLEmptyEnumCheck.givesEmptyEnumValue(
            query: query, variables: variables, operationName: operationName, rules: rules, schema: schema)
        guard !givesEmptyEnum else {
            return GraphQLDocumentRefusal(limit: .emptyEnumValue)
        }
        let limit = GraphQLGateVerdictCheck.refusal(
            query: query, variables: variables, operationName: operationName, rules: rules,
            hostAsksTheGate: hostAsksTheGate, schema: schema)
        return limit.map { limit in GraphQLDocumentRefusal(limit: limit) }
    }

    /// Checks a call of an endpoint, as ``refusal(query:variables:operationName:rules:hostAsksTheGate:schema:)``.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation to run, or `nil`.
    ///   - endpoint: The endpoint that runs the document.
    /// - Returns: The refusal, or `nil` when the engine can run the call.
    static func refusal(
        query: String, variables: [String: Map], operationName: String?, on endpoint: any GraphQLEndpoint
    ) -> GraphQLDocumentRefusal? {
        refusal(
            query: query, variables: variables, operationName: operationName, rules: endpoint.nameRules,
            hostAsksTheGate: true
        ) {
            try buildSchema(source: endpoint.schema)
        }
    }

    /// Checks the arguments of a GraphQL tool before their decode, which reads a JSON text of the variables: the
    /// document in `query`, and the value in `variables`, as an object or as JSON text, which goes through
    /// ``JSONTextCheck``.
    ///
    /// - Parameter arguments: The arguments.
    /// - Returns: The refusal, or `nil` for arguments in the limits with no duplicate key and no number that does not
    ///   fit in a variables text.
    static func refusal(ofArguments arguments: GeneratedContent) -> GraphQLDocumentRefusal? {
        guard case .structure(let properties, _) = arguments.kind else {
            return nil
        }
        if case .string(let query)? = properties[queryKey]?.kind, let refusal = refusal(ofDocument: query) {
            return refusal
        }
        guard let variables = properties[variablesKey] else {
            return nil
        }
        guard case .string(let text) = variables.kind else {
            return isWithin(variables, levels: mostVariablesDepth) ? nil : GraphQLDocumentRefusal(limit: .valueDepth)
        }
        guard !text.utf8.contains(0) else {
            return GraphQLDocumentRefusal(limit: .zeroByte)
        }
        if let refusal = JSONTextCheck.refusal(ofJSONText: text, levels: mostVariablesDepth) {
            switch refusal {
            case .overLimit: return GraphQLDocumentRefusal(limit: .valueDepth)
            case .duplicateKey: return GraphQLDocumentRefusal(limit: .duplicateKey)
            }
        }
        return JSONTextCheck.numbersFit(inJSONText: text) ? nil : GraphQLDocumentRefusal(limit: .numberOutOfRange)
    }

    /// Checks a call of a tool that takes a GraphQL document: a tool whose arguments are `GraphQLArguments`, for
    /// example the `graphql` tool and a `GraphQLTool` of Extras, also inside a decorator. A name that selects no one
    /// definition is refused for each such tool, with or without an endpoint (``GraphQLDefinitionNameCheck``).
    ///
    /// - Parameters:
    ///   - tool: The tool of the call.
    ///   - arguments: The arguments of the call.
    /// - Returns: The refusal, or `nil` for a tool that takes no document and for a call that the engine can run.
    static func refusal(ofCall tool: any Tool, arguments: GeneratedContent) -> GraphQLDocumentRefusal? {
        let levels = ModelSecretValueCheck.decoratorLevels(of: tool)
        guard levels.contains(where: { level in takesGraphQLArguments(level) }) else {
            return nil
        }
        if let refusal = refusal(ofArguments: arguments) {
            return refusal
        }
        guard let call = try? GraphQLArguments(arguments) else {
            return nil
        }
        guard !GraphQLDefinitionNameCheck.hasUnclearName(query: call.query) else {
            return GraphQLDocumentRefusal(limit: .unclearDefinitionName)
        }
        let endpoints = levels.flatMap { level in (level as? any GraphQLEndpointTool)?.graphQLEndpoints ?? [] }
        return endpoints.lazy.compactMap { endpoint in
            refusal(
                query: call.query, variables: call.variables, operationName: call.operationName, on: endpoint)
        }.first
    }

    /// Tells if the arguments of a tool are `GraphQLArguments`.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: True when they are.
    private static func takesGraphQLArguments<T: Tool>(_: T) -> Bool {
        T.Arguments.self == GraphQLArguments.self
    }

    // MARK: - The depth of a value

    /// Tells if the lists and objects of a value are at most `levels` deep. It does not call itself.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - levels: The most levels.
    /// - Returns: True when it is not deeper.
    static func isWithin(_ value: Map, levels: Int) -> Bool {
        isWithin(value, levels: levels) { value in
            switch value {
            case .array(let items): items
            case .dictionary(let fields): Array(fields.values)
            case .undefined, .null, .bool, .number, .string: nil
            }
        }
    }

    /// Tells if the arrays and structures of a content are at most `levels` deep. It does not call itself.
    ///
    /// - Parameters:
    ///   - content: The content.
    ///   - levels: The most levels.
    /// - Returns: True when it is not deeper.
    static func isWithin(_ content: GeneratedContent, levels: Int) -> Bool {
        isWithin(content, levels: levels) { content in
            switch content.kind {
            case .array(let items): items
            case .structure(let properties, _): Array(properties.values)
            default: nil
            }
        }
    }

    /// Tells if a tree is at most `levels` deep, with no call of itself.
    ///
    /// - Parameters:
    ///   - root: The root of the tree.
    ///   - levels: The most levels.
    ///   - children: Gives the items of a container, or `nil` for a value that is no container.
    /// - Returns: True when no container is deeper than `levels`.
    private static func isWithin<Value>(_ root: Value, levels: Int, children: (Value) -> [Value]?) -> Bool {
        var unread = [(value: root, outer: 0)]
        while let (value, outer) = unread.popLast() {
            guard let items = children(value) else {
                continue
            }
            guard outer < levels else {
                return false
            }
            unread += items.map { item in (value: item, outer: outer + 1) }
        }
        return true
    }

    /// Tells if the arrays and objects of a JSON text are at most `levels` deep. It reads the brackets outside the
    /// strings, and parses nothing.
    ///
    /// A text with a zero byte is never in the limit. JSON in UTF-8 has none, and the decoder of Foundation reads such
    /// a text as UTF-16 or UTF-32, where a quote of this scan can be half of another character.
    ///
    /// - Parameters:
    ///   - text: The text, which can have a Markdown code fence around it.
    ///   - levels: The most levels.
    /// - Returns: True when it is not deeper.
    static func isWithin(json text: String, levels: Int) -> Bool {
        var depth = 0
        var isInString = false
        var isEscaped = false
        for byte in text.utf8 {
            guard byte != 0 else {
                return false
            }
            if isInString {
                isInString = isEscaped || byte != UInt8(ascii: "\"")
                isEscaped = !isEscaped && byte == UInt8(ascii: "\\")
                continue
            }
            switch byte {
            case UInt8(ascii: "\""):
                isInString = true
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                depth += 1
                guard depth <= levels else {
                    return false
                }
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                depth = max(0, depth - 1)
            default:
                break
            }
        }
        return true
    }

    // MARK: - The parse

    /// Parses a document of a model or of a client, after the check of its text.
    ///
    /// - Parameter document: The text.
    /// - Returns: The document.
    /// - Throws: ``GraphQLDocumentRefusal`` for a text over a limit or with a definition of the type system, or the
    ///   error of the parser.
    static func parse(_ document: String) throws -> Document {
        if let refusal = refusal(ofDocument: document) {
            throw refusal
        }
        return try parse(trusted: document)
    }

    /// Parses a text with no check: a text that this package wrote from a checked document, or the SDL of a group of
    /// the host. Never a text that a model or a client wrote.
    ///
    /// - Parameter text: The text.
    /// - Returns: The document.
    /// - Throws: The error of the parser.
    static func parse(trusted text: String) throws -> Document {
        try GraphQL.parse(source: text)
    }

    /// Runs the name rewrite of Extras, which parses the document, after the check of the document and its variables.
    ///
    /// - Parameters:
    ///   - rewriter: The rewriter of the schema.
    ///   - query: The document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation to run, or `nil`.
    /// - Returns: The rewritten document.
    /// - Throws: ``GraphQLDocumentRefusal`` for a call over a limit, or the error of the rewrite.
    static func rewrittenQuery(
        by rewriter: DocumentRewriter, from query: String, variables: [String: Map], operationName: String?
    ) throws -> RewrittenDocument {
        if let refusal = refusal(query: query, variables: variables) {
            throw refusal
        }
        return try rewriter.rewrittenDocument(from: query, variables: variables, operationName: operationName)
    }
}

/// The refusal of a document, or of its variables, over a limit of ``GraphQLDocumentLimits``, of a document that the
/// parser or the engine cannot read without a trap (a cut-off escape, a definition of the type system), or of a
/// variables text with a duplicate key. Its text holds no part of the document.
struct GraphQLDocumentRefusal: CodedError, Equatable, CustomStringConvertible, LocalizedError {
    /// Why a document does not run: a limit that it is over, a text that the parser or the engine cannot read, or a
    /// duplicate key in its variables text.
    enum Limit: Equatable, Sendable {
        /// ``GraphQLDocumentLimits/mostTokens``.
        case tokens

        /// ``GraphQLDocumentLimits/mostSelectionDepth``.
        case selectionDepth

        /// ``GraphQLDocumentLimits/mostValueDepth``.
        case valueDepth

        /// A string ends inside an escape. The lexer of the parser traps on it.
        case cutOffEscape

        /// A definition or an extension of the type system. The validation of the engine traps on a `schema` one.
        case typeSystemDefinition

        /// A number that does not fit (``GraphQLDocumentLimits/numberFits(_:)``).
        case numberOutOfRange

        /// A value or an argument of a directive that is not valid, and that the validation of the engine does not
        /// report (``GraphQLLiteralCheck``).
        case uncheckedValue

        /// The gate cannot read the call, so no check can judge it (``GraphQLGateVerdictCheck``).
        case gateCannotCheck

        /// Two operations or two fragments have one name, or an operation with no name stands beside another one.
        /// The validation of the engine traps on equal operations (``GraphQLDefinitionNameCheck``).
        case unclearDefinitionName

        /// A call gives no value for a variable whose default an argument reads, and the gate reads no default.
        case defaultNotSent

        /// A number stands for a `Boolean` in the variables. The engine reads a truth value, and the gate the number.
        case numberForBoolean

        /// A number stands for an `ID`. The engine reads a text, and the gate the number.
        ///
        /// INTERIM: the form is valid GraphQL. It runs again when this package takes a gate of Extras that gives a
        /// rule the value that the engine reads.
        case numberForID

        /// One value stands where a list goes. The engine reads a list, and the gate one value.
        ///
        /// INTERIM: the form is valid GraphQL. It runs again when this package takes a gate of Extras that gives a
        /// rule the value that the engine reads.
        case singleValueForList

        /// A variable stands inside the literal of a custom scalar. The engine does not read it, and the gate does.
        case variableInScalarLiteral

        /// A variable gives "" for an enum. The engine traps on it (``GraphQLEmptyEnumCheck``).
        case emptyEnumValue

        /// An object in the JSON text of the variables gives one key two times.
        case duplicateKey

        /// The JSON text of the variables holds a zero byte.
        case zeroByte
    }

    /// The code of a document that is over a limit, or that the parser or the engine cannot read.
    /// FoundationModelsACPAgent uses the same code.
    static let limitCode = "DOCUMENT_LIMIT"

    /// The code of a call that the gate cannot judge: the code that the gate of a newer Extras gives.
    static let cannotCheckCode = "GATE_CANNOT_CHECK"

    /// Why the document does not run.
    let limit: Limit

    /// True for a document in each limit that the gate cannot judge. Each reader of this package can read it, so the
    /// check of a secret value still runs on it, and its refusal comes first.
    var isOfTheGate: Bool {
        switch limit {
        case .uncheckedValue, .gateCannotCheck, .unclearDefinitionName, .defaultNotSent, .numberForBoolean, .numberForID,
            .singleValueForList, .variableInScalarLiteral:
            true
        case .tokens, .selectionDepth, .valueDepth, .cutOffEscape, .typeSystemDefinition, .numberOutOfRange,
            .emptyEnumValue, .duplicateKey, .zeroByte:
            false
        }
    }

    /// The code: ``limitCode``, `INVALID_VARIABLES` for a value of a variable, the code of a duplicate key
    /// (``JSONTextRefusal/duplicateKey``), `GRAPHQL_VALIDATION_FAILED`, or ``cannotCheckCode``.
    var code: String {
        switch limit {
        case .tokens, .selectionDepth, .valueDepth, .cutOffEscape, .typeSystemDefinition, .zeroByte, .numberOutOfRange:
            Self.limitCode
        case .uncheckedValue, .unclearDefinitionName:
            GraphQLToolkitError.graphQLValidationFailed(detail: "").code
        case .gateCannotCheck, .defaultNotSent, .numberForBoolean, .numberForID, .singleValueForList,
            .variableInScalarLiteral:
            Self.cannotCheckCode
        case .emptyEnumValue:
            GraphQLToolkitError.invalidVariables(received: "").code
        case .duplicateKey:
            JSONTextRefusal.duplicateKey.code
        }
    }

    /// Why the document did not run.
    var message: String {
        let reason =
            switch limit {
            case .tokens:
                "it has more than \(GraphQLDocumentLimits.mostTokens) tokens, with its comments"
            case .selectionDepth:
                "its selection sets are more than \(GraphQLDocumentLimits.mostSelectionDepth) levels deep, also "
                    + "through its fragment spreads (a fragment that spreads itself has no deepest level)"
            case .valueDepth:
                "a value in it or in its variables is more than \(GraphQLDocumentLimits.mostValueDepth) levels deep"
            case .cutOffEscape:
                "a string in it ends inside an escape: after `\\` comes one character, and after `\\u` come four"
            case .typeSystemDefinition:
                "it has a definition or an extension of the type system, for example `schema` or `type`"
            case .emptyEnumValue:
                "a variable gives an empty string for a value of an enum"
            case .duplicateKey:
                "an object in the JSON text of its variables gives one key two times, or a bad key"
            case .zeroByte:
                "the JSON text of its variables holds a zero byte"
            case .numberOutOfRange:
                "a number in it or in its variables does not fit: an integer must be from \(Int32.min) to "
                    + "\(Int32.max), and a float must be finite"
            case .uncheckedValue:
                "a value in it does not have the type of its place, or a directive has an argument that it does not "
                    + "take"
            case .gateCannotCheck:
                "the rules cannot read its arguments, so no check can judge it"
            case .unclearDefinitionName:
                "two of its operations or two of its fragments have one name, or an operation with no name stands "
                    + "beside another one"
            case .defaultNotSent:
                "an argument reads the default of a variable that the call does not send, and the rules cannot see "
                    + "a default"
            case .numberForBoolean:
                "its variables give a number for a Boolean, and the rules cannot read it as a truth value"
            case .numberForID:
                "it gives a number for an ID, and the rules read an ID only as a string"
            case .singleValueForList:
                "it gives one value where a list goes, and the rules read a list only as a list"
            case .variableInScalarLiteral:
                "a variable stands inside a literal JSON value, where the engine does not read it"
            }
        return "The document did not run: \(reason)."
    }

    /// What the caller can do.
    var correction: String? {
        switch limit {
        case .tokens, .selectionDepth, .valueDepth:
            "Send a smaller document with less nesting, or send the work as more than one document."
        case .cutOffEscape:
            "Complete the escape and close the string, then send the document again."
        case .typeSystemDefinition:
            "Send only operations and fragments. To read the schema, send an introspection query."
        case .emptyEnumValue:
            "Send one of the values of the enum, null, or leave the variable out."
        case .duplicateKey:
            JSONTextRefusal.duplicateKey.correction
        case .zeroByte:
            "Remove the zero byte from the text of the variables, then send the call again."
        case .numberOutOfRange:
            "Send a smaller number, or send a large whole number as a string where the field takes one."
        case .uncheckedValue:
            "Remove each argument that a directive does not take, and give each value the type of its place."
        case .gateCannotCheck:
            "Give a value for each variable inside a list, and send only values that JSON can hold."
        case .unclearDefinitionName:
            "Give each operation and each fragment its own name, then send the document again."
        case .defaultNotSent:
            #"Send the value in variables, also when the variable has a default, for example {"path": "a.txt"}."#
        case .numberForBoolean:
            #"Write true or false in variables, for example {"recursive": true}, not {"recursive": 1}."#
        case .numberForID:
            #"Write each ID as a string in quotes: write "2024", not 2024. In variables, send {"id": "2024"}."#
        case .singleValueForList:
            #"Write a list in brackets, also for one item: write ["x"], not "x". In variables, send {"v": ["x"]}."#
        case .variableInScalarLiteral:
            "Send the whole JSON value as one variable, for example data: $data with variables "
                + #"{"data": {"dryRun": true}}, or write each value in the literal, for example data: {dryRun: true}."#
        }
    }

    /// The code, the message and the correction, as a snippet reads them.
    var description: String {
        "\(code): \(message) \(correction ?? "")"
    }

    /// The same text as ``description``.
    var errorDescription: String? { description }
}

/// One pass over the text of a document, that counts its tokens and its nesting. It does not call itself and does not
/// use the parser.
private struct DocumentTextScan {
    /// A token, as far as the limits read it.
    private enum Token: Equatable {
        case openingBrace, openingBracket, openingParenthesis
        case closingBrace, closingBracket, closingParenthesis
        case spread, equals, at, comment, string, other
        case name(String)
    }

    /// What an open bracket is.
    private enum Level {
        case selectionSet, value, parenthesis
    }

    /// The keyword before the name of a fragment definition.
    private static let fragmentKeyword = "fragment"

    /// The keyword of a type condition, which is never the name of a fragment.
    private static let typeConditionKeyword = "on"

    /// The keyword of a `schema` definition, after which the parser reads a directive or a `{`.
    private static let schemaKeyword = "schema"

    /// The keyword of a definition of a directive, after which the parser reads a `@`.
    private static let directiveKeyword = "directive"

    /// The keywords that start a definition or an extension of the type system, as the parser reads them
    /// (`parseDefinition`). A name with one of these words at another place is an ordinary name.
    private static let typeSystemKeywords: Set<String> = [
        schemaKeyword, directiveKeyword, "scalar", "type", "interface", "union", "enum", "input", "extend",
    ]

    /// The bytes that the parser skips: a space, a tab, a comma and the line breaks.
    private static let ignoredBytes = Set(" \t,\n\r".utf8)

    /// The byte order mark, which the parser skips too.
    private static let byteOrderMark = Array("\u{FEFF}".utf8)

    /// The bounds of a block string.
    private static let tripleQuote = Array("\"\"\"".utf8)

    /// The three bounds inside a block string.
    private static let escapedTripleQuote = Array("\\\"\"\"".utf8)

    /// The token of three dots.
    private static let dots = Array("...".utf8)

    /// The start of an escape of a code point.
    private static let unicodeEscape = Array("\\u".utf8)

    /// The count of the hexadecimal digits of such an escape.
    private static let unicodeDigits = 4

    /// The length of each other escape: the `\` and one byte.
    private static let shortEscapeLength = 2

    /// The token of each punctuator that the limits read.
    private static let punctuators: [UInt8: Token] = [
        UInt8(ascii: "{"): .openingBrace, UInt8(ascii: "}"): .closingBrace,
        UInt8(ascii: "["): .openingBracket, UInt8(ascii: "]"): .closingBracket,
        UInt8(ascii: "("): .openingParenthesis, UInt8(ascii: ")"): .closingParenthesis,
        UInt8(ascii: "="): .equals, UInt8(ascii: "@"): .at,
    ]

    /// The text, as UTF-8.
    private let bytes: [UInt8]

    /// The place of the next byte.
    private var index = 0

    /// The open brackets, the innermost last.
    private var open: [Level] = []

    /// The count of the open selection sets.
    private var selectionDepth = 0

    /// The count of the open lists and objects of values.
    private var valueDepth = 0

    /// The last token that is not a comment.
    private var previous = Token.other

    /// The name of the fragment definition whose selection set comes next.
    private var fragmentName: String?

    /// The spreads of each definition.
    private var fragments = FragmentGraph()

    /// True when a string ends inside an escape.
    private var hasCutOffEscape = false

    /// True when a number does not fit (``GraphQLDocumentLimits/numberFits(_:)``).
    private var hasNumberOutOfRange = false

    /// True at the start of a definition: at the start of the text, and after the selection set that ends a
    /// definition. A description keeps it.
    private var startsDefinition = true

    /// The keyword of ``typeSystemKeywords`` that started the definition, until the next token tells if the parser
    /// can read such a definition.
    private var typeSystemKeyword: String?

    /// Makes the scan of a text.
    ///
    /// - Parameter text: The text.
    init(_ text: String) {
        bytes = Array(text.utf8)
    }

    /// Reads the text, and stops at the first limit that it is over, at the first definition of the type system, or
    /// at the first number that does not fit.
    ///
    /// - Returns: The limit, or `nil` for a text in the limits with no such definition and no such number.
    mutating func exceededLimit() -> GraphQLDocumentRefusal.Limit? {
        var tokens = 0
        while let token = nextToken() {
            if hasCutOffEscape {
                return .cutOffEscape
            }
            if hasNumberOutOfRange {
                return .numberOutOfRange
            }
            tokens += 1
            if tokens > GraphQLDocumentLimits.mostTokens {
                return .tokens
            }
            guard token != .comment else {
                continue
            }
            if startsTypeSystemDefinition(token) {
                return .typeSystemDefinition
            }
            read(token)
            if selectionDepth > GraphQLDocumentLimits.mostSelectionDepth {
                return .selectionDepth
            }
            if valueDepth > GraphQLDocumentLimits.mostValueDepth {
                return .valueDepth
            }
            previous = token
        }
        return fragments.isWithin(GraphQLDocumentLimits.mostSelectionDepth) ? nil : .selectionDepth
    }

    /// Takes one token into the search for a definition of the type system.
    ///
    /// - Parameter token: The token, which is no comment.
    /// - Returns: True when it is the token after the keyword of such a definition, and the parser can go on.
    private mutating func startsTypeSystemDefinition(_ token: Token) -> Bool {
        if let keyword = typeSystemKeyword {
            typeSystemKeyword = nil
            if Self.canFollow(token, keyword) {
                return true
            }
        }
        if startsDefinition, token != .string {
            startsDefinition = false
            if case .name(let name) = token, Self.typeSystemKeywords.contains(name) {
                typeSystemKeyword = name
            }
        }
        return false
    }

    /// Tells if the parser can read a token after a keyword of the type system: a `{` or a `@` after `schema`, a `@`
    /// after `directive`, and a name after each other keyword.
    ///
    /// - Parameters:
    ///   - token: The token.
    ///   - keyword: The keyword before it.
    /// - Returns: True when it can.
    private static func canFollow(_ token: Token, _ keyword: String) -> Bool {
        switch (keyword, token) {
        case (schemaKeyword, .openingBrace), (schemaKeyword, .at), (directiveKeyword, .at):
            true
        case (schemaKeyword, _), (directiveKeyword, _):
            false
        case (_, .name):
            true
        default:
            false
        }
    }

    /// Takes one token into the nesting and into the fragments.
    ///
    /// - Parameter token: The token.
    private mutating func read(_ token: Token) {
        switch token {
        case .openingParenthesis:
            open.append(.parenthesis)
        case .openingBracket:
            openValue()
        case .openingBrace:
            openBrace()
        case .closingBrace, .closingBracket, .closingParenthesis:
            close()
        case .name(let name):
            read(name: name)
        case .spread, .equals, .at, .comment, .string, .other:
            break
        }
    }

    /// Opens a list or an object of a value.
    private mutating func openValue() {
        open.append(.value)
        valueDepth += 1
    }

    /// Opens a `{`: an object of a value inside parentheses, inside a value or after `=`, else a selection set. A
    /// selection set is never inside parentheses or inside a value.
    private mutating func openBrace() {
        let isInValue = open.last.map { level in level != .selectionSet } ?? false
        guard !isInValue, previous != .equals else {
            openValue()
            return
        }
        if open.isEmpty {
            fragments.startDefinition(named: fragmentName)
            fragmentName = nil
        }
        open.append(.selectionSet)
        selectionDepth += 1
        fragments.reach(depth: selectionDepth)
    }

    /// Closes the innermost bracket. A text that closes another bracket does not parse.
    private mutating func close() {
        switch open.popLast() {
        case .selectionSet:
            selectionDepth -= 1
            if open.isEmpty {
                fragments.endDefinition()
                startsDefinition = true
            }
        case .value:
            valueDepth -= 1
        case .parenthesis, nil:
            break
        }
    }

    /// Takes a name: the name of a fragment definition, or of a fragment spread.
    ///
    /// - Parameter name: The name.
    private mutating func read(name: String) {
        guard name != Self.typeConditionKeyword else {
            return
        }
        if open.isEmpty, previous == .name(Self.fragmentKeyword) {
            fragmentName = name
        }
        if previous == .spread {
            fragments.spread(name, atDepth: selectionDepth)
        }
    }

    // MARK: Tokens

    /// Reads the next token.
    ///
    /// - Returns: The token, or `nil` at the end of the text.
    private mutating func nextToken() -> Token? {
        skipIgnored()
        guard index < bytes.count else {
            return nil
        }
        let byte = bytes[index]
        if let punctuator = Self.punctuators[byte] {
            index += 1
            return punctuator
        }
        if byte == UInt8(ascii: "#") {
            skipComment()
            return .comment
        }
        if byte == UInt8(ascii: "\"") {
            skipString()
            return .string
        }
        if take(Self.dots) {
            return .spread
        }
        if Self.isNameStart(byte) {
            let start = index
            skip { next in Self.isNameStart(next) || Self.isDigit(next) }
            return .name(String(decoding: bytes[start..<index], as: UTF8.self))
        }
        if byte == UInt8(ascii: "-") || Self.isDigit(byte) {
            skipNumber()
            return .other
        }
        index += 1
        return .other
    }

    /// Moves past the bytes that are no token.
    private mutating func skipIgnored() {
        while index < bytes.count {
            if Self.ignoredBytes.contains(bytes[index]) {
                index += 1
            } else if !take(Self.byteOrderMark) {
                return
            }
        }
    }

    /// Moves past some bytes when they come next.
    ///
    /// - Parameter expected: The bytes.
    /// - Returns: True when they came next.
    private mutating func take(_ expected: [UInt8]) -> Bool {
        guard bytes[index...].starts(with: expected) else {
            return false
        }
        index += expected.count
        return true
    }

    /// Moves past each byte that matches.
    ///
    /// - Parameter matches: The test of a byte.
    private mutating func skip(while matches: (UInt8) -> Bool) {
        while index < bytes.count, matches(bytes[index]) {
            index += 1
        }
    }

    /// Moves past a comment. As in the lexer of the parser, it ends at a control character that is not a tab.
    private mutating func skipComment() {
        index += 1
        skip { byte in byte >= UInt8(ascii: " ") || byte == UInt8(ascii: "\t") }
    }

    /// Moves past a string or a block string. A quoted string goes on past a line break, as after the repair of the
    /// name rewrite of Extras.
    private mutating func skipString() {
        if take(Self.tripleQuote) {
            while index < bytes.count, !take(Self.tripleQuote) {
                if !take(Self.escapedTripleQuote) {
                    index += 1
                }
            }
            return
        }
        index += 1
        while index < bytes.count {
            let byte = bytes[index]
            guard byte != UInt8(ascii: "\\") else {
                skipEscape()
                continue
            }
            index += 1
            if byte == UInt8(ascii: "\"") {
                return
            }
        }
    }

    /// Moves past the `\` of an escape and the byte after it, and notes an escape that the text cuts off.
    private mutating func skipEscape() {
        let isUnicode = bytes[index...].starts(with: Self.unicodeEscape)
        let length = isUnicode ? Self.unicodeEscape.count + Self.unicodeDigits : Self.shortEscapeLength
        if index + length > bytes.count {
            hasCutOffEscape = true
        }
        index += Self.shortEscapeLength
    }

    /// Moves past a number: `-`, digits, a fraction and an exponent, and notes a number that does not fit. A name
    /// right after it is a token of its own.
    private mutating func skipNumber() {
        let start = index
        index += 1
        skip(while: Self.isDigit)
        if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
            index += 1
            skip(while: Self.isDigit)
        }
        if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
            index += 1
            if index < bytes.count, bytes[index] == UInt8(ascii: "+") || bytes[index] == UInt8(ascii: "-") {
                index += 1
            }
            skip(while: Self.isDigit)
        }
        if !GraphQLDocumentLimits.numberFits(String(decoding: bytes[start..<index], as: UTF8.self)) {
            hasNumberOutOfRange = true
        }
    }

    /// Tells if a byte can start a name: an ASCII letter or `_`.
    private static func isNameStart(_ byte: UInt8) -> Bool {
        let character = Character(UnicodeScalar(byte))
        return character == "_" || (character.isASCII && character.isLetter)
    }

    /// Tells if a byte is an ASCII digit.
    private static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }
}

/// The selection sets of the definitions of a document and their fragment spreads: the depth of the document through
/// its fragments, which the gate and the engine follow.
private struct FragmentGraph {
    /// One definition, or all the definitions of one fragment name.
    private struct Definition {
        /// The deepest selection set of its own text.
        var depth = 0

        /// Each spread: the name of the fragment, and the depth of the selection set that holds it.
        var spreads: [(fragment: String, depth: Int)] = []

        /// The depth with the fragments that it spreads.
        ///
        /// - Parameter depths: The depth of each fragment.
        /// - Returns: The depth.
        func depth(through depths: [String: Int]) -> Int {
            spreads.reduce(depth) { deepest, spread in
                max(deepest, spread.depth + (depths[spread.fragment] ?? 0))
            }
        }
    }

    /// The definitions of each fragment name.
    private var fragments: [String: Definition] = [:]

    /// The definitions with no fragment name: the operations.
    private var operations: [Definition] = []

    /// The definition that the scan is in, with its fragment name.
    private var current: (name: String?, definition: Definition)?

    /// Starts a definition.
    ///
    /// - Parameter name: The name of its fragment, or `nil` for an operation.
    mutating func startDefinition(named name: String?) {
        endDefinition()
        current = (name, name.flatMap { fragments.removeValue(forKey: $0) } ?? Definition())
    }

    /// Takes the depth of a selection set of the current definition.
    ///
    /// - Parameter depth: The depth of the selection set.
    mutating func reach(depth: Int) {
        guard let deepest = current?.definition.depth else {
            return
        }
        current?.definition.depth = max(deepest, depth)
    }

    /// Takes a spread of the current definition.
    ///
    /// - Parameters:
    ///   - fragment: The name of the fragment.
    ///   - depth: The depth of the selection set that holds the spread.
    mutating func spread(_ fragment: String, atDepth depth: Int) {
        current?.definition.spreads.append((fragment, depth))
    }

    /// Ends the current definition.
    mutating func endDefinition() {
        guard let (name, definition) = current else {
            return
        }
        if let name {
            fragments[name] = definition
        } else {
            operations.append(definition)
        }
        current = nil
    }

    /// Tells if each definition is at most `limit` deep through its fragments. A fragment that spreads itself, also
    /// through others, has no deepest level. It does not call itself.
    ///
    /// - Parameter limit: The most levels.
    /// - Returns: True when each definition is in the limit.
    mutating func isWithin(_ limit: Int) -> Bool {
        endDefinition()
        var depths: [String: Int] = [:]
        var entered: Set<String> = []
        for start in fragments.keys {
            var path = [start]
            while let name = path.last {
                guard depths[name] == nil, let definition = fragments[name] else {
                    path.removeLast()
                    continue
                }
                let unread = definition.spreads.map(\.fragment).filter { spread in
                    fragments[spread] != nil && depths[spread] == nil
                }
                if unread.isEmpty {
                    let depth = definition.depth(through: depths)
                    guard depth <= limit else {
                        return false
                    }
                    depths[name] = depth
                    path.removeLast()
                } else if entered.insert(name).inserted {
                    path += unread
                } else {
                    // The fragment is on the path to itself.
                    return false
                }
            }
        }
        return operations.allSatisfy { operation in operation.depth(through: depths) <= limit }
    }
}
