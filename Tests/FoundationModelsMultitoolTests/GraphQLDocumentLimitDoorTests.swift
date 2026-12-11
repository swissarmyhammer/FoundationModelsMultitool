// `GraphQLDocumentLimitDoorTests` — the limits of a GraphQL document of a
// model or of a client, at each door of this package (card ^pv9dcj6).
//
// The parser of GraphQL 4.4.0 calls itself for each level of a document, so a
// deep document overflows the stack and ends the process. Thus each door
// checks the text BEFORE any parse, and refuses with the code
// `DOCUMENT_LIMIT`. The three limits are: at most 15,000 tokens with the
// comments, selection sets at most 30 deep (also through fragment spreads),
// and values at most 10 deep.
//
// A door that does not check does not fail a case: it ends the test process.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the limits of a GraphQL document at each door.
@Suite("GraphQLDocumentLimitDoorTests", .ownsTemporaryDirectories)
struct GraphQLDocumentLimitDoorTests {

    // MARK: - The limits

    /// The code of the refusal.
    static let code = "DOCUMENT_LIMIT"

    /// The most tokens of one document.
    static let mostTokens = 15_000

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

    /// A document of `count` tokens, most of them comments.
    static func comments(tokens count: Int) -> String {
        String(repeating: "#\n", count: count - 3) + "{a}"
    }

