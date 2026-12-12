// `ExcludePatternsVolumeRuleTests` — the case and Unicode rule of the volume
// for the host exclude patterns (^b14eb4h, ^qgc4mp7).
//
// The rule: a file is excluded when ONE spelling of its path matches a host
// pattern. A spelling is each text that has the same canonical caseless form
// (NFD, then the full case folding, then NFD) as the name. A macOS volume that
// does not see letter case opens a file by each spelling. A range holds a
// unit of the name when the raw scalar, or a scalar with the same caseless
// form, or a simple case mapping of the unit, is between the raw scalars of
// the two range ends. A host pattern is never less strict than the
// comparison of main (`GlobPattern.matches(relativePath:caseSensitive:)`),
// which this suite keeps as the reference.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests for the case and Unicode rule of the volume in ``ExcludePatterns``.
@Suite(.ownsTemporaryDirectories) struct ExcludePatternsVolumeRuleTests {
    // MARK: Test scaffolding

    /// The range of the Letterlike Symbols block, U+2100 to U+214F.
    private static let letterlikeRange = "/[\u{2100}-\u{214F}]x.txt"

    /// The range from U+017E to U+0180, which holds U+017F (long s).
    private static let longSRange = "/[\u{17E}-\u{180}]x"

    /// The negated form of ``longSRange``.
    private static let negatedLongSRange = "/[!\u{17E}-\u{180}]x"

    /// The negated range of the ASCII small letters.
    private static let negatedSmallLetters = "/[!a-z]x"

    /// Whether one pattern excludes a path.
    ///
    /// - Parameters:
    ///   - pattern: one host pattern line.
    ///   - path: the path relative to the session root.
    /// - Returns: `true` when the pattern excludes the path.
    private static func excludes(_ pattern: String, _ path: String) -> Bool {
        ExcludePatterns([pattern]).excludes(relativePath: path)
    }

    /// The comparison of main for one glob text and one path: the reference.
    ///
    /// - Parameters:
    ///   - glob: the glob text, which matches the whole path.
    ///   - path: the path relative to the session root.
    /// - Returns: `true` when the comparison of main matches.
    private static func mainMatches(_ glob: String, _ path: String) -> Bool {
        guard let pattern = try? GlobPattern(glob, matchesWholePath: true) else { return false }
        return pattern.matches(relativePath: path, caseSensitive: false)
    }

    /// The text, its two letter cases, and its canonical decomposition. Each
    /// is a spelling that a volume with no letter case opens. A Swift `String`
    /// compares canonical equivalents as equal, thus this is a list and not a set.
    ///
    /// - Parameter text: the text of one scalar.
    /// - Returns: the spellings, which can repeat.
    private static func spellings(of text: String) -> [String] {
        [text, text.lowercased(), text.uppercased(), text.decomposedStringWithCanonicalMapping]
    }

    // MARK: The known cases of the card

    /// The Letterlike Symbols range hides the Kelvin sign and the Ohm sign, as
    /// on main, and also each other spelling of the two names.
    @Test(arguments: ["\u{212A}x.txt", "kx.txt", "Kx.txt", "\u{2126}x.txt", "\u{3C9}x.txt", "\u{3A9}x.txt"])
    func theLetterlikeRangeHidesEachSpellingOfKelvinAndOhm(name: String) {
        #expect(Self.excludes(Self.letterlikeRange, name))
    }

    /// A range from U+2129 to U+212B is not empty: it holds the Kelvin sign,
    /// thus each spelling of k.
    @Test func aRangeWithAnEndThatDecomposesIsNotEmpty() {
        #expect(Self.excludes("/[\u{2129}-\u{212B}]x", "kx"))
        #expect(Self.excludes("/[\u{2129}-\u{212B}]x", "\u{C5}x"))
    }

    /// The range that holds U+017F excludes `ſx` and also `sx` and `Sx`, which
    /// the volume finds equal.
    @Test(arguments: ["\u{17F}x", "sx", "Sx"])
    func theLongSRangeExcludesEachSpellingOfS(name: String) {
        #expect(Self.excludes(Self.longSRange, name))
    }

