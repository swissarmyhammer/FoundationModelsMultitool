// `GraphQLRepeatedNameDoorTests` — a document in which a name selects no one
// definition is refused at each door (card ^6f2mhfh).
//
// `ValidationContext` of GraphQL 4.4.0 keys its dictionaries by a definition,
// which has a structural `==` and a hash of its identity. So the validation of
// ten equal operations, or of ten equal fragments, ends the process. The
// parse is safe. Extras refuses such a document at its door, and each door of
// this package gives the same code.
//
// A door that does not check does not fail a case: it ends the test process.

import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the refusal of a repeated operation or fragment name.
@Suite("GraphQLRepeatedNameDoorTests", .ownsTemporaryDirectories)
struct GraphQLRepeatedNameDoorTests {
    /// The code of the refusal.
    static let code = "GRAPHQL_VALIDATION_FAILED"

    /// The number of the equal definitions of a document.
    private static let copies = 10

    /// Documents with equal definitions: operations of one name, operations with no name, and fragments of one name.
    static let documents = [
        repeated("query M { __typename }"),
        repeated("{ __typename }"),
        "{ ...f } " + repeated("fragment f on Query { __typename }"),
    ]

    /// A definition ``copies`` times.
    ///
    /// - Parameter definition: The definition.
    /// - Returns: The document.
    private static func repeated(_ definition: String) -> String {
        Array(repeating: definition, count: copies).joined(separator: " ")
    }

    @Test(
        "a document with equal definitions is refused, and the process lives",
        arguments: GraphQLDocumentLimitDoorTests.Door.allCases, documents)
    func equalDefinitionsAreRefused(_ door: GraphQLDocumentLimitDoorTests.Door, _ document: String) async throws {
        let answer = try await GraphQLDocumentLimitDoorTests.answer(of: door, to: document)

        #expect(answer.contains(Self.code), "answer: \(answer.prefix(500))")
    }
}
