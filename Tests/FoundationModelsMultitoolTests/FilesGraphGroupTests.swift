// `FilesGraphGroupTests` — the `files` group of the unified GraphQL namespace
// (step 3; card 01M9B5X64DK068DCEC7DGYHW6Q): the standard form of a noun
// keyed by a path (`files` as one level with `under:`, `file(id:)`,
// `File.text` with a range of lines, `search`, `trashFile`), and the group check.
//
// Each case uses its own temporary session folder. A case that moves an item
// to the macOS Trash deletes it from the Trash at its end.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the `files` group and its root fields.
@Suite("FilesGraphGroupTests", .ownsTemporaryDirectories)
struct FilesGraphGroupTests {

    /// A session folder and its endpoint.
    typealias Setup = FilesGraphTests.Setup

    /// The op strings of the `files` tool for the operations of the contract
    /// that it names with another verb.
    private static let toolOperations = ["show file": "read file", "add file": "write file"]

    /// The text of the file of the text cases: three lines.
    private static let threeLines = "one\ntwo\nthree\n"

    /// Reads the paths of the items of the first page of a `files` call.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the call, or an empty text for none.
    ///   - setup: The session folder.
    /// - Returns: The paths.
    /// - Throws: An error when the response has no page.
    private static func listedPaths(_ arguments: String, in setup: Setup) async throws -> [String] {
        let document = arguments.isEmpty ? "{ files { items { path } } }" : "{ files(\(arguments)) { items { path } } }"
        let reply = try await setup.run(document)
        let items = try #require(try reply.object("files")["items"] as? [[String: Any]], "\(reply.messages)")
        return items.compactMap { item in item["path"] as? String }
    }

    /// Makes a session folder with a file in a folder in a folder, and one
    /// file at the top.
    ///
    /// - Returns: The session folder.
    /// - Throws: What a write throws.
    private static func nestedTree() throws -> Setup {
        let setup = Setup()
        try setup.write("Sources/App/main.swift")
        try setup.write("README.md")
        return setup
    }

    /// Deletes an item that a case moved to the Trash: the item of that name
    /// in the Trash of the user.
    ///
    /// - Parameter name: The name of the item, which is unique for the case.
    private static func deleteFromTheTrash(named name: String) {
        let trash = try? FileManager.default.url(
            for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        if let trash {
            try? FileManager.default.removeItem(at: trash.appendingPathComponent(name))
        }
    }

    // MARK: - The group

    @Test("the files capability gives the group files")
    func theCapabilityGivesTheGroup() throws {
        let setup = Setup()

        #expect(
            try FilesCapability(root: setup.root, folderWatch: .none).graphQLGroups.map(\.name) == [
                FilesGraph.endpointName
            ])
    }

    @Test("the group check finds no problem")
    func theGroupCheckFindsNoProblem() async throws {
        let setup = Setup()

        let problems = await GraphQLCatalogGroupConformance.problems(
            group: setup.graph.catalogGroup, tool: try FilesTool(root: setup.root), noun: FileNames.file,
            columns: FilesGraph.catalogColumns, exceptions: FilesGraph.standardFieldExceptions,
            operations: Self.toolOperations)

        #expect(problems.isEmpty, "problems: \(problems)")
    }

    // MARK: - files

    @Test("files gives one level of the tree")
    func filesGivesOneLevel() async throws {
        let setup = try Self.nestedTree()

        #expect(try await Self.listedPaths("", in: setup) == ["README.md", "Sources"])
    }

    @Test("files of a folder gives the level of that folder")
    func filesOfAFolderGivesItsLevel() async throws {
        let setup = try Self.nestedTree()

        #expect(try await Self.listedPaths(#"path: "Sources""#, in: setup) == ["Sources/App"])
    }

    @Test("files with the filter under gives each level below the folder")
    func filesUnderGivesEachLevel() async throws {
        let setup = try Self.nestedTree()

        let paths = try await Self.listedPaths(#"filter: "under:Sources""#, in: setup)

        #expect(paths == ["Sources/App", "Sources/App/main.swift"])
    }

    @Test("files with first 1 gives the first item of the level")
    func filesGivesAPageOfTheSize() async throws {
        let setup = try Self.nestedTree()

        #expect(try await Self.listedPaths("first: 1", in: setup) == ["README.md"])
    }

    // MARK: - file and text

    @Test("file gives the item of the id")
    func fileGivesTheItemOfTheId() async throws {
        let setup = try Self.nestedTree()

        let file = try await setup.run(#"{ file(id: "Sources/App/main.swift") { kind } }"#).object("file")

        #expect(file["kind"] as? String == "FILE")
    }

    @Test("file with the old argument path is refused with a correction that names id")
    func fileWithPathFailsValidation() async throws {
        let setup = try Self.nestedTree()

        let reply = try await setup.run(#"{ file(path: "README.md") { id } }"#)

        #expect(reply.data?["file"] == nil && reply.refusesWrongName(correctingTo: "id"), "errors: \(reply.messages)")
    }

    @Test("text gives the whole text of a file")
    func textGivesTheWholeText() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.threeLines)

        let file = try await setup.run(#"{ file(id: "a.txt") { text } }"#).object("file")

        #expect(file["text"] as? String == Self.threeLines)
    }

    @Test("text gives the lines from start to end")
    func textGivesTheLinesOfARange() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.threeLines)

        let file = try await setup.run(#"{ file(id: "a.txt") { text(start: 2, end: 3) } }"#).object("file")

        #expect(file["text"] as? String == "two\nthree\n")
    }

    /// `content` is the word models reach for (default24b django__django-14855).
    @Test("content is the same field as text, with the same range")
    func contentIsText() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.threeLines)

