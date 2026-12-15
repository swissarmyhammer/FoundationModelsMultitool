import Testing

@testable import FoundationModelsMultitool

/// Coverage for the closers that a document with unclosed brackets gets (`UnclosedBrackets`).
@Suite("UnclosedBracketsTests")
struct UnclosedBracketsTests {
    @Test("a document one brace short gets the brace at the end")
    func oneBraceShort() {
        let mended = UnclosedBrackets.candidate(
            #"mutation { kanban { addComment(input: { task: "jvh94a1", body: "VERDICT: PASS." }) { author { name } } }"#)

        #expect(mended?.closers == "}")
        #expect(mended?.query.hasSuffix("} } }}") == true)
    }

    @Test("the closers close the open brackets from the inside out")
    func closersInOrder() {
        #expect(UnclosedBrackets.candidate("{ a(b: [1, 2")?.closers == "])}")
    }

    @Test("brackets in a string, a block string with an escaped quote, and a comment do not count")
    func stringsAndCommentsDoNotCount() {
        let query = """
            { a(b: "} \\" )", c: \"\"\"} \\\"\"\" ]\"\"\") # } ) ]
            { d
            """
        #expect(UnclosedBrackets.candidate(query)?.closers == "}}")
    }

    @Test("a document with each bracket closed gets no closers")
    func balancedDocument() {
        #expect(UnclosedBrackets.candidate("{ a { b } }") == nil)
    }

    @Test("a closer that does not match its opener gets no closers, and the hint names the counts")
    func mismatchedCloser() {
        #expect(UnclosedBrackets.candidate("{ a(b: 1 } ") == nil)
        #expect(UnclosedBrackets.hint("{ a(b: 1 } ") == "The document opens 1 `(` and closes 0.")
    }

    @Test("the hint says to add each missing closer at the end, and to remove an extra one")
    func hintWords() {
        #expect(
            UnclosedBrackets.hint("{ a { b { c }")
                == "The document opens 3 `{` and closes 1: add 2 `}` at the end.")
        #expect(UnclosedBrackets.hint("{ a } }") == "The document opens 1 `{` and closes 2: remove 1 `}`.")
        #expect(UnclosedBrackets.hint("{ a }") == nil)
    }

    @Test("a string with no closing quote gives no closers, and the hint says so")
    func unterminatedString() {
        #expect(UnclosedBrackets.candidate(#"{ a(b: "x) }"#) == nil)
        #expect(UnclosedBrackets.hint(#"{ a(b: "x) }"#)?.contains("string") == true)
    }

    /// `{ git { status { } } }` gave only 'Expected Name, found }' (default24b django__django-14855).
    @Test("an empty selection set gets a hint that names its place and says it needs a field")
    func emptySelectionHint() throws {
        let hint = try #require(UnclosedBrackets.hint("{ git { status { } } }"))

        #expect(hint.contains("line 1, column 16"), "hint: \(hint)")
        #expect(hint.contains("needs at least one field"), "hint: \(hint)")
    }

    @Test("an empty input object is no empty selection")
    func emptyInputObjectIsNoEmptySelection() {
        #expect(UnclosedBrackets.hint("mutation { notes { add(input: {}) { id } } }") == nil)
    }
}
