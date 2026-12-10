// `FilesToolTests` — the behavioral suite of the `files` operation tool: each
// of its six operations (`search files`, `read file`, `write file`,
// `edit file`, `list files`, `trash file`), the pages of a list and of a
// search, and the lane F names (`FileNames`) that the resolver takes.
//
// Each case makes its own session root and calls the tool directly with an
// `op` payload, as the model calls a direct noun tool.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for ``FilesTool``.
@Suite(.ownsTemporaryDirectories) struct FilesToolTests {

    // MARK: - Fixtures

    /// The name of the temporary directory of one test, thus a leaked
    /// directory is traceable to this suite.
    private static let testDirectoryName = "FilesToolTests"

    /// The number of files that is more than one page of the default size.
    private static let overOnePage = ListPaging.defaultSize + 2

    /// The result cap of the Rust `files` tool, in files.
    private static let rustResultCap = 10_000

    /// The tool over one session root, for one case.
    private struct Setup {
        /// The session root.
        let root: URL

        /// The tool.
        let tool: FilesTool

        /// Makes a setup with the files that `files` names, each with its
        /// content.
        ///
        /// - Parameters:
        ///   - files: The relative path and the content of each file.
        ///   - readOnly: Whether the session of the tool is read-only.
        /// - Throws: When a file does not write, or the tool does not build.
        init(_ files: [String: String] = [:], readOnly: Bool = false) throws {
            root = TestSupport.makeTemporaryDirectory(named: FilesToolTests.testDirectoryName)
            for (path, content) in files {
                try Self.write(content, to: path, in: root)
            }
            tool = try FilesTool(root: root, readOnly: readOnly, deniedPaths: .none)
        }

        /// Writes `content` to `path` under `root`, with its folders.
        ///
        /// - Parameters:
        ///   - content: The content.
        ///   - path: The relative path.
        ///   - root: The session root.
        /// - Throws: When the file does not write.
        private static func write(_ content: String, to path: String, in root: URL) throws {
            let url = root.appendingPathComponent(path, isDirectory: false)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }

