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
/// The validator of GraphQL 4.4.0 stops its check of the literals at some values, so a document can carry each wrong
/// value after such a place and still validate. The gate of Extras and the doors of this package must then refuse the
/// call, and a rule must read the value that the resolver gets. Each case here is a document of that kind.
@Suite("GraphQLGateBypassTests", .ownsTemporaryDirectories)
struct GraphQLGateBypassTests {
    /// The text in an argument that the deny rule of these cases denies.
    private static let forbidden = "forbidden"

    /// A deny rule that reads the arguments: it denies each field whose arguments hold a text.
    private struct ArgumentRule: GraphQLFieldCheck {
        /// The denied text.
        var text = GraphQLGateBypassTests.forbidden

        /// Denies the field when its arguments, or the arguments of its root field, hold the denied text.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            work.argumentTexts.contains { arguments in arguments.contains(text) }
                ? ComposedGraphQLPrePassTests.denial : nil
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
        static let hugeInt = "99999999999999999999999"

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

    /// Runs a call as the root model, in a tool context. The gate refuses the mutation of a caller that it does not
    /// know, so a call with no context runs no mutation whatever its document is.
    private static func asModel(_ call: @Sendable () async throws -> String) async throws -> String {
        try await ToolContext.$current.withValue(LeasedSession(workingDirectory: nil).context) {
            try await call()
        }
    }

