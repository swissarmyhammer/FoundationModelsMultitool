// `FilesGlobTests` — the behavioral suite of the `tools.files.glob` verb.
//
// A port of `../FoundationModelsFileTool/Tests/FileToolTests/
// GlobFilesTests.swift`, adapted to the `Tool` call shape: the sibling
// decoded a `GlobFiles` operation out of `GeneratedContent`; here the suite
// constructs `GlobArguments` with the memberwise initializer and calls the
// `Glob` verb directly, the way the Shell suites call their verbs. The cap
// seam stays an engine-level test, as in the sibling, because the verb
// makes its engine with the default cap.

import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the ``GlobEngine`` and the `tools.files.glob` verb.
///
/// Every case of the sibling `glob files` suite is here: the git-aware walk
/// that hides a gitignored file by default and shows it when
/// `respectGitIgnore` is off, the non-repository `FileManager` fallback
/// walk, the full broad-pattern matrix (each broad pattern rejected
/// unscoped and permitted when a `path` scopes the walk), case sensitivity
/// in both directions, strict mtime-descending order with explicitly set
/// file dates, the pages of `limit` and `cursor` over the whole sorted
/// list, the nonexistent-directory correction, the
/// outside-the-root path correction, a long pattern that parses and finds
/// its file, and the invalid-glob-syntax correction.
@Suite(.ownsTemporaryDirectories) struct FilesGlobTests {
    // MARK: Test scaffolding

    /// The pattern length of the Rust `files` tool, in characters. The verb
    /// has no length rule, thus a longer pattern that parses is a search.
    private static let rustPatternLength = 1000

    /// The size of a small page: five files are three pages.
    private static let smallPage = 2

    /// The number of files that is one more than a page of the default size.
    private static let overOnePage = ListPaging.defaultSize + 1

    /// The number of files the page tests write.
    private static let pagedTestFileCount = 5

    /// The number of seconds between the modification dates of two
    /// successive files, large enough for a filesystem timestamp to keep the
    /// order.
    private static let modificationStride: TimeInterval = 100

    /// The fixed modification date that each dated file starts from, thus no
    /// test reads the clock: 2023-11-14 22:13:20 UTC.
    private static let fixedBaseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// The files of the tie test: more than two pages of ``smallPage``, each
    /// with the same modification date.
    private static let tiedNames = ["a.txt", "b.txt", "c.txt", "d.txt", "e.txt", "f.txt"]

    /// A page size far above each page of the tests: the verb has no largest
    /// page size.
    private static let farAbovePage = overOnePage * 100

    /// Create a fresh temporary directory for one test.
    ///
    /// - Returns: the URL of a fresh temporary directory this suite owns.
    private static func makeDirectory() -> URL {
        TestSupport.makeTemporaryDirectory(named: "FilesGlobTests")
    }

    /// Make the `tools.files.glob` verb over a session rooted at a directory.
    ///
    /// - Parameter root: the session working directory.
    /// - Returns: the verb, over a fresh ``FileContext``.
    private static func makeVerb(root: URL) -> Glob {
        Glob(context: FileContext(root: root, deniedPaths: .none))
    }

