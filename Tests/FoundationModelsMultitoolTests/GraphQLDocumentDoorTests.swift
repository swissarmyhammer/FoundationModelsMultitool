// `GraphQLDocumentDoorTests` — the document of a model or of a client is admitted at each door of this package by
// `GraphQLDocumentDoor` of Extras (cards ^pv9dcj6, ^6f2mhfh and ^9e92ave).
//
// The parser, the validation and the engine of GraphQL 4.4.0 end the process on some documents: two operations or two
// fragments of one name, a fragment cycle, a selection set deeper than 30 levels or a value deeper than 10, a text
// that ends inside an escape, a definition of the type system, a `@oneOf` input with no key, and an empty text for an
// enum. Extras refuses each of them with a coded error, and this package has no check of its own: the six package
// endpoints run through `respond` and `subscribe` of Extras, the composed endpoint, the `graphql` tool and a
// `GraphQLTool` of the host call `GraphQLDocumentDoor.admit` or the door of `GraphQLTool.answer`.
//
// A door that does not admit does not fail a case: it ends the test process.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the limits of a GraphQL document at each door.
@Suite("GraphQLDocumentDoorTests", .ownsTemporaryDirectories)
struct GraphQLDocumentDoorTests {

    // MARK: - The limits

    /// The code of a document or a value that nests too deep.
    static let tooLargeCode = GraphQLDocumentRefusal.tooLargeCode

    /// The code of a document that the engine cannot validate or run.
    static let validationCode = GraphQLToolkitError.graphQLValidationFailed(detail: "").code

    /// The part of the correction that tells that a text ends inside an escape.
    static let cutOffEscapeText = "ends inside an escape"

    /// The part of the correction that tells that a variable gives an empty text to an enum.
    static let emptyEnumText = "empty text to the enum"

    /// The code of a variable value that the engine cannot read.
    static let invalidVariablesCode = GraphQLToolkitError.invalidVariables(received: "").code

    /// The deepest nesting of the selection sets of one document.
    static let mostSelectionDepth = 30

    /// The deepest nesting of one value.
    static let mostValueDepth = 10

    /// The name of the Extras tool of a case.
    private static let extrasToolName = "notesGraph"

    // MARK: - Documents

    /// A document whose selection sets are `depth` deep.
    static func selections(_ depth: Int) -> String {
        String(repeating: "{a", count: depth) + String(repeating: "}", count: depth)
    }

    /// A list value that is `depth` deep.
    static func list(_ depth: Int, of item: String = "1") -> String {
        String(repeating: "[", count: depth) + item + String(repeating: "]", count: depth)
    }

    /// An object value that is `depth` deep.
    static func object(_ depth: Int) -> String {
        String(repeating: "{b:", count: depth) + "1" + String(repeating: "}", count: depth)
    }

    /// A document whose selection sets are `depth` deep only through a chain of fragment spreads.
    static func fragmentChain(_ depth: Int) -> String {
        let fragments = (1..<depth).map { index in
            "fragment f\(index) on Query{\(index == depth - 1 ? "a" : "...f\(index + 1)")}"
        }
        return "{...f1} " + fragments.joined(separator: " ")
    }

    /// One shape of a document, with its limit.
    enum Shape: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case selectionSets
        case fragmentChain
        case listArgument
        case objectArgument
        case directiveArgument
        case variableDefault
        case variableType

        var testDescription: String { rawValue }

        /// The limit that the shape reaches.
        var limit: Int {
            switch self {
            case .selectionSets, .fragmentChain: GraphQLDocumentDoorTests.mostSelectionDepth
            case .listArgument, .objectArgument, .directiveArgument, .variableDefault, .variableType:
                GraphQLDocumentDoorTests.mostValueDepth
            }
        }