        let file = try await setup.run(
            #"{ file(id: "a.txt") { content part: content(start: 2, end: 3) } }"#).object("file")

        #expect(file["content"] as? String == Self.threeLines)
        #expect(file["part"] as? String == "two\nthree\n")
    }

    @Test("text of a folder is null")
    func textOfAFolderIsNull() async throws {
        let setup = try Self.nestedTree()

        let file = try await setup.run(#"{ file(id: "Sources") { text } }"#).object("file")

        #expect(file["text"] is NSNull)
    }

    // MARK: - search

    @Test("search with the filter is:match gives the matched lines of the files, with no context line")
    func searchGivesTheMatchedLines() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: "needle\nhay\n")
        try setup.write("b.txt", text: "hay\n")

        let reply = try await setup.run(
            #"{ search(query: "needle", filter: "is:match") { items { path line } } }"#)

        let page = try reply.object("search")
        let items = try #require(page["items"] as? [[String: Any]], "\(reply.messages)")
        #expect(items.map { [$0["path"] as? String, ($0["line"] as? Int).map(String.init)] } == [["a.txt", "1"]])
    }

    /// A hit's `id` is its path, the id of its file (default24b django__django-14855).
    @Test("the id of a search hit is the path of its file")
    func searchHitIDIsItsPath() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: "needle\nhay\n")

        let reply = try await setup.run(#"{ search(query: "needle", filter: "is:match") { items { id path } } }"#)

        let items = try #require(try reply.object("search")["items"] as? [[String: Any]], "\(reply.messages)")
        #expect(items.map { $0["id"] as? String } == ["a.txt"])
    }

    @Test("search names a binary file in skipped, with its reason")
    func searchNamesASkippedFile() async throws {
        let setup = Setup()
        try setup.write("bin.dat", data: Data("needle\u{0}\n".utf8))

        let reply = try await setup.run(#"{ search(query: "needle") { skipped { count files { file reason } } } }"#)

        let skipped = try #require(try reply.object("search")["skipped"] as? [String: Any], "\(reply.messages)")
        #expect(skipped["files"] as? [[String: String]] == [["file": "bin.dat", "reason": "binary"]])
    }

    @Test("search gives the number of the hits of the whole search")
    func searchGivesTheTotal() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: "needle\nneedle\n")

        let reply = try await setup.run(#"{ search(query: "needle", first: 1) { total } }"#)

        #expect(try reply.object("search")["total"] as? Int == 2)
    }

    @Test("search gives one row of the unified search for each hit, with the noun file")
    func searchGivesTheRows() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: "needle\n")

        let reply = try await setup.run(#"{ search(query: "needle") { rows { noun title snippet } } }"#)

        let rows = try #require(try reply.object("search")["rows"] as? [[String: Any]], "\(reply.messages)")
        let fields = rows.map { row in [row["noun"] as? String, row["title"] as? String, row["snippet"] as? String] }
        #expect(fields == [["file", "a.txt", "needle"]])
    }

    // MARK: - trashFile

    @Test("trashFile moves the file out of the session folder")
    func trashFileMovesTheFile() async throws {
        let setup = Setup()
        let name = "trash-\(UUID().uuidString).txt"
        try setup.write(name)
        defer { Self.deleteFromTheTrash(named: name) }

        let reply = try await setup.run("mutation { trashFile(input: { id: \"\(name)\" }) { id } }")

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(setup.text(of: name) == nil)
    }

    @Test("trashFile gives the file as it was before the move")
    func trashFileGivesTheFileBeforeTheMove() async throws {
        let setup = Setup()
        let name = "trash-\(UUID().uuidString).txt"
        try setup.write(name)
        defer { Self.deleteFromTheTrash(named: name) }

        let file = try await setup.run("mutation { trashFile(input: { id: \"\(name)\" }) { path } }")
            .object("trashFile")

        #expect(file["path"] as? String == name)
    }

    @Test("trashFile of a path with nothing at it gives NOT_FOUND")
    func trashFileOfNothingGivesNotFound() async throws {
        let reply = try await Setup().run(#"mutation { trashFile(input: { id: "absent.txt" }) { id } }"#)

        #expect(reply.codes == [GraphQLToolkitError.notFound(kind: "", id: "").code])
    }
}
