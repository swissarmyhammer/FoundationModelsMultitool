import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for ``SearchArgument``: a search argument by another name, for example `commits(query:)` for
/// `commits(message:)` (default24b django__django-14915).
@Suite("A search argument by another name")
struct SearchArgumentTests {
    /// A schema with one field of one search argument, one of two, and one of none.
    static let sdl = """
        type Query {
          commits(message: String, first: Int): [String]
          files(query: String!, path: String): [String]
          both(query: String, pattern: String): [String]
          none(path: String): [String]
        }
        """

    @Test("a search word in place of the one search argument of a field becomes that argument",
        arguments: [
            ("{ commits(query: \"fix\") }", "{ commits(message: \"fix\") }"),
            ("{ commits(grep: \"fix\", first: 2) }", "{ commits(message: \"fix\", first: 2) }"),
            ("{ files(search: \"x\") }", "{ files(query: \"x\") }"),
            ("{ files(pattern: \"x\") }", "{ files(query: \"x\") }"),
        ])
    func searchWordBecomesTheArgument(query: String, expected: String) throws {
        let outcome = try #require(SearchArgument.matched(query, schema: try buildSchema(source: Self.sdl)))

        #expect(outcome.query == expected)
        #expect(outcome.warning.code == SearchArgument.warningCode)
    }

    @Test("a field with two search arguments, or none, or one that the call gives, is left alone",
        arguments: ["{ both(grep: \"x\") }", "{ none(query: \"x\") }", "{ commits(message: \"a\", query: \"b\") }"])
    func ambiguousFieldsAreLeftAlone(query: String) throws {
        #expect(SearchArgument.matched(query, schema: try buildSchema(source: Self.sdl)) == nil)
    }
}