    /// A document of `count` tokens with no comment: a flat selection of a field that each schema has. A field that a
    /// schema does not have gives one error each, and Extras compares each error with each other one, which takes
    /// minutes for this many.
    static func fields(tokens count: Int) -> String {
        "{" + String(repeating: "__typename ", count: count - 2) + "}"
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
        case commentTokens
        case fieldTokens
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
            case .commentTokens, .fieldTokens: GraphQLDocumentLimitDoorTests.mostTokens
            case .selectionSets, .fragmentChain: GraphQLDocumentLimitDoorTests.mostSelectionDepth
            case .listArgument, .objectArgument, .directiveArgument, .variableDefault, .variableType:
                GraphQLDocumentLimitDoorTests.mostValueDepth
            }
        }

        /// The document of the shape with this size.
        func document(_ size: Int) -> String {
            typealias Tests = GraphQLDocumentLimitDoorTests
            return switch self {
            case .commentTokens: Tests.comments(tokens: size)
            case .fieldTokens: Tests.fields(tokens: size)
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

    /// A check of the host that allows each call, so that each snippet call computes its facts.
    private static let allowEach: InnerCallCheck = { _ in .allow }

    /// The composed endpoint of the test groups.
    private static func composed() throws -> ComposedGraphQLEndpoint {
        let probe = CompositionProbe()
        return try ComposedGraphQLEndpoint(
            groups: [CompositionGroups.notes(probe: probe), CompositionGroups.tags(probe: probe)])
    }

    /// A registry with the test groups and a check of the host.
    private static func registry() throws -> MultiTool.Registry {
        let probe = CompositionProbe()
        return MultiTool.Registry(
            surface: APISurface(entries: []), tools: [:],
            graphQLGroups: [try CompositionGroups.notes(probe: probe)], graphQLFieldChecks: [],
            innerCallCheck: allowEach)
    }

    /// An Extras `GraphQLTool` over the composed endpoint.
    private static func extrasTool() throws -> GraphQLTool {
        GraphQLTool(name: extrasToolName, description: "The notes.", endpoint: try composed(), checks: [])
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
        let group: GraphQLFieldMarksCoverageTests.Group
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
        let endpoint = GraphQLFieldMarksCoverageTests.endpoint(group).endpoint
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

    @Test("a snippet that sends a document 1,000 levels deep gets DOCUMENT_LIMIT, and the process lives")
    func theDeepDocumentOfASnippetIsRefused() async throws {
        let answer = try await Self.run(
            #"tools.graphql("{a".repeat(1000) + "}".repeat(1000))"#, in: try Self.registry())

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    @Test("a short document with a value 22 levels deep, which the engine reads in 32 s, is refused")
    func theSlowNestedValueIsRefused() async throws {
        let document = "{ a(b: \(Self.list(22, of: "\"a value that is long enough to print on lines of its own\""))) }"

        let answer = try await Self.answer(of: .composedExecute, to: document)

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    @Test("a list 125 levels deep, which overflows the stack, is refused", arguments: Door.allCases)
    func aDeepListIsRefused(_ door: Door) async throws {
        let answer = try await Self.answer(of: door, to: "{ a(b: \(Self.list(125))) }")

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    @Test("a document of 100,000 comments, whose release overflows the stack, is refused", arguments: Door.allCases)
    func aCommentFloodIsRefused(_ door: Door) async throws {
        let answer = try await Self.answer(of: door, to: Self.comments(tokens: 100_000))

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    // MARK: - Each limit at its edge, at each door

    @Test("a document one over a limit is refused", arguments: Door.allCases, Shape.allCases)
    func overTheLimitIsRefused(_ door: Door, _ shape: Shape) async throws {
        let answer = try await Self.answer(of: door, to: shape.document(shape.limit + 1))

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    @Test("a document at a limit is not refused for it", arguments: Door.allCases, Shape.allCases)
    func atTheLimitPasses(_ door: Door, _ shape: Shape) async throws {
        let answer = try await Self.answer(of: door, to: shape.document(shape.limit))

        #expect(!answer.contains(Self.code), "answer: \(answer.prefix(500))")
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

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    @Test("a variable value at the limit is not refused for it", arguments: Door.allCases)
    func aVariableAtTheLimitPasses(_ door: Door) async throws {
        let answer = try await Self.answer(
            of: door, to: "query($v: Int) { a(b: $v) }", variables: ["v": Self.value(Self.mostValueDepth)])

        #expect(!answer.contains(Self.code), "answer: \(answer.prefix(500))")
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

        #expect("\(over)".contains(Self.code), "answer: \(over)")
        #expect(!"\(atLimit)".contains(Self.code), "answer: \(atLimit)")
    }

    @Test("a variables JSON text 100,000 levels deep in a snippet is refused, and the process lives")
    func aDeepJSONTextInASnippetIsRefused() async throws {
        let answer = try await Self.run(
            #"tools.graphql({query: "{ a }", variables: "{\"v\":" + "[".repeat(100000) + "]".repeat(100000) + "}"})"#,
            in: try Self.registry())

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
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
            answer.contains(Self.code) || answer.contains(GraphQLToolkitError.invalidVariables(received: "").code),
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
            "{ a(b: \"a raw\nline break \(brackets)\") }",
        ])
    func aBracketInATextDoesNotCount(_ document: String) async throws {
        let answer = try await Self.answer(of: .composedExecute, to: document)

        #expect(!answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    @Test(
        "a string, a block string or a comment does not hide the nesting after it",
        arguments: [
            "{ a(b: \"\\\\\", c: \(list(11))) }",
            "{ a(b: \"\"\"\\\"\"\"\"\"\", c: \(list(11))) }",
            "# \"\n{ a(c: \(list(11))) }",
            "# \"\r{ a(c: \(list(11))) }",
            "{ a(b: \"#\", c: \(list(11))) }",
            "{ a(b: \"a raw\nline break\", c: \(list(11))) }",
            "query Q($x: Int = 1) @d(a: \"}\") { a(c: \(list(11))) }",
        ])
    func aTextDoesNotHideNesting(_ document: String) async throws {
        let answer = try await Self.answer(of: .composedExecute, to: document)

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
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

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    /// The count of fragments of the fan-out that the ceiling of Extras refuses.
    private static let refusedFanOut = 24

    /// The count of fragments of a fan-out that is under that ceiling: 3 to the power of 7 spreads written out.
    private static let admittedFanOut = 8

    /// Fragments, each of which spreads the next one three times: in the limits of this package, and 3 to the power
    /// of one less than the count of steps for a walk that reads a fragment each time that it is spread. With
    /// ``refusedFanOut`` fragments a walk of that kind does not end.
    private static func fanOut(on type: String, ending: String, fragments last: Int = refusedFanOut) -> String {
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

        #expect(!answer.isEmpty && !answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    @Test(
        "a group whose fragments spread each other many times gets its answer, with a field check or with none",
        arguments: ["__typename", "cursor"], [false, true])
    func theGroupWalksReadEachFragmentOneTime(_ ending: String, checked: Bool) async throws {
        let document = "{ notes { ...f1 } } " + Self.fanOut(on: "NotesQuery", ending: ending, fragments: Self.admittedFanOut)
        let checks: [any GraphQLFieldCheck] = checked ? [ComposedGraphQLPrePassTests.RecordingCheck()] : []
        let endpoint = try Self.composed().with(session: nil, gate: ComposedGraphQLGate(checks: checks))

        let answer = try await endpoint.execute(query: document, variables: [:], operationName: nil, viewer: nil)

        #expect(answer.contains("\"data\""), "answer: \(answer.prefix(500))")
    }

    @Test(
        "a group whose fragments spread each other past the ceiling of Extras is refused with its code",
        arguments: ["__typename", "cursor"], [false, true])
    func aFanOutPastTheCeilingIsRefused(_ ending: String, checked: Bool) async throws {
        let document = "{ notes { ...f1 } } " + Self.fanOut(on: "NotesQuery", ending: ending)
        let checks: [any GraphQLFieldCheck] = checked ? [ComposedGraphQLPrePassTests.RecordingCheck()] : []
        let endpoint = try Self.composed().with(session: nil, gate: ComposedGraphQLGate(checks: checks))

        let answer = try await endpoint.execute(query: document, variables: [:], operationName: nil, viewer: nil)

        #expect(
            answer.contains(FoundationModelsExtras.GraphQLDocumentRefusal.tooLargeCode)
                && !answer.contains("\"data\""),
            "answer: \(answer.prefix(500))")
    }

    @Test(
        "a document that ends inside an escape, on which the lexer traps, is refused at each door",
        arguments: Door.allCases,
        [#"{a(s:"\"#, #"{a(s:"\u"#, #"{a(s:"\u0"#, #"{a(s:"\u00"#, #"{a(s:"\u004"#])
    func aCutOffEscapeIsRefused(_ door: Door, _ document: String) async throws {
        let answer = try await Self.answer(of: door, to: document)

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    @Test(
        "a whole escape is not refused",
        arguments: [#"{ a(s: "\u0041") }"#, #"{ a(s: "\\") }"#, #"{ a(s: "\""#])
    func aWholeEscapePasses(_ document: String) async throws {
        let answer = try await Self.answer(of: .composedExecute, to: document)

        #expect(!answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }

    @Test("a JSON text that is too deep to read, with an escaped key, counts as a secret value")
    func aDeepJSONTextWithAnEscapedKeyFailsClosed() throws {
        let text = "{\"header\\u0053ecrets\": \"\(MCPSecretValueRefusalTests.token)\", \"x\": \(Self.list(100))}"
        let arguments = try GeneratedContent(json: Self.json(["input": text]))

        #expect(ModelSecretValueCheck.givesSecretValue(toolArguments: arguments))
    }

    @Test(
        "a variable that gives \"\" for an enum, on which the engine traps, is refused at each door",
        arguments: Door.allCases)
    func anEmptyEnumVariableIsRefused(_ door: Door) async throws {
        // The document reads the variable: the name rewrite takes out a definition that nothing reads.
        let answer = try await Self.answer(
            of: door, to: "query($v: __TypeKind) { __typename @include(if: $v) }", variables: ["v": ""])

        #expect(answer.contains(Self.invalidVariables), "answer: \(answer.prefix(500))")
    }

    /// The code of a variable value that the engine cannot read.
    private static let invalidVariables = GraphQLToolkitError.invalidVariables(received: "").code

    /// A schema with an enum in each kind of input position.
    private static let colorSchema = """
        enum Color { RED GREEN }
        input Filter { color: Color colors: [Color!] inner: Filter name: String }
        type Query { find(color: Color, colors: [Color!], filter: Filter, name: String): String }
        """

    /// A call of ``colorSchema`` that gives a variable of one type.
    struct ColorCall: Sendable, CustomTestStringConvertible {
        /// The type of the variable `$v`.
        let type: String

        /// The argument that reads it.
        let argument: String

        /// The value of the variable.
        let value: Map

        var testDescription: String { "\(argument): \(type) = \(value)" }

        var query: String { "query($v: \(type)) { find(\(argument): $v) }" }
    }

    private static func isRefused(_ call: ColorCall) throws -> Bool {
        let schema = try buildSchema(source: colorSchema)
        return GraphQLDocumentLimits.refusal(
            query: call.query, variables: ["v": call.value], operationName: nil, rules: .standard,
            schema: { schema })?.limit == .emptyEnumValue
    }

    @Test(
        "\"\" for an enum is refused at any depth of the variables",
        arguments: [
            ColorCall(type: "Color", argument: "color", value: ""),
            ColorCall(type: "Color!", argument: "color", value: ""),
            ColorCall(type: "[Color!]", argument: "colors", value: ["RED", ""]),
            ColorCall(type: "[Color!]", argument: "colors", value: ""),
            ColorCall(type: "Filter", argument: "filter", value: ["color": ""]),
            ColorCall(type: "Filter", argument: "filter", value: ["inner": ["inner": ["colors": [""]]]]),
            ColorCall(type: "Filter", argument: "filter", value: ["Color": ""]),
            ColorCall(type: "[Color!]", argument: "colors", value: "[\"\"]"),
            ColorCall(type: "Filter", argument: "filter", value: ["colors": "[\"RED\", \"\"]"]),
        ])
    func anEmptyEnumAtAnyDepthIsRefused(_ call: ColorCall) throws {
        #expect(try Self.isRefused(call))
    }

    @Test(
        "an empty string that is not for an enum, and a value of the enum, pass",
        arguments: [
            ColorCall(type: "String", argument: "name", value: ""),
            ColorCall(type: "Filter", argument: "filter", value: ["name": "", "color": "RED"]),
            ColorCall(type: "Color", argument: "color", value: "RED"),
            ColorCall(type: "Color", argument: "color", value: .null),
        ])
    func anEmptyTextThatIsNoEnumPasses(_ call: ColorCall) throws {
        #expect(try !Self.isRefused(call))
    }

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

    @Test("the refusal says which limit, and holds no part of the document")
    func theRefusalNamesTheLimit() async throws {
        let answer = try await Self.answer(of: .composedExecute, to: "{ secretField(b: \(Self.list(11))) }")

        #expect(answer.contains("\(Self.mostValueDepth) levels"), "answer: \(answer)")
        #expect(!answer.contains("secretField"), "answer: \(answer)")
    }

    // MARK: - The checks of a call

    @Test("the facts of a call with a document over a limit are each fact")
    func theFactsOfADeepDocumentAreUnknown() throws {
        let arguments = try Self.json(["query": Self.selections(1000)])

        let facts = InnerCallFacts.facts(of: try Self.extrasTool(), argumentsJSON: arguments)

        #expect(facts == OperationFact.allCases)
    }

    /// Texts over a limit that give a secret value.
    private static let deepSecretTexts: [String] = {
        let token = MCPSecretValueRefusalTests.token
        let literal = "headerSecrets: [{name: \"Authorization\", value: \"\(token)\"}]"
        return [
            "mutation { addMCPServer(input: {\(literal)}) \(selections(1000)) }",
            "mutation { addMCPServer(input: {\(literal), x: \(list(11))}) { name } }",
            String(repeating: "#\n", count: 100_000) + "mutation { addMCPServer(input: {\(literal)}) { name } }",
            "{\"header\\u0053ecrets\": \"\(token)\", \"x\": \(list(100_000))}",
        ]
    }()

    @Test("the redaction of a text over a limit fails closed", arguments: 0..<4)
    func theRedactionOfADeepTextFailsClosed(_ index: Int) {
        let text = Self.deepSecretTexts[index]

        let redaction = SecretArgumentPaths.redaction(of: .dictionary(["query": .string(text)]))
        let arguments = SecretArgumentPaths.redact(GraphQLArguments(query: text))

        #expect(!"\(redaction.value)".contains(MCPSecretValueRefusalTests.token))
        #expect(redaction.hidesText)
        #expect(!arguments.query.contains(MCPSecretValueRefusalTests.token))
    }

    @Test("the redaction of a value that is very deep fails closed")
    func theRedactionOfADeepValueFailsClosed() {
        let secret = Map.dictionary(["headerSecrets": .string(MCPSecretValueRefusalTests.token)])
        // Deeper than the redaction reads. Not much deeper: Swift releases a value with one call for each level.
        let deep = (0..<100).reduce(secret) { inner, _ in .array([inner]) }

        let redaction = SecretArgumentPaths.redaction(of: deep)

        #expect(redaction.value == .string(SecretArgumentPaths.mark))
        #expect(redaction.hidesText)
    }

    @Test("the secret check of a document over a limit reads its names, and parses nothing")
    func theSecretCheckOfADeepDocumentFailsClosed() {
        let refusal = ModelSecretValueCheck.refusal(query: Self.deepSecretTexts[0], variables: [:], viewer: nil)

        #expect(refusal?.code == MCPServersRefusal.secretValueRefused.code)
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

    /// With the decoder of GraphQL, an object 30 levels deep takes about a billion decodes, so this case does not end.
    @Test("the redaction of a JSON object at the depth bound ends")
    func theRedactionOfADeepObjectEnds() {
        let text = Self.jsonObject(Self.mostSelectionDepth)

        let redaction = SecretArgumentPaths.redaction(of: .string(text))

        #expect(redaction.value == .string(text))
    }

    @Test("a text that the decoder reads as UTF-16, whose brackets the depth scan cannot count, is not read")
    func aTextThatReadsAsUTF16IsNotRead() {
        // The low byte of U+0122 is the byte of a quote, so a scan of the bytes takes the brackets for a string.
        let json = "{\"k\":\"\u{0122}\",\"x\":\(Self.list(500))}"
        let bytes = json.utf16.flatMap { unit in [UInt8(unit & 0xFF), UInt8(unit >> 8)] }
        let text = String(decoding: bytes, as: UTF8.self)

        let redaction = SecretArgumentPaths.redaction(of: .string(text))

        #expect(!GraphQLDocumentLimits.isWithin(json: text, levels: GraphQLDocumentLimits.mostJSONDepth))
        #expect(redaction.value == .string(SecretArgumentPaths.mark))
    }

    /// A JSON text that gives a secret value, as UTF-16 with the high byte first: it starts with a zero byte, not
    /// with a bracket, and no code that reads its characters finds the name of the field.
    private static let secretAsUTF16: String = {
        let json = "{\"headerSecrets\": \"\(MCPSecretValueRefusalTests.token)\"}"
        let bytes = json.utf16.flatMap { unit in [UInt8(unit >> 8), UInt8(unit & 0xFF)] }
        return String(decoding: bytes, as: UTF8.self)
    }()

    @Test("a tool argument with a zero byte counts as a secret value, because the check cannot read it")
    func aToolArgumentWithAZeroByteIsRefused() throws {
        let arguments = try GeneratedContent(json: Self.json(["input": Self.secretAsUTF16]))

        #expect(ModelSecretValueCheck.givesSecretValue(toolArguments: arguments))
    }

    @Test("a document with a zero byte gets the secret refusal, because the check cannot read it")
    func aDocumentWithAZeroByteIsRefused() {
        let refusal = ModelSecretValueCheck.refusal(query: Self.secretAsUTF16, variables: [:], viewer: nil)

        #expect(refusal != nil)
    }

    @Test("the redaction of a text with a zero byte hides it, and says so")
    func theRedactionOfATextWithAZeroByteHidesIt() {
        let redaction = SecretArgumentPaths.redaction(of: .dictionary(["input": .string(Self.secretAsUTF16)]))

        #expect(redaction.value == .dictionary(["input": .string(SecretArgumentPaths.mark)]))
        #expect(redaction.hidesText)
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
        let depths = try GraphQLFieldMarksCoverageTests.Group.allCases.flatMap { group -> [Int] in
            let schema = try buildSchema(source: GraphQLFieldMarksCoverageTests.endpoint(group).endpoint.schema)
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
        let document = try GraphQLDocumentLimits.parse(text)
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
        let depths = try GraphQLFieldMarksCoverageTests.Group.allCases.map { group in
            let schema = try buildSchema(source: GraphQLFieldMarksCoverageTests.endpoint(group).endpoint.schema)
            let roots = [schema.queryType, schema.mutationType, schema.subscriptionType].compactMap { $0 }
            // One more for the field of the group in the composed document.
            return try 1 + (roots.map { try Self.deepestSelection(below: $0, inside: []) }.max() ?? 0)
        }
        let deepest = try #require(depths.max())

        print("The deepest selection of a schema of this package: \(deepest) selection sets.")
        #expect(deepest * 2 <= Self.mostSelectionDepth, "deepest: \(deepest)")
    }

    // MARK: - The one parse

    /// The one file that parses a document.
    private static let limitsFile = "GraphQLDocumentLimits.swift"

    /// A call that the sources may hold, with the only files that may hold it.
    private static let guardedCalls: [(String, [String])] = [
        ("parse(source:", [limitsFile]),
        (".rewrittenDocument(", [limitsFile]),
        // The decoder of GraphQL takes 2 to the power of the depth (`Map.decodingJSON`). No code gives it a type
        // that holds a `Map`: not alone, and not in a list or an object.
        ("Map.self", []),
        ("Map].self", []),
    ]

    @Test("only one file calls the parser, and no code decodes a Map with the decoder of GraphQL", arguments: guardedCalls)
    func onlyTheLimitsFileParses(_ call: String, _ allowed: [String]) throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(!files.isEmpty)

        let callers = try files.filter { file in
            try String(contentsOf: file, encoding: .utf8).split(separator: "\n").contains { line in
                let code = line.drop(while: \.isWhitespace)
                return !code.hasPrefix("//") && code.contains(call)
            }
        }.map(\.lastPathComponent)

        #expect(callers.sorted() == allowed)
    }
}
