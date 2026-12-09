import Testing

@testable import FoundationModelsMultitool

/// Coverage for ``PatternSet``, the Aho-Corasick automaton that
/// ``ToolReturnLedger`` reads its two sides with.
///
/// The cases need the failure links of the automaton: a match that starts
/// after the first byte of a partial match, and a pattern that is a suffix of
/// another pattern.
@Suite("PatternSet")
struct PatternSetTests {
    @Test("a match that starts inside a partial match of another pattern is found")
    func aMatchInsideAPartialMatchIsFound() {
        #expect(PatternSet(["he", "she", "his", "hers"]).isAnyPattern(in: "ushers"))
    }

    @Test("a pattern found only through a failure link is found")
    func aPatternFoundThroughAFailureLinkIsFound() {
        #expect(PatternSet(["abcd", "bce"]).isAnyPattern(in: "abce"))
    }

    @Test("a pattern that is a suffix of another pattern is found inside a partial match")
    func aSuffixPatternIsFound() {
        #expect(PatternSet(["abcx", "bc"]).isAnyPattern(in: "zabcz"))
    }

    @Test("a text that holds no pattern gives false")
    func aTextWithNoPatternGivesFalse() {
        #expect(!PatternSet(["abcd", "bce"]).isAnyPattern(in: "abcbcd"))
    }

    @Test("an empty pattern is inside each text")
    func anEmptyPatternIsInsideEachText() {
        #expect(PatternSet([""]).isAnyPattern(in: ""))
    }

    @Test("an empty set of patterns is inside no text")
    func anEmptySetIsInsideNoText() {
        #expect(!PatternSet([String]()).isAnyPattern(in: "anything"))
    }

    @Test("a multibyte pattern is found in a multibyte text")
    func aMultibytePatternIsFound() {
        #expect(PatternSet(["\u{E9}t\u{E9}", "\u{1F600}"]).isAnyPattern(in: "un \u{E9}t\u{E9} chaud"))
    }
}
