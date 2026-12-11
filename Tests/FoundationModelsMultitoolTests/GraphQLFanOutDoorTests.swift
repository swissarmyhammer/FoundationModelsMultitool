// `GraphQLFanOutDoorTests` — a document whose fragments spread each other many times ends at each reader of a
// document of this package, with an answer (review of ^9jk4r5j).
//
// 24 fragments that each spread the next one 3 times are 3 to the power of 23 spreads written out. A reader that
// walks a spread each time that it meets it does not end. The ceiling of Extras refuses such a document with
// `DOCUMENT_TOO_LARGE` before the rewrite is read, and each reader here must end, whether it walks the document
// before or after that refusal.

import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests of the readers of a document, with a fan-out of fragments.
@Suite("GraphQLFanOutDoorTests", .ownsTemporaryDirectories)
struct GraphQLFanOutDoorTests {
    /// The document: each fragment spreads the next one three times.
    private static let document = "{ ...f1 } " + GraphQLDocumentLimitDoorTests.fanOut(on: "Query", ending: "__typename")

    @Test("each door ends with an answer for a fan-out of fragments", .timeLimit(.minutes(1)),
        arguments: GraphQLDocumentLimitDoorTests.Door.allCases)
    func eachDoorEnds(_ door: GraphQLDocumentLimitDoorTests.Door) async throws {
        let answer = try await GraphQLDocumentLimitDoorTests.answer(of: door, to: Self.document)

        #expect(!answer.isEmpty)
    }

    @Test("the refusal of a call of a tool ends for a fan-out of fragments", .timeLimit(.minutes(1)))
    func theRefusalOfACallEnds() throws {
        let tool = try GraphQLDocumentLimitDoorTests.extrasTool()
        let content = GraphQLArguments(query: Self.document).generatedContent

        let refusal = GraphQLDocumentLimits.refusal(ofCall: tool, arguments: content)

        #expect(refusal == nil || refusal?.code.isEmpty == false)
    }

    @Test("the facts of a query end for a fan-out of fragments", .timeLimit(.minutes(1)))
    func theFactsEnd() throws {
        let endpoint = try GraphQLDocumentLimitDoorTests.composed()

        let facts = GraphQLQueryFacts.facts(of: GraphQLArguments(query: Self.document), on: endpoint)

        #expect(!facts.isEmpty)
    }

    @Test("the check of a secret value ends for a fan-out of fragments", .timeLimit(.minutes(1)))
    func theSecretCheckEnds() throws {
        let endpoint = try GraphQLDocumentLimitDoorTests.composed()

        _ = try ModelSecretValueCheck.refusal(
            query: Self.document, variables: ["x": "y"], operationName: nil, viewer: nil,
            schema: endpoint.composed.schema, rules: endpoint.nameRules)
    }

    @Test("the check of an empty enum ends for a fan-out of fragments", .timeLimit(.minutes(1)))
    func theEmptyEnumCheckEnds() throws {
        let endpoint = try GraphQLDocumentLimitDoorTests.composed()

        _ = GraphQLEmptyEnumCheck.givesEmptyEnumValue(
            query: Self.document, variables: ["x": "y"], operationName: nil, rules: endpoint.nameRules,
            schema: { endpoint.composed.schema })
    }
}
