// `GlobPatternStepTests` — the step count and the match results of
// ``GlobPattern``.
//
// The matcher counts its steps through the `steps` seam of
// `matches(relativePath:caseSensitive:steps:)`. A step is one compare of a
// pattern position with a name position, or one `**` state that a path
// component carries. The card (^w8cfw5s) gives the bound: the steps are not
// more than the pattern length times the name length. Each length here has
// one added, so that an empty pattern or an empty name also has a bound.
// No test uses a clock.

import Testing

@testable import FoundationModelsMultitool

/// Tests that ``GlobPattern`` matches in a number of steps that the pattern
/// length times the name length bounds, and that its results stay the same.
@Suite struct GlobPatternStepTests {
    // MARK: Test scaffolding

    /// The number of `*a` pairs of the short pattern that does not match.
    /// The old backtracking matcher needed more than a million steps for it.
    private static let shortStarCount = 8

    /// The length of the name of the short case.
    private static let shortNameLength = 24

    /// The number of `*` of the long pattern that does not match: the example
    /// of the card (^w8cfw5s).
    private static let longStarCount = 40

    /// The length of the name of the long case.
    private static let longNameLength = 200

    /// The number of `**` components of the path pattern that does not match.
    private static let recursiveCount = 6

    /// The number of `a` components of the path of the `**` case.
    private static let pathComponentCount = 20

    /// The step bound of the card for one pattern and one name.
    ///
    /// - Parameters:
    ///   - pattern: the raw glob pattern.
    ///   - name: the candidate path or file name.
    /// - Returns: the pattern length plus one, times the name length plus one.
    private static func stepBound(pattern: String, name: String) -> Int {
        (pattern.count + 1) * (name.count + 1)
    }

    /// Matches a name and gives the result and the number of steps.
    ///
    /// - Parameters:
    ///   - pattern: the raw glob pattern.
    ///   - name: the candidate path or file name.
    /// - Returns: whether the name matches, and the steps of the match.
    private static func measure(pattern: String, name: String) throws -> (matched: Bool, steps: Int) {
        let compiled = try GlobPattern(pattern)
        var steps = 0
        let matched = compiled.matches(relativePath: name, caseSensitive: true, steps: &steps)
        return (matched, steps)
    }

    /// A `*a*a…b` pattern of a number of `*a` pairs.
    ///
    /// - Parameter count: the number of `*a` pairs.
    /// - Returns: the pattern, which ends in a `b` that a name of `a` does not have.
    private static func starPattern(count: Int) -> String {
        String(repeating: "*a", count: count) + "b"
    }

    // MARK: Step bound

    @Test func manyStarsOnAShortNameThatDoesNotMatchStayInTheBound() throws {
        let pattern = Self.starPattern(count: Self.shortStarCount)
        let name = String(repeating: "a", count: Self.shortNameLength)
        let result = try Self.measure(pattern: pattern, name: name)
        #expect(!result.matched)
        #expect(result.steps <= Self.stepBound(pattern: pattern, name: name))
    }

    @Test func fortyStarsOnALongNameThatDoesNotMatchStayInTheBound() throws {
        let pattern = Self.starPattern(count: Self.longStarCount)
        let name = String(repeating: "a", count: Self.longNameLength)
        let result = try Self.measure(pattern: pattern, name: name)
        #expect(!result.matched)
        #expect(result.steps <= Self.stepBound(pattern: pattern, name: name))
    }

    @Test func manyRecursiveComponentsOnALongPathThatDoesNotMatchStayInTheBound() throws {
        let pattern = String(repeating: "**/a/", count: Self.recursiveCount) + "b"
        let name = Array(repeating: "a", count: Self.pathComponentCount).joined(separator: "/") + "/c"
        let result = try Self.measure(pattern: pattern, name: name)
        #expect(!result.matched)
        #expect(result.steps <= Self.stepBound(pattern: pattern, name: name))
    }

    @Test func manyStarsInEachComponentOfAPathStayInTheBound() throws {
        let segment = Self.starPattern(count: Self.shortStarCount)
        let pattern = "**/" + segment + "/" + segment
        let component = String(repeating: "a", count: Self.shortNameLength)
        let name = Array(repeating: component, count: Self.recursiveCount).joined(separator: "/")
        let result = try Self.measure(pattern: pattern, name: name)
        #expect(!result.matched)
        #expect(result.steps <= Self.stepBound(pattern: pattern, name: name))
    }

