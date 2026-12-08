// `FilesGraphTests` — the behavioral suite of the `files` GraphQL endpoint
// (MT-11): the facts of the endpoint, the toolkit conformance, the schema
// golden file, the file tree, one file, and the endpoint that `runCode`
// gives.
//
// Each case uses its own temporary session folder. The endpoint of a case
// starts no watch of the disk, so no case waits for an event of the system.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import TelemetryTestSupport
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for ``FilesGraph``.
@Suite("FilesGraphTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesGraphTests {

    // MARK: - Fixtures

    /// The text of each file that a case writes, unless the case gives one.
    private static let text = "hello\n"

    /// The selection of each item of the tree that a case reads.
    private static let itemSelection = "{ id path name kind }"

    /// The mode of a folder that no process can enter, so the attributes of
    /// each file in it cannot be read.
    private static let lockedFolderMode = 0o000

    /// The mode of a folder that the owner can read, write and enter.
    private static let openFolderMode = 0o755

    /// A session folder and its endpoint, for one case.
    struct Setup {
        /// The session folder.
        let root: URL

        /// The file context of the session, which the endpoint and the verbs
        /// share.
        let context: FileContext

        /// The endpoint over the session folder.
        let graph: FilesGraph

        /// Makes an empty session folder and its endpoint.
        ///
        /// - Parameters:
        ///   - excludePatterns: The host exclude patterns of the files
        ///     capability.
        ///   - readOnly: Whether the session forbids the writes.
        ///   - recordsChanges: Whether the writes record their changes in the
        ///     change journal.
        ///   - allowSymlinks: Whether the path guard resolves a symlink.
        ///   - additionalRoots: The other roots of the session.
        ///   - folder: The canonical session folder, or `nil` for a new
        ///     temporary folder.
        init(
            excludePatterns: [String] = [], readOnly: Bool = false, recordsChanges: Bool = false,
            allowSymlinks: Bool = false, additionalRoots: Set<URL> = [], folder: URL? = nil
        ) {
            root =
                folder
                ?? TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "FilesGraphTests"))
            context = FileContext(
                root: root, additionalRoots: additionalRoots, readOnly: readOnly, allowSymlinks: allowSymlinks,
                recordsChanges: recordsChanges, excludePatterns: excludePatterns)
            graph = FilesGraph(context: context, watch: FilesGraph.noWatch)
        }

        /// Writes a text file, and makes each parent folder that is missing.
        ///
        /// - Parameters:
        ///   - path: The path of the file, relative to the session folder.
        ///   - text: The text of the file.
        func write(_ path: String, text: String = FilesGraphTests.text) throws {
            try write(path, data: Data(text.utf8))
        }

        /// Writes a file, and makes each parent folder that is missing.
        ///
        /// - Parameters:
        ///   - path: The path of the file, relative to the session folder.
        ///   - data: The bytes of the file.
        func write(_ path: String, data: Data) throws {
            let url = root.appendingPathComponent(path, isDirectory: false)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }

        /// Makes an empty folder, and each parent folder that is missing.
        ///
        /// - Parameter path: The path of the folder, relative to the session
        ///   folder.
        func makeFolder(_ path: String) throws {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(path, isDirectory: true), withIntermediateDirectories: true)
        }

        /// Gives a folder another name, with the exact bytes of that name.
        /// The other name can differ only in the letter case or in the text
        /// form of a character.
        ///
        /// - Parameters:
        ///   - path: The path of the folder, relative to the session folder.
        ///   - newPath: The new path, relative to the session folder.
        func renameFolder(_ path: String, to newPath: String) throws {
            try #require(Foundation.rename(root.path + "/" + path, root.path + "/" + newPath) == 0)
        }

        /// Tells if two names that differ only in the letter case are two
        /// items on the volume of the test folders.
        ///
        /// - Returns: `true` for a volume with case-sensitive names.
        static func hasCaseSensitiveNames() throws -> Bool {
            let values = try TestRunFolder.temporary.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            guard let isSensitive = values.volumeSupportsCaseSensitiveNames as Bool? else {
                throw CocoaError(.fileReadUnknown)
            }
            return isSensitive
        }

        /// Reads the path of each item of the tree.
        ///
        /// - Returns: The paths, in the order of the response.
        func treePaths() async throws -> [String] {
            try await tree("{ path }").compactMap { $0["path"] as? String }
        }

        /// Reads each item at each level below a folder: each page of
        /// `files` with the folder as its path and the filter
        /// `under:<folder>`, to the last page.
        ///
        /// - Parameters:
        ///   - selection: The selection of each item, for example `{ path }`.
        ///   - folder: The folder, relative or absolute, or `nil` for the
        ///     session folder.
        /// - Returns: The items, in the order of the pages.
        /// - Throws: An error when a response has no page.
        func tree(_ selection: String, under folder: String? = nil) async throws -> [[String: Any]] {
            var shown = "."
            if let folder {
                shown = try await shownPath(of: folder)
            }
            let document =
                "query($path: String, $filter: String, $after: String) { files(path: $path, filter: $filter, "
                + "after: $after) { items \(selection) nextCursor } }"
            var items: [[String: Any]] = []
            var after: Map = .null
            repeat {
                let variables: [String: Map] = [
                    "path": folder.map(Map.string) ?? .null, "filter": .string("under:\(shown)"), "after": after,
                ]
                let page = try await run(document, variables: variables).object("files")
                items += try #require(page["items"] as? [[String: Any]])
                after = (page["nextCursor"] as? String).map(Map.string) ?? .null
            } while after != .null
            return items
        }

        /// Reads the path of a folder as the endpoint shows it.
        ///
        /// - Parameter folder: The folder, relative or absolute.
        /// - Returns: The path that `Query.file` gives for it.
        /// - Throws: An error when the response has no item.
        private func shownPath(of folder: String) async throws -> String {
            let reply = try await run("query($id: ID!) { file(id: $id) { path } }", variables: ["id": .string(folder)])
            return try #require(try reply.object("file")["path"] as? String, "errors: \(reply.messages)")
        }

        /// Writes a file in a folder, then locks the folder, so the attributes
        /// of the file cannot be read. The case calls ``unlock(_:)`` at its
        /// end, so the temporary folder can be removed.
        ///
        /// - Parameters:
        ///   - folder: The path of the folder, relative to the session folder.
        ///   - file: The name of the file in the folder.
        func writeLocked(_ folder: String, holding file: String) throws {
            try write(folder + "/" + file)
            try FileManager.default.setAttributes(
                [.posixPermissions: FilesGraphTests.lockedFolderMode],
                ofItemAtPath: root.appendingPathComponent(folder).path)
        }

        /// Opens a folder that ``writeLocked(_:holding:)`` locked.
        ///
        /// - Parameter folder: The path of the folder, relative to the session
        ///   folder.
        func unlock(_ folder: String) {
            try? FileManager.default.setAttributes(
                [.posixPermissions: FilesGraphTests.openFolderMode],
                ofItemAtPath: root.appendingPathComponent(folder).path)
        }

        /// Runs one document on the endpoint.
        ///
        /// - Parameters:
        ///   - document: The GraphQL document.
        ///   - variables: The values of the variables of the document.
        ///   - viewer: The client of the call, or `nil` for the agent.
        /// - Returns: The response.
        func run(
            _ document: String, variables: [String: Map] = [:], viewer: GraphQLViewer? = nil
        ) async throws -> GraphQLReply {
            try await GraphQLReply.run(document, variables: variables, viewer: viewer, on: graph)
        }

        /// Reads the text of a file of the session folder.
        ///
        /// - Parameter path: The path of the file, relative to the session
        ///   folder.
        /// - Returns: The text, or `nil` when nothing can be read at the path.
        func text(of path: String) -> String? {
            try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
    }

    // MARK: - The endpoint contract

    @Test("the endpoint is files, version 1, with the session folder scope")
    func theEndpointFacts() {
        let graph = Setup().graph

        #expect(
            [graph.name, graph.version, graph.scope.rawValue]
                == ["files", "1", GraphQLEndpointScope.sessionFolder.rawValue])
    }

    @Test("the endpoint conforms with no exception, with the tree and fileChanges alias probes")
    func theEndpointConforms() async throws {
        let setup = Setup()
        try setup.write("a.txt")
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        try setup.write("b.txt")
        await setup.graph.changes.rescan()
        let probes = [
            GraphQLAliasProbe(query: "{ tree { items { path } } }", from: "tree", to: "files"),
            GraphQLAliasProbe(
                query: "subscription($after: String) { fileChanges(after: $after) { added } }",
                variables: ["after": .string(cursor)], from: "fileChanges", to: "changes", kind: .subscription),
        ]

        let problems = await GraphQLEndpointConformance.problems(
            of: setup.graph, scope: .sessionFolder, probes: probes, codes: FilesGraphError.codes,
            clock: ManualRunClock())

        #expect(problems.isEmpty, "problems: \(problems)")
    }

    @Test("the schema matches the golden file")
    func theSchemaMatchesTheGoldenFile() {
        let goldenFile = RepositoryFile.root
            .appendingPathComponent("Tests/FoundationModelsMultitoolTests/Goldens")
            .appendingPathComponent("files.graphql")

        let problems = GraphQLSchemaGolden.problems(of: Setup().graph.schema, against: goldenFile)

        #expect(problems.isEmpty, "problems: \(problems)")
    }

    @Test("the schema has one mutation for the work of each write verb of tools.files")
    func theSchemaHasTheWriteMutations() throws {
        let mutation = try #require(try buildSchema(source: Setup().graph.schema).mutationType)

        #expect(
            try Set(mutation.fields().keys)
                == ["addFile", "updateFile", "removeFile", "patchFiles", "addFolder", "removeFolder", "trashFile"])
    }

    // MARK: - The tree

    @Test("files gives each file and each folder, in path order, with the path as the id")
    func filesGivesTheTree() async throws {
        let setup = Setup()
        try setup.write("Sources/App/main.swift")
        try setup.write("README.md")

        let items = try await setup.tree("\(Self.itemSelection)")

        #expect(
            items.map { [$0["id"], $0["path"], $0["name"], $0["kind"]] as? [String] }
                == [
                    ["README.md", "README.md", "README.md", "FILE"],
                    ["Sources", "Sources", "Sources", "FOLDER"],
                    ["Sources/App", "Sources/App", "App", "FOLDER"],
                    ["Sources/App/main.swift", "Sources/App/main.swift", "main.swift", "FILE"],
                ])
    }

    @Test("a package is one leaf of the tree, with none of its files")
    func aPackageIsOneLeaf() async throws {
        let setup = Setup()
        try setup.write("Docs/Guide.rtfd/TXT.rtf")
        try setup.write("Docs/Guide.rtfd/image.png")

        let items = try await setup.tree("{ path kind }")

        #expect(
            items.map { [$0["path"], $0["kind"]] as? [String] }
                == [["Docs", "FOLDER"], ["Docs/Guide.rtfd", "PACKAGE"]])
    }

    @Test("files does not give a file that a host exclude pattern names")
    func filesSkipsTheExcludedFiles() async throws {
        let setup = Setup(excludePatterns: ["*.log"])
        try setup.write("build.log")
        try setup.write("main.swift")

        let paths = try await setup.tree("{ path }").compactMap { $0["path"] as? String }

        #expect(paths == ["main.swift"])
    }

    @Test("files does not give a file that the ignore rules of git exclude")
    func filesSkipsTheIgnoredFiles() async throws {
        let setup = Setup()
        try setup.write("main.swift")
        try setup.write(".gitignore", text: "build/\n")
        try setup.write("build/output.o")
        try GitFixture.initRepository(at: setup.root)

        let paths = try await setup.tree("{ path }").compactMap { $0["path"] as? String }

        #expect(paths == ["main.swift"])
    }

    @Test("files gives an empty folder, and each folder that holds it")
    func filesGivesAnEmptyFolder() async throws {
        let setup = Setup()
        try setup.makeFolder("Outer/Empty")

        let items = try await setup.tree("{ path kind }")

        #expect(
            items.map { [$0["path"], $0["kind"]] as? [String] } == [["Outer", "FOLDER"], ["Outer/Empty", "FOLDER"]])
    }

    @Test("files gives a folder that holds only a hidden file")
    func filesGivesAFolderWithAHiddenFile() async throws {
        let setup = Setup()
        try setup.write("Empty/.keep")

        #expect(try await setup.treePaths() == ["Empty"])
    }

    @Test("files gives an empty package as a package")
    func filesGivesAnEmptyPackage() async throws {
        let setup = Setup()
        try setup.makeFolder("Guide.rtfd")

        let items = try await setup.tree("{ path kind }")

        #expect(items.map { [$0["path"], $0["kind"]] as? [String] } == [["Guide.rtfd", "PACKAGE"]])
    }

    @Test("files gives no empty folder that is hidden or that a host exclude pattern names")
    func filesSkipsTheHiddenAndExcludedEmptyFolders() async throws {
        let setup = Setup(excludePatterns: ["cache/"])
        for folder in ["Shown", ".hidden/Inner", "cache/Inner"] {
            try setup.makeFolder(folder)
        }

        #expect(try await setup.treePaths() == ["Shown"])
    }

    @Test("files gives no empty folder that the ignore rules of git exclude, and gives the folder that holds it")
    func filesSkipsTheIgnoredEmptyFolders() async throws {
        let setup = Setup()
        try setup.write(".gitignore", text: "build/\n")
        for folder in ["Shown", "build/Inner", "Sources/build"] {
            try setup.makeFolder(folder)
        }
        try GitFixture.initRepository(at: setup.root)

        #expect(try await setup.treePaths() == ["Shown", "Sources"])
    }

    @Test("files gives a package and not a folder in it")
    func filesGivesNoFolderOfAPackage() async throws {
        let setup = Setup()
        try setup.write("Guide.rtfd/TXT.rtf")
        try setup.makeFolder("Guide.rtfd/Images/Large")

        #expect(try await setup.treePaths() == ["Guide.rtfd"])
    }

    @Test("files gives the folder of another repository in the repository, and not a folder in it")
    func filesGivesTheFolderOfAnotherRepository() async throws {
        let setup = Setup()
        try setup.makeFolder("Clone/Inner")
        try GitFixture.initRepository(at: setup.root)
        try GitFixture.initRepository(at: setup.root.appendingPathComponent("Clone", isDirectory: true))

        #expect(try await setup.treePaths() == ["Clone"])
    }

    @Test("a folder whose letter case differs in the git index is in the tree one time, with the name of the index")
    func aFolderWithAnotherLetterCaseIsOneFolder() async throws {
        let setup = Setup()
        try setup.write("docs/sub/a.txt")
        try GitFixture.initRepository(at: setup.root)
        try GitFixture.stageAll(in: setup.root)
        try setup.renameFolder("docs/sub", to: "docs/Sub")
        try setup.renameFolder("docs", to: "Docs")
        try setup.makeFolder("Docs/Sub/Empty")

        // On a case-sensitive volume the file of the index is absent, and the
        // file of the disk is a new file.
        let expected =
            try Setup.hasCaseSensitiveNames()
            ? ["Docs", "Docs/Sub", "Docs/Sub/Empty", "Docs/Sub/a.txt"]
            : ["docs", "docs/sub", "docs/sub/Empty", "docs/sub/a.txt"]
        #expect(try await setup.treePaths() == expected)
    }

    @Test("a package whose letter case differs in the git index is in the tree one time")
    func aPackageWithAnotherLetterCaseIsOnePackage() async throws {
        let setup = Setup()
        try setup.write("demo.app/Contents/Info.plist")
        try GitFixture.initRepository(at: setup.root)
        try GitFixture.stageAll(in: setup.root)
        try setup.renameFolder("demo.app", to: "Demo.app")

        let expected = try Setup.hasCaseSensitiveNames() ? ["Demo.app"] : ["demo.app"]
        #expect(try await setup.treePaths() == expected)
    }

    @Test("the id of a folder has the same text form as the ids of its files")
    func aFolderHasTheTextFormOfItsFiles() async throws {
        let setup = Setup()
        let composed = "caf\u{E9}"
        let decomposed = "cafe\u{301}"
        try setup.write(decomposed + "/a.txt")
        // Foundation can write a name in another text form than the form that
        // it gets. The rename sets the exact bytes.
        try setup.renameFolder(decomposed, to: composed)
        try GitFixture.initRepository(at: setup.root)
        try GitFixture.stageAll(in: setup.root)
        try setup.renameFolder(composed, to: decomposed)

        let paths = try await setup.treePaths()

        // Two equal strings can have different bytes, so the case compares
        // the bytes.
        try #require(paths.count == 2)
        #expect(Array(paths[1].utf8) == Array((paths[0] + "/a.txt").utf8))
    }

    @Test("each folder of the walk gets the name of the list, at each level of the path")
    func eachLevelGetsTheNameOfTheList() {
        let names = FilesGraphTree.namedAsListed(
            ["Docs", "Docs/Other", "Docs/Sub", "Docs/Sub/Empty"], files: ["docs/sub/a.txt"]
        ) { _, _ in true }

        #expect(names == ["docs", "docs/Other", "docs/sub", "docs/sub/Empty"])
    }

    @Test("two different folders whose names differ only in the letter case both stay")
    func twoDifferentFoldersBothStay() {
        let walked = ["Docs", "Docs/Sub", "docs", "docs/Sub"]

        let names = FilesGraphTree.namedAsListed(walked, files: ["docs/Sub/a.txt"]) { _, _ in false }

        #expect(names == walked)
    }

    @Test("the walk examines the disk only for names that differ only in the letter case")
    func onlyNamesWithAnotherLetterCaseAreExamined() {
        var examined: [[String]] = []

        _ = FilesGraphTree.namedAsListed(
            ["Empty", "Guide", "Sources"], files: ["Sources/a.swift", "guide/a.txt"]
        ) { listed, walked in
            examined.append([listed, walked])
            return true
        }

        #expect(examined == [["guide", "Guide"]])
    }

    @Test("two folders on the disk are not the same folder, and a folder is the same folder as itself")
    func theIdentityOfAFolderIsItsPlaceOnTheDisk() throws {
        let setup = Setup()
        try setup.makeFolder("First")
        try setup.makeFolder("Second")

        #expect(FilesGraphTree.isSameFolder("First", "First", under: setup.root))
        #expect(!FilesGraphTree.isSameFolder("First", "Second", under: setup.root))
        #expect(!FilesGraphTree.isSameFolder("First", "Absent", under: setup.root))
    }

    @Test("a path that is a file in the list and a folder in the later walk is only a folder")
    func aFileThatBecameAFolderIsAFolder() {
        let tree = FilesGraphTree.joined(leaves: ["config", "main.swift"], folders: ["config", "config/Inner"])

        #expect(tree.leaves == ["main.swift"] && tree.folders == ["config", "config/Inner"])
    }

    @Test("a path that is a file and also holds a file of the same list is only a folder")
    func aFileThatHoldsAFileIsAFolder() {
        let tree = FilesGraphTree.joined(leaves: ["config", "config/a.txt"], folders: [])

        #expect(tree.leaves == ["config/a.txt"] && tree.folders == ["config"])
    }

    @Test("a folder that became a file after the list of its files is one folder, with its files")
    func aFolderThatBecameAFileStaysAFolder() {
        let tree = FilesGraphTree.joined(leaves: ["config/a.txt"], folders: [])

        #expect(tree.leaves == ["config/a.txt"] && tree.folders == ["config"])
    }

    @Test("a tree item whose attributes cannot be read logs the read failure at the error level")
    func anUnreadableTreeItemLogsTheFailure() async throws {
        let setup = Setup()
        try setup.writeLocked("Locked", holding: "secret.txt")
        defer { setup.unlock("Locked") }

        let records = try await TelemetryCapture.run(forbidding: []) { context in
            _ = FilesGraphTree.item(at: "Locked/secret.txt", kind: .file, under: setup.root)
            return LogReadback.records(.fileAttributesReadFailed, in: context)
        }

        #expect(records.map(\.level) == [.error])
    }

    @Test("a tree item that went away during the read logs no read failure")
    func aRemovedTreeItemLogsNoFailure() async throws {
        let setup = Setup()

        let records = try await TelemetryCapture.run(forbidding: []) { context in
            _ = FilesGraphTree.item(at: "gone.txt", kind: .file, under: setup.root)
            return LogReadback.records(.fileAttributesReadFailed, in: context)
        }

        #expect(records.isEmpty)
    }

    // MARK: - One file

    @Test("file gives the text and the size in bytes of a text file")
    func fileGivesTheTextAndTheSize() async throws {
        let setup = Setup()
        try setup.write("Notes/plan.md", text: "# Plan\n")

        let file = try await setup.run("{ file(id: \"Notes/plan.md\") { id kind size text } }").object("file")

        #expect(
            [file["id"] as? String, file["kind"] as? String, (file["size"] as? Int).map(String.init),
             file["text"] as? String]
                == ["Notes/plan.md", "FILE", "7", "# Plan\n"])
    }

    // MARK: - The lines of the text

    /// A text with two kinds of line terminator, and none after its last line.
    private static let rangeText = "one\ntwo\r\nthree\nfour"

    /// The arguments of a range of ``rangeText``, with the text of the range.
    static let ranges = [
        ("start: 2", "two\r\nthree\nfour"), ("end: 2", "one\ntwo\r\n"), ("start: 2, end: 2", "two\r\n"),
        ("start: 4, end: 9", "four"), ("start: 5", ""), ("start: null, end: null", rangeText),
    ]

    @Test("text gives the lines from start to end, and size stays the size of the whole file", arguments: ranges)
    func textGivesARangeOfLines(arguments: String, text: String) async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.rangeText)

        let file = try await setup.run("{ file(id: \"a.txt\") { size text(\(arguments)) } }").object("file")

        #expect(file["text"] as? String == text)
        #expect(file["size"] as? Int == Self.rangeText.utf8.count)
    }

    @Test("text refuses a start below 1 and an end before start", arguments: ["start: 0", "start: 3, end: 2"])
    func textRefusesARangeWithNoLine(arguments: String) async throws {
        let setup = Setup()
        try setup.write("a.txt")

        let reply = try await setup.run("{ file(id: \"a.txt\") { text(\(arguments)) } }")

        #expect(reply.codes == ["INVALID_FILE"])
    }

    @Test("file gives no text for a file that is not UTF-8 text, and still its size")
    func fileGivesNoTextForABinaryFile() async throws {
        let setup = Setup()
        try setup.write("image.bin", data: Data([0xFF, 0xFE, 0x00, 0x01]))

        let file = try await setup.run("{ file(id: \"image.bin\") { size text } }").object("file")

        #expect(file["text"] is NSNull && file["size"] as? Int == 4)
    }

    @Test("file gives the size of a file larger than 2 GiB")
    func fileGivesTheSizeOfALargeFile() async throws {
        let setup = Setup()
        let size: UInt64 = 3 << 30
        try setup.write("movie.mov", data: Data())
        let handle = try FileHandle(forWritingTo: setup.root.appendingPathComponent("movie.mov"))
        try handle.truncate(atOffset: size)
        try handle.close()

        let file = try await setup.run("{ file(path: \"movie.mov\") { size } }").object("file")

        #expect((file["size"] as? NSNumber)?.uint64Value == size)
    }

    @Test("file gives a folder with no size and no text")
    func fileGivesAFolder() async throws {
        let setup = Setup()
        try setup.write("Sources/main.swift")

        let file = try await setup.run("{ file(id: \"Sources\") { kind size text } }").object("file")

        #expect(file["kind"] as? String == "FOLDER" && file["size"] is NSNull && file["text"] is NSNull)
    }

    @Test("file gives a package with the size of all its files and no text")
    func fileGivesAPackage() async throws {
        let setup = Setup()
        try setup.write("Guide.rtfd/TXT.rtf", text: "abc")
        try setup.write("Guide.rtfd/Images/one.png", text: "defg")

        let file = try await setup.run("{ file(id: \"Guide.rtfd\") { kind size text } }").object("file")

        #expect(file["kind"] as? String == "PACKAGE" && file["size"] as? Int == 7 && file["text"] is NSNull)
    }

    @Test("file gives FILE_UNREADABLE for the size of a package with a folder that cannot be read")
    func fileGivesUnreadableForAPackageWithALockedFolder() async throws {
        let setup = Setup()
        try setup.write("Guide.rtfd/TXT.rtf", text: "abc")
        try setup.writeLocked("Guide.rtfd/Images", holding: "one.png")
        defer { setup.unlock("Guide.rtfd/Images") }

        let reply = try await setup.run("{ file(path: \"Guide.rtfd\") { size } }")

        #expect(reply.codes == ["FILE_UNREADABLE"])
    }

    @Test("file gives null for a path where there is no file")
    func fileGivesNullForAnAbsentPath() async throws {
        let reply = try await Setup().run("{ file(path: \"Missing/absent.txt\") { path } }")

        #expect(reply.isNull("file") && reply.codes.isEmpty)
    }

    @Test("the kind of a path whose attributes cannot be read gives FILE_UNREADABLE")
    func theKindOfALockedPathIsUnreadable() throws {
        let setup = Setup()
        try setup.writeLocked("Locked", holding: "secret.txt")
        defer { setup.unlock("Locked") }
        let url = setup.root.appendingPathComponent("Locked/secret.txt")

        #expect {
            try FilesGraphResolver.kind(at: url, reportedAs: "Locked/secret.txt")
        } throws: { error in
            (error as? FilesGraphError)?.code == "FILE_UNREADABLE"
        }
    }

    @Test("the kind of a path where there is no file is nil, with no error")
    func theKindOfAnAbsentPathIsNil() throws {
        let url = Setup().root.appendingPathComponent("Missing/absent.txt")

        #expect(try FilesGraphResolver.kind(at: url, reportedAs: "Missing/absent.txt") == nil)
    }

    @Test("the kind of a path under a regular file is nil, with no error")
    func theKindOfAPathUnderARegularFileIsNil() throws {
        let setup = Setup()
        try setup.write("plain.txt")
        let url = setup.root.appendingPathComponent("plain.txt/child")

        #expect(try FilesGraphResolver.kind(at: url, reportedAs: "plain.txt/child") == nil)
    }

    /// The errors that say that nothing is at the path: each code that
    /// `FilesGraphTree.isAbsentPathError` maps to an absent path.
    private static let absentPathErrors = [
        NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError),
        NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError),
        NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT)),
        NSError(domain: NSPOSIXErrorDomain, code: Int(ENOTDIR)),
        cocoaReadError(causedBy: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOTDIR))),
    ]

    /// The errors that say that a path is present but cannot be read: a code
    /// of each known domain that is not an absent path, a general Cocoa read
    /// error with and without a cause, and a domain that the function does
    /// not know.
    private static let presentPathErrors = [
        NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError),
        NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError),
        cocoaReadError(causedBy: NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))),
        NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)),
        NSError(domain: NSURLErrorDomain, code: NSURLErrorFileDoesNotExist),
    ]

    /// A general Cocoa read error with an underlying error, as Foundation
    /// gives it for a path under a regular file.
    ///
    /// - Parameter cause: The underlying error.
    /// - Returns: The error.
    private static func cocoaReadError(causedBy cause: NSError) -> NSError {
        NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError, userInfo: [NSUnderlyingErrorKey: cause])
    }

    @Test("an error that says that nothing is at the path is an absent path", arguments: absentPathErrors)
    func anAbsentPathErrorIsAbsent(error: NSError) {
        #expect(FilesGraphTree.isAbsentPathError(error))
    }

    @Test("an error that does not say that nothing is at the path is not an absent path", arguments: presentPathErrors)
    func aPresentPathErrorIsNotAbsent(error: NSError) {
        #expect(!FilesGraphTree.isAbsentPathError(error))
    }

    @Test("file refuses a path outside the session folder with PATH_REFUSED")
    func fileRefusesAPathOutsideTheRoot() async throws {
        let reply = try await Setup().run("{ file(id: \"/etc/hosts\") { id } }")

        #expect(reply.codes == ["PATH_REFUSED"])
    }

    @Test("file refuses a path that climbs out of the session folder with PATH_REFUSED")
    func fileRefusesAClimbingPath() async throws {
        let reply = try await Setup().run("{ file(id: \"../secret.txt\") { id } }")

        #expect(reply.codes == ["PATH_REFUSED"])
    }

    // MARK: - The endpoint of runCode

    @Test("runCode gives the files endpoint of its files capability")
    func runCodeGivesTheFilesEndpoint() throws {
        let root = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "FilesGraphTests"))
        let registry = try MultiTool.Builder(mode: .open).withFiles(root: root).buildRegistry()

        let tool: any Tool = MultiTool(registry: registry)

        #expect(
            (tool as? any GraphQLEndpointTool)?.graphQLEndpoints.map(\.endpointDescription.name) == ["files"])
    }
}

extension FilesGraph {
    /// The watch of a case: none. A case reads the tree again with
    /// `changes.rescan()`, so it knows when each change is in the log.
    static let noWatch: FolderTreeWatch.Starter = { _, _ in nil }
}