    /// The gate of a root run with a deny rule.
    private static func gate(_ checks: [any GraphQLFieldCheck] = [ArgumentRule()]) -> ComposedGraphQLGate {
        ComposedGraphQLGate(checks: checks, isChildRun: false, sessionGroups: nil, folderCheck: nil)
    }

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
            extraFields: GraphQLCatalogGroup.Fields(), declaredExtraFields: [], nameHints: [:], feeds: [:],
            fieldMarks: .none, descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: "tags"),
            endpoint: { _ in endpoint })
    }

    /// Runs a document on the composed endpoint of the group of ``tags(_:)``, as the root model.
    private static func composed(
        _ query: String, variables: [String: Map] = [:], operationName: String? = nil,
        probe: CompositionProbe, checks: [any GraphQLFieldCheck] = [ArgumentRule()]
    ) async throws -> String {
        let endpoint = try ComposedGraphQLEndpoint(groups: [tags(probe)], gate: gate(checks))
        return try await asModel {
            try await endpoint.execute(
                query: query, variables: variables, operationName: operationName, viewer: nil)
        }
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
        _ query: String, variables: [String: Map] = [:], operationName: String? = nil,
        in registry: MultiTool.Registry
    ) async throws -> String {
        let text = { (value: String) in String(decoding: try JSONEncoder().encode(value), as: UTF8.self) }
        // JavaScript has the value Infinity, which JSON has not.
        let pairs = variables.keys.sorted().map { name in "\(name): Infinity" }.joined(separator: ", ")
        let operation = try operationName.map { name in ", \(try text(name))" } ?? ""
        let call = "tools.graphql(\(try text(query)), {\(pairs)}\(operation))"
        let tool = MultiTool(registry: registry)
        return try await asModel {
            try await tool.call(
                arguments: RunCodeArguments(
                    code: "try { return await \(call); } catch (error) { return String(error); }"))
        }
    }

    /// Runs a call on an Extras `GraphQLTool` over the `files` endpoint of a setup, with the deny rule.
    private static func files(
        _ setup: FilesGraphTests.Setup, _ arguments: GraphQLArguments, denied: String = forbidden
    ) async throws -> String {
        let tool = GraphQLTool(
            name: "files", description: "The files.", endpoint: setup.graph, checks: [ArgumentRule(text: denied)],
            nameHints: [:])
        return try await asModel {
            try await tool.call(arguments: arguments)
        }
    }

    /// Tells if the file with the forbidden name is there.
    private static func madeForbiddenFile(in setup: FilesGraphTests.Setup) -> Bool {
        FileManager.default.fileExists(atPath: setup.root.appendingPathComponent("\(forbidden).txt").path)
    }

    // MARK: - The doors

    @Test("the composed endpoint refuses the call, and the mutation does not run", arguments: Shape.allCases)
    func composedEndpointRefuses(_ shape: Shape) async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(shape.document(Self.addTag), variables: shape.variables, probe: probe)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains("\"code\""), "answer: \(answer)")
    }

    @Test("a package endpoint behind the gate of Extras refuses the call", arguments: Shape.allCases)
    func packageEndpointRefuses(_ shape: Shape) async throws {
        let setup = FilesGraphTests.Setup()

        let answer = try await Self.files(
            setup, GraphQLArguments(query: shape.document(Self.addFile), variables: shape.variables))

        #expect(!Self.madeForbiddenFile(in: setup), "answer: \(answer)")
        #expect(answer.contains("\"code\""), "answer: \(answer)")
    }

    @Test("the model tool graphql refuses the call", arguments: Shape.allCases)
    func graphQLToolRefuses(_ shape: Shape) async throws {
        let probe = CompositionProbe()
        let registry = try Self.registry(probe, checks: [ArgumentRule()])
        let tool = try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)

        let answer = try await Self.asModel {
            try await tool.call(
                arguments: GraphQLArguments(query: shape.document(Self.addTag), variables: shape.variables))
        }

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains("\"code\""), "answer: \(answer)")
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

        let answer = try await Self.snippet(
            shape.document(Self.addTag), variables: shape.variables,
            in: try Self.registry(probe, checks: [], innerCallCheck: Self.denyChanges))

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
    }

    /// An inner-call check that denies each call that changes something.
    private static let denyChanges: InnerCallCheck = { call in
        call.facts.contains(.change) ? .deny(code: "RULE_DENIED", message: "A rule denies the call.") : .allow
    }

    /// The shape that a host proved: a list for the `JSON` scalar, at which the validator stops, then a denied
    /// field, then an integer that no `Int` holds.
    private static let threeAliases =
        #"mutation { tags { a: add(input: {name: "t", data: []}) { name } "#
        + #"add(input: {name: "\#(forbidden)"}) { name } "#
        + #"b: add(input: {name: "u", data: \#(Shape.hugeInt)}) { name } } }"#

    @Test("a list for a JSON value, then an integer that no Int holds, runs no field of the composed document")
    func theThreeAliasShapeRunsNothingInTheComposedEndpoint() async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(Self.threeAliases, probe: probe)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains("\"code\""), "answer: \(answer)")
    }

    @Test("tools.graphql runs no field of the document with that shape")
    func theThreeAliasShapeRunsNothingInASnippet() async throws {
        let probe = CompositionProbe()

        let answer = try await Self.snippet(Self.threeAliases, in: try Self.registry(probe, checks: [ArgumentRule()]))

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
    }

    @Test(
        "with a rule that matches nothing, the document runs, so the rule is what refuses it",
        arguments: [Shape.hugeInteger, .hugeFloat, .nestedHugeInteger, .nestedHugeFloat, .unsentListVariable])
    func theDocumentRunsWithNoMatchingRule(_ shape: Shape) async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(
            shape.document(Self.addTag), variables: shape.variables, probe: probe,
            checks: [ArgumentRule(text: "no-such-text")])

        #expect(probe.current.writes == ["tags.add \(Self.forbidden)"], "answer: \(answer)")
    }

    // MARK: - The numbers

    @Test(
        "a number that does not fit, and a value that is not valid after the break, get a coded refusal",
        arguments: [
            #"{ tags { list(first: 2147483648) { name } } }"#,
            #"{ tags { list(first: -2147483649) { name } } }"#,
            #"{ tags { list(first: 1e999) { name } } }"#,
            #"{ ... @include(if: true, x: {}) { tags { list(first: "x") { name } } } }"#,
        ])
    func theRefusalHasACode(_ query: String) async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(query, probe: probe)

        #expect(answer.contains("\"code\""), "answer: \(answer)")
        #expect(probe.current.runs.isEmpty, "answer: \(answer)")
    }

    @Test(
        "a number at the bounds, and an object or a list for a JSON value, still run",
        arguments: ["2147483647", "-2147483648", "1.5e308", "{a: [1]}", "[]", "{}"])
    func aValueThatFitsRuns(_ value: String) async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(
            #"mutation { tags { add(input: {name: "t", data: \#(value)}) { name } } }"#, probe: probe)

        #expect(probe.current.writes == ["tags.add t"], "answer: \(answer)")
    }

    @Test(
        "a number in a variables text that does not fit does not hide an argument from the rule",
        arguments: [Shape.hugeInt, "2147483648", "1e999", #"[{"a": -1e999}]"#])
    func aNumberInAVariablesTextDoesNotHideAnArgument(_ number: String) async throws {
        let setup = FilesGraphTests.Setup()
        let query =
            "mutation($p: ID!, $j: Int) { ... \(Shape.breaker) "
            + #"{ addFile(input: {id: $p, content: "x", junk: $j}) { id } } }"#
        let arguments = try GraphQLArguments(
            GeneratedContent(
                properties: ["query": query, "variables": #"{"p": "\#(Self.forbidden).txt", "j": \#(number)}"#]))

        let answer = try await Self.files(setup, arguments)

        #expect(!Self.madeForbiddenFile(in: setup), "answer: \(answer)")
        #expect(answer.contains("\"code\""), "answer: \(answer)")
    }

    /// Strings that hold a raw line break, quotes or brackets: a reader that loses its place in one of them does not
    /// see what comes after it.
    private static let strings = [
        "\"one\ntwo\"", "\"one\r\ntwo\"", "\"one\n}}}) \\\" two\"",
        "\"\"\"say \"hi\" and \"\" }}}\n\\\"\"\" more\"\"\"",
    ]

    @Test("a number after a string with a raw line break or with quotes does not run the mutation", arguments: strings)
    func aNumberAfterAStringIsRefused(_ string: String) async throws {
        let probe = CompositionProbe()
        let query =
            "mutation { ... \(Shape.breaker) { tags { add(input: {name: \"\(Self.forbidden)\", data: \(string), "
            + "junk: \(Shape.hugeInt)}) { name } } } }"

        let answer = try await Self.composed(query, probe: probe)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
    }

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
        let query = "{ a(s: \(string), t: \"x\n\(brackets) \(Shape.hugeInt)\") { b } }"

        #expect(GraphQLDocumentLimits.refusal(ofDocument: query) == nil)
    }

    // MARK: - The defaults

    @Test("a default of a variable does not hide an argument from the gate of Extras")
    func aDefaultDoesNotHideAnArgumentFromAHostGate() async throws {
        let setup = FilesGraphTests.Setup()

        let answer = try await Self.files(
            setup,
            GraphQLArguments(
                query: #"mutation($p: ID = "\#(Self.forbidden).txt") "#
                    + #"{ addFile(input: {id: $p, content: "x"}) { id } }"#,
                variables: [:]))

        #expect(!Self.madeForbiddenFile(in: setup), "answer: \(answer)")
        #expect(answer.contains(ComposedGraphQLPrePassTests.ruleDeniedCode), "answer: \(answer)")
    }

    @Test("the composed endpoint shows a rule the default of a variable that the call does not give")
    func composedGateReadsADefault() async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(
            #"mutation($t: String! = "\#(Self.forbidden)") { tags { add(input: {name: $t, data: {}}) { name } } }"#,
            probe: probe)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains(ComposedGraphQLPrePassTests.ruleDeniedCode), "answer: \(answer)")
    }

    @Test("the composed feed shows a rule the default of a variable that the call does not give")
    func theComposedFeedGateReadsADefault() async throws {
        let marks = ComposedGraphQLPrePassTests.marks
        let endpoint = try ComposedGraphQLEndpoint(
            groups: [CompositionGroups.notes(probe: CompositionProbe(), fieldMarks: marks)], gate: Self.gate())

        let stream = try await endpoint.subscribe(
            query: #"subscription($a: String = "\#(Self.forbidden)") { notesChanged(after: $a) { cursor } }"#,
            variables: [:], operationName: nil, viewer: nil)
        var events = stream.makeAsyncIterator()
        let answer = try #require(try await events.next())

        #expect(answer.contains(ComposedGraphQLPrePassTests.ruleDeniedCode), "answer: \(answer)")
    }

    /// Three operations with one variable name: only the mutation `Real` has the forbidden default.
    private static let decoyBesideMutation =
        #"mutation Decoy($t: String! = "harmless") { tags { add(input: {name: $t, data: {}}) { name } } } "#
        + #"mutation Real($t: String! = "\#(forbidden)") { tags { add(input: {name: $t, data: {}}) { name } } } "#
        + #"mutation Last($t: String! = "harmless") { tags { add(input: {name: $t, data: {}}) { name } } }"#

    @Test("the composed endpoint reads the defaults of the operation that runs, not of another one")
    func theDefaultsAreOfTheOperationThatRuns() async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(Self.decoyBesideMutation, operationName: "Real", probe: probe)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains(ComposedGraphQLPrePassTests.ruleDeniedCode), "answer: \(answer)")
    }

    @Test("a document with two operations and no operation name runs nothing")
    func twoOperationsWithNoNameRunNothing() async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(Self.decoyBesideMutation, probe: probe)

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains("\"errors\""), "answer: \(answer)")
    }

    @Test("a package endpoint behind a host gate does not take the default of another operation")
    func aHostGateDoesNotReadTheDefaultOfAnotherOperation() async throws {
        let setup = FilesGraphTests.Setup()
        let query =
            #"query Decoy($p: ID = "harmless") { file(id: $p) { id } } "#
            + #"mutation Real($p: ID = "\#(Self.forbidden).txt") { addFile(input: {id: $p, content: "x"}) { id } }"#

        let answer = try await Self.files(
            setup, GraphQLArguments(query: query, variables: [:], operationName: "Real"))

        #expect(!Self.madeForbiddenFile(in: setup), "answer: \(answer)")
    }

    @Test("the inner-call check gets the facts of the mutation that runs beside a query")
    func theFactsAreOfTheMutationThatRuns() async throws {
        let probe = CompositionProbe()
        let query =
            #"query Peek { tags { list { name } } } "#
            + #"mutation Real { tags { add(input: {name: "t", data: {}}) { name } } }"#

        let answer = try await Self.snippet(
            query, operationName: "Real", in: try Self.registry(probe, checks: [], innerCallCheck: Self.denyChanges))

        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
        #expect(answer.contains("RULE_DENIED"), "answer: \(answer)")
    }

    @Test("a decoy operation does not make a call that runs a harmless operation fail")
    func theArgumentsOfAnotherOperationDoNotCount() async throws {
        let probe = CompositionProbe()
        let query =
            #"mutation Other { tags { add(input: {name: "\#(Self.forbidden)", data: {}}) { name } } } "#
            + #"mutation Real { tags { add(input: {name: "t", data: {}}) { name } } }"#

        let answer = try await Self.composed(query, operationName: "Real", probe: probe)

        #expect(probe.current.writes == ["tags.add t"], "answer: \(answer)")
    }

    // MARK: - The values that the engine reads in another form

    @Test(
        "a rule reads a number for an ID as the string that the resolver gets",
        arguments: [
            (#"mutation { trashFile(input: {id: 2024}) { id } }"#, [:]),
            (#"mutation($p: ID!) { trashFile(input: {id: $p}) { id } }"#, ["p": Map(2024)]),
            (#"mutation($p: ID = 2024) { trashFile(input: {id: $p}) { id } }"#, [:]),
        ] as [(String, [String: Map])])
    func aRuleReadsANumberForAnID(_ query: String, _ variables: [String: Map]) async throws {
        let setup = FilesGraphTests.Setup()
        try setup.write("2024", text: "x")

        let answer = try await Self.files(
            setup, GraphQLArguments(query: query, variables: variables), denied: #""id":"2024""#)

        #expect(FileManager.default.fileExists(atPath: setup.root.appendingPathComponent("2024").path))
        #expect(answer.contains(ComposedGraphQLPrePassTests.ruleDeniedCode), "answer: \(answer)")
    }

    @Test(
        "a rule reads one value where a list goes as the list that the resolver gets",
        arguments: [
            (#"mutation { updateFile(input: {id: "a", find: "x", replace: ["y"]}) { id } }"#, [:]),
            (
                #"mutation($r: [String!]) { updateFile(input: {id: "a", find: ["x"], replace: $r}) { id } }"#,
                ["r": Map("y")]),
        ] as [(String, [String: Map])])
    func aRuleReadsOneValueForAList(_ query: String, _ variables: [String: Map]) async throws {
        let setup = FilesGraphTests.Setup()
        try setup.write("a", text: "x")
        let denied = query.contains(#"find: "x""#) ? #""find":["x"]"# : #""replace":["y"]"#

        let answer = try await Self.files(
            setup, GraphQLArguments(query: query, variables: variables), denied: denied)

        #expect(try String(contentsOf: setup.root.appendingPathComponent("a"), encoding: .utf8) == "x")
        #expect(answer.contains(ComposedGraphQLPrePassTests.ruleDeniedCode), "answer: \(answer)")
    }

    @Test("a rule reads a number for a Boolean as the truth value that the resolver gets")
    func aRuleReadsANumberForABoolean() async throws {
        let setup = FilesGraphTests.Setup()
        try setup.write("d/a", text: "x")

        let answer = try await Self.files(
            setup,
            GraphQLArguments(
                query: #"mutation($r: Boolean) { removeFolder(input: {path: "d", recursive: $r}) { path } }"#,
                variables: ["r": 1]),
            denied: #""recursive":true"#)

        #expect(FileManager.default.fileExists(atPath: setup.root.appendingPathComponent("d/a").path))
        #expect(answer.contains(ComposedGraphQLPrePassTests.ruleDeniedCode), "answer: \(answer)")
    }

    @Test(
        "a variable inside the literal of a JSON value does not give the resolver a value that the rule did not read",
        arguments: ["{dryRun: $m}", "[$m]", "[{a: [$m]}]"])
    func aVariableInsideAJSONLiteralDoesNotHideAValue(_ value: String) async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(
            #"mutation($m: JSON) { tags { add(input: {name: "t", data: \#(value)}) { name } } }"#,
            variables: ["m": .string(Self.forbidden)], probe: probe)

        #expect(!probe.current.writes.contains(GateTagsResolver.forbiddenData), "answer: \(answer)")
    }

    // MARK: - Two definitions with one name

    /// The engine runs the last of two fragments or operations with one name, and the validation of GraphQL 4.4.0
    /// does not report them.
    private static let doubledNames: [(String, String?)] = [
        (
            "mutation { tags { ...F } } "
                + #"fragment F on TagsMutation { add(input: {name: "harmless"}) { name } } "#
                + #"fragment F on TagsMutation { add(input: {name: "forbidden"}) { name } }"#, nil),
        (
            "mutation { tags { ...F } } "
                + #"fragment F on TagsMutation { add(input: {name: "forbidden"}) { name } } "#
                + #"fragment F on TagsMutation { add(input: {name: "harmless"}) { name } }"#, nil),
        (
            #"mutation M { tags { add(input: {name: "harmless"}) { name } } } "#
                + #"mutation M { tags { add(input: {name: "forbidden"}) { name } } }"#, "M"),
    ]

    /// The code of a document in which a name selects no one definition.
    private static let doubledNameCode = "GRAPHQL_VALIDATION_FAILED"

    @Test("two operations or two fragments with one name are refused, and no field runs", arguments: doubledNames)
    func aDoubledNameDoesNotHideAField(_ query: String, _ operationName: String?) async throws {
        let probe = CompositionProbe()

        let answer = try await Self.composed(query, operationName: operationName, probe: probe)

        #expect(answer.contains(Self.doubledNameCode), "answer: \(answer)")
        #expect(probe.current.writes.isEmpty, "answer: \(answer)")
    }

    @Test("two fragments with one name are refused at a package endpoint, and no field runs")
    func aDoubledFragmentDoesNotHideAFieldOfAPackage() async throws {
        let setup = FilesGraphTests.Setup()
        let query =
            "mutation { ...F } "
            + #"fragment F on Mutation { addFile(input: {id: "harmless", content: "x"}) { id } } "#
            + #"fragment F on Mutation { addFile(input: {id: "\#(Self.forbidden).txt", content: "x"}) { id } }"#

        let answer = try await Self.files(setup, GraphQLArguments(query: query, variables: [:]))

        #expect(answer.contains(Self.doubledNameCode), "answer: \(answer)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: setup.root.path).isEmpty, "answer: \(answer)")
    }

    /// The number of equal definitions at which the validation of GraphQL 4.4.0 ends the process: it keys a
    /// dictionary by a definition, which has a structural `==` and a hash of its identity.
    private static let equalDefinitions = 10

    /// Documents with ten equal definitions: operations with no name, operations with one name, and fragments.
    private static let equalDocuments: [(String, String?)] = {
        let repeated = { (definition: String) in
            Array(repeating: definition, count: equalDefinitions).joined(separator: " ")
        }
        return [
            (repeated("{ tags { list { name } } }"), nil),
            (repeated("query M { tags { list { name } } }"), "M"),
            ("{ tags { ...F } } " + repeated("fragment F on TagsQuery { list { name } }"), nil),
        ]
    }()

    @Test(
        "the composed endpoint refuses equal definitions before the engine reads them",
        arguments: equalDocuments)
    func equalDefinitionsAreRefusedAtTheComposedEndpoint(_ query: String, _ operationName: String?) async throws {
        let answer = try await Self.composed(query, operationName: operationName, probe: CompositionProbe())

        #expect(answer.contains("GRAPHQL_VALIDATION_FAILED"), "answer: \(answer)")
    }

    @Test("tools.graphql refuses equal definitions before the engine reads them", arguments: equalDocuments)
    func equalDefinitionsAreRefusedInASnippet(_ query: String, _ operationName: String?) async throws {
        let answer = try await Self.snippet(
            query, operationName: operationName, in: try Self.registry(CompositionProbe(), checks: []))

        #expect(answer.contains("GRAPHQL_VALIDATION_FAILED"), "answer: \(answer)")
    }

    @Test("a package endpoint of this package refuses equal operations before the engine reads them")
    func equalDefinitionsAreRefusedAtAPackageEndpoint() async throws {
        let graph = FilesGraphTests.Setup().graph
        let query = Array(repeating: "query M { cursor }", count: Self.equalDefinitions).joined(separator: " ")

        let answer = try await Self.asModel {
            try await graph.execute(query: query, variables: [:], operationName: "M", viewer: nil)
        }

        #expect(answer.contains("GRAPHQL_VALIDATION_FAILED"), "answer: \(answer)")
    }

    @Test(
        "a host tool that takes a document and has no endpoint does not get equal definitions",
        arguments: equalDocuments)
    func equalDefinitionsDoNotReachAHostTool(_ query: String, _ operationName: String?) async throws {
        let tool = DocumentRecordingTool()
        let registry = try MultiTool.Builder(mode: .open).addTool(tool).buildRegistry()
        let encoded = { (value: String) in String(decoding: try JSONEncoder().encode(value), as: UTF8.self) }
        let operation = try operationName.map { name in ", operationName: \(try encoded(name))" } ?? ""
        let call = "tools.\(tool.name)({query: \(try encoded(query))\(operation)})"

        let answer = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(code: "try { return await \(call); } catch (error) { return String(error); }"))

        #expect(tool.documents.withLock { documents in documents.isEmpty }, "answer: \(answer)")
        #expect(answer.contains(Self.doubledNameCode), "answer: \(answer)")
    }

    @Test("an invalid document whose fragments spread each other under many fields gets an error")
    func anInvalidFanOutOfFragmentsEnds() async throws {
        let fields = { (spread: String) in (0..<10).map { index in "a\(index) { ...\(spread) }" }.joined(separator: " ") }
        let fragments = (1..<14).map { index in "fragment F\(index) on Query { \(fields("F\(index + 1)")) }" }
        let query = "{ ...F1 } " + fragments.joined(separator: " ") + " fragment F14 on Query { z }"

        let answer = try await Self.composed(query, probe: CompositionProbe())

        #expect(answer.contains("\"errors\""), "answer: \(answer.prefix(500))")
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

    /// A count, so that the composed schema has the type `Int` for a variable.
    let count: Int?

    /// A ratio, so that the composed schema has the type `Float` for a variable.
    let ratio: Double?
}

/// The resolver of the package of these cases.
struct GateTagsResolver: Sendable {
    /// The write that records data that holds the forbidden text.
    static let forbiddenData = "tags.data forbidden"

    /// The probe of the case.
    let probe: CompositionProbe

    /// Resolves `Query.tags`.
    func tags(context _: CompositionContext, arguments _: Graphiti.NoArguments) -> [CompositionTag] {
        []
    }

    /// Resolves `Mutation.addTag`, and records the write, and the data when it holds the forbidden text.
    func addTag(context _: CompositionContext, arguments: CompositionInputArguments<GateTagInput>) -> CompositionTag {
        let input = arguments.input
        let holdsForbidden = String(describing: input.data).contains("forbidden")
        probe.record { records in
            records.writes.append("tags.add \(input.name)")
            if holdsForbidden {
                records.writes.append(Self.forbiddenData)
            }
        }
        return CompositionTag(name: input.name)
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
                    InputField("count", at: \.count)
                    InputField("ratio", at: \.ratio)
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