    /// The negated long s range: main excludes `sx`, and a host pattern is
    /// never less strict than main. `ſx` has a spelling in the class (the raw
    /// U+017F), thus it is not excluded (the decision of the coordinator).
    @Test func theNegatedLongSRangeKeepsTheResultsOfMain() {
        #expect(Self.excludes(Self.negatedLongSRange, "sx"))
        #expect(!Self.excludes(Self.negatedLongSRange, "\u{17F}x"))
    }

    /// The negated range of the small letters: main does not exclude the
    /// Kelvin sign (its lower case k is in the range), and k is a candidate of
    /// each spelling, thus no spelling of kx is excluded. An earlier example of
    /// the design said that main excludes the Kelvin sign here; that is wrong.
    @Test func theNegatedSmallLettersKeepEachSpellingOfK() {
        for name in ["\u{212A}x", "kx", "Kx"] {
            #expect(!Self.mainMatches("[!a-z]x", name))
            #expect(!Self.excludes(Self.negatedSmallLetters, name), "\(name)")
        }
    }

    /// The negated range matches a unit that has no candidate in the class:
    /// the caseless form of U+0130 is i U+0307, and no scalar with that form
    /// is a small ASCII letter.
    @Test func theNegatedRangeMatchesAUnitWithNoCandidateInTheClass() {
        #expect(Self.excludes(Self.negatedSmallLetters, "\u{130}x"))
        #expect(Self.excludes(Self.negatedSmallLetters, "i\u{307}x"))
    }

    /// A `*` followed by the spacing mark U+09C7 is a wildcard and a literal:
    /// the `*` consumes U+0995, and the mark matches.
    @Test func aStarBeforeASpacingMarkIsAWildcard() {
        #expect(Self.excludes("*\u{9C7}", "\u{995}\u{9C7}"))
        #expect(Self.excludes("/*\u{9C7}", "\u{995}\u{9C7}"))
        #expect(!Self.excludes("*\u{9C7}", "\u{995}"))
    }

    /// `?` consumes one scalar, or one cluster, or the caseless form of one
    /// scalar: `??` and `?` match কে, and `stra?e` matches straße and strasse.
    @Test func aQuestionMarkTakesTheUnionOfItsMeanings() {
        #expect(Self.excludes("/??", "\u{995}\u{9C7}"))
        #expect(Self.excludes("/?", "\u{995}\u{9C7}"))
        #expect(Self.excludes("/stra?e", "stra\u{DF}e"))
        #expect(Self.excludes("/stra?e", "strasse"))
        #expect(Self.excludes("/stras*", "stra\u{DF}e"))
    }

    // MARK: Never less strict than main

    /// A negated line puts a file back. It uses only the comparison of main,
    /// thus a spelling does not put back a file that main excludes.
    @Test func aNegatedLineDoesNotPutBackASpelling() {
        #expect(ExcludePatterns(["stra*", "!strasse"]).excludes(relativePath: "stra\u{DF}e"))
        #expect(ExcludePatterns(["*.txt", "![\u{2100}-\u{214F}]x.txt"]).excludes(relativePath: "kx.txt"))
        #expect(!ExcludePatterns(["*.txt", "!kx.txt"]).excludes(relativePath: "KX.txt"))
    }

    /// Each scalar that the canonical caseless form changes, in each class
    /// shape, with the scalar and each spelling of it as the name: the result
    /// is true each time that the result of main is true.
    @Test func eachClassShapeIsASupersetOfMain() {
        let scalars = (0...0x10FFFF).compactMap(Unicode.Scalar.init).filter { scalar in
            let text = String(scalar)
            return scalar.properties.generalCategory != .unassigned
                && (text.lowercased() != text || text.uppercased() != text
                    || !text.decomposedStringWithCanonicalMapping.unicodeScalars.elementsEqual(text.unicodeScalars))
        }
        #expect(scalars.count > 1000)
        var checked = 0
        for scalar in scalars {
            let text = String(scalar)
            let names = Self.spellings(of: text)
            for glob in ["[\(text)-\(text)]x", "[\(text)]x", "[!\(text)-\(text)]x", "[!\(text)]x", "[a-z]x", "?x"] {
                let patterns = ExcludePatterns(["/" + glob])
                for name in names where Self.mainMatches(glob, name + "x") {
                    checked += 1
                    #expect(patterns.excludes(relativePath: name + "x"), "U+\(String(scalar.value, radix: 16)) \(glob)")
                }
            }
        }
        #expect(checked > 0)
    }

