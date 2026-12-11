import Foundation
import FoundationModels
import FoundationModelsExtras
import Graphiti
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// A deny rule is there, so the call is refused and the mutation does not run (card ^b3ak3h2).
///
/// The gate of the pinned Extras gives no denial when it cannot read a document, and gives a check the arguments `{}`
/// when they do not encode as JSON. The validator of GraphQL 4.4.0 stops its check of the literals at some values, so
/// such a document can still run. Each case here is a document of that kind.
@Suite("GraphQLGateBypassTests", .ownsTemporaryDirectories)
struct GraphQLGateBypassTests {
    /// The text in an argument that the deny rule of these cases denies.
    private static let forbidden = "forbidden"

    /// A deny rule that reads the arguments: it denies each field whose arguments hold ``forbidden``.
    private struct ArgumentRule: GraphQLFieldCheck {
        /// Denies the field when its arguments hold the forbidden text.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            work.argumentsJSON.contains(GraphQLGateBypassTests.forbidden) ? ComposedGraphQLPrePassTests.denial : nil
        }
    }

    /// One document that went past the rule: a mutation with the forbidden argument.
    enum Shape: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// An integer that no `Int` holds, after the value at which the validator stops.
        case hugeInteger
        /// A float that is not finite, after that value.
        case hugeFloat
        /// The integer inside a list and an object.
        case nestedHugeInteger
        /// The float inside a list.
        case nestedHugeFloat
        /// The integer as the default of a variable.
        case hugeIntegerDefault
        /// A float that is not finite as the default of a variable.
        case hugeFloatDefault
        /// A float that is not finite as the value of a variable.
        case infiniteVariable
        /// A list with a variable that has no value: the list does not encode as JSON.
        case unsentListVariable

        var testDescription: String { rawValue }

        /// The value at which the validator of GraphQL 4.4.0 stops: an object for an argument that no directive has.
        static let breaker = "@include(if: true, x: {})"

        /// The integer of the report: it is more than a 64-bit integer holds.
        private static let hugeInt = "99999999999999999999999"

        /// A float that reads as infinity.
        private static let hugeNumber = "1e999"

        /// The values of the variables of the call.
        var variables: [String: Map] {
            self == .infiniteVariable ? ["j": .number(Number(Double.infinity))] : [:]
        }

        /// The document.
        ///
        /// - Parameter field: Gives the mutation selection for the text of the extra field of its input.
        /// - Returns: The document.
        func document(_ field: @escaping (String) -> String) -> String {
            let broken = { (junk: String) in "... \(Self.breaker) { \(field(junk)) }" }
            let afterBreak = "fragment Breaks on Mutation { ... \(Self.breaker) { __typename } }"
            return switch self {
            case .hugeInteger: "mutation { \(broken(Self.hugeInt)) }"
            case .hugeFloat: "mutation { \(broken(Self.hugeNumber)) }"
            case .nestedHugeInteger: "mutation { \(broken("[[{a: \(Self.hugeInt)}]]")) }"
            case .nestedHugeFloat: "mutation { \(broken("[\(Self.hugeNumber)]")) }"
            case .hugeIntegerDefault: "\(afterBreak) mutation($j: Int = \(Self.hugeInt)) { ...Breaks \(field("$j")) }"
            case .hugeFloatDefault:
                "\(afterBreak) mutation($j: Float = \(Self.hugeNumber)) { ...Breaks \(field("$j")) }"
            case .infiniteVariable: "mutation($j: Float) { \(broken("$j")) }"
            case .unsentListVariable: "mutation($j: String) { \(broken("[$j]")) }"
            }
        }
    }

    /// The mutation of the `tags` group of the composed schema, with an extra field in its input. The object for
    /// the `JSON` scalar `data` is valid, and the validator stops at it too, so the composed document and the
    /// document of the package both have such a place.
    private static func addTag(_ junk: String) -> String {
        #"tags { add(input: {name: "\#(forbidden)", data: {}, junk: \#(junk)}) { name } }"#
    }

    /// The mutation of the `files` endpoint that makes a file, with an extra field in its input.
    private static func addFile(_ junk: String) -> String {
        #"addFile(input: {id: "\#(forbidden).txt", content: "x", junk: \#(junk)}) { id }"#
    }

    // MARK: - Helpers

    /// The `tags` group whose `add` takes a `JSON` value and a list: ``GateTagsAPI``.
    private static func tags(_ probe: CompositionProbe) throws -> GraphQLCatalogGroup {
        let endpoint = CompositionEndpoint(
            name: "tags",
            engine: GateTagsAPI(resolver: GateTagsResolver(probe: probe), schema: try GateTagsAPI.builtSchema.get()),
            probe: probe, transaction: nil, fieldMarks: CompositionMarks.tags)
        return GraphQLCatalogGroup(
            name: "tags", scope: .server, sdl: endpoint.schema,
            standardFields: GraphQLCatalogGroup.Fields(
                query: [GraphQLCatalogGroup.Standard.list: "tags"],
                mutation: [GraphQLCatalogGroup.Standard.add: "addTag"]),
            extraFields: GraphQLCatalogGroup.Fields(), declaredExtraFields: [], fieldAliases: [:], feeds: [:],
            fieldMarks: .none, descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: "tags"),
            endpoint: { _ in endpoint })
    }

    /// The composed endpoint of the group of ``tags(_:)`` with the deny rule.
    private static func composed(_ probe: CompositionProbe) throws -> ComposedGraphQLEndpoint {
        try ComposedGraphQLEndpoint(groups: [tags(probe)])
            .with(session: nil, gate: ComposedGraphQLGate(checks: [ArgumentRule()]))
    }

    /// A registry with the group of ``tags(_:)``.
    private static func registry(
        _ probe: CompositionProbe, checks: [any GraphQLFieldCheck], innerCallCheck: InnerCallCheck? = nil
    ) throws -> MultiTool.Registry {
        MultiTool.Registry(
            surface: APISurface(entries: []), tools: [:], graphQLGroups: [try tags(probe)],
            graphQLFieldChecks: checks, innerCallCheck: innerCallCheck)
    }

    /// Runs a call in a snippet, and gives its answer or its error text.
    private static func snippet(
        _ query: String, variables: [String: Map], in registry: MultiTool.Registry
    ) async throws -> String {
        let text = String(decoding: try JSONEncoder().encode(query), as: UTF8.self)
        // JavaScript has the value Infinity, which JSON has not.
        let pairs = variables.keys.sorted().map { name in "\(name): Infinity" }.joined(separator: ", ")
        let call = "tools.graphql(\(text), {\(pairs)})"
        return try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(code: "try { return await \(call); } catch (error) { return String(error); }"))
    }

    // MARK: - The doors

    @Test("the composed endpoint refuses the call, and the mutation does not run", arguments: Shape.allCases)
    func composedEndpointRefuses(_ shape: Shape) async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(probe).execute(
            query: shape.document(Self.addTag), variables: shape.variables, operationName: nil, viewer: nil)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains("\"errors\""), "answer: \(answer)")
    }

    @Test("a package endpoint behind the gate of Extras refuses the call", arguments: Shape.allCases)
    func packageEndpointRefuses(_ shape: Shape) async throws {
        let setup = FilesGraphTests.Setup()
        let tool = GraphQLTool(name: "files", description: "The files.", endpoint: setup.graph, checks: [ArgumentRule()])

        let answer = try await tool.call(
            arguments: GraphQLArguments(query: shape.document(Self.addFile), variables: shape.variables))

        let made = setup.root.appendingPathComponent("\(Self.forbidden).txt")
        #expect(!FileManager.default.fileExists(atPath: made.path), "answer: \(answer)")
        #expect(answer.contains("\"errors\""), "answer: \(answer)")
    }

    @Test("the model tool graphql refuses the call", arguments: Shape.allCases)
    func graphQLToolRefuses(_ shape: Shape) async throws {
        let probe = CompositionProbe()
        let registry = try Self.registry(probe, checks: [ArgumentRule()])
        let tool = try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)

        let answer = try await tool.call(
            arguments: GraphQLArguments(query: shape.document(Self.addTag), variables: shape.variables))

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains("\"errors\""), "answer: \(answer)")
    }

    @Test("tools.graphql refuses the call", arguments: Shape.allCases)
    func snippetRefuses(_ shape: Shape) async throws {
        let probe = CompositionProbe()

        let answer = try await Self.snippet(
            shape.document(Self.addTag), variables: shape.variables,
            in: try Self.registry(probe, checks: [ArgumentRule()]))

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
    }

    @Test("tools.graphql behind an inner-call check that denies each change refuses the call", arguments: Shape.allCases)
    func innerCallCheckRefuses(_ shape: Shape) async throws {
        let probe = CompositionProbe()
        let denyChanges: InnerCallCheck = { call in
            call.facts.contains(.change) ? .deny(code: "RULE_DENIED", message: "A rule denies the call.") : .allow
        }

        let answer = try await Self.snippet(
            shape.document(Self.addTag), variables: shape.variables,
            in: try Self.registry(probe, checks: [], innerCallCheck: denyChanges))

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
    }

    /// The shape that a host proved: a list for the `JSON` scalar, at which the validator stops, then a denied
    /// field, then an integer that no `Int` holds.
    private static let threeAliases =
        #"mutation { tags { a: add(input: {name: "t", data: []}) { name } "#
        + #"add(input: {name: "\#(forbidden)"}) { name } "#
        + #"b: add(input: {name: "u", data: 99999999999999999999999}) { name } } }"#

    @Test("a list for a JSON value, then an integer that no Int holds, runs no field of the composed document")
    func theThreeAliasShapeRunsNothingInTheComposedEndpoint() async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(probe).execute(
            query: Self.threeAliases, variables: [:], operationName: nil, viewer: nil)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains("\"errors\""), "answer: \(answer)")
    }

    @Test("tools.graphql runs no field of the document with that shape")
    func theThreeAliasShapeRunsNothingInASnippet() async throws {
        let probe = CompositionProbe()

        let answer = try await Self.snippet(
            Self.threeAliases, variables: [:], in: try Self.registry(probe, checks: [ArgumentRule()]))

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
    }

    @Test(
        "a document that the gate cannot judge gets a coded refusal",
        arguments: [
            (#"{ tags { list(first: 2147483648) { name } } }"#, "DOCUMENT_LIMIT"),
            (#"{ tags { list(first: -2147483649) { name } } }"#, "DOCUMENT_LIMIT"),
            (#"{ tags { list(first: 1e999) { name } } }"#, "DOCUMENT_LIMIT"),
            (#"{ ... @include(if: true, x: {}) { tags { list { name } } } }"#, "GRAPHQL_VALIDATION_FAILED"),
            (#"mutation { tags { add(input: {name: "t", data: {}, junk: 1}) { name } } }"#, "GRAPHQL_VALIDATION_FAILED"),
        ])
    func theRefusalHasACode(_ query: String, _ code: String) async throws {
        let answer = try await Self.composed(CompositionProbe()).execute(
            query: query, variables: [:], operationName: nil, viewer: nil)

        #expect(answer.contains(code), "answer: \(answer)")
    }

    @Test(
        "a number at the bounds, and an object or a list for a JSON value, still run",
        arguments: ["2147483647", "-2147483648", "1.5e308", "{a: [1]}", "[]", "{}"])
    func aValueThatFitsRuns(_ value: String) async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(probe).execute(
            query: #"mutation { tags { add(input: {name: "t", data: \#(value)}) { name } } }"#,
            variables: [:], operationName: nil, viewer: nil)

        #expect(probe.current.writes == ["tags.add t"], "answer: \(answer)")
    }

    @Test(
        "a number in a variables text that does not fit is refused",
        arguments: [
            #"{"v": 99999999999999999999999}"#, #"{"v": 2147483648}"#, #"{"v": 1e999}"#, #"{"v": [{"a": -1e999}]}"#,
        ])
    func aNumberInAVariablesTextIsRefused(_ text: String) throws {
        let arguments = GeneratedContent(properties: ["query": "{ a }", "variables": text])

        #expect(GraphQLDocumentLimits.refusal(ofArguments: arguments)?.limit == .numberOutOfRange)
    }

    @Test(
        "a number in a variables text that fits is not refused, and a text in a string is no number",
        arguments: [#"{"v": 2147483647}"#, #"{"v": -1.5e308}"#, #"{"v": "99999999999999999999999 1e999"}"#])
    func aNumberInAVariablesTextThatFitsPasses(_ text: String) throws {
        let arguments = GeneratedContent(properties: ["query": "{ a }", "variables": text])

        #expect(GraphQLDocumentLimits.refusal(ofArguments: arguments) == nil)
    }

    @Test(
        "a default of a variable does not hide an argument from the gate of Extras, also under another name",
        arguments: ["id", "path", "file"])
    func aDefaultDoesNotHideAnArgumentFromAHostGate(_ key: String) async throws {
        let setup = FilesGraphTests.Setup()
        let tool = GraphQLTool(name: "files", description: "The files.", endpoint: setup.graph, checks: [ArgumentRule()])

        let answer = try await tool.call(
            arguments: GraphQLArguments(
                query: #"mutation($p: ID = "\#(Self.forbidden).txt") "#
                    + #"{ addFile(input: {\#(key): $p, content: "x"}) { id } }"#,
                variables: [:]))

        let made = setup.root.appendingPathComponent("\(Self.forbidden).txt")
        #expect(!FileManager.default.fileExists(atPath: made.path), "answer: \(answer)")
    }

    @Test(
        "a package endpoint refuses a call whose variables the gate of a host would read with another value",
        arguments: [
            (#"mutation($a: JSON = "x") { addTag(input: {name: "n", data: [$a]}) { name } }"#, [:]),
            (#"mutation($b: Boolean!) { addTag(input: {name: "n"}) @include(if: $b) { name } }"#, ["b": Map(1)]),
        ] as [(String, [String: Map])])
    func aValueThatTheGateReadsInAnotherWayIsRefused(_ query: String, _ variables: [String: Map]) throws {
        let endpoint = try Self.tags(CompositionProbe()).endpoint(nil)

        let refusal = GraphQLDocumentLimits.refusal(
            query: query, variables: variables, operationName: nil, on: endpoint)

        #expect(refusal?.code == GraphQLDocumentRefusal.cannotCheckCode)
    }

    @Test(
        "a number for a Boolean, which the engine reads as a truth value, is refused at a package endpoint",
        arguments: ["path", "folder", "dir"])
    func aNumberForABooleanIsRefused(_ key: String) throws {
        let query = #"mutation($r: Boolean) { removeFolder(input: {\#(key): "d", recursive: $r}) { path } }"#
        let graph = FilesGraphTests.Setup().graph
        let refusal = { (value: Map) in
            GraphQLDocumentLimits.refusal(query: query, variables: ["r": value], operationName: nil, on: graph)?.code
        }

        #expect(refusal(1) == GraphQLDocumentRefusal.cannotCheckCode)
        #expect(refusal(true) == nil)
    }

    @Test("an invalid document whose fragments spread each other under many fields gets the error of the engine")
    func anInvalidFanOutOfFragmentsEnds() async throws {
        let fields = { (spread: String) in (0..<10).map { index in "a\(index) { ...\(spread) }" }.joined(separator: " ") }
        let fragments = (1..<14).map { index in "fragment F\(index) on Query { \(fields("F\(index + 1)")) }" }
        let query = "{ ...F1 } " + fragments.joined(separator: " ") + " fragment F14 on Query { z }"

        let answer = try await Self.composed(CompositionProbe()).execute(
            query: query, variables: [:], operationName: nil, viewer: nil)

        #expect(answer.contains("\"errors\""), "answer: \(answer.prefix(500))")
    }

    @Test("the composed feed shows a rule the default of a variable that the call does not give")
    func theComposedFeedGateReadsADefault() async throws {
        let marks = ComposedGraphQLPrePassTests.marks
        let endpoint = try ComposedGraphQLEndpoint(
            groups: [CompositionGroups.notes(probe: CompositionProbe(), fieldMarks: marks)]
        ).with(session: nil, gate: ComposedGraphQLGate(checks: [ArgumentRule()]))

        let stream = try await endpoint.subscribe(
            query: #"subscription($a: String = "\#(Self.forbidden)") { notesChanged(after: $a) { cursor } }"#,
            variables: [:], operationName: nil, viewer: nil)
        var events = stream.makeAsyncIterator()
        let answer = try #require(try await events.next())

        #expect(answer.contains(ComposedGraphQLPrePassTests.ruleDeniedCode), "answer: \(answer)")
    }

    @Test("a variable that can be null for the one field of a OneOf object does not pass the check of the values")
    func aNullableVariableOfAOneOfObjectDoesNotPass() throws {
        let schema = try buildSchema(
            source: """
                directive @oneOf on INPUT_OBJECT
                input Choice @oneOf { a: String b: String }
                type Query { pick(choice: Choice): String }
                """)
        let document = try GraphQLDocumentLimits.parse("query($v: String) { pick(choice: {a: $v}) }")

        #expect(!GraphQLLiteralCheck.passes(document, on: schema))
    }

    @Test("the composed endpoint shows a rule the default of a variable that the call does not give")
    func composedGateReadsADefault() async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(probe).execute(
            query: #"mutation($t: String! = "\#(Self.forbidden)") { tags { add(input: {name: $t}) { name } } }"#,
            variables: [:], operationName: nil, viewer: nil)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains(ComposedGraphQLPrePassTests.ruleDeniedCode), "answer: \(answer)")
    }
}

// MARK: - The package of these cases

/// The input of the `addTag` of these cases: a name, a free `JSON` value and a list.
struct GateTagInput: Codable, Sendable {
    /// The name of the new tag.
    let name: String

    /// A free value of the `JSON` scalar.
    let data: Map?

    /// A list of texts.
    let labels: [String?]?
}

/// The resolver of the package of these cases.
struct GateTagsResolver: Sendable {
    /// The probe of the case.
    let probe: CompositionProbe

    /// Resolves `Query.tags`.
    func tags(context _: CompositionContext, arguments _: Graphiti.NoArguments) -> [CompositionTag] {
        []
    }

    /// Resolves `Mutation.addTag`, and records the write.
    func addTag(context _: CompositionContext, arguments: CompositionInputArguments<GateTagInput>) -> CompositionTag {
        probe.record { records in records.writes.append("tags.add \(arguments.input.name)") }
        return CompositionTag(name: arguments.input.name)
    }
}

/// The Graphiti engine of the package of these cases.
struct GateTagsAPI: API {
    /// The schema, built once.
    static let builtSchema = Result { try makeSchema() }

    /// The root resolver.
    let resolver: GateTagsResolver

    /// The schema.
    let schema: Schema<GateTagsResolver, CompositionContext>

    /// Builds the schema of the package.
    ///
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema() throws -> Schema<GateTagsResolver, CompositionContext> {
        try SchemaBuilder(GateTagsResolver.self, CompositionContext.self)
            .addToolkitScalars()
            .add {
                Type(CompositionTag.self, as: "Tag") {
                    Field("name", at: \.name)
                }
                Input(GateTagInput.self, as: "AddTagInput") {
                    InputField("name", at: \.name)
                    InputField("data", at: \.data)
                    InputField("labels", at: \.labels)
                }
            }
            .addQuery {
                Field("tags", at: GateTagsResolver.tags)
            }
            .addMutation {
                Field("addTag", at: GateTagsResolver.addTag) {
                    Argument("input", at: \.input)
                }
            }
            .build()
    }
}
