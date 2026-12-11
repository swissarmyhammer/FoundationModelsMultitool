import Foundation
import FoundationModels
import FoundationModelsExtras
import Graphiti
import GraphQL
import Synchronization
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
            work.argumentTexts.contains { $0.contains(GraphQLGateBypassTests.forbidden) } ? ComposedGraphQLPrePassTests.denial : nil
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
        var endpoint = CompositionEndpoint(
            name: "tags",
            engine: GateTagsAPI(resolver: GateTagsResolver(probe: probe), schema: try GateTagsAPI.builtSchema.get()),
            probe: probe, transaction: nil, fieldMarks: CompositionMarks.tags)
        // The gate reads each default as the resolver gets it, which the SDL of the schema cannot give.
        endpoint.givesExecutableSchema = true
        let gated = endpoint
        return GraphQLCatalogGroup(
            name: "tags", scope: .server, sdl: endpoint.schema,
            standardFields: GraphQLCatalogGroup.Fields(
                query: [GraphQLCatalogGroup.Standard.list: "tags"],
                mutation: [GraphQLCatalogGroup.Standard.add: "addTag"]),
            extraFields: GraphQLCatalogGroup.Fields(), declaredExtraFields: [], fieldAliases: [:], feeds: [:],
            fieldMarks: .none, descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: "tags"),
            endpoint: { _ in gated })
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

        #expect(refusal != nil)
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

        #expect(refusal(1) == DocumentLimitRefusal.cannotCheckCode)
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

        #expect(GraphQLLiteralCheck.refusal(of: document, on: schema) == .uncheckedValue)
    }

    @Test(
        "a value that the engine changes to another form is refused: a number for an ID, one value for a list",
        arguments: [
            (#"mutation { trashFile(input: {id: 2024}) { id } }"#, [:]),
            (#"mutation($p: ID!) { trashFile(input: {id: $p}) { id } }"#, ["p": Map(2024)]),
            (#"mutation($p: ID = 2024) { trashFile(input: {id: $p}) { id } }"#, [:]),
            (#"mutation { updateFile(input: {id: "a", find: "x", replace: "y"}) { id } }"#, [:]),
            (#"mutation($r: [String!]) { updateFile(input: {id: "a", find: ["x"], replace: $r}) { id } }"#, ["r": Map("y")]),
        ] as [(String, [String: Map])])
    func aValueThatTheEngineChangesIsRefused(_ query: String, _ variables: [String: Map]) {
        let graph = FilesGraphTests.Setup().graph

        #expect(
            GraphQLDocumentLimits.refusal(query: query, variables: variables, operationName: nil, on: graph) != nil)
    }

    /// The document of a variable whose default is the id of a file, with no value in the call.
    private static let defaultedID = #"mutation($p: ID = "a") { trashFile(input: {id: $p}) { id } }"#

    @Test("a call at a package door whose variable has a default reaches the rule with that default")
    func theRuleReceivesTheDefaultOfAVariable() async throws {
        let graph = FilesGraphTests.Setup().graph
        let check = ComposedGraphQLPrePassTests.RecordingCheck()

        let refusal = GraphQLDocumentLimits.refusal(
            query: Self.defaultedID, variables: [:], operationName: nil, on: graph)
        let denial = await GraphQLGate.check(
            query: Self.defaultedID, variables: [:], operationName: nil, endpoint: graph, viewer: nil,
            checks: [check])

        #expect(refusal == nil && denial == nil, "refusal: \(String(describing: refusal)), denial: \(String(describing: denial))")
        let work = try #require(check.works.first)
        #expect(work.fieldArgumentsJSON.contains(#""id":"a""#), "field: \(work.fieldArgumentsJSON)")
        #expect(work.rootArgumentsJSON.contains(#""id":"a""#), "root: \(work.rootArgumentsJSON)")
    }

    /// The `tags` endpoint of these cases.
    ///
    /// - Parameters:
    ///   - probe: The probe of the case.
    ///   - givesExecutableSchema: `true` when the endpoint gives the schema that runs its documents, and `false` for an
    ///     endpoint with only the SDL.
    private static func tagsEndpoint(
        _ probe: CompositionProbe, givesExecutableSchema: Bool
    ) throws -> CompositionEndpoint<GateTagsAPI> {
        var endpoint = CompositionEndpoint(
            name: "tags",
            engine: GateTagsAPI(resolver: GateTagsResolver(probe: probe), schema: try GateTagsAPI.builtSchema.get()),
            probe: probe, transaction: nil, fieldMarks: CompositionMarks.tags)
        endpoint.givesExecutableSchema = givesExecutableSchema
        return endpoint
    }

    @Test(
        "the gate denies a field that reads a default of the schema when the endpoint gives no schema that runs",
        arguments: [false, true])
    func aMissingExecutableSchemaDeniesADefault(_ givesExecutableSchema: Bool) async throws {
        let endpoint = try Self.tagsEndpoint(CompositionProbe(), givesExecutableSchema: givesExecutableSchema)
        let check = ComposedGraphQLPrePassTests.RecordingCheck()

        let denial = await GraphQLGate.check(
            query: #"mutation { addTag(input: {name: "n"}) { name } }"#, variables: [:], operationName: nil,
            endpoint: endpoint, viewer: nil, checks: [check])

        #expect(
            givesExecutableSchema
                ? denial == nil && !check.works.isEmpty
                : denial?.code == DocumentLimitRefusal.cannotCheckCode && check.works.isEmpty,
            "denial: \(String(describing: denial))")
    }

    @Test(
        "the refusal of a valid form tells a model the exact form to write",
        arguments: [
            (#"mutation { trashFile(input: {id: 2024}) { id } }"#, #"write "2024", not 2024"#),
            (#"mutation { updateFile(input: {id: "a", find: "x", replace: ["y"]}) { id } }"#, #"write ["x"], not "x""#),
        ])
    func theCorrectiveSaysTheFormToWrite(_ query: String, _ form: String) {
        let refusal = GraphQLDocumentLimits.refusal(
            query: query, variables: [:], operationName: nil, on: FilesGraphTests.Setup().graph)

        #expect(refusal?.code == DocumentLimitRefusal.cannotCheckCode)
        #expect(refusal?.correction?.contains(form) == true, "correction: \(refusal?.correction ?? "none")")
    }

    @Test("the refusal of a variable inside a JSON literal tells a model to send the whole value as one variable")
    func theCorrectiveOfAJSONLiteralSaysTheFormToWrite() async throws {
        let answer = try await Self.composed(CompositionProbe()).execute(
            query: #"mutation($m: JSON) { tags { add(input: {name: "t", data: {a: $m}}) { name } } }"#,
            variables: ["m": true], operationName: nil, viewer: nil)

        #expect(answer.contains("Send the whole JSON value as one variable"), "answer: \(answer)")
    }

    @Test(
        "two operations or two fragments with one name are refused: the engine takes the last, the gate the first",
        arguments: [
            (
                "mutation { ...F } "
                    + #"fragment F on Mutation { addTag(input: {name: "harmless"}) { name } } "#
                    + #"fragment F on Mutation { addTag(input: {name: "forbidden"}) { name } }"#, nil),
            (
                #"mutation M { addTag(input: {name: "harmless"}) { name } } "#
                    + #"mutation M { addTag(input: {name: "forbidden"}) { name } }"#, "M"),
        ] as [(String, String?)])
    func aNameThatTwoDefinitionsHaveIsRefused(_ query: String, _ operationName: String?) throws {
        let endpoint = try Self.tags(CompositionProbe()).endpoint(nil)

        let refusal = GraphQLDocumentLimits.refusal(
            query: query, variables: [:], operationName: operationName, on: endpoint)

        #expect(refusal?.limit == .unclearDefinitionName)
    }

    /// The number of copies of one definition in the documents of ``UnclearDocument``. Two equal definitions can
    /// already end the process, but not in each process: the validation of GraphQL 4.4.0 keys a dictionary by a
    /// definition, which has a structural `==` and a hash of its identity. With ten copies it ends in most processes.
    private static let equalDefinitions = 10

    /// One document in which a name selects no one definition.
    enum UnclearDocument: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// Equal operations with no name.
        case equalUnnamedOperations
        /// Equal operations with one name.
        case equalNamedOperations
        /// Equal fragments.
        case equalFragments
        /// Equal operations with a raw line break in a string, which the name rewrite of Extras repairs.
        case rawNewlineOperations
        /// An operation with no name beside a named one.
        case unnamedBesideNamed

        var testDescription: String { rawValue }

        /// The document.
        var query: String {
            let repeated = { (definition: String) in
                Array(repeating: definition, count: GraphQLGateBypassTests.equalDefinitions).joined(separator: " ")
            }
            return switch self {
            case .equalUnnamedOperations: repeated("{ __typename }")
            case .equalNamedOperations: repeated("query M { __typename }")
            case .equalFragments: "{ ...F } " + repeated("fragment F on Query { __typename }")
            case .rawNewlineOperations: repeated("{ __typename(x: \"one\ntwo\") }")
            case .unnamedBesideNamed: "{ __typename } query M { __typename }"
            }
        }
    }

    /// Tells if an answer is the refusal of a name that selects no one definition, and not an error of the engine: the
    /// refusal of this package, or the refusal of the door of Extras (`GraphQLTool`), which a tool of Extras gives
    /// first. Both have the code of a failed validation.
    private static func refusesTheNames(_ answer: String) throws -> Bool {
        let own = try #require(DocumentLimitRefusal(limit: .unclearDefinitionName).correction)
        let ofExtras: [FoundationModelsExtras.GraphQLDocumentRefusal] = [
            .anonymousOperationNotAlone, .duplicateOperationName("M"), .duplicateFragmentName("F"),
        ]
        let corrections = [own] + ofExtras.compactMap(\.correction)
        return corrections.contains(where: answer.contains)
            && answer.contains(GraphQLToolkitError.graphQLValidationFailed(detail: "").code)
    }

    /// Gives the first response of a stream.
    private static func first(of stream: AsyncThrowingStream<String, Error>) async throws -> String {
        var responses = stream.makeAsyncIterator()
        return try #require(try await responses.next())
    }

    @Test("the composed endpoint refuses unclear names before the engine reads them", arguments: UnclearDocument.allCases)
    func theComposedEndpointRefusesUnclearNames(_ document: UnclearDocument) async throws {
        let answer = try await Self.composed(CompositionProbe()).execute(
            query: document.query, variables: [:], operationName: nil, viewer: nil)

        #expect(try Self.refusesTheNames(answer), "answer: \(answer)")
    }

    @Test("a composed subscription refuses unclear names before the engine reads them", arguments: UnclearDocument.allCases)
    func aComposedSubscriptionRefusesUnclearNames(_ document: UnclearDocument) async throws {
        let stream = try await Self.composed(CompositionProbe()).subscribe(
            query: document.query, variables: [:], operationName: nil, viewer: nil)

        let answer = try await Self.first(of: stream)

        #expect(try Self.refusesTheNames(answer), "answer: \(answer)")
    }

    @Test("the model tool graphql refuses unclear names before the engine reads them", arguments: UnclearDocument.allCases)
    func theModelToolRefusesUnclearNames(_ document: UnclearDocument) async throws {
        let sessionTools = try Self.registry(CompositionProbe(), checks: []).makeSessionTools(selection: nil)
        let tool = try #require(sessionTools.compactMap { $0 as? UnifiedGraphQLTool }.first)

        let answer = try await tool.call(
            arguments: GraphQLArguments(query: document.query, variables: [:], operationName: nil))

        #expect(try Self.refusesTheNames(answer), "answer: \(answer)")
    }

    @Test("tools.graphql refuses unclear names before the engine reads them", arguments: UnclearDocument.allCases)
    func aSnippetRefusesUnclearNames(_ document: UnclearDocument) async throws {
        let answer = try await Self.snippet(
            document.query, variables: [:], in: try Self.registry(CompositionProbe(), checks: []))

        #expect(try Self.refusesTheNames(answer), "answer: \(answer)")
    }

    @Test("a package endpoint refuses unclear names before the engine reads them", arguments: UnclearDocument.allCases)
    func aPackageEndpointRefusesUnclearNames(_ document: UnclearDocument) async throws {
        let answer = try await FilesGraphTests.Setup().graph.execute(
            query: document.query, variables: [:], operationName: nil, viewer: nil)

        #expect(try Self.refusesTheNames(answer), "answer: \(answer)")
    }

    @Test(
        "a subscription of a package endpoint refuses unclear names before the engine reads them",
        arguments: UnclearDocument.allCases)
    func aPackageSubscriptionRefusesUnclearNames(_ document: UnclearDocument) async throws {
        let stream = try await FilesGraphTests.Setup().graph.subscribe(
            query: document.query, variables: [:], operationName: nil, viewer: nil)

        let answer = try await Self.first(of: stream)

        #expect(try Self.refusesTheNames(answer), "answer: \(answer)")
    }

    @Test(
        "a host tool that takes a document and has no endpoint does not get unclear names",
        arguments: UnclearDocument.allCases)
    func unclearNamesDoNotReachAHostTool(_ document: UnclearDocument) async throws {
        let tool = DocumentRecordingTool()
        let registry = try MultiTool.Builder(mode: .open).addTool(tool).buildRegistry()
        let text = String(decoding: try JSONEncoder().encode(document.query), as: UTF8.self)
        let call = "tools.\(tool.name)({query: \(text)})"

        let answer = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(code: "try { return await \(call); } catch (error) { return String(error); }"))

        #expect(tool.documents.withLock { documents in documents.isEmpty }, "answer: \(answer)")
        #expect(answer.contains(GraphQLToolkitError.graphQLValidationFailed(detail: "").code), "answer: \(answer)")
    }

    @Test(
        "a variable inside the literal of a JSON value, which the engine does not read, is refused",
        arguments: ["{dryRun: $m}", "[$m]", "[{a: [$m]}]"])
    func aVariableInsideAJSONLiteralIsRefused(_ value: String) async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(probe).execute(
            query: #"mutation($m: JSON) { tags { add(input: {name: "t", data: \#(value)}) { name } } }"#,
            variables: ["m": true], operationName: nil, viewer: nil)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
    }

    /// Two operations with one variable name: the query that does not run has a harmless default, and the mutation
    /// that runs has the forbidden one.
    private static let decoyBesideMutation =
        #"query Decoy($t: String = "harmless") { tags { list { name } } } "#
        + #"mutation Real($t: String! = "\#(forbidden)") { tags { add(input: {name: $t}) { name } } } "#
        + #"query Last($t: String = "harmless") { tags { list { name } } }"#

    @Test("the composed endpoint reads the defaults of the operation that runs, not of another one")
    func theDefaultsAreOfTheOperationThatRuns() async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(probe).execute(
            query: Self.decoyBesideMutation, variables: [:], operationName: "Real", viewer: nil)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains(ComposedGraphQLPrePassTests.ruleDeniedCode), "answer: \(answer)")
    }

    @Test("a document with two operations and no operation name runs nothing")
    func twoOperationsWithNoNameRunNothing() async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(probe).execute(
            query: Self.decoyBesideMutation, variables: [:], operationName: nil, viewer: nil)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains("\"errors\""), "answer: \(answer)")
    }

    @Test("a package endpoint behind a host gate does not take the default of another operation")
    func aHostGateDoesNotReadTheDefaultOfAnotherOperation() async throws {
        let setup = FilesGraphTests.Setup()
        let tool = GraphQLTool(name: "files", description: "The files.", endpoint: setup.graph, checks: [ArgumentRule()])
        let query =
            #"query Decoy($p: ID = "harmless") { file(id: $p) { id } } "#
            + #"mutation Real($p: ID = "\#(Self.forbidden).txt") { addFile(input: {id: $p, content: "x"}) { id } }"#

        let answer = try await tool.call(
            arguments: GraphQLArguments(query: query, variables: [:], operationName: "Real"))

        let made = setup.root.appendingPathComponent("\(Self.forbidden).txt")
        #expect(!FileManager.default.fileExists(atPath: made.path), "answer: \(answer)")
    }

    @Test("the inner-call check gets the facts of the mutation that runs beside a query")
    func theFactsAreOfTheMutationThatRuns() async throws {
        let probe = CompositionProbe()
        let denyChanges: InnerCallCheck = { call in
            call.facts.contains(.change) ? .deny(code: "RULE_DENIED", message: "A rule denies the call.") : .allow
        }
        let query = String(decoding: try JSONEncoder().encode(Self.decoyBesideMutation), as: UTF8.self)

        let answer = try await MultiTool(registry: try Self.registry(probe, checks: [], innerCallCheck: denyChanges))
            .call(
                arguments: RunCodeArguments(
                    code: "try { return await tools.graphql(\(query), {}, \"Real\"); } catch (e) { return String(e); }"))

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains("RULE_DENIED"), "answer: \(answer)")
    }

    @Test("a decoy operation does not make a call that runs a harmless operation fail")
    func theArgumentsOfAnotherOperationDoNotCount() async throws {
        let probe = CompositionProbe()
        let query =
            #"query Other($v: JSON) { tags { list { name } } } "#
            + #"mutation Real { tags { add(input: {name: "t"}) { name } } }"#

        let answer = try await Self.composed(probe).execute(
            query: query, variables: [:], operationName: "Real", viewer: nil)

        #expect(probe.current.writes == ["tags.add t"], "answer: \(answer)")
    }

    /// Strings that the name rewrite of Extras reads past, before the engine: a quoted string with a raw line break
    /// (LF, CR LF), which the rewrite repairs, and a block string with quotes and brackets.
    private static let strings = [
        "\"one\ntwo\"", "\"one\r\ntwo\"", "\"one\n}}}) \\\" two\"",
        "\"\"\"say \"hi\" and \"\" }}}\n\\\"\"\" more\"\"\"",
    ]

    @Test(
        "the depth after a string with a raw line break or with quotes is counted, and the document is refused",
        arguments: strings)
    func theScanReadsPastAString(_ string: String) {
        let query = "{ a(s: \(string)) \(GraphQLDocumentLimitDoorTests.selections(60)) }"

        #expect(GraphQLDocumentLimits.refusal(ofDocument: query)?.limit == .selectionDepth)
    }

    @Test("a bracket inside such a string does not count, so a document in the limits passes", arguments: strings)
    func theScanDoesNotCountInsideAString(_ string: String) {
        let brackets = String(repeating: "{", count: 60)
        let query = "{ a(s: \(string), t: \"x\n\(brackets) 99999999999999999999999\") { b } }"

        #expect(GraphQLDocumentLimits.refusal(ofDocument: query) == nil)
    }

    @Test("a number after a string with a raw line break is still refused", arguments: strings)
    func theScanReadsANumberAfterAString(_ string: String) {
        let query = "{ a(s: \(string), n: 99999999999999999999999) { b } }"

        #expect(GraphQLDocumentLimits.refusal(ofDocument: query)?.limit == .numberOutOfRange)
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

// MARK: - The host tool of these cases

/// A host tool that takes `GraphQLArguments` and gives no endpoint, so it runs the document by its own means. It
/// records each document that it gets.
final class DocumentRecordingTool: Tool {
    /// The name of the tool.
    let name = "hostDocument"

    /// The description of the tool.
    let description = "Runs one GraphQL document."

    /// The schema of the arguments.
    var parameters: GenerationSchema {
        GraphQLArguments.generationSchema
    }

    /// The documents of the calls.
    let documents = Mutex<[String]>([])

    /// Records the document of one call.
    func call(arguments: GraphQLArguments) async throws -> String {
        documents.withLock { documents in documents.append(arguments.query) }
        return "ran"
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