    /// Write a file, create each intermediate directory, and set an optional
    /// modification date.
    ///
    /// - Parameters:
    ///   - name: the file name; a `/` in it creates nested directories.
    ///   - directory: the directory to create the file under.
    ///   - contents: the UTF-8 text content to write.
    ///   - modified: the modification date to set, or `nil` to keep the
    ///     filesystem default.
    private static func write(
        _ name: String,
        in directory: URL,
        contents: String = "content",
        modified: Date? = nil
    ) throws {
        let url = directory.appendingPathComponent(name, isDirectory: false)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(contents.utf8).write(to: url)
        if let modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        }
    }

    // MARK: Gitignore awareness

    /// A gitignored file does not appear in the matches: the default walk is
    /// git-aware inside a repository.
    @Test func gitignoredFileIsAbsentByDefault() async throws {
        let root = Self.makeDirectory()
        try GitFixture.initRepository(at: root)
        try Self.write(".gitignore", in: root, contents: "*.log\n")
        try Self.write("keep.txt", in: root)
        try Self.write("debug.log", in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.log"))

        #expect(result.correction == nil)
        #expect(!result.files.contains("debug.log"))
        #expect(result.total == 0)
    }

    /// With `respectGitIgnore` off, the walk shows the gitignored file.
    @Test func gitignoredFileIsPresentWhenRespectGitIgnoreIsFalse() async throws {
        let root = Self.makeDirectory()
        try GitFixture.initRepository(at: root)
        try Self.write(".gitignore", in: root, contents: "*.log\n")
        try Self.write("keep.txt", in: root)
        try Self.write("debug.log", in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.log", respectGitIgnore: false))

        #expect(result.correction == nil)
        #expect(result.files.contains("debug.log"))
    }

    /// Tracked and untracked files that no ignore rule covers stay visible.
    @Test func gitTrackedAndUntrackedNonIgnoredFilesAreVisible() async throws {
        let root = Self.makeDirectory()
        try GitFixture.initRepository(at: root)
        try Self.write(".gitignore", in: root, contents: "*.log\n")
        try Self.write("keep.txt", in: root)
        try Self.write("notes.txt", in: root)
        try Self.write("debug.log", in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt"))

        #expect(Set(result.files) == ["keep.txt", "notes.txt"])
    }

    /// A search scoped to a subdirectory answers with paths relative to the
    /// session root, not to the subdirectory.
    @Test func gitScopedSubdirectoryReturnsSessionRelativePaths() async throws {
        let root = Self.makeDirectory()
        try GitFixture.initRepository(at: root)
        try Self.write("sub/a.txt", in: root)
        try Self.write("sub/deep/b.txt", in: root)
        try Self.write("top.txt", in: root)
        let subdirectory = root.appendingPathComponent("sub", isDirectory: true)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "**/*.txt", path: subdirectory.path))

        #expect(Set(result.files) == ["sub/a.txt", "sub/deep/b.txt"])
    }

    // MARK: Non-repository fallback

    /// Outside a repository, the plain `FileManager` walk finds the files.
    @Test func nonRepositoryFallbackWalkFindsFiles() async throws {
        let root = Self.makeDirectory()
        try Self.write("foo.txt", in: root)
        try Self.write("bar.txt", in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt"))

        #expect(Set(result.files) == ["foo.txt", "bar.txt"])
    }

    /// A relative-path pattern with `**` matches the nested files and the
    /// top-level files alike.
    @Test func relativePathPatternMatchesNestedFiles() async throws {
        let root = Self.makeDirectory()
        try Self.write("src/deep/nested.swift", in: root)
        try Self.write("top.swift", in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "**/*.swift", path: root.path))

        #expect(Set(result.files) == ["src/deep/nested.swift", "top.swift"])
    }

    // MARK: Broad-pattern matrix

    /// The broad patterns the engine rejects when no `path` scopes the walk.
    private static let broadPatterns = ["*", "**", "**/*", "*.*", "**/*.swift"]

    /// Each broad pattern comes back as a correction when no `path` scopes
    /// the walk, and the correction tells the model to give a `path`.
    @Test func broadPatternsAreRejectedWhenUnscoped() async throws {
        let root = Self.makeDirectory()
        try Self.write("a.txt", in: root)
        try Self.write("b.swift", in: root)

        for pattern in Self.broadPatterns {
            let result = try await Self.makeVerb(root: root)
                .call(arguments: GlobArguments(pattern: pattern))
            let correction = try #require(result.correction, "expected \(pattern) to be rejected unscoped")
            #expect(correction.contains("path"), "expected guidance to scope with a path, got: \(correction)")
            #expect(result.files.isEmpty)
            #expect(result.total == 0)
            #expect(result.nextCursor == nil)
        }
    }

    /// Each broad pattern is permitted when a `path` scopes the walk.
    @Test func broadPatternsAreAllowedWhenScopedByPath() async throws {
        let root = Self.makeDirectory()
        try Self.write("a.txt", in: root)
        try Self.write("b.swift", in: root)

        for pattern in Self.broadPatterns {
            let result = try await Self.makeVerb(root: root)
                .call(arguments: GlobArguments(pattern: pattern, path: root.path))
            #expect(result.correction == nil, "expected \(pattern) to be allowed when scoped")
        }
    }

    // MARK: Case sensitivity

    /// Matching is case-insensitive when `caseSensitive` is absent.
    @Test func caseInsensitiveMatchingIsTheDefault() async throws {
        let root = Self.makeDirectory()
        try Self.write("README.md", in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "readme.md"))

        #expect(result.files == ["README.md"])
    }

    /// With `caseSensitive` on, a case mismatch is no match.
    @Test func caseSensitiveMatchingRejectsMismatchedCase() async throws {
        let root = Self.makeDirectory()
        try Self.write("README.md", in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "readme.md", caseSensitive: true))

        #expect(result.correction == nil)
        #expect(result.files.isEmpty)
    }

    // MARK: Ordering

    /// The matches come back sorted by modification time, newest first.
    @Test func resultsAreOrderedByModificationTimeNewestFirst() async throws {
        let root = Self.makeDirectory()
        let names = ["a.txt", "b.txt", "c.txt"]
        for (index, name) in names.enumerated() {
            try Self.write(
                name, in: root, modified: Self.fixedBaseDate.addingTimeInterval(Double(index) * Self.modificationStride))
        }

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt"))

        #expect(result.files == names.reversed())
    }

    // MARK: Pages

    /// Write the files `f1.txt` to `f5.txt`, each newer than the one before:
    /// ``fixedBaseDate`` plus `index` times ``modificationStride``.
    ///
    /// - Parameter root: the directory to write them in.
    private static func writeDatedFiles(in root: URL) throws {
        for index in 1...pagedTestFileCount {
            try write(
                "f\(index).txt", in: root,
                modified: fixedBaseDate.addingTimeInterval(Double(index) * modificationStride))
        }
    }

    /// Files with one modification date come one page after the other in
    /// descending path order, with no loss and no repeat, and the count of
    /// the joined pages is the total.
    @Test func pagesOfOneModificationDateLoseAndRepeatNoFile() async throws {
        let root = Self.makeDirectory()
        for name in Self.tiedNames {
            try Self.write(name, in: root, modified: Self.fixedBaseDate)
        }
        let verb = Self.makeVerb(root: root)
        var paths: [String] = []
        var total = 0
        var cursor: String?
        for _ in Self.tiedNames {
            let page = try await verb.call(
                arguments: GlobArguments(pattern: "*.txt", limit: Self.smallPage, cursor: cursor))
            paths += page.files
            total = page.total
            cursor = page.nextCursor
            if cursor == nil { break }
        }

        #expect(cursor == nil && paths == Self.tiedNames.sorted(by: >) && paths.count == total)
    }

    /// A `limit` far above the number of matches gives each match on one
    /// page: the verb has no largest page size.
    @Test func limitFarAboveEachPageGivesEachMatch() async throws {
        let root = Self.makeDirectory()
        for index in 1...Self.overOnePage {
            try Self.write("f\(index).txt", in: root, modified: Self.fixedBaseDate)
        }

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt", limit: Self.farAbovePage))

        #expect(result.files.count == Self.overOnePage && result.nextCursor == nil)
    }

    /// The first page of `limit` files is the newest matches, and the total
    /// counts each match of the whole list.
    @Test func firstPageIsTheNewestMatches() async throws {
        let root = Self.makeDirectory()
        try Self.writeDatedFiles(in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt", limit: Self.smallPage))

        #expect(result.files == ["f5.txt", "f4.txt"] && result.total == Self.pagedTestFileCount)
    }

    /// The `nextCursor` of a page, sent as `cursor`, gives the next newest
    /// matches.
    @Test func nextCursorGivesTheNextPage() async throws {
        let root = Self.makeDirectory()
        try Self.writeDatedFiles(in: root)
        let verb = Self.makeVerb(root: root)
        let first = try await verb.call(arguments: GlobArguments(pattern: "*.txt", limit: Self.smallPage))

        let second = try await verb.call(
            arguments: GlobArguments(pattern: "*.txt", limit: Self.smallPage, cursor: first.nextCursor))

        #expect(second.files == ["f3.txt", "f2.txt"])
    }

    /// The last page has no `nextCursor`.
    @Test func lastPageHasNoNextCursor() async throws {
        let root = Self.makeDirectory()
        try Self.writeDatedFiles(in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt", limit: Self.pagedTestFileCount))

        #expect(result.files.count == Self.pagedTestFileCount && result.nextCursor == nil)
    }

    /// A cursor of another search is a correction with the shared code
    /// `INVALID_CURSOR`, not a page.
    @Test func cursorOfAnotherSearchIsInvalidCursor() async throws {
        let root = Self.makeDirectory()
        try Self.writeDatedFiles(in: root)
        let verb = Self.makeVerb(root: root)
        let first = try await verb.call(arguments: GlobArguments(pattern: "*.txt", limit: Self.smallPage))

        let other = try await verb.call(arguments: GlobArguments(pattern: "f*", cursor: first.nextCursor))

        #expect(other.correction?.hasPrefix("\(PageError.invalidCursor.code): ") == true && other.files.isEmpty)
    }

    /// A page size below 1 is a correction with the shared code
    /// `INVALID_PAGE_SIZE`, not a page.
    @Test func pageSizeBelowOneIsInvalidPageSize() async throws {
        let root = Self.makeDirectory()
        try Self.writeDatedFiles(in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt", limit: 0))

        #expect(result.correction?.hasPrefix("\(PageError.pageSizeBelowOne.code): ") == true && result.files.isEmpty)
    }

    /// A call with no `limit` gives the first page of
    /// ``ListPaging/defaultSize`` files, the total of the whole search, and
    /// the cursor of the next page.
    @Test func directGlobGivesAtMostOnePage() async throws {
        let root = Self.makeDirectory()
        for index in 1...Self.overOnePage {
            try Self.write("f\(index).txt", in: root, modified: Self.fixedBaseDate)
        }

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt", path: root.path))

        #expect(
            result.correction == nil && result.files.count == ListPaging.defaultSize
                && result.total == Self.overOnePage && result.nextCursor != nil)
    }

    // MARK: Corrective outcomes

    /// A search directory that does not exist comes back as a correction, not
    /// as a thrown error.
    @Test func nonexistentDirectoryIsCorrective() async throws {
        let root = Self.makeDirectory()
        let missing = root.appendingPathComponent("does-not-exist", isDirectory: true)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt", path: missing.path))
        let correction = try #require(result.correction)

        #expect(!correction.isEmpty)
    }

    /// A path outside the session root comes back as a correction: the
    /// search root stays bounded through the session's path guard.
    @Test func pathOutsideTheSessionRootIsCorrective() async throws {
        let root = Self.makeDirectory()
        let outside = Self.makeDirectory()

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt", path: outside.path))
        let correction = try #require(result.correction)

        #expect(!correction.isEmpty)
    }

    /// A pattern longer than the pattern length of the Rust tool that parses
    /// is a search: the run of `*` before `.txt` finds the file.
    @Test func longPatternThatParsesFindsTheFile() async throws {
        let root = Self.makeDirectory()
        try Self.write("long.txt", in: root)
        let pattern = String(repeating: "*", count: Self.rustPatternLength) + ".txt"

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: pattern, path: root.path))

        #expect(result.files == ["long.txt"])
    }

    /// A pattern that is not valid glob syntax comes back as a correction.
    @Test func invalidPatternSyntaxIsCorrective() async throws {
        let root = Self.makeDirectory()

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "[", path: root.path))
        let correction = try #require(result.correction)

        #expect(!correction.isEmpty)
    }

    // MARK: Verb wiring

    /// The verb applies the defaults, echoes the pattern, and answers the
    /// matches with no correction.
    @Test func verbAppliesDefaultsAndAnswersTheMatches() async throws {
        let root = Self.makeDirectory()
        try Self.write("foo.txt", in: root)

        let result = try await Self.makeVerb(root: root)
            .call(arguments: GlobArguments(pattern: "*.txt"))

        #expect(result.files == ["foo.txt"])
        #expect(result.pattern == "*.txt")
        #expect(result.total == 1)
        #expect(result.nextCursor == nil)
        #expect(result.correction == nil)
    }
}
