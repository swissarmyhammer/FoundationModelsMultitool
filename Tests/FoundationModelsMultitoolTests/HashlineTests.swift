import Foundation
import Testing

@testable import FoundationModelsMultitool

/// Golden-vector and behavioral tests for the ``Hashline`` module.
///
/// This suite is a port of the sibling FileTool suite. The golden fixtures in
/// `FilesGoldens/hashline-golden.json` come directly from the Rust
/// `swissarmyhammer-hashline` crate (per-line `crc32fast` hash, `tag`
/// line-ending preservation, `parse_anchor`, `resolve_anchor_in`) plus the
/// `md5`-based whole-file freshness token from `swissarmyhammer-tools`'
/// `shared_utils::whole_file_hash`. Assertion of the Swift port against them
/// pins the cross-tool anchor dialect: an anchor that the Rust `files` tool
/// emits must parse identically here, and the reverse also holds. The
/// resolution differs on purpose: the vectors of a line that moved with no
/// text expect no line here (card ^442p8ys).
@Suite struct HashlineTests {
    // MARK: Golden fixture model

    private struct Golden: Decodable {
        struct HashLineCase: Decodable {
            let input: String
            let hash: UInt8
            let rendered: String
        }
        struct TagCase: Decodable {
            let content: String
            let startLine: Int
            let expected: String
        }
        struct WholeFileCase: Decodable {
            let content: String
            let expected: String
        }
        struct AnchorResult: Decodable {
            let line: Int
            let hash: UInt8
        }
        struct ParseCase: Decodable {
            let input: String
            let result: AnchorResult?
        }
        struct ResolveCase: Decodable {
            let content: String
            let line: Int
            let hash: UInt8
            let text: String?
            let expected: Int?
        }
        let hashLine: [HashLineCase]
        let tag: [TagCase]
        let wholeFileHash: [WholeFileCase]
        let parseAnchor: [ParseCase]
        let resolveAnchor: [ResolveCase]
    }

    private static func loadGolden() throws -> Golden {
        try TestResource.bundledJSON(Golden.self, named: "hashline-golden", in: "FilesGoldens")
    }

    // MARK: Golden-vector parity (cross-tool anchor dialect)

