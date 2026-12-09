// `SessionsUpdateMarksTests` — the mark of `updateSession` depends on its
// input (card 01M9D64HP589KXNNB66RV2GCC5): one input object renames, pins and
// tags a session, so through `GraphQLGate` a tag-only or an untag-only update
// gives the check only that operation, and each other input fails closed to
// the whole set of the field.
//
// The gate reads the schema and the marks of the endpoint and runs no field,
// so no case changes a session.

import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the input-dependent mark of `updateSession`.
@Suite("SessionsUpdateMarksTests")
struct SessionsUpdateMarksTests {
    /// The operations of `updateSession`: the whole set of the field.
    private static let union: Set<String> = [EditSession.opString, TagSession.opString, UntagSession.opString]

    /// Gives the operations that the gate gives the check for one update of
    /// the session `s1`.
    ///
    /// - Parameter input: The fields of the input after `id`, in GraphQL.
    /// - Returns: The operations of the work of the field.
    private static func operations(of input: String) async throws -> [GraphQLFieldOperation] {
        try await GateFieldWork.operations(
            of: #"mutation { updateSession(input: {id: "s1", \#(input)}) { id } }"#,
            on: SessionsGraph.endpoint(of: InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) })))
    }

    @Test("a tag-only update is tag session")
    func aTagOnlyUpdateIsTheTag() async throws {
        #expect(try await Self.operations(of: #"addTags: ["a"]"#).map(\.op) == [TagSession.opString])
    }

    @Test("an untag-only update is untag session")
    func anUntagOnlyUpdateIsTheUntag() async throws {
        #expect(try await Self.operations(of: #"removeTags: ["a"]"#).map(\.op) == [UntagSession.opString])
    }

    @Test(
        "each other input carries the whole set of the field",
        arguments: [
            "",
            #"title: "other""#,
            "pinned: true",
            #"addTags: ["a"], title: "other""#,
            #"addTags: ["a"], removeTags: ["b"]"#,
        ])
    func eachOtherInputCarriesTheUnion(_ input: String) async throws {
        #expect(Set(try await Self.operations(of: input).map(\.op)) == Self.union)
    }
}