        /// The document of the shape with this size.
        func document(_ size: Int) -> String {
            typealias Tests = GraphQLDocumentDoorTests
            return switch self {
            case .selectionSets: Tests.selections(size)
            case .fragmentChain: Tests.fragmentChain(size)
            case .listArgument: "{a(b:\(Tests.list(size)))}"
            case .objectArgument: "{a(b:\(Tests.object(size)))}"
            case .directiveArgument: "{a @skip(if:\(Tests.list(size)))}"
            case .variableDefault: "query($v:Int=\(Tests.object(size))){a}"
            case .variableType: "query($v:\(Tests.list(size, of: "Int"))){a}"
            }
        }
    }

    // MARK: - Doors

    /// One door that takes a document and the values of its variables.
    enum Door: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case composedExecute, composedSubscribe
        case environmentExecute, environmentSubscribe
        case filesExecute, filesSubscribe
        case gitExecute, gitSubscribe
        case mcpServersExecute, mcpServersSubscribe
        case sessionsExecute, sessionsSubscribe
        case snapshotsExecute, snapshotsSubscribe
        case graphQLTool
        case snippetGraphQL
        case snippetExtrasTool
        case invokerExtrasTool

        var testDescription: String { rawValue }
    }

    /// A check of the host that allows each call.
    private static let allowEach: InnerCallCheck = { _ in .allow }

    /// The composed endpoint of the test groups.
    private static func composed() throws -> ComposedGraphQLEndpoint {
        let probe = CompositionProbe()
        return try ComposedGraphQLEndpoint(
            groups: [CompositionGroups.notes(probe: probe), CompositionGroups.tags(probe: probe)],
            gate: .rootRunWithNoHostRule)
    }

    /// A registry with the test groups and a check of the host.
    private static func registry() throws -> MultiTool.Registry {
        let probe = CompositionProbe()
        return MultiTool.Registry(
            surface: APISurface(entries: []), tools: [:],
            graphQLGroups: [try CompositionGroups.notes(probe: probe)],
            innerCallCheck: allowEach)
    }

    /// An Extras `GraphQLTool` over the composed endpoint.
    private static func extrasTool() throws -> GraphQLTool {
        GraphQLTool(name: extrasToolName, description: "The notes.", endpoint: try composed())
    }

    /// A value as JSON text.
    private static func json(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    /// Runs a snippet in a `runCode` tool, and gives its answer or its error text.
    private static func run(_ call: String, in registry: MultiTool.Registry) async throws -> String {
        try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(code: "try { return await \(call); } catch (error) { return String(error); }"))
    }

    /// Sends a document and its variables through a door.
    ///
    /// - Returns: The text of the answer.
    static func answer(of door: Door, to query: String, variables: [String: Map] = [:]) async throws -> String {
        let variablesJSON = try json(variables)
        let group: PackageGroup
        let subscribes: Bool
        switch door {
        case .composedExecute:
            return try await composed().execute(
                query: query, variables: variables, operationName: nil, viewer: nil)
        case .composedSubscribe:
            return try await first(
                of: composed().subscribe(query: query, variables: variables, operationName: nil, viewer: nil))
        case .graphQLTool:
            let tool = try #require(
                try registry().makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
            return try await tool.call(arguments: GraphQLArguments(query: query, variables: variables))
        case .snippetGraphQL:
            return try await run("tools.graphql(\(try json(query)), \(variablesJSON))", in: try registry())
        case .snippetExtrasTool:
            let extras = try MultiTool.Builder(mode: .open).addTool(try extrasTool()).withInnerCallCheck(allowEach)
                .buildRegistry()
            return try await run(
                "tools.\(extrasToolName)({query: \(try json(query)), variables: \(variablesJSON)})", in: extras)
        case .invokerExtrasTool:
            let content = try GeneratedContent(
                json: "{\"query\": \(try json(query)), \"variables\": \(variablesJSON)}")
            return "\(try await ToolInvoker.answer(try extrasTool(), content: content))"
        case .environmentExecute: (group, subscribes) = (.environment, false)
        case .environmentSubscribe: (group, subscribes) = (.environment, true)
        case .filesExecute: (group, subscribes) = (.files, false)
        case .filesSubscribe: (group, subscribes) = (.files, true)
        case .gitExecute: (group, subscribes) = (.git, false)
        case .gitSubscribe: (group, subscribes) = (.git, true)
        case .mcpServersExecute: (group, subscribes) = (.mcpServers, false)
        case .mcpServersSubscribe: (group, subscribes) = (.mcpServers, true)
        case .sessionsExecute: (group, subscribes) = (.sessions, false)
        case .sessionsSubscribe: (group, subscribes) = (.sessions, true)
        case .snapshotsExecute: (group, subscribes) = (.snapshots, false)
        case .snapshotsSubscribe: (group, subscribes) = (.snapshots, true)
        }
        let endpoint = group.endpoint().endpoint
        guard subscribes else {
            return try await endpoint.execute(query: query, variables: variables, operationName: nil, viewer: nil)
        }
        return try await first(
            of: endpoint.subscribe(query: query, variables: variables, operationName: nil, viewer: nil))
    }

    /// The first response of a stream, or an empty text for a stream with none.
    private static func first(of stream: AsyncThrowingStream<String, Error>) async throws -> String {
        var iterator = stream.makeAsyncIterator()
        return try await iterator.next() ?? ""
    }

    // MARK: - The crashes of the card

    @Test("a snippet that sends a document 1,000 levels deep gets DOCUMENT_TOO_LARGE, and the process lives")
    func theDeepDocumentOfASnippetIsRefused() async throws {
        let answer = try await Self.run(
            #"tools.graphql("{a".repeat(1000) + "}".repeat(1000))"#, in: try Self.registry())

        #expect(answer.contains(Self.tooLargeCode), "answer: \(answer.prefix(500))")
    }

    @Test("a short document with a value 22 levels deep, which the engine reads in 32 s, is refused")
    func theSlowNestedValueIsRefused() async throws {
        let document = "{ a(b: \(Self.list(22, of: "\"a value that is long enough to print on lines of its own\""))) }"

        let answer = try await Self.answer(of: .composedExecute, to: document)

        #expect(answer.contains(Self.tooLargeCode), "answer: \(answer.prefix(500))")
    }

    @Test("a list 125 levels deep, which overflows the stack, is refused", arguments: Door.allCases)
    func aDeepListIsRefused(_ door: Door) async throws {
        let answer = try await Self.answer(of: door, to: "{ a(b: \(Self.list(125))) }")

        #expect(answer.contains(Self.tooLargeCode), "answer: \(answer.prefix(500))")
    }

    // MARK: - Each limit at its edge, at each door

    @Test("a document one over a limit is refused", arguments: Door.allCases, Shape.allCases)
    func overTheLimitIsRefused(_ door: Door, _ shape: Shape) async throws {
        let answer = try await Self.answer(of: door, to: shape.document(shape.limit + 1))

        #expect(answer.contains(Self.tooLargeCode), "answer: \(answer.prefix(500))")
    }

    @Test("a document at a limit is not refused for it", arguments: Door.allCases, Shape.allCases)
    func atTheLimitPasses(_ door: Door, _ shape: Shape) async throws {
        let answer = try await Self.answer(of: door, to: shape.document(shape.limit))

        #expect(!answer.contains(Self.tooLargeCode), "answer: \(answer.prefix(500))")
    }

    /// A variable value that is `depth` deep.
    private static func value(_ depth: Int) -> Map {
        (0..<depth).reduce(Map.number(1)) { inner, level in
            level.isMultiple(of: 2) ? .array([inner]) : .dictionary(["b": inner])
        }
    }

    @Test("a variable value one level over the limit is refused", arguments: Door.allCases)
    func aDeepVariableIsRefused(_ door: Door) async throws {
        let answer = try await Self.answer(
            of: door, to: "query($v: Int) { a(b: $v) }", variables: ["v": Self.value(Self.mostValueDepth + 1)])

        // A tool door reads the variables before the document, and gives INVALID_VARIABLES.
        #expect(
            answer.contains(Self.tooLargeCode) || answer.contains(Self.invalidVariablesCode),
            "answer: \(answer.prefix(500))")
    }

    @Test("a variable value at the limit is not refused for it", arguments: Door.allCases)
    func aVariableAtTheLimitPasses(_ door: Door) async throws {
        let answer = try await Self.answer(
            of: door, to: "query($v: Int) { a(b: $v) }", variables: ["v": Self.value(Self.mostValueDepth)])

        #expect(!answer.contains(Self.tooLargeCode), "answer: \(answer.prefix(500))")
    }

    /// The arguments of a call whose `variables` is a JSON text with the value of `$v` this deep.
    private static func textVariables(_ depth: Int, fenced: Bool) throws -> GeneratedContent {
        let text = "{\"v\": \(list(depth))}"
        let variables = fenced ? "```json\n\(text)\n```" : text
        return try GeneratedContent(
            json: "{\"query\": \"query($v: Int) { a(b: $v) }\", \"variables\": \(try json(variables))}")
    }

    @Test("a variables JSON text is read with the same limit", arguments: [false, true])
    func aJSONTextOfVariablesHasTheLimit(fenced: Bool) async throws {
        let tool = try Self.extrasTool()

        let over = try await ToolInvoker.answer(
            tool, content: try Self.textVariables(Self.mostValueDepth + 1, fenced: fenced))
        let atLimit = try await ToolInvoker.answer(
            tool, content: try Self.textVariables(Self.mostValueDepth, fenced: fenced))

        #expect("\(over)".contains(Self.invalidVariablesCode), "answer: \(over)")
        #expect(!"\(atLimit)".contains(Self.invalidVariablesCode), "answer: \(atLimit)")
    }

    @Test("a variables JSON text 100,000 levels deep in a snippet is refused, and the process lives")
    func aDeepJSONTextInASnippetIsRefused() async throws {
        let answer = try await Self.run(
            #"tools.graphql({query: "{ a }", variables: "{\"v\":" + "[".repeat(100000) + "]".repeat(100000) + "}"})"#,
            in: try Self.registry())

        #expect(answer.contains(Self.invalidVariablesCode), "answer: \(answer.prefix(500))")
    }

    @Test(
        "a direct call of the graphql tool with a variables text that is very deep runs nothing",
        arguments: [mostValueDepth + 1, 100_000])
    func theDirectToolReadsADeepText(_ depth: Int) async throws {
        let tool = try #require(
            try Self.registry().makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)

        // The framework decodes the arguments before the tool runs, with the decoder of Extras.
        let arguments = try GraphQLArguments(try Self.textVariables(depth, fenced: false))
        let answer = try await tool.call(arguments: arguments)

        #expect(
            answer.contains(Self.tooLargeCode) || answer.contains(Self.invalidVariablesCode),
            "answer: \(answer.prefix(500))")
    }

    // MARK: - Strings and comments

    /// Brackets that nest deeper than each limit.
    private static let brackets = String(repeating: "{[(", count: 200)

    @Test(
        "a bracket in a string, a block string or a comment does not count",
        arguments: [
            "{ a(b: \"\(brackets)\") }",
            "{ a(b: \"\\\" \(brackets)\") }",
            "{ a(b: \"\"\"\n\" \\\"\"\" \(brackets)\n\"\"\") }",
            "# \(brackets)\n{ a }",
        ])
    func aBracketInATextDoesNotCount(_ document: String) async throws {
        let answer = try await Self.answer(of: .composedExecute, to: document)

        #expect(!answer.contains(Self.tooLargeCode), "answer: \(answer.prefix(500))")
    }

    @Test(
        "a string, a block string or a comment does not hide the nesting after it",
        arguments: [
            "{ a(b: \"\\\\\", c: \(list(11))) }",
            "{ a(b: \"\"\"\\\"\"\"\"\"\", c: \(list(11))) }",
            "# \"\n{ a(c: \(list(11))) }",
            "# \"\r{ a(c: \(list(11))) }",
            "{ a(b: \"#\", c: \(list(11))) }",
            "query Q($x: Int = 1) @d(a: \"}\") { a(c: \(list(11))) }",
        ])
    func aTextDoesNotHideNesting(_ document: String) async throws {
        let answer = try await Self.answer(of: .composedExecute, to: document)

        #expect(answer.contains(Self.tooLargeCode), "answer: \(answer.prefix(500))")
    }

    @Test(
        "a cycle of fragments is refused, because its selection sets have no deepest level",
        arguments: [
            "{ ...a } fragment a on Query { ...a }",
            "{ ...a } fragment a on Query { b { ...c } } fragment c on Query { ...a }",
            "{ a } fragment fragment on Query { b { ...fragment } }",
        ])
    func aFragmentCycleIsRefused(_ document: String) async throws {
        let answer = try await Self.answer(of: .composedExecute, to: document)

        #expect(answer.contains(Self.validationCode), "answer: \(answer.prefix(500))")
    }

    /// Twenty-four fragments, each of which spreads the next one three times: in the limits, and 3 to the power of 23
    /// steps for a walk that reads a fragment each time that it is spread. A walk of that kind does not end.
    private static func fanOut(on type: String, ending: String) -> String {
        let last = 24
        let fragments = (1..<last).map { index in
            "fragment f\(index) on \(type) { ...f\(index + 1) ...f\(index + 1) ...f\(index + 1) }"
        }
        return (fragments + ["fragment f\(last) on \(type) { \(ending) }"]).joined(separator: " ")
    }

    @Test("a feed whose fragments spread each other many times gets its answer")
    func theFeedWalkReadsEachFragmentOneTime() async throws {
        let document =
            "subscription { ...f1 } " + Self.fanOut(on: "Subscription", ending: "notesChanged { cursor }")

        let answer = try await Self.answer(of: .composedSubscribe, to: document)

        #expect(!answer.isEmpty && !answer.contains(Self.tooLargeCode), "answer: \(answer.prefix(500))")
    }

    @Test("a group whose fragments spread each other many times gets its answer")
    func theGroupWalksReadEachFragmentOneTime() async throws {
        let document = "{ notes { ...f1 } } " + Self.fanOut(on: "NotesQuery", ending: "__typename")
        let endpoint = try Self.composed().with(session: nil, gate: .rootRunWithNoHostRule)

        let answer = try await endpoint.execute(query: document, variables: [:], operationName: nil, viewer: nil)

        #expect(answer.contains("\"data\""), "answer: \(answer.prefix(500))")
    }

    @Test(
        "a document that ends inside an escape, on which the lexer traps, is refused at each door",
        arguments: Door.allCases,
        [#"{a(s:"\"#, #"{a(s:"\u"#, #"{a(s:"\u0"#, #"{a(s:"\u00"#, #"{a(s:"\u004"#])
    func aCutOffEscapeIsRefused(_ door: Door, _ document: String) async throws {
        let answer = try await Self.answer(of: door, to: document)

        #expect(answer.contains(Self.cutOffEscapeText), "answer: \(answer.prefix(500))")
    }

    @Test(
        "a whole escape is not refused",
        arguments: [#"{ a(s: "\u0041") }"#, #"{ a(s: "\\") }"#, #"{ a(s: "\""#])
    func aWholeEscapePasses(_ document: String) async throws {
        let answer = try await Self.answer(of: .composedExecute, to: document)

        #expect(!answer.contains(Self.cutOffEscapeText), "answer: \(answer.prefix(500))")
    }

    @Test(
        "a variable that gives \"\" for an enum, on which the engine traps, is refused at each door",
        arguments: Door.allCases)
    func anEmptyEnumVariableIsRefused(_ door: Door) async throws {
        let answer = try await Self.answer(
            of: door, to: "query($v: __TypeKind) { __typename @include(if: $v) }", variables: ["v": ""])

        #expect(answer.contains(Self.emptyEnumText), "answer: \(answer.prefix(500))")
    }

    /// A schema with an enum in each kind of input position.
    private static let colorSchema = """
        enum Color { RED GREEN }
        input Filter { color: Color colors: [Color!] inner: Filter name: String }
        type Query { find(color: Color, colors: [Color!], filter: Filter, name: String): String }
        """

    @Test(
        "\"\" for an enum as a literal or as a default gives an error of the engine, and the process lives",
        arguments: [
            #"{ find(color: "") }"#, #"{ find(filter: {color: ""}) }"#,
            #"query($v: Color = "") { find(color: $v) }"#, #"{ find(color: """""") }"#,
        ])
    func anEmptyEnumLiteralDoesNotTrap(_ query: String) async throws {
        let result = try await graphql(schema: try buildSchema(source: Self.colorSchema), request: query)

        #expect(!result.errors.isEmpty)
    }

    @Test("the refusal holds no part of the document")
    func theRefusalHoldsNoPartOfTheDocument() async throws {
        let answer = try await Self.answer(of: .composedExecute, to: "{ secretField(b: \(Self.list(11))) }")

        #expect(answer.contains(Self.tooLargeCode), "answer: \(answer)")
        #expect(!answer.contains("secretField"), "answer: \(answer)")
    }

    // MARK: - The decode of JSON

    /// A JSON object that is `depth` levels deep.
    private static func jsonObject(_ depth: Int) -> String {
        String(repeating: "{\"k\":", count: depth) + "1" + String(repeating: "}", count: depth)
    }

    /// A JSON text of each kind of value, with the value that it holds.
    private static let jsonTexts: [(String, Map)] = [
        ("null", .null), ("true", .bool(true)), ("2", .number(2)), ("\"a\"", .string("a")),
        ("[1, [false, null]]", .array([.number(1), .array([.bool(false), .null])])),
        ("{\"a\": {\"b\": [\"c\"]}}", .dictionary(["a": .dictionary(["b": .array([.string("c")])])])),
        ("{}", [:]), ("[]", .array([])),
    ]

    @Test("a JSON text decodes to the value that it holds", arguments: jsonTexts)
    func aJSONTextDecodes(_ text: String, _ value: Map) throws {
        #expect(try Map.decodingJSON(Data(text.utf8)) == value)
    }

    // MARK: - The documents of this package

    /// The depth of a value of an input type: one level for each list and each input object. An input object that
    /// holds itself counts one time on each path.
    private static func valueDepth(of type: any GraphQLType, inside: Set<String>) throws -> Int {
        if let nonNull = type as? GraphQLNonNull {
            return try valueDepth(of: nonNull.ofType, inside: inside)
        }
        if let list = type as? GraphQLList {
            return try 1 + valueDepth(of: list.ofType, inside: inside)
        }
        guard let object = type as? GraphQLInputObjectType, !inside.contains(object.name) else {
            return 0
        }
        let fields = try object.fields().values.map { field in
            try valueDepth(of: field.type, inside: inside.union([object.name]))
        }
        return 1 + (fields.max() ?? 0)
    }

    @Test("the deepest value that a schema of this package takes is under half of the value limit")
    func theDeepestInputOfThisPackageHasRoom() throws {
        let depths = try PackageGroup.allCases.flatMap { group -> [Int] in
            let schema = try buildSchema(source: group.endpoint().endpoint.schema)
            let types = schema.typeMap.values.compactMap { $0 as? GraphQLObjectType }
                .filter { !$0.name.hasPrefix("__") }
            return try types.flatMap { type in
                try type.fields().values.flatMap { field in
                    try field.args.values.map { argument in try Self.valueDepth(of: argument.type, inside: []) }
                }
            }
        }
        let deepest = try #require(depths.max())

        print("The deepest value of a schema of this package: \(deepest) levels.")
        #expect(deepest * 2 < Self.mostValueDepth, "deepest: \(deepest)")
    }

    /// The introspection query that a client sends (`getIntrospectionQuery` of graphql-js), with the nine levels of
    /// `ofType` of its newest form.
    private static let clientIntrospectionQuery = """
        query IntrospectionQuery {
          __schema {
            queryType { name }
            mutationType { name }
            subscriptionType { name }
            types { ...FullType }
            directives { name description locations args { ...InputValue } }
          }
        }
        fragment FullType on __Type {
          kind name description
          fields(includeDeprecated: true) {
            name description args { ...InputValue } type { ...TypeRef } isDeprecated deprecationReason
          }
          inputFields { ...InputValue }
          interfaces { ...TypeRef }
          enumValues(includeDeprecated: true) { name description isDeprecated deprecationReason }
          possibleTypes { ...TypeRef }
        }
        fragment InputValue on __InputValue { name description type { ...TypeRef } defaultValue }
        fragment TypeRef on __Type {
          kind name
          ofType { kind name ofType { kind name ofType { kind name ofType { kind name ofType { kind name
            ofType { kind name ofType { kind name ofType { kind name ofType { kind name } } } } } } } } }
        }
        """

    /// The depth of the selection sets of a document that has no cycle, also through its fragments.
    private static func selectionDepth(of text: String) throws -> Int {
        let document = try GraphQL.parse(source: text)
        let fragments = Dictionary(
            uniqueKeysWithValues: document.definitions.compactMap { $0 as? FragmentDefinition }
                .map { ($0.name.value, $0.selectionSet) })
        func depth(_ set: SelectionSet) -> Int {
            let below = set.selections.map { selection -> Int in
                if let field = selection as? Field {
                    return field.selectionSet.map(depth) ?? 0
                }
                if let inline = selection as? InlineFragment {
                    return depth(inline.selectionSet)
                }
                return (selection as? FragmentSpread).flatMap { fragments[$0.name.value] }.map(depth) ?? 0
            }
            return 1 + (below.max() ?? 0)
        }
        return document.definitions.compactMap { ($0 as? OperationDefinition)?.selectionSet }.map(depth).max() ?? 0
    }

    /// The most selection sets that a document nests below a type with no type two times on its path.
    private static func deepestSelection(below type: any GraphQLType, inside: Set<String>) throws -> Int {
        guard let named = getNamedType(type: type) as? GraphQLObjectType, !inside.contains(named.name) else {
            return 0
        }
        let below = try named.fields().values.map { field in
            try deepestSelection(below: field.type, inside: inside.union([named.name]))
        }
        return 1 + (below.max() ?? 0)
    }

    @Test("the introspection query of a client runs, and its depth has room under the selection limit")
    func theClientIntrospectionQueryHasRoom() async throws {
        let depth = try Self.selectionDepth(of: Self.clientIntrospectionQuery)

        let answer = try await Self.answer(of: .composedExecute, to: Self.clientIntrospectionQuery)

        print("The depth of the introspection query of a client: \(depth) selection sets.")
        #expect(depth * 3 <= Self.mostSelectionDepth * 2, "depth: \(depth)")
        #expect(!answer.contains("\"errors\""), "answer: \(answer.prefix(500))")
    }

    @Test("the deepest selection of each schema of this package has room under the selection limit")
    func theDeepestSelectionOfThisPackageHasRoom() throws {
        let depths = try PackageGroup.allCases.map { group in
            let schema = try buildSchema(source: group.endpoint().endpoint.schema)
            let roots = [schema.queryType, schema.mutationType, schema.subscriptionType].compactMap { $0 }
            // One more for the field of the group in the composed document.
            return try 1 + (roots.map { try Self.deepestSelection(below: $0, inside: []) }.max() ?? 0)
        }
        let deepest = try #require(depths.max())

        print("The deepest selection of a schema of this package: \(deepest) selection sets.")
        #expect(deepest * 2 <= Self.mostSelectionDepth, "deepest: \(deepest)")
    }

    // MARK: - The decoder of Map

    @Test("no code decodes a Map with the decoder of GraphQL, which takes 2 to the power of the depth")
    func noCodeDecodesAMapWithTheDecoderOfGraphQL() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(!files.isEmpty)

        let callers = try files.filter { file in
            try String(contentsOf: file, encoding: .utf8).split(separator: "\n").contains { line in
                let code = line.drop(while: \.isWhitespace)
                return !code.hasPrefix("//") && code.contains("decode(Map.self")
            }
        }.map(\.lastPathComponent)

        #expect(callers == [])
    }
}