        /// Calls one operation.
        ///
        /// - Parameters:
        ///   - op: The op string.
        ///   - fields: The fields of the call.
        /// - Returns: The answer.
        /// - Throws: What the tool throws.
        func call(_ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)] = []) async throws -> String {
            try await tool.call(arguments: SessionsToolFixtures.payload(op, fields))
        }

        /// Calls one operation and decodes its answer.
        ///
        /// - Parameters:
        ///   - type: The type of the answer.
        ///   - op: The op string.
        ///   - fields: The fields of the call.
        /// - Returns: The decoded answer.
        /// - Throws: What the tool throws, or the error of the decoder.
        func decoded<Value: Decodable>(
            _ type: Value.Type, _ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)] = []
        ) async throws -> Value {
            let answer = try await call(op, fields)
            return try JSONDecoder().decode(type, from: Data(answer.utf8))
        }

        /// Calls `trash file`, decodes its answer, and deletes the item that
        /// the call put in the Trash of the user, so the test leaves nothing
        /// there.
        ///
        /// - Parameters:
        ///   - fields: The fields of the call.
        ///   - op: The op string. The default is `trash file`.
        /// - Returns: The decoded answer.
        /// - Throws: What the tool throws, or the error of the decoder.
        func trash(
            _ fields: [(String, any ConvertibleToGeneratedContent)], op: String = "trash file"
        ) async throws -> TrashValue {
            let value = try await decoded(TrashValue.self, op, fields)
            if let trashPath = value.trashPath {
                try FileManager.default.removeItem(atPath: trashPath)
            }
            return value
        }

        /// The text of the file at `path`, or `nil` when no file is there.
        ///
        /// - Parameter path: The relative path.
        /// - Returns: The text.
        func text(at path: String) -> String? {
            try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }

        /// Whether anything is at `path`.
        ///
        /// - Parameter path: The relative path.
        /// - Returns: `true` when a file or a folder is there.
        func exists(_ path: String) -> Bool {
            FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)
        }
    }

    /// A page of names or paths.
    private struct NamePage: Decodable {
        /// The items of the page.
        let items: [String]

        /// The cursor of the next page.
        let nextCursor: String?

        /// The correction, when the operation gave one.
        let correction: String?
    }

    /// The answer of `read file`.
    private struct ReadValue: Decodable {
        /// The lines of the file, or of the range. A correction of the tool
        /// itself has no lines.
        let lines: [String]?

        /// The correction, when the operation gave one.
        let correction: String?

        /// The note of the keys that the operation ignored.
        let ignored: String?
    }

    /// One line of a text search.
    private struct Line: Decodable, Equatable {
        /// The path of the file.
        let file: String

        /// The 1-based line number.
        let line: Int

        /// The text of the line.
        let text: String

        /// Whether the line matched.
        let isMatch: Bool
    }

    /// A page of the lines of a text search.
    private struct LinePage: Decodable {
        /// The lines of the page.
        let items: [Line]

        /// The cursor of the next page.
        let nextCursor: String?

        /// The number of matched lines of the whole search.
        let matchCount: Int
    }

    /// The part of an answer with only a correction.
    private struct CorrectionValue: Decodable {
        /// The correction.
        let correction: String?
    }

    /// The answer of `trash file`.
    private struct TrashValue: Decodable {
        /// Whether the call moved the item to the Trash.
        let trashed: Bool

        /// The path of the item in the Trash, when the system gives it.
        let trashPath: String?

        /// The correction.
        let correction: String?
    }

    /// The text `line 1` to `line 12`, one on each line: more lines than
    /// one page of a list.
    private static var manyLines: String {
        (1...overOnePage).map { "line \($0)\n" }.joined()
    }

    /// The files `f00.txt` to `f11.txt`: more than one page.
    private static var manyFiles: [String: String] {
        Dictionary(
            uniqueKeysWithValues: (0..<overOnePage).map { index in
                (String(format: "f%02d.txt", index), "x\n")
            })
    }

    // MARK: - The operations

    @Test("the tool has the six operations, in order")
    func operationsInOrder() throws {
        let setup = try Setup()

        #expect(
            setup.tool.operationDescriptors.map(\.opString) == [
                "search files", "read file", "write file", "edit file", "list files", "trash file",
            ])
    }

    @Test("the tool has the name files")
    func toolName() throws {
        let setup = try Setup()

        #expect(setup.tool.name == "files")
    }

    // MARK: - read file

    @Test("read file gives the lines of the file")
    func readGivesTheLines() async throws {
        let setup = try Setup(["a.txt": "one\ntwo\n"])

        let value = try await setup.decoded(ReadValue.self, "read file", [("path", "a.txt"), ("format", "plain")])

        #expect(value.lines == ["one", "two"])
    }

    @Test("read file takes the name file for the path, from the lane F table")
    func readTakesThePathAlias() async throws {
        let setup = try Setup(["a.txt": "one\n"])

        let value = try await setup.decoded(ReadValue.self, "read file", [("file", "a.txt"), ("format", "plain")])

        #expect(value.lines == ["one"])
    }

    @Test("read file gives the whole text of a file of more lines than a page")
    func readGivesTheWholeText() async throws {
        let setup = try Setup(["a.txt": Self.manyLines])

        let value = try await setup.decoded(ReadValue.self, "read file", [("path", "a.txt"), ("format", "plain")])

        #expect(value.lines == (1...Self.overOnePage).map { "line \($0)" })
    }

    @Test("read file gives the lines from start to end")
    func readGivesTheRange() async throws {
        let setup = try Setup(["a.txt": Self.manyLines])

        let value = try await setup.decoded(
            ReadValue.self, "read file", [("path", "a.txt"), ("format", "plain"), ("start", 3), ("end", 5)])

        #expect(value.lines == ["line 3", "line 4", "line 5"])
    }

    @Test("read file with only start gives the lines from start to the last line")
    func readGivesTheRangeFromStart() async throws {
        let setup = try Setup(["a.txt": Self.manyLines])

        let value = try await setup.decoded(
            ReadValue.self, "read file", [("path", "a.txt"), ("format", "plain"), ("start", Self.overOnePage - 1)])

        #expect(value.lines == ["line \(Self.overOnePage - 1)", "line \(Self.overOnePage)"])
    }

    @Test("read file with an end before the start gives a correction")
    func readOfAnEndBeforeTheStartIsCorrected() async throws {
        let setup = try Setup(["a.txt": Self.manyLines])

        let value = try await setup.decoded(
            ReadValue.self, "read file", [("path", "a.txt"), ("start", 5), ("end", 3)])

        #expect(value.correction == LineRange.repair(start: 5, end: 3))
    }

    @Test("read file with a start below the first line gives a correction")
    func readOfAStartBelowTheFirstLineIsCorrected() async throws {
        let setup = try Setup(["a.txt": Self.manyLines])

        let value = try await setup.decoded(ReadValue.self, "read file", [("path", "a.txt"), ("start", 0)])

        #expect(value.correction == LineRange.repair(start: 0, end: nil))
    }

    @Test("read file has no parameter first: the answer names it as ignored")
    func readIgnoresFirst() async throws {
        let setup = try Setup(["a.txt": Self.manyLines])

        let value = try await setup.decoded(
            ReadValue.self, "read file", [("path", "a.txt"), ("format", "plain"), ("first", 2)])

        #expect(value.ignored?.hasPrefix("ignored: first ") == true)
    }

    @Test("read file of a path with no file gives a correction")
    func readOfAMissingFileIsCorrected() async throws {
        let setup = try Setup()

        let value = try await setup.decoded(ReadValue.self, "read file", [("path", "absent.txt")])

        #expect(value.correction != nil)
    }

    @Test("cat file runs read file")
    func catRunsRead() async throws {
        let setup = try Setup(["a.txt": "one\n"])

        let value = try await setup.decoded(ReadValue.self, "cat file", [("path", "a.txt"), ("format", "plain")])

        #expect(value.lines == ["one"])
    }

    // MARK: - write file

    @Test("write file makes the folders of the path")
    func writeMakesTheFolders() async throws {
        let setup = try Setup()

        let answer = try await setup.call("write file", [("path", "new/sub/a.txt"), ("content", "hello\n")])

        #expect(setup.text(at: "new/sub/a.txt") == "hello\n", "the answer was: \(answer)")
    }

    // MARK: - edit file

    @Test("edit file replaces the find text with the replace text")
    func editReplaces() async throws {
        let setup = try Setup(["a.txt": "hello world\n"])

        _ = try await setup.call("edit file", [("path", "a.txt"), ("find", ["world"]), ("replace", ["there"])])

        #expect(setup.text(at: "a.txt") == "hello there\n")
    }

    @Test("edit file takes oldText and newText, from the lane F table")
    func editTakesTheFindAliases() async throws {
        let setup = try Setup(["a.txt": "hello world\n"])

        _ = try await setup.call("edit file", [("path", "a.txt"), ("oldText", ["world"]), ("newText", ["there"])])

        #expect(setup.text(at: "a.txt") == "hello there\n")
    }

    @Test("edit file takes one string for find and one for replace, as a snippet does")
    func editTakesOneString() async throws {
        let setup = try Setup(["a.txt": "hello world\n"])

        _ = try await setup.call("edit file", [("path", "a.txt"), ("find", "world"), ("replace", "there")])

        #expect(setup.text(at: "a.txt") == "hello there\n")
    }

    @Test("edit file in a read-only session gives a correction that names edit file")
    func editCorrectionNamesTheOp() async throws {
        let setup = try Setup(["a.txt": "hello\n"], readOnly: true)

        let value = try await setup.decoded(
            CorrectionValue.self, "edit file", [("path", "a.txt"), ("find", ["hello"]), ("replace", ["bye"])])

        #expect(value.correction?.contains("edit file") == true, "the correction was: \(value.correction ?? "")")
    }

    @Test("edit file applies a patch")
    func editAppliesAPatch() async throws {
        let setup = try Setup()
        let patch = "*** Begin Patch\n*** Add File: \(TestSupport.path("b.txt", in: setup.root))\n+hi\n*** End Patch\n"

        _ = try await setup.call("edit file", [("patch", patch)])

        #expect(setup.text(at: "b.txt") == "hi\n")
    }

    @Test("patch file runs edit file with the patch")
    func patchRunsEdit() async throws {
        let setup = try Setup()
        let patch = "*** Begin Patch\n*** Add File: \(TestSupport.path("b.txt", in: setup.root))\n+hi\n*** End Patch\n"

        _ = try await setup.call("patch file", [("patch", patch)])

        #expect(setup.text(at: "b.txt") == "hi\n")
    }

    @Test("edit file with a patch and a path gives a correction and changes nothing")
    func editWithPatchAndPathIsCorrected() async throws {
        let setup = try Setup(["a.txt": "hello\n"])
        let patch = "*** Begin Patch\n*** Add File: \(TestSupport.path("b.txt", in: setup.root))\n+hi\n*** End Patch\n"

        let value = try await setup.decoded(
            CorrectionValue.self, "edit file", [("patch", patch), ("path", "a.txt")])

        #expect(value.correction == FilesToolText.patchAlone)
    }

    @Test("edit file with no path and no patch gives a correction")
    func editWithNoPathIsCorrected() async throws {
        let setup = try Setup()

        let value = try await setup.decoded(CorrectionValue.self, "edit file", [("find", ["a"]), ("replace", ["b"])])

        #expect(value.correction == FilesToolText.editNeedsPathOrPatch)
    }

    // MARK: - list files

    @Test("list files gives a first page of the default size")
    func listGivesTheFirstPage() async throws {
        let setup = try Setup(Self.manyFiles)

        let page = try await setup.decoded(NamePage.self, "list files")

        #expect(page.items == (0..<ListPaging.defaultSize).map { String(format: "f%02d.txt", $0) })
    }

    @Test("list files gives the rest of the names with the cursor of the first page")
    func listGivesTheNextPage() async throws {
        let setup = try Setup(Self.manyFiles)
        let first = try await setup.decoded(NamePage.self, "list files")
        let cursor = try #require(first.nextCursor)

        let page = try await setup.decoded(NamePage.self, "list files", [("cursor", cursor)])

        #expect(page.items == (ListPaging.defaultSize..<Self.overOnePage).map { String(format: "f%02d.txt", $0) })
    }

    @Test("list files gives no cursor on the last page")
    func listLastPageHasNoCursor() async throws {
        let setup = try Setup(["a.txt": "x\n"])

        let page = try await setup.decoded(NamePage.self, "list files")

        #expect(page.nextCursor == nil)
    }

    @Test("list files gives a page of the limit")
    func listTakesTheLimit() async throws {
        let setup = try Setup(Self.manyFiles)

        let page = try await setup.decoded(NamePage.self, "list files", [("limit", 3)])

        #expect(page.items == ["f00.txt", "f01.txt", "f02.txt"])
    }

    @Test("list files marks a folder with a trailing slash")
    func listMarksAFolder() async throws {
        let setup = try Setup(["sub/a.txt": "x\n"])

        let page = try await setup.decoded(NamePage.self, "list files")

        #expect(page.items == ["sub/"])
    }

    @Test("list files with a cursor that is not a cursor gives INVALID_CURSOR")
    func listRefusesABadCursor() async throws {
        let setup = try Setup(["a.txt": "x\n"])

        let page = try await setup.decoded(NamePage.self, "list files", [("cursor", "not a cursor")])

        #expect(page.correction == "\(PageError.invalidCursor.code): \(PageError.invalidCursor.message)")
    }

    @Test("list files of a path with no folder gives a correction")
    func listOfAMissingFolderIsCorrected() async throws {
        let setup = try Setup()

        let page = try await setup.decoded(NamePage.self, "list files", [("path", "absent")])

        #expect(page.correction != nil)
    }

    // MARK: - search files

    /// A page of a text search: only its skipped files.
    private struct SkippedPage: Decodable {
        /// The files that the search did not search.
        let skipped: GrepSkipped?
    }

    @Test("search files by text names a binary file in skipped, with its reason")
    func searchByTextNamesASkippedFile() async throws {
        let setup = try Setup(["bin.dat": "needle\u{0}\n", "a.txt": "needle\n"])

        let page = try await setup.decoded(SkippedPage.self, "search files", [("pattern", "needle"), ("path", ".")])

        #expect(page.skipped?.files == [GrepSkippedFile(file: "bin.dat", reason: GrepSkipReason.binary.rawValue)])
    }

    @Test("search files with a glob gives the paths that match the name")
    func searchByName() async throws {
        let setup = try Setup(["a.swift": "x\n", "b.txt": "x\n"])

        let page = try await setup.decoded(NamePage.self, "search files", [("glob", "*.swift"), ("path", ".")])

        #expect(page.items == ["a.swift"])
    }

    @Test("search files gives each file of a tree past the 10,000 of the Rust tool through the pages")
    func searchByNamePagesPastTheRustCap() async throws {
        let names = (0...Self.rustResultCap).map { "f\($0).txt" }
        let setup = try Setup(Dictionary(uniqueKeysWithValues: names.map { ($0, "") }))

        let page = try await setup.decoded(
            NamePage.self, "search files", [("glob", "*.txt"), ("path", "."), ("limit", Self.rustResultCap + 1)])

        #expect(page.items.count == Self.rustResultCap + 1)
    }

    @Test("search files by name with a limit below 1 gives the shared code INVALID_PAGE_SIZE")
    func searchByNameWithALimitBelowOneIsInvalidPageSize() async throws {
        let setup = try Setup(["a.swift": "x\n"])

        let page = try await setup.decoded(
            NamePage.self, "search files", [("glob", "*.swift"), ("path", "."), ("limit", 0)])

        #expect(page.correction?.hasPrefix("\(PageError.pageSizeBelowOne.code): ") == true)
    }

    @Test("search files by name with a cursor that is not a cursor gives the shared code INVALID_CURSOR")
    func searchByNameWithABadCursorIsInvalidCursor() async throws {
        let setup = try Setup(["a.swift": "x\n"])

        let page = try await setup.decoded(
            NamePage.self, "search files", [("glob", "*.swift"), ("path", "."), ("cursor", "not-a-cursor")])

        #expect(page.correction?.hasPrefix("\(PageError.invalidCursor.code): ") == true)
    }

    /// Calls `search files` by name and by text with one more field, and
    /// gives the two corrections.
    ///
    /// - Parameters:
    ///   - setup: The setup, with `a.swift` that holds `needle`.
    ///   - field: The page field and its value.
    /// - Returns: The correction of the name search and of the text search.
    private static func searchCorrections(
        in setup: Setup, with field: (String, any ConvertibleToGeneratedContent)
    ) async throws -> (byName: String?, byText: String?) {
        let byName = try await setup.decoded(
            CorrectionValue.self, "search files", [("glob", "*.swift"), ("path", "."), field])
        let byText = try await setup.decoded(
            CorrectionValue.self, "search files", [("pattern", "needle"), ("path", "."), field])
        return (byName.correction, byText.correction)
    }

    @Test("search files gives one INVALID_PAGE_SIZE correction for a limit below 1, by name and by text")
    func searchGivesOnePageSizeCorrection() async throws {
        let setup = try Setup(["a.swift": "needle\n"])

        let corrections = try await Self.searchCorrections(in: setup, with: ("limit", 0))

        #expect(
            corrections.byName == corrections.byText
                && corrections.byName?.hasPrefix("\(PageError.pageSizeBelowOne.code): ") == true)
    }

    @Test("search files gives one INVALID_CURSOR correction for a text that is not a cursor, by name and by text")
    func searchGivesOneCursorCorrection() async throws {
        let setup = try Setup(["a.swift": "needle\n"])

        let corrections = try await Self.searchCorrections(in: setup, with: ("cursor", "not-a-cursor"))

        #expect(
            corrections.byName == corrections.byText
                && corrections.byName?.hasPrefix("\(PageError.invalidCursor.code): ") == true)
    }

    @Test("search files with a pattern gives the matched line")
    func searchByText() async throws {
        let setup = try Setup(["a.txt": "hay\nneedle\n"])

        let page = try await setup.decoded(
            LinePage.self, "search files", [("pattern", "needle"), ("contextLines", 0)])

        #expect(page.items == [Line(file: "a.txt", line: 2, text: "needle", isMatch: true)])
    }

    @Test("search files with a pattern and a glob searches only the files whose names match")
    func searchByTextAndName() async throws {
        let setup = try Setup(["a.swift": "needle\n", "b.txt": "needle\n"])

        let page = try await setup.decoded(
            LinePage.self, "search files", [("pattern", "needle"), ("glob", "*.txt"), ("contextLines", 0)])

        #expect(page.items.map(\.file) == ["b.txt"])
    }

    @Test("search files gives the lines a page at a time")
    func searchPagesTheLines() async throws {
        let setup = try Setup(["a.txt": "needle 1\nneedle 2\n"])
        let first = try await setup.decoded(
            LinePage.self, "search files", [("pattern", "needle"), ("contextLines", 0), ("limit", 1)])
        let cursor = try #require(first.nextCursor)

        let page = try await setup.decoded(
            LinePage.self, "search files",
            [("pattern", "needle"), ("contextLines", 0), ("limit", 1), ("cursor", cursor)])

        #expect(page.items.map(\.line) == [2])
    }

    @Test("search files counts each matched line of the whole search")
    func searchCountsTheMatches() async throws {
        let setup = try Setup(["a.txt": "needle 1\nneedle 2\n"])

        let page = try await setup.decoded(
            LinePage.self, "search files", [("pattern", "needle"), ("contextLines", 0), ("limit", 1)])

        #expect(page.matchCount == 2)
    }

    @Test("search files with caseSensitive false finds a text of another case")
    func searchIgnoresCase() async throws {
        let setup = try Setup(["a.txt": "NEEDLE\n"])

        let page = try await setup.decoded(
            LinePage.self, "search files", [("pattern", "needle"), ("caseSensitive", false), ("contextLines", 0)])

        #expect(page.items.map(\.text) == ["NEEDLE"])
    }

    @Test("search files with a pattern and respectGitIgnore gives a correction")
    func searchRefusesGitIgnoreWithAPattern() async throws {
        let setup = try Setup(["a.txt": "needle\n"])

        let page = try await setup.decoded(
            NamePage.self, "search files", [("pattern", "needle"), ("respectGitIgnore", false)])

        #expect(page.correction == FilesToolText.gitIgnoreNeedsNameSearch)
    }

    @Test("search files with filesWithMatches gives the paths of the files")
    func searchGivesTheFiles() async throws {
        let setup = try Setup(["a.txt": "needle\n", "b.txt": "hay\n"])

        let page = try await setup.decoded(
            NamePage.self, "search files", [("pattern", "needle"), ("outputMode", "filesWithMatches")])

        #expect(page.items == ["a.txt"])
    }

    @Test("find files runs search files")
    func findRunsSearch() async throws {
        let setup = try Setup(["a.swift": "x\n"])

        let page = try await setup.decoded(NamePage.self, "find files", [("glob", "*.swift"), ("path", ".")])

        #expect(page.items == ["a.swift"])
    }

    // MARK: - trash file

    @Test("trash file moves a file out of its folder")
    func trashMovesAFile() async throws {
        let setup = try Setup(["a.txt": "x\n"])

        _ = try await setup.trash([("path", "a.txt")])

        #expect(!setup.exists("a.txt"))
    }

    @Test("trash file gives the path of the file in the Trash")
    func trashGivesTheTrashPath() async throws {
        let setup = try Setup(["a.txt": "x\n"])

        let value = try await setup.decoded(TrashValue.self, "trash file", [("path", "a.txt")])
        let trashPath = try #require(value.trashPath)
        defer { try? FileManager.default.removeItem(atPath: trashPath) }

        #expect(FileManager.default.fileExists(atPath: trashPath))
    }

    @Test("trash file moves a folder with recursive true")
    func trashMovesAFolder() async throws {
        let setup = try Setup(["sub/a.txt": "x\n"])

        _ = try await setup.trash([("path", "sub"), ("recursive", true)])

        #expect(!setup.exists("sub"))
    }

    @Test("trash file of a folder that is not empty, with no recursive, moves nothing")
    func trashKeepsAFullFolder() async throws {
        let setup = try Setup(["sub/a.txt": "x\n"])

        let value = try await setup.trash([("path", "sub")])

        #expect(!value.trashed)
    }

    @Test("trash file of a path with nothing at it gives a correction")
    func trashOfAMissingPathIsCorrected() async throws {
        let setup = try Setup()

        let value = try await setup.trash([("path", "absent.txt")])

        #expect(value.correction != nil)
    }

    @Test("trash file in a read-only session gives a correction that names trash file")
    func trashCorrectionNamesTheOp() async throws {
        let setup = try Setup(["a.txt": "x\n"], readOnly: true)

        let value = try await setup.trash([("path", "a.txt")])

        #expect(value.correction?.contains("trash file") == true, "the correction was: \(value.correction ?? "")")
    }

    @Test("delete file runs trash file")
    func deleteRunsTrash() async throws {
        let setup = try Setup(["a.txt": "x\n"], readOnly: true)

        let value = try await setup.trash([("path", "a.txt")], op: "delete file")

        #expect(value.correction?.contains("trash file") == true, "the correction was: \(value.correction ?? "")")
    }
}