    /// The caseless form of a scalar range is in its own range: `[c-c]x`
    /// excludes each spelling of c followed by x.
    @Test func eachSpellingOfAScalarIsInItsOwnRange() {
        for value in [0x212A, 0x2126, 0x212B, 0x1FBE, 0xF900, 0xFAD9, 0x17F, 0xDF, 0x130, 0x1E9E] {
            let scalar = Unicode.Scalar(UInt32(value))!
            let text = String(scalar)
            let pattern = ExcludePatterns(["/[\(text)-\(text)]x"])
            for name in Self.spellings(of: text) {
                #expect(pattern.excludes(relativePath: name + "x"), "U+\(String(value, radix: 16)) \(name)")
            }
        }
    }

    // MARK: Step bound

    /// The patterns and the names of the step bound, which do not match: the
    /// cases of ``GlobPatternStepTests`` with `?` and a class also.
    private static let stepCases: [(pattern: String, name: String)] = {
        let longName: String = String(repeating: "a", count: 200)
        let path: String = Array(repeating: "a", count: 20).joined(separator: "/") + "/c"
        return [
            (String(repeating: "*a", count: 40) + "b", longName),
            (String(repeating: "*?", count: 40) + "b", longName),
            (String(repeating: "*[a-z]", count: 8) + "b", String(repeating: "s", count: 24)),
            (String(repeating: "**/a/", count: 6) + "b", path),
        ]
    }()

    /// The caseless match visits each state (a token position and a scalar
    /// position) one time at most. For an ASCII pattern and an ASCII name the
    /// caseless tokens are not more than the pattern length and the caseless
    /// form has the name length, thus the bound of ``GlobPatternStepTests``
    /// (the pattern length plus one, times the name length plus one) holds.
    @Test(arguments: stepCases)
    func theCaselessMatchStaysInTheStepBound(pattern: String, name: String) throws {
        let compiled = try GlobPattern(pattern, matchesWholePath: true)
        var steps = 0
        #expect(!compiled.caselessMatches(GlobPattern.CaselessPath(name), steps: &steps))
        #expect(steps <= (pattern.count + 1) * (name.count + 1))
    }

    // MARK: A real folder

    /// The file `sx` on a volume that does not see letter case: the volume
    /// opens it by the name `ſx` too (a declared condition), and the glob of
    /// the folder hides it for the range that holds U+017F.
    @Test(.enabled(if: try !FilesGraphTests.Setup.hasCaseSensitiveNames()))
    func aRealFolderHidesEachSpellingThatTheVolumeFindsEqual() async throws {
        let root = TestSupport.canonicalDirectory(
            TestSupport.makeTemporaryDirectory(named: "ExcludePatternsVolumeRuleTests"))
        for name in ["sx.txt", "kx.txt", "other.txt"] {
            try Data("needle".utf8).write(to: root.appendingPathComponent(name))
        }
        try #require(FileManager.default.fileExists(atPath: root.appendingPathComponent("\u{17F}x.txt").path))
        try #require(FileManager.default.fileExists(atPath: root.appendingPathComponent("\u{212A}x.txt").path))

        let context = FileContext(
            root: root, excludePatterns: ["/[\u{17E}-\u{180}]x.txt", Self.letterlikeRange], deniedPaths: .none)
        let result = try await Glob(context: context).call(arguments: GlobArguments(pattern: "*.txt"))
        #expect(result.correction == nil)
        #expect(Set(result.files) == ["other.txt"])
    }
}