    @Test func hashLineMatchesRustGoldenVectors() throws {
        for c in try Self.loadGolden().hashLine {
            #expect(
                Hashline.hashLine(c.input) == c.hash,
                "hashLine(\(c.input.debugDescription)) should be \(c.hash)"
            )
            #expect(
                Hashline.renderHash(Hashline.hashLine(c.input)) == c.rendered,
                "renderHash for \(c.input.debugDescription) should be \(c.rendered)"
            )
        }
    }

    @Test func tagMatchesRustGoldenVectors() throws {
        for c in try Self.loadGolden().tag {
            #expect(
                Hashline.tag(lines: c.content, startingAtLine: c.startLine) == c.expected,
                "tag(\(c.content.debugDescription), \(c.startLine)) mismatch"
            )
        }
    }

    @Test func wholeFileHashMatchesRustGoldenVectors() throws {
        for c in try Self.loadGolden().wholeFileHash {
            let bytes = Data(c.content.utf8)
            #expect(
                Hashline.wholeFileHash(bytes: bytes) == c.expected,
                "wholeFileHash(\(c.content.debugDescription)) mismatch"
            )
        }
    }

    @Test func parseAnchorMatchesRustGoldenVectors() throws {
        for c in try Self.loadGolden().parseAnchor {
            let parsed = Hashline.parseAnchor(c.input)
            if let expected = c.result {
                #expect(parsed?.line == expected.line, "line for \(c.input.debugDescription)")
                #expect(parsed?.hash == expected.hash, "hash for \(c.input.debugDescription)")
            } else {
                #expect(parsed == nil, "\(c.input.debugDescription) must not parse")
            }
        }
    }

    @Test func resolveAnchorMatchesRustGoldenVectors() throws {
        for c in try Self.loadGolden().resolveAnchor {
            let resolved = Hashline.resolveAnchorIn(
                c.content, line: c.line, hash: c.hash, text: c.text
            )
            #expect(
                resolved == c.expected,
                "resolve(line \(c.line), hash \(c.hash), text \(String(describing: c.text))) mismatch"
            )
        }
    }

    // MARK: Behavioral tests (drift, staleness, |text)

    /// An 8-bit hash cannot confirm a line: a match on the hash alone away
    /// from the exact line is never used (card ^442p8ys).
    @Test func aMovedAnchorWithNoTextIsStale() {
        // The anchor points at line 2 ("b"); an inserted line moved "b" to
        // line 3. With no text, nothing confirms line 3.
        let content = "a\nx\nb\nc"
        #expect(Hashline.resolveAnchorIn(content, line: 2, hash: Hashline.hashLine("b"), text: nil) == nil)
    }

    @Test func aMovedAnchorWithTextResolves() {
        let content = "a\nx\nb\nc"
        #expect(Hashline.resolveAnchorIn(content, line: 2, hash: Hashline.hashLine("b"), text: "b") == 3)
    }

    /// The count of filler-line candidates the far-move tests examine to find
    /// a filler whose hash differs from the needle's hash.
    ///
    /// Each candidate is a run of `"z"` of a different length, so at most one
    /// candidate can collide with the needle's single-byte hash per length;
    /// this many candidates make a full miss impossible in practice.
    private static let fillerCandidateCount = 40

    /// The lines between the anchor and the moved line in the far-move tests:
    /// more than the 50 lines of the window that is gone.
    private static let farMove = 1000

    /// A filler line whose hash differs from the hash of `needle`.
    ///
    /// - Parameter needle: The line that the tests look for.
    /// - Returns: The filler line.
    /// - Throws: When no candidate differs.
    private static func filler(unlike needle: String) throws -> String {
        try #require(
            (1...fillerCandidateCount).map { String(repeating: "z", count: $0) }
                .first { Hashline.hashLine($0) != Hashline.hashLine(needle) },
            "a filler line whose hash differs from the needle's must exist")
    }

    @Test func anAnchorWithTextResolvesFarDownTheFile() throws {
        let needle = "NEEDLE"
        let content = (Array(repeating: try Self.filler(unlike: needle), count: Self.farMove) + [needle])
            .joined(separator: "\n")

        #expect(
            Hashline.resolveAnchorIn(content, line: 1, hash: Hashline.hashLine(needle), text: needle)
                == Self.farMove + 1)
    }

    @Test func anAnchorWithTextResolvesFarUpTheFile() throws {
        let needle = "NEEDLE"
        let content = ([needle] + Array(repeating: try Self.filler(unlike: needle), count: Self.farMove))
            .joined(separator: "\n")

        #expect(
            Hashline.resolveAnchorIn(content, line: Self.farMove + 1, hash: Hashline.hashLine(needle), text: needle)
                == 1)
    }

    @Test func aNearbyMatchOnTheHashAloneIsStale() throws {
        // Line 2 has the hash of the anchor, but the anchor names line 1 and
        // carries no text.
        let needle = "NEEDLE"
        let content = [try Self.filler(unlike: needle), needle].joined(separator: "\n")

        #expect(Hashline.resolveAnchorIn(content, line: 1, hash: Hashline.hashLine(needle), text: nil) == nil)
    }

    @Test func staleAnchorFallsThroughToNil() {
        // Nothing in the content hashes to the expected value -> nil, so the
        // caller can fall through to literal interpretation and not misapply.
        let content = "a\nb\nc"
        #expect(
            Hashline.resolveAnchorIn(content, line: 2, hash: Hashline.hashLine("totally-different"), text: nil) == nil
        )
    }

    @Test func textSuffixRelocatesToSharedHashLine() {
        // Two lines share the same hash; the symmetric search hits
        // +delta first, so the below-anchor "match" (line 5) wins.
        let content = "match\nfiller\nanchor_pos\nfiller\nmatch"
        #expect(
            Hashline.resolveAnchorIn(content, line: 3, hash: Hashline.hashLine("match"), text: "match") == 5
        )
    }

    @Test func tokenAndHashesAreStableAcrossRepeatedHashing() {
        let content = "alpha\nbeta\ngamma\n"
        let bytes = Data(content.utf8)
        #expect(Hashline.wholeFileHash(bytes: bytes) == Hashline.wholeFileHash(bytes: bytes))
        #expect(Hashline.tag(lines: content, startingAtLine: 1) == Hashline.tag(lines: content, startingAtLine: 1))
        #expect(Hashline.hashLine("beta") == Hashline.hashLine("beta"))
        // A changed file yields a different token.
        #expect(
            Hashline.wholeFileHash(bytes: bytes) != Hashline.wholeFileHash(bytes: Data("alpha\nBETA\ngamma\n".utf8)))
    }

    @Test func emptyFileAndEmptyLineEdgeCases() {
        #expect(Hashline.tag(lines: "", startingAtLine: 1) == "")
        #expect(Hashline.hashLine("") == 0)
        #expect(Hashline.resolveAnchorIn("", line: 1, hash: 0, text: nil) == nil)
        // MD5 of the empty byte string.
        #expect(Hashline.wholeFileHash(bytes: Data()) == "d41d8cd98f00b204e9800998ecf8427e")
    }

    // MARK: String-form resolveAnchor(_:in:) — the anchor dialect callers use

    @Test func resolveAnchorFromTaggedLineString() {
        // Lift an anchor back out of tagged content and resolve it, exactly as
        // `edit file` will: the anchor string carries `N:HH|text`.
        let content = "one\ntwo\nthree"
        let tagged = Hashline.tag(lines: content, startingAtLine: 1)
        let secondAnchor = String(tagged.split(separator: "\n")[1])  // "2:HH|two"
        #expect(Hashline.resolveAnchor(secondAnchor, in: content) == 2)
    }

    @Test func resolveAnchorStringRelocatesUnderDrift() {
        // The anchor comes from the original; the content then drifted by an
        // insertion.
        let original = "one\ntwo\nthree"
        let tagged = Hashline.tag(lines: original, startingAtLine: 1)
        let secondAnchor = String(tagged.split(separator: "\n")[1])  // anchors "two" at line 2
        let drifted = "one\nINSERTED\ntwo\nthree"
        #expect(Hashline.resolveAnchor(secondAnchor, in: drifted) == 3)
    }

    @Test func resolveAnchorStringReturnsNilForUnparseable() {
        #expect(Hashline.resolveAnchor("not an anchor", in: "one\ntwo") == nil)
    }

    // MARK: Exactness edge cases surfaced by adversarial review

    @Test func parseAnchorAcceptsLeadingPlusRejectsMinusAndSpace() {
        // Rust `usize::from_str` accepts an optional leading `+` but rejects
        // `-` and surrounding whitespace; the port matches that exactly.
        #expect(Hashline.parseAnchor("+42:a3")?.line == 42)
        #expect(Hashline.parseAnchor("+42:a3")?.hash == 0xa3)
        #expect(Hashline.parseAnchor("-42:a3") == nil)
        #expect(Hashline.parseAnchor(" 42:a3") == nil)
        #expect(Hashline.parseAnchor("42 :a3") == nil)
    }

    @Test func hashLineTrimsHorizontalWhitespaceByScalarNotGrapheme() {
        // Rust `trim_matches([' ', '\t'])` trims per scalar, so a leading
        // space followed by a combining mark trims to the bare mark — the
        // identical hash to the already-bare form. A grapheme-based trim
        // (which treats " \u{0301}" as one cluster) would NOT trim and would
        // hash differently.
        #expect(Hashline.hashLine("\u{20}\u{0301}x") == Hashline.hashLine("\u{0301}x"))
    }

    // MARK: Tagged blocks — several tagged lines pasted back as one find

    @Test func parseBlockReadsEveryTaggedLine() {
        let content = "one\ntwo\nthree\n"
        let firstLine = 2
        let lastLine = 3
        let entries = Hashline.parseBlock(
            TestSupport.taggedBlock(forLines: firstLine...lastLine, in: content))
        #expect(entries?.map(\.line) == [firstLine, lastLine])
        #expect(entries?.map(\.text) == ["two", "three"])
    }

    @Test func parseBlockRejectsALoneAnchor() {
        // One tagged line is an ordinary anchor, which `parseAnchor` covers.
        #expect(Hashline.parseBlock("2:a3|two") == nil)
    }

    @Test func parseBlockRejectsAPartlyTaggedPaste() {
        // The second line carries no prefix, so the paste is not a block.
        #expect(Hashline.parseBlock("1:a3|one\ntwo") == nil)
    }

    @Test func parseBlockRejectsALineNumberGap() {
        // A gap means the lines are not consecutive, so they do not describe
        // one span.
        #expect(Hashline.parseBlock("1:a3|one\n3:b4|three") == nil)
    }

    @Test func untaggedTextRebuildsTheLinesTheBlockTagged() {
        let content = "one\ntwo\nthree\n"
        let entries = Hashline.parseBlock(TestSupport.taggedBlock(forLines: 1...3, in: content))
        #expect(entries.map(Hashline.untaggedText(of:)) == "one\ntwo\nthree")
    }

    @Test func resolveBlockFindsTheSpanItNames() {
        let content = "one\ntwo\nthree\nfour\n"
        let firstLine = 2
        let lastLine = 3
        let entries = Hashline.parseBlock(
            TestSupport.taggedBlock(forLines: firstLine...lastLine, in: content))
        #expect(entries.flatMap { Hashline.resolveBlock($0, in: content) } == firstLine...lastLine)
    }

    @Test func resolveBlockRelocatesTheWholeSpanUnderDrift() {
        // The block comes from the original; the content then drifted by one
        // inserted line, so the span sits one line lower.
        let original = "one\ntwo\nthree\nfour\n"
        let entries = Hashline.parseBlock(TestSupport.taggedBlock(forLines: 2...3, in: original))
        let drifted = "INSERTED\none\ntwo\nthree\nfour\n"
        #expect(entries.flatMap { Hashline.resolveBlock($0, in: drifted) } == 3...4)
    }

    @Test func resolveBlockRelocatesTheWholeSpanFarDownTheFile() throws {
        let original = "one\ntwo\nthree\nfour\n"
        let entries = Hashline.parseBlock(TestSupport.taggedBlock(forLines: 2...3, in: original))
        let filler = try Self.filler(unlike: "two")
        let moved = Array(repeating: filler, count: Self.farMove).joined(separator: "\n") + "\n" + original
        let start = Self.farMove + 2

        #expect(entries.flatMap { Hashline.resolveBlock($0, in: moved) } == start...(start + 1))
    }

    /// The candidates the collision helper reads to find a line of other
    /// text with the hash of a given line. One byte of hash has 256 values,
    /// so this many candidates make a full miss impossible in practice.
    private static let collisionCandidateCount = 10_000

    /// A line whose text differs from `line` and whose hash is the hash of
    /// `line`: the one-byte collision that the text of an anchor guards
    /// against.
    ///
    /// - Parameter line: The line to collide with.
    /// - Returns: The colliding line.
    /// - Throws: When no candidate collides.
    private static func collision(with line: String) throws -> String {
        try #require(
            (1...collisionCandidateCount).map { "other \($0)" }
                .first { Hashline.hashLine($0) == Hashline.hashLine(line) },
            "a line of other text with the same hash must exist")
    }

    @Test func anAnchorWithTextPastTheLastLineResolvesByItsText() {
        #expect(Hashline.resolveAnchorIn("a\nb", line: 100, hash: Hashline.hashLine("b"), text: "b") == 2)
    }

    @Test func anAnchorOfTheLargestLineNumberResolvesByItsText() {
        #expect(Hashline.resolveAnchorIn("a\nb", line: Int.max, hash: Hashline.hashLine("b"), text: "b") == 2)
    }

    @Test func anAnchorOfTheLargestLineNumberWithNoTextIsStale() {
        #expect(Hashline.resolveAnchorIn("a\nb", line: Int.max, hash: Hashline.hashLine("b"), text: nil) == nil)
    }

    @Test func anAnchorWithTextInEmptyContentIsStale() {
        #expect(Hashline.resolveAnchorIn("", line: 1, hash: Hashline.hashLine("b"), text: "b") == nil)
    }

    @Test func aBlockFallsBackToItsExactPositionWhenOnlyTheHashesMatch() throws {
        let original = "one\ntwo\nthree\n"
        let entries = try #require(Hashline.parseBlock(TestSupport.taggedBlock(forLines: 2...3, in: original)))
        let collided = "one\n\(try Self.collision(with: "two"))\n\(try Self.collision(with: "three"))\n"

        #expect(Hashline.resolveBlock(entries, in: collided) == 2...3)
    }

    @Test func aBlockConfirmedByItsTextElsewhereWinsOverTheHashesAtItsExactPosition() throws {
        let original = "one\ntwo\nthree\n"
        let entries = try #require(Hashline.parseBlock(TestSupport.taggedBlock(forLines: 2...3, in: original)))
        let collided =
            "one\n\(try Self.collision(with: "two"))\n\(try Self.collision(with: "three"))\nfour\ntwo\nthree\n"

        #expect(Hashline.resolveBlock(entries, in: collided) == 5...6)
    }

    @Test func aBlockOnTheLastLinesOfTheContentResolves() throws {
        let content = "one\ntwo\nthree"
        let entries = try #require(Hashline.parseBlock(TestSupport.taggedBlock(forLines: 2...3, in: content)))

        #expect(Hashline.resolveBlock(entries, in: "zero\n" + content) == 3...4)
    }

    @Test func aBlockOfTheLargestLineNumberResolvesByItsText() {
        let entries = [
            Hashline.BlockEntry(line: Int.max - 1, hash: Hashline.hashLine("two"), text: "two"),
            Hashline.BlockEntry(line: Int.max, hash: Hashline.hashLine("three"), text: "three"),
        ]

        #expect(Hashline.resolveBlock(entries, in: "one\ntwo\nthree\n") == 2...3)
    }

    @Test func resolveBlockReturnsNilWhenALineItNamedChanged() {
        // The second line of the span no longer hashes to its entry, and no
        // other position in the content carries the whole block.
        let original = "one\ntwo\nthree\nfour\n"
        let entries = Hashline.parseBlock(TestSupport.taggedBlock(forLines: 2...3, in: original))
        let changed = "one\ntwo\nCHANGED\nfour\n"
        #expect(entries.flatMap { Hashline.resolveBlock($0, in: changed) } == nil)
    }
}
