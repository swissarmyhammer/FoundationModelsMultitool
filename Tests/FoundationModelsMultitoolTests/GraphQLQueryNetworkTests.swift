// `GraphQLQueryNetworkTests` — a GraphQL query inside a `runCode` snippet has
// each fact of the fields that it selects, and `network` when it can use the
// network, so that a rule of a person about a fact selects it (card
// ^cw9cwjp).
//
// An endpoint of a host says what its fields do with its field marks. A query
// field of such an endpoint that no mark gives an operation is not known, so
// it can use the network. The cases use the test groups `notes` and `tags` of
// `ComposedGraphQLTestEndpoints.swift`, and the group `sessions` of this
// package, whose query `share` reads a share in iCloud.
//
// Each case runs a snippet through the check of the host before each call,
// with the rule "never use the network". A denied call does not run. No case
// sends a request or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the fact `network` of a GraphQL query of a snippet.
@Suite("GraphQLQueryNetworkTests")
struct GraphQLQueryNetworkTests {
    /// The result of a call that ran.
    private static let ran = "ran"

    /// The rule "never use the network".
    private static let neverNetwork = PersonRule(actions: [.network])

    /// What the mark of the query field `notes` of the group `notes` says.
    enum NotesMark: String, Sendable, CaseIterable {
        /// No mark.
        case none

        /// A mark with no operation.
        case noOperation

        /// A mark whose operation only reads.
        case reads

        /// A mark whose operation uses the network.
        case network

        /// The marks of the `notes` package with this mark of `notes`.
        var marks: GraphQLFieldMarks {
            let listing: GraphQLFieldMark
            switch self {
            case .none:
                return GraphQLFieldMarks([:])
            case .noOperation:
                listing = GraphQLFieldMark(operations: [])
            case .reads:
                listing = GraphQLFieldMark(operations: [Self.operation(facts: [.read])])
            case .network:
                listing = GraphQLFieldMark(operations: [Self.operation(facts: [.read, .network])])
            }
            return GraphQLFieldMarks(["Query.notes": listing])
        }

        /// The operation `list note` of the `notes` package, with some facts.
        private static func operation(facts: [OperationFact]) -> GraphQLFieldOperation {
            GraphQLFieldOperation(
                tool: CompositionMarks.notesTool,
                descriptor: OperationDescriptor(
                    verb: "list", noun: "note", opString: "list note", description: "List the notes.",
                    parameters: [], isReadOnly: true, facts: facts))
        }
    }

    /// The query of the notes, and the same query with aliases and a fragment.
    static let notesQueries = [
        "{ notes { list(first: 1) { items { id } } } }",
        "query { a: notes { ...F } } fragment F on NotesQuery { b: list(first: 1) { items { id } } }",
        "{ ... on Query { notes { ... on NotesQuery { list(first: 1) { items { id } } } } } }",
    ]