    // MARK: Match results

    /// One pattern, one name, and the result that the matcher must give.
    struct Case: Sendable, CustomTestStringConvertible {
        /// The raw glob pattern.
        let pattern: String

        /// The candidate path relative to the search root.
        let name: String

        /// Whether the name must match.
        let matches: Bool

        var testDescription: String { "\(pattern) on \(name) is \(matches)" }
    }

    /// The match results of the old backtracking matcher.
    static let cases: [Case] = [
        Case(pattern: "*", name: "", matches: false),
        Case(pattern: "*", name: "file.txt", matches: true),
        Case(pattern: "*.txt", name: "file.txt", matches: true),
        Case(pattern: "*.txt", name: "file.txt.bak", matches: false),
        Case(pattern: "*.txt", name: "sub/file.txt", matches: true),
        Case(pattern: "a*b*c", name: "abc", matches: true),
        Case(pattern: "a*b*c", name: "axxbyyc", matches: true),
        Case(pattern: "a*b*c", name: "axxbyycd", matches: false),
        Case(pattern: "a*b*c", name: "acb", matches: false),
        Case(pattern: "*ab", name: "aab", matches: true),
        Case(pattern: "*ab*ab", name: "abxabab", matches: true),
        Case(pattern: "a**b", name: "ab", matches: true),
        Case(pattern: "?", name: "a", matches: true),
        Case(pattern: "?", name: "ab", matches: false),
        Case(pattern: "*?", name: "", matches: false),
        Case(pattern: "*?", name: "a", matches: true),
        Case(pattern: "?*?", name: "a", matches: false),
        Case(pattern: "?*?", name: "ab", matches: true),
        Case(pattern: "file[0-9].txt", name: "file7.txt", matches: true),
        Case(pattern: "file[0-9].txt", name: "fileA.txt", matches: false),
        Case(pattern: "file[!0-9].txt", name: "fileA.txt", matches: true),
        Case(pattern: "*[xy]", name: "abcy", matches: true),
        Case(pattern: "*[]]", name: "a]", matches: true),
        Case(pattern: "src/*.swift", name: "src/a.swift", matches: true),
        Case(pattern: "src/*.swift", name: "src/sub/a.swift", matches: false),
        Case(pattern: "**", name: "a/b/c", matches: true),
        Case(pattern: "**/*.swift", name: "a.swift", matches: true),
        Case(pattern: "**/*.swift", name: "a/b/c.swift", matches: true),
        Case(pattern: "src/**/*.swift", name: "src/a.swift", matches: true),
        Case(pattern: "src/**/*.swift", name: "src/x/y/a.swift", matches: true),
        Case(pattern: "src/**/*.swift", name: "lib/x/a.swift", matches: false),
        Case(pattern: "src/**", name: "src", matches: true),
        Case(pattern: "src/**", name: "src/a/b", matches: true),
        Case(pattern: "**/a/**/b", name: "a/b", matches: true),
        Case(pattern: "**/a/**/b", name: "x/a/y/z/b", matches: true),
        Case(pattern: "**/a/**/b", name: "x/b/y/a", matches: false),
        Case(pattern: "**/**/b", name: "b", matches: true),
        Case(pattern: "a/b", name: "a/b/c", matches: false),
        Case(pattern: "a/b/", name: "a/b", matches: false),
    ]

    @Test(arguments: cases) func matchResultsStayTheSame(_ testCase: Case) throws {
        let compiled = try GlobPattern(testCase.pattern)
        #expect(compiled.matches(relativePath: testCase.name, caseSensitive: true) == testCase.matches)
    }

    @Test func caseInsensitiveMatchFoldsTheCaseAfterAStar() throws {
        let compiled = try GlobPattern("*A*b")
        #expect(compiled.matches(relativePath: "xaYB", caseSensitive: false))
        #expect(!compiled.matches(relativePath: "xaYB", caseSensitive: true))
    }
}
