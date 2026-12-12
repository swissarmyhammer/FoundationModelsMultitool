// `FilesGraphSearchTests` — the behavioral suite of the search queries of the
// `files` GraphQL endpoint (D251 (i)): `glob` and `grep` do the work of the
// verbs of `tools.files` with the same names, over the same file context.
//
// Each case uses its own temporary session folder.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the `glob` and `grep` queries of ``FilesGraph``.
@Suite("FilesGraphSearchTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesGraphSearchTests {

    /// A session folder and its endpoint.
    typealias Setup = FilesGraphTests.Setup

    /// A session folder with two Swift files and one Markdown file.
    ///
    /// - Returns: The setup.
    private static func sourceTree() throws -> Setup {
        let setup = Setup()
        try setup.write("Sources/main.swift", text: "let answer = 42\n")
        try setup.write("Sources/util.swift", text: "func help() {}\n")
        try setup.write("README.md", text: "The answer is here.\n")
        return setup
    }

    /// A session folder in a git repository: one file to find, one file that
    /// `.gitignore` ignores, and one file that a host exclude pattern names.
    ///
    /// - Returns: The setup.
    private static func treeWithSkippedFiles() throws -> Setup {
        let setup = Setup(excludePatterns: ["hidden/"])
        try setup.write(".gitignore", text: "ignored/\n")
        try setup.write("kept.txt", text: "needle\n")
        try setup.write("ignored/a.txt", text: "needle\n")
        try setup.write("hidden/b.txt", text: "needle\n")
        try GitFixture.initRepository(at: setup.root)
        return setup
    }

    /// The fixed modification date of each file of the tie test, thus no
    /// test reads the clock: 2023-11-14 22:13:20 UTC.
    private static let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// The files of the tie test: more than two pages of ``smallPage``.
    private static let tiedNames = ["a.txt", "b.txt", "c.txt", "d.txt", "e.txt", "f.txt"]

    /// The size of a small page.
    private static let smallPage = 2

    /// A page size far above each page of the tests: the endpoint has no
    /// largest page size.
    private static let farAbovePage = ListPaging.defaultSize * 100

    /// A session folder with the files of ``tiedNames``, each with
    /// ``fixedDate``.
    ///
    /// - Returns: The setup.
    private static func tiedTree() throws -> Setup {
        let setup = Setup()
        for name in tiedNames {
            try setup.write(name)
            try FileManager.default.setAttributes(
                [.modificationDate: fixedDate], ofItemAtPath: setup.root.appendingPathComponent(name).path)
        }
        return setup
    }

    /// The names of the arguments of a query of the schema.
    ///
    /// - Parameter query: The name of the query.
    /// - Returns: The names.
    private static func argumentNames(of query: String) throws -> Set<String> {
        let type = try #require(try buildSchema(source: Setup().graph.schema).queryType)
        return Set(try #require(try type.fields()[query]).args.keys)
    }

    /// The names of the parameters of a verb of `tools.files`.
    ///
    /// - Parameter verb: The verb.
    /// - Returns: The names.
    private static func parameterNames(of verb: any Tool) throws -> Set<String> {
        let schema = try JSONSerialization.jsonObject(with: JSONEncoder().encode(verb.parameters)) as? [String: Any]
        return Set(try #require(schema?["properties"] as? [String: Any]).keys)
    }

    /// Each old name of `glob` and `grep`, with its query. A document is
    /// strict, so each one is refused with a correction.
    private static let oldNames = [
        ("globFiles", "glob"), ("matchFiles", "glob"), ("grepFiles", "grep"),
    ]

    // MARK: - The names

    /// The names of a page in a tool verb, by the names of the page in the
    /// endpoint: the verb takes `limit` and `cursor`, the field `first` and
    /// `after` (`ListPaging`).
    private static let verbPageNames = [GraphQLPage.firstArgument: "limit", GraphQLPage.afterArgument: "cursor"]

    @Test("glob has the parameter names of the glob verb, with the page names of the endpoint")
    func globHasTheParameterNamesOfTheVerb() throws {
        let fieldNames = try Self.argumentNames(of: "glob").map { name in Self.verbPageNames[name] ?? name }

        #expect(Set(fieldNames) == (try Self.parameterNames(of: Glob(context: Setup().context))))
    }

    @Test("grep has the parameter names of the grep verb")
    func grepHasTheParameterNamesOfTheVerb() throws {
        #expect(try Self.argumentNames(of: "grep") == Self.parameterNames(of: Grep(context: Setup().context)))
    }

    @Test("an old name of glob and grep is refused with a correction that names its query", arguments: oldNames)
    func anOldNameIsRefused(oldName: String, query: String) async throws {
        let reply = try await Self.sourceTree().run(#"{ \#(oldName)(pattern: "main.*") { __typename } }"#)

        #expect(reply.refusesWrongName(correctingTo: query), "errors: \(reply.messages) \(reply.corrections)")
    }

    /// `find` names a search, never a list (catalog contract, the user
    /// 2026-12-07). The search of the files is `search`, a field of its own,
    /// and a document is strict, so `findFiles` is refused.
    @Test("findFiles is refused with a correction that names the search")
    func findFilesIsRefused() async throws {
        let reply = try await Self.sourceTree().run("{ findFiles { __typename } }")

        #expect(reply.refusesWrongName(correctingTo: FileNames.searchField), "errors: \(reply.messages)")
    }

    // MARK: - The skipped files

    @Test("glob skips the files that git ignores and the files that the host excludes")
    func globSkipsTheIgnoredAndTheExcludedFiles() async throws {
        let result = try await Self.treeWithSkippedFiles().run(
            #"{ glob(pattern: "*.txt") { files } }"#
        ).object("glob")

        #expect(result["files"] as? [String] == ["kept.txt"])
    }

    @Test("glob with respectGitIgnore false gives the files that git ignores, and not the files that the host excludes")
    func globWithNoIgnoreRulesSkipsTheExcludedFiles() async throws {
        let result = try await Self.treeWithSkippedFiles().run(
            #"{ glob(pattern: "*.txt", respectGitIgnore: false) { files } }"#
        ).object("glob")

        #expect(Set(result["files"] as? [String] ?? []) == ["kept.txt", "ignored/a.txt"])
    }

    @Test("grep skips the files that git ignores and the files that the host excludes")
    func grepSkipsTheIgnoredAndTheExcludedFiles() async throws {
        let result = try await Self.treeWithSkippedFiles().run(
            #"{ grep(pattern: "needle", outputMode: "filesWithMatches") { files } }"#
        ).object("grep")

        #expect(result["files"] as? [String] == ["kept.txt"])
    }

    @Test("grep names a binary file in skipped, with its reason")
    func grepNamesASkippedFile() async throws {
        let setup = Setup()
        try setup.write("bin.dat", data: Data("needle\u{0}\n".utf8))

        let reply = try await setup.run(#"{ grep(pattern: "needle") { skipped { count files { file reason } } } }"#)

        let skipped = try #require(try reply.object("grep")["skipped"] as? [String: Any], "\(reply.messages)")
        #expect(skipped["files"] as? [[String: String]] == [["file": "bin.dat", "reason": "binary"]])
    }

    // MARK: - glob

    @Test("glob gives the files whose path matches the pattern, as the glob verb does")
    func globGivesTheMatchingFiles() async throws {
        let result = try await Self.sourceTree().run(
            #"{ glob(pattern: "*.swift", path: "Sources") { pattern files total nextCursor } }"#
        ).object("glob")

        #expect(
            Set(result["files"] as? [String] ?? []) == ["Sources/main.swift", "Sources/util.swift"]
                && result["total"] as? Int == 2 && result["nextCursor"] is NSNull)
    }

    @Test("glob with first gives one page and the cursor of the next page")
    func globGivesAPage() async throws {
        let result = try await Self.sourceTree().run(
            #"{ glob(pattern: "*.swift", path: "Sources", first: 1) { files total nextCursor } }"#
        ).object("glob")

        #expect(
            (result["files"] as? [String])?.count == 1 && result["total"] as? Int == 2
                && result["nextCursor"] is String)
    }

    @Test("glob with the cursor of a page as after gives the next page")
    func globAfterGivesTheNextPage() async throws {
        let setup = try Self.sourceTree()
        let first = try await setup.run(
            #"{ glob(pattern: "*.swift", path: "Sources", first: 1) { files nextCursor } }"#
        ).object("glob")
        let cursor = try #require(first["nextCursor"] as? String)

        let second = try await setup.run(
            #"{ glob(pattern: "*.swift", path: "Sources", first: 1, after: "\#(cursor)") { files } }"#
        ).object("glob")

        #expect(
            Set((first["files"] as? [String] ?? []) + (second["files"] as? [String] ?? []))
                == ["Sources/main.swift", "Sources/util.swift"])
    }

    @Test("glob pages of files with one modification date lose and repeat no file, in descending path order")
    func globPagesOfOneDateLoseAndRepeatNoFile() async throws {
        let setup = try Self.tiedTree()
        var paths: [String] = []
        var total = 0
        var cursor: String?
        for _ in Self.tiedNames {
            let after = cursor.map { #", after: "\#($0)""# } ?? ""
            let page = try await setup.run(
                #"{ glob(pattern: "*.txt", path: ".", first: \#(Self.smallPage)\#(after)) { files total nextCursor } }"#
            ).object("glob")
            paths += page["files"] as? [String] ?? []
            total = page["total"] as? Int ?? 0
            cursor = page["nextCursor"] as? String
            if cursor == nil { break }
        }

        #expect(cursor == nil && paths == Self.tiedNames.sorted(by: >) && paths.count == total)
    }

    @Test("glob with a first far above the matches gives each match on one page")
    func globWithAFirstFarAboveGivesEachMatch() async throws {
        let result = try await Self.tiedTree().run(
            #"{ glob(pattern: "*.txt", path: ".", first: \#(Self.farAbovePage)) { files nextCursor } }"#
        ).object("glob")

        #expect((result["files"] as? [String])?.count == Self.tiedNames.count && result["nextCursor"] is NSNull)
    }

    @Test("glob with first below 1 gives the shared code INVALID_PAGE_SIZE")
    func globWithAPageSizeBelowOneIsInvalidPageSize() async throws {
        let reply = try await Self.sourceTree().run(
            #"{ glob(pattern: "*.swift", path: "Sources", first: 0) { files } }"#)

        #expect(reply.codes == [PageError.pageSizeBelowOne.code])
    }

    @Test("glob with a cursor of another search gives the shared code INVALID_CURSOR")
    func globWithACursorOfAnotherSearchIsInvalidCursor() async throws {
        let setup = try Self.sourceTree()
        let first = try await setup.run(
            #"{ glob(pattern: "*.swift", path: "Sources", first: 1) { nextCursor } }"#
        ).object("glob")
        let cursor = try #require(first["nextCursor"] as? String)

        let reply = try await setup.run(#"{ glob(pattern: "*.md", path: ".", after: "\#(cursor)") { files } }"#)

        #expect(reply.codes == [PageError.invalidCursor.code])
    }

    @Test("glob with a broad pattern and no path gives INVALID_FILE with the correction of the glob verb")
    func globWithABroadPatternIsInvalid() async throws {
        let reply = try await Self.sourceTree().run(#"{ glob(pattern: "*") { files } }"#)

        #expect(reply.codes == ["INVALID_FILE"])
    }

    @Test("glob with a path outside the session folder gives PATH_REFUSED")
    func globOutsideTheRootIsRefused() async throws {
        let reply = try await Self.sourceTree().run(#"{ glob(pattern: "*.swift", path: "/etc") { files } }"#)

        #expect(reply.codes == ["PATH_REFUSED"])
    }

    // MARK: - grep

    @Test("grep gives each matched line with its file and its 1-based line, as the grep verb does")
    func grepGivesTheMatchedLines() async throws {
        let result = try await Self.sourceTree().run(
            #"{ grep(pattern: "answer", contextLines: 0) { matches { file line text isMatch } matchCount fileCount } }"#
        ).object("grep")
        let matches = (result["matches"] as? [[String: Any]] ?? []).map { match in
            [match["file"] as? String, (match["line"] as? Int).map(String.init), match["text"] as? String]
        }

        #expect(
            Set(matches)
                == [["README.md", "1", "The answer is here."], ["Sources/main.swift", "1", "let answer = 42"]])
    }

    @Test("grep in the filesWithMatches mode gives only the files")
    func grepGivesTheFilesWithMatches() async throws {
        let result = try await Self.sourceTree().run(
            #"{ grep(pattern: "answer", glob: "*.swift", outputMode: "filesWithMatches") { files matches { file } } }"#
        ).object("grep")

        #expect(result["files"] as? [String] == ["Sources/main.swift"] && result["matches"] is NSNull)
    }

    @Test("grep refuses query, an alias of pattern in the grep verb, with a correction that names pattern")
    func grepRefusesThePatternAliasOfTheVerb() async throws {
        let reply = try await Self.sourceTree().run(#"{ grep(query: "help") { fileCount } }"#)

        #expect(reply.refusesWrongName(correctingTo: "pattern"), "errors: \(reply.messages)")
    }

    @Test("grep with a pattern that is not a regular expression gives INVALID_FILE")
    func grepWithABadPatternIsInvalid() async throws {
        let reply = try await Self.sourceTree().run(#"{ grep(pattern: "(unclosed") { matchCount } }"#)

        #expect(reply.codes == ["INVALID_FILE"])
    }

    @Test("a client can search: glob and grep are queries")
    func aClientCanSearch() async throws {
        let reply = try await Self.sourceTree().run(#"{ grep(pattern: "help") { fileCount } }"#, viewer: .testClient)

        #expect(reply.codes.isEmpty)
    }
}