    /// Runs one document with `tools.graphql` in a snippet over some groups,
    /// with a rule of a person.
    ///
    /// - Parameters:
    ///   - document: The document, which holds no `\` and no `'`.
    ///   - groups: The groups of the registry.
    ///   - rule: The rule. The default is the rule about the network.
    /// - Returns: ``ran``, or the text of the error of the call.
    /// - Throws: An error of the mount or of the snippet.
    private static func run(
        _ document: String, over groups: [GraphQLCatalogGroup], under rule: PersonRule = neverNetwork
    ) async throws -> String {
        let registry = MultiTool.Registry(
            surface: APISurface(entries: []), tools: [:], graphQLGroups: groups, innerCallCheck: rule.check)
        let runCode = try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? MultiTool }.first)
        return try await runCode.call(
            arguments: RunCodeArguments(
                code: "try { await tools.graphql('\(document)'); return '\(ran)'; } "
                    + "catch (error) { return String(error); }"))
    }

    @Test(
        "a query of a host group whose field uses the network, or says nothing, has the fact network",
        arguments: [NotesMark.none, .noOperation, .network], notesQueries)
    func aHostQueryThatCanUseTheNetworkIsSelected(_ mark: NotesMark, document: String) async throws {
        let notes = try CompositionGroups.notes(probe: CompositionProbe(), fieldMarks: mark.marks)

        let output = try await Self.run(document, over: [notes])

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    @Test("a query of a host group whose field only reads has no fact network", arguments: notesQueries)
    func aHostQueryThatOnlyReadsRuns(_ document: String) async throws {
        let notes = try CompositionGroups.notes(probe: CompositionProbe(), fieldMarks: NotesMark.reads.marks)

        let output = try await Self.run(document, over: [notes])

        #expect(!output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    /// An operation of the mark of `notes`, and a fact of a rule that must
    /// select a query of it.
    struct MarkedFactCase: Sendable, CustomTestStringConvertible {
        /// The facts that the operation declares.
        let declared: [OperationFact]

        /// `true` when the operation only reads.
        let isReadOnly: Bool

        /// The fact of the rule.
        let fact: OperationFact

        /// The name of the case.
        var testDescription: String { "declared \(declared.map(\.rawValue)), actions [\(fact.rawValue)]" }
    }

    /// A read operation that sends, a read operation that deletes, and an
    /// operation of a query field that changes something and declares no
    /// facts: Extras gives it `change` only, so nothing says that it does not
    /// delete or send.
    static let markedFactCases = [
        MarkedFactCase(declared: [.read, .send], isReadOnly: true, fact: .send),
        MarkedFactCase(declared: [.read, .delete], isReadOnly: true, fact: .delete),
        MarkedFactCase(declared: [], isReadOnly: false, fact: .delete),
        MarkedFactCase(declared: [], isReadOnly: false, fact: .send),
    ]

    @Test("a query has each fact of the operations of its fields", arguments: markedFactCases)
    func aQueryHasTheFactsOfItsMarks(_ factCase: MarkedFactCase) async throws {
        let operation = GraphQLFieldOperation(
            tool: CompositionMarks.notesTool,
            descriptor: OperationDescriptor(
                verb: "list", noun: "note", opString: "list note", description: "List the notes.", parameters: [],
                isReadOnly: factCase.isReadOnly, facts: factCase.declared))
        let notes = try CompositionGroups.notes(
            probe: CompositionProbe(),
            fieldMarks: GraphQLFieldMarks(["Query.notes": GraphQLFieldMark(operations: [operation])]))

        let output = try await Self.run(
            Self.notesQueries[0], over: [notes], under: PersonRule(actions: [factCase.fact]))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    /// The group `sessions` over an empty directory.
    private static func sessions() -> GraphQLCatalogGroup {
        SessionsGraph.endpoint(of: InMemorySessionDirectory()).catalogGroup
    }

    @Test("a query of a share of this package has the fact network, also below a session and in a fragment")
    func aShareQueryUsesTheNetwork() async throws {
        let group = Self.sessions()
        let share = try #require(group.extraFields.query.first { $0.value == "share" }?.key)
        let documents = [
            #"{ sessions { \#(share)(id: "x") { url } } }"#,
            #"{ sessions { s: show(id: "x") { share { url } } } }"#,
            #"query { sessions { ...F } } fragment F on SessionsQuery { show(id: "x") { share { url } } }"#,
        ]

        for document in documents {
            let output = try await Self.run(document, over: [group])

            #expect(output.contains(PersonRule.deniedCode), "\(document): \(output)")
        }
    }

    /// A door of this line repairs a wrong spelling of a name before it runs
    /// the document, so the facts read the repaired names.
    @Test("a wrong spelling of a name does not hide the share of a session or a group of a host")
    func aRepairedNameKeepsItsFacts() async throws {
        let notes = try CompositionGroups.notes(probe: CompositionProbe(), fieldMarks: NotesMark.none.marks)
        let documents = [
            (#"{ Sessions { show(id: "x") { share { url } } } }"#, Self.sessions()),
            (#"{ sessions { show(id: "x") { Share { url } } } }"#, Self.sessions()),
            ("{ Notes { list(first: 1) { items { id } } } }", notes),
        ]

        for (document, group) in documents {
            let output = try await Self.run(document, over: [group])

            #expect(output.contains(PersonRule.deniedCode), "\(document): \(output)")
        }
    }

    @Test("a list of the sessions has no fact network")
    func aListOfTheSessionsRuns() async throws {
        let output = try await Self.run("{ sessions { list { items { id } } } }", over: [Self.sessions()])

        #expect(!output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    @Test(
        "a query of a GraphQL tool of a host whose field says nothing has the fact network, and a read has not",
        arguments: [true, false])
    func aGraphQLToolOfAHostIsSelected(saysNothing: Bool) async throws {
        let mark = saysNothing ? NotesMark.none : .reads
        let probe = CompositionProbe()
        let endpoint = CompositionEndpoint(
            name: "notes",
            engine: CompositionNotesAPI(
                resolver: CompositionNotesResolver(probe: probe), schema: try CompositionNotesAPI.builtSchema.get()),
            probe: probe, transaction: nil, fieldMarks: mark.marks)
        let tool = GraphQLTool(description: "The notes.", endpoint: endpoint, checks: [])
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(tool)
            .withInnerCallCheck(Self.neverNetwork.check)
            .buildRegistry()

        let output = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(
                code: "try { await tools.\(tool.name)({ query: '{ notes(first: 1) { items { id } } }' }); "
                    + "return '\(Self.ran)'; } catch (error) { return String(error); }"))

        #expect(output.contains(PersonRule.deniedCode) == saysNothing, "output: \(output)")
    }
}
