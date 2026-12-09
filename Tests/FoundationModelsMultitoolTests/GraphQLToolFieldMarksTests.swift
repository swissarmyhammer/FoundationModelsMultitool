// `GraphQLToolFieldMarksTests` — the selections of a table of marks
// (`GraphQLToolFieldMarks.marks`): a field keeps only the selections of the
// operations of its own set, as Extras `derivedFieldMarks` does.
//
// The marks read only the declarations of the operations of a tool over an
// empty directory, with a fixed time, so no case reads a clock.

import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the selections of `GraphQLToolFieldMarks.marks`.
@Suite("GraphQLToolFieldMarksTests")
struct GraphQLToolFieldMarksTests {
    /// The coordinate of the field of each case.
    private static let coordinate = "Mutation.updateSession"

    /// Gives the mark of a field with the set `edit session` and `tag
    /// session`, and some selections.
    ///
    /// - Parameter selections: The selections of the field.
    /// - Returns: The mark.
    private static func mark(selections: [GraphQLInputSelection]) throws -> GraphQLFieldMark {
        let tool = try SessionsTool(directory: InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) }))
        let marks = GraphQLToolFieldMarks.marks(
            [coordinate: [EditSession.opString, TagSession.opString]], tool: tool,
            selections: [coordinate: selections])
        return try #require(marks[coordinate])
    }

    @Test("a field keeps the selection of an operation of its set")
    func aSelectionOfTheSetStays() throws {
        let tag = GraphQLInputSelection(op: TagSession.opString, keys: ["addTags"])

        #expect(try Self.mark(selections: [tag]).selections == [tag])
    }

    @Test("a field drops the selection of an operation that is not in its set")
    func aSelectionOutsideTheSetIsDropped() throws {
        let untag = GraphQLInputSelection(op: UntagSession.opString, keys: ["removeTags"])

        #expect(try Self.mark(selections: [untag]).selections.isEmpty)
    }
}
