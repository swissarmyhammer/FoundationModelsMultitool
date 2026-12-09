// `FilesGraphFolderTests` — the argument `path` of `Query.files`: the tree
// below one folder of the session, with the path rules of `tools.files.list`.

import Foundation
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests for the tree below one folder.
@Suite("FilesGraphFolderTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesGraphFolderTests {

    /// A session folder and its endpoint.
    typealias Setup = FilesGraphTests.Setup

    /// Makes a session folder with two folders whose names start with the same
    /// text, and one file outside them.
    ///
    /// - Returns: The setup.
    private static func sourceTree() throws -> Setup {
        let setup = Setup()
        for path in ["Sources/App/main.swift", "Sources/util.swift", "SourcesOld/old.swift", "README.md"] {
            try setup.write(path)
        }
        return setup
    }

    /// Runs `Query.files` with a path.
    ///
    /// - Parameters:
    ///   - path: The path of the folder.
    ///   - setup: The session folder and its endpoint.
    /// - Returns: The response.
    private static func run(_ path: String, in setup: Setup) async throws -> GraphQLReply {
        try await setup.run(
            "query($path: String) { files(path: $path) { items { id path } } }", variables: ["path": .string(path)])
    }

    /// Reads the items of the page of a `files` response.
    ///
    /// - Parameter reply: The response.
    /// - Returns: The items.
    /// - Throws: An error when the response has no page.
    private static func items(of reply: GraphQLReply) throws -> [[String: Any]] {
        try #require(try reply.object("files")["items"] as? [[String: Any]], "errors: \(reply.messages)")
    }

    /// Reads the paths of the tree below a folder.
    ///
    /// - Parameters:
    ///   - path: The path of the folder.
    ///   - setup: The session folder and its endpoint.
    /// - Returns: The paths, in the order of the response.
    private static func paths(below path: String, in setup: Setup) async throws -> [String] {
        try await setup.tree("{ path }", under: path).compactMap { $0["path"] as? String }
    }

    /// Reads the id and the text of one file with `Query.file`.
    ///
    /// - Parameters:
    ///   - id: The id that `Query.files` gave.
    ///   - setup: The session folder and its endpoint.
    /// - Returns: The id and the text.
    private static func file(_ id: String, in setup: Setup) async throws -> [String]? {
        let reply = try await setup.run(
            "query($id: ID!) { file(id: $id) { id text } }", variables: ["id": .string(id)])
        let file = try reply.object("file")
        return [file["id"], file["text"]] as? [String]
    }

    // MARK: - The tree

    @Test("files with a path gives the tree below that folder, with paths relative to the session folder")
    func filesGivesTheTreeBelowTheFolder() async throws {
        let paths = try await Self.paths(below: "Sources", in: Self.sourceTree())

        #expect(paths == ["Sources/App", "Sources/App/main.swift", "Sources/util.swift"])
    }

    @Test("files takes an inner folder, with and with no slash at its end", arguments: ["Sources/App", "Sources/App/"])
    func filesTakesAnInnerFolder(_ path: String) async throws {
        let paths = try await Self.paths(below: path, in: Self.sourceTree())

        #expect(paths == ["Sources/App/main.swift"])
    }

    @Test("files takes the absolute path of a folder, and the paths of the result stay relative")
    func filesTakesAnAbsolutePath() async throws {
        let setup = try Self.sourceTree()

        let paths = try await Self.paths(below: setup.root.appendingPathComponent("Sources/App").path, in: setup)

        #expect(paths == ["Sources/App/main.swift"])
    }

    @Test("files with the session folder as the path gives the whole tree")
    func filesOfTheSessionFolderIsTheWholeTree() async throws {
        let setup = try Self.sourceTree()
        let tree = try await setup.treePaths()

        let relative = try await Self.paths(below: ".", in: setup)
        let absolute = try await Self.paths(below: setup.root.path, in: setup)

        #expect(relative == tree && absolute == tree)
    }

    @Test("files with a null path gives the whole tree")
    func filesWithANullPathIsTheWholeTree() async throws {
        let setup = try Self.sourceTree()
        let level = try await Self.items(of: setup.run("{ files { items { path } } }"))

        let paths = try await Self.items(of: setup.run("{ files(path: null) { items { path } } }"))

        #expect(paths.map { $0["path"] as? String } == level.map { $0["path"] as? String })
    }

    @Test("the id of an item below a folder works in file(id:)")
    func theIDWorksInFile() async throws {
        let setup = try Self.sourceTree()
        let id = try #require(try await Self.items(of: Self.run("Sources/App", in: setup)).first?["id"] as? String)

        let file = try await Self.file(id, in: setup)

        #expect(file == ["Sources/App/main.swift", "hello\n"])
    }

    @Test("files of an empty folder gives no item")
    func filesOfAnEmptyFolderIsEmpty() async throws {
        let setup = Setup()
        try setup.makeFolder("Empty")

        let paths = try await Self.paths(below: "Empty", in: setup)

        #expect(paths.isEmpty)
    }

    @Test("files takes the name of the disk and gives the name of the index when the letter case differs")
    func filesTakesTheNameOfTheDisk() async throws {
        let setup = Setup()
        try setup.write("docs/a.txt")
        try GitFixture.initRepository(at: setup.root)
        try GitFixture.stageAll(in: setup.root)
        try setup.renameFolder("docs", to: "Docs")

        let paths = try await Self.paths(below: "Docs", in: setup)

        #expect(paths == (try Setup.hasCaseSensitiveNames() ? ["Docs/a.txt"] : ["docs/a.txt"]))
    }

    @Test("files of a folder in another root of the session gives absolute paths, which work in file(id:)")
    func filesOfAnotherRootGivesAbsolutePaths() async throws {
        let other = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "FilesGraphFolderTests"))
        let inner = other.appendingPathComponent("Inner", isDirectory: true)
        let file = inner.appendingPathComponent("b.txt")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: false)
        try Data("other".utf8).write(to: file)
        let setup = Setup(additionalRoots: [other])

        let rootPaths = try await Self.paths(below: other.path, in: setup)
        let innerPaths = try await Self.paths(below: inner.path, in: setup)
        let item = try await Self.file(file.path, in: setup)

        #expect(rootPaths == [inner.path, file.path])
        #expect(innerPaths == [file.path])
        #expect(item == [file.path, "other"])
    }

    // MARK: - A root that holds the session folder

    /// The host patterns of a session in another root.
    private static let anchoredPatterns = ["/private/", "/key.txt"]

    /// Makes a session folder in another root of the session, with anchored
    /// host patterns. The root and the session folder each have the items that
    /// the patterns name, and the patterns are for the session folder only.
    ///
    /// - Parameter isRepository: Whether the other root is the work folder of a
    ///   repository.
    /// - Returns: The setup, and the other root.
    private static func nestedSession(isRepository: Bool = false) throws -> (setup: Setup, outer: URL) {
        let outer = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "FilesGraphFolderTests"))
        let folder = outer.appendingPathComponent("Session", isDirectory: true)
        let setup = Setup(excludePatterns: anchoredPatterns, additionalRoots: [outer], folder: folder)
        for path in ["a.txt", "key.txt", "private/secret.txt", "../key.txt", "../private/open.txt"] {
            try setup.write(path)
        }
        if isRepository {
            try GitFixture.initRepository(at: outer)
            try GitFixture.stageAll(in: outer)
        }
        return (setup, outer)
    }

    /// The paths of ``nestedSession(isRepository:)`` that a client sees.
    ///
    /// - Parameter outer: The root that holds the session folder.
    /// - Returns: The paths, in path order.
    private static func shownPaths(in outer: URL) -> [String] {
        [".", outer.path + "/key.txt", outer.path + "/private", outer.path + "/private/open.txt", "a.txt"]
    }

    @Test(
        "files of a root that holds the session folder matches the host patterns in the session folder only",
        arguments: [false, true])
    func thePatternsAreRelativeToTheSessionFolder(isRepository: Bool) async throws {
        let (setup, outer) = try Self.nestedSession(isRepository: isRepository)

        let paths = try await Self.paths(below: outer.path, in: setup)

        #expect(paths == Self.shownPaths(in: outer))
    }

    @Test(
        "a session folder whose letter case differs in the git index keeps its patterns and its ids",
        .enabled(if: try !Setup.hasCaseSensitiveNames()))
    func thePatternsApplyWithTheNameOfTheIndex() async throws {
        let (first, outer) = try Self.nestedSession(isRepository: true)
        try first.renameFolder("../Session", to: "../SESSION")
        let setup = Setup(
            excludePatterns: Self.anchoredPatterns, additionalRoots: [outer],
            folder: outer.appendingPathComponent("SESSION", isDirectory: true))

        let paths = try await Self.paths(below: outer.path, in: setup)

        #expect(paths == Self.shownPaths(in: outer))
    }

    @Test("each id of files(path:) is the id that file(id:) gives for the same item")
    func eachItemHasOneID() async throws {
        let (setup, outer) = try Self.nestedSession()
        let shown = Self.shownPaths(in: outer)

        let ids = try await setup.tree("{ id }", under: outer.path).compactMap { $0["id"] as? String }
        var idsOfFile: [String] = []
        var idsOfLocation: [String] = []
        for path in shown {
            let location = path.hasPrefix("/") ? path : setup.root.appendingPathComponent(path).standardizedFileURL.path
            idsOfFile.append(try #require(try await Self.id(of: path, in: setup)))
            idsOfLocation.append(try #require(try await Self.id(of: location, in: setup)))
        }

        #expect(ids == shown)
        #expect(idsOfFile == shown)
        #expect(idsOfLocation == shown)
    }

    /// Reads the id that `Query.file` gives for a path.
    ///
    /// - Parameters:
    ///   - path: The path, relative or absolute.
    ///   - setup: The session folder and its endpoint.
    /// - Returns: The id.
    private static func id(of path: String, in setup: Setup) async throws -> String? {
        let reply = try await setup.run(
            "query($id: ID!) { file(id: $id) { id } }", variables: ["id": .string(path)])
        return try reply.object("file")["id"] as? String
    }

    @Test("files of the session folder gives its tree also when another root holds it")
    func filesOfTheNestedSessionFolder() async throws {
        let (setup, _) = try Self.nestedSession()

        let paths = try await Self.paths(below: setup.root.path, in: setup)

        #expect(paths == ["a.txt"])
    }

    @Test(
        "glob and grep of a root that holds the session folder match the host patterns in the session folder",
        arguments: [
            ("glob", #"pattern: "*.txt""#), ("grep", #"pattern: "hello", outputMode: "filesWithMatches""#),
        ])
    func theSearchesUseTheSessionFolder(field: String, arguments: String) async throws {
        let (setup, outer) = try Self.nestedSession()

        let reply = try await setup.run(
            "query($path: String) { \(field)(\(arguments), path: $path) { files } }",
            variables: ["path": .string(outer.path)])

        let files = try #require(try reply.object(field)["files"] as? [String])
        #expect(files.sorted() == [outer.path + "/key.txt", outer.path + "/private/open.txt", "a.txt"])
    }

    @Test("grep of one file in another root gives the path that file(id:) gives")
    func grepOfAFileInAnotherRootGivesItsPath() async throws {
        let (setup, outer) = try Self.nestedSession()
        let path = outer.path + "/key.txt"

        let reply = try await setup.run(
            #"query($path: String) { grep(pattern: "hello", path: $path, outputMode: "filesWithMatches") { files } }"#,
            variables: ["path": .string(path)])

        #expect(try reply.object("grep")["files"] as? [String] == [path])
    }

    // MARK: - The folders that the whole tree does not show

    @Test(
        "files of a folder that the whole tree does not show, and of a folder in it, gives no item",
        arguments: [".hidden", ".hidden/Inner", "ignored", "ignored/Inner", "excluded", "excluded/Inner"])
    func filesOfASkippedFolderIsEmpty(_ path: String) async throws {
        let setup = Setup(excludePatterns: ["excluded/"])
        try setup.write(".gitignore", text: "ignored/\n")
        for folder in [".hidden", "ignored", "excluded"] {
            try setup.write("\(folder)/Inner/a.txt")
        }
        try GitFixture.initRepository(at: setup.root)

        let paths = try await Self.paths(below: path, in: setup)

        #expect(paths.isEmpty)
    }

    @Test("files of a package, which is one leaf, gives no item", arguments: ["Guide.rtfd", "Guide.rtfd/Images"])
    func filesOfAPackageIsEmpty(_ path: String) async throws {
        let setup = Setup()
        try setup.write("Guide.rtfd/Images/one.png")

        let paths = try await Self.paths(below: path, in: setup)

        #expect(paths.isEmpty)
    }

    @Test("files gives only the tracked file of an ignored folder, as the whole tree does")
    func filesGivesATrackedFileOfAnIgnoredFolder() async throws {
        let setup = Setup()
        try setup.write("build/kept.txt")
        try GitFixture.initRepository(at: setup.root)
        try GitFixture.stageAll(in: setup.root)
        try setup.write(".gitignore", text: "build/\n")
        try setup.write("build/output.o")

        let tree = try await setup.treePaths()
        let paths = try await Self.paths(below: "build", in: setup)

        #expect(tree == ["build", "build/kept.txt"])
        #expect(paths == ["build/kept.txt"])
    }

    // MARK: - Another repository in the session folder

    @Test("files of another repository in the session folder uses its ignore rules and the host patterns")
    func filesOfAnotherRepository() async throws {
        let setup = Setup(excludePatterns: ["/clone/private/"])
        try setup.write("a.txt")
        for path in ["a.txt", "src/b.txt", "build/o.txt", "private/key.txt", ".hidden/c.txt", "Guide.rtfd/TXT.rtf"] {
            try setup.write("clone/" + path)
        }
        try setup.write("clone/.gitignore", text: "build/\n")
        try GitFixture.initRepository(at: setup.root)
        try GitFixture.initRepository(at: setup.root.appendingPathComponent("clone", isDirectory: true))

        #expect(try await setup.treePaths() == ["a.txt", "clone"])
        #expect(
            try await Self.paths(below: "clone", in: setup)
                == ["clone/Guide.rtfd", "clone/a.txt", "clone/src", "clone/src/b.txt"])
        #expect(try await Self.paths(below: "clone/src", in: setup) == ["clone/src/b.txt"])
        for path in ["clone/build", "clone/private", "clone/.hidden", "clone/Guide.rtfd"] {
            #expect(try await Self.paths(below: path, in: setup).isEmpty, "path: \(path)")
        }
    }

    @Test("files of another repository that the outer repository ignores gives its files")
    func filesOfAnIgnoredRepository() async throws {
        let setup = Setup()
        try setup.write(".gitignore", text: "clone/\n")
        try setup.write("clone/a.txt")
        try GitFixture.initRepository(at: setup.root)
        try GitFixture.initRepository(at: setup.root.appendingPathComponent("clone", isDirectory: true))

        #expect(try await setup.treePaths().isEmpty)
        #expect(try await Self.paths(below: "clone", in: setup) == ["clone/a.txt"])
    }

    @Test(
        "files of another repository in a hidden folder, in a package or in an excluded folder gives no item",
        arguments: [".hidden", "Guide.rtfd", "excluded"])
    func filesOfARepositoryInASkippedFolderIsEmpty(_ folder: String) async throws {
        let setup = Setup(excludePatterns: ["excluded/"])
        try setup.write(folder + "/clone/src/a.txt")
        try GitFixture.initRepository(at: setup.root.appendingPathComponent(folder + "/clone", isDirectory: true))

        #expect(try await Self.paths(below: folder + "/clone", in: setup).isEmpty)
        #expect(try await Self.paths(below: folder + "/clone/src", in: setup).isEmpty)
    }

    // MARK: - The refusals

    /// Each path that `tools.files.list` refuses, with the code of the
    /// endpoint.
    static let refusals = [
        ("/etc", "PATH_REFUSED"), ("../other", "PATH_REFUSED"), ("", "PATH_REFUSED"), ("link", "PATH_REFUSED"),
        ("absent", "INVALID_FILE"), ("absent/inner", "INVALID_FILE"), ("README.md", "INVALID_FILE"),
    ]

    @Test("files refuses each path that the verb list refuses, with the code that glob gives", arguments: refusals)
    func filesRefusesThePathsOfTheVerb(path: String, code: String) async throws {
        let setup = try Self.sourceTree()
        try FileManager.default.createSymbolicLink(
            at: setup.root.appendingPathComponent("link"),
            withDestinationURL: setup.root.appendingPathComponent("Sources", isDirectory: true))

        let listed = try await List(context: setup.context).call(arguments: ListArguments(path: path))
        let globbed = try await setup.run(
            #"query($path: String) { glob(pattern: "*.swift", path: $path) { files } }"#,
            variables: ["path": .string(path)])
        let reply = try await Self.run(path, in: setup)

        #expect(listed.correction != nil)
        #expect(globbed.codes == [code])
        #expect(reply.codes == [code])
    }

    @Test("the error of an absent folder has the correction of the verb list")
    func theErrorHasTheCorrectionOfTheVerb() async throws {
        let setup = Setup()
        let listed = try await List(context: setup.context).call(arguments: ListArguments(path: "absent"))
        let correction = try #require(listed.correction)

        let reply = try await Self.run("absent", in: setup)

        #expect(reply.messages == [correction])
    }

    // MARK: - The names

    @Test(
        "files refuses each alias of path in the table of the tool with a correction that names path",
        arguments: FileNames.file.parameters[FileNames.key] ?? [])
    func filesRefusesEachAliasOfThePath(_ alias: String) async throws {
        let reply = try await Self.sourceTree().run("{ files(\(alias): \"Sources/App\") { items { path } } }")

        #expect(reply.refusesWrongName(correctingTo: FileNames.key), "errors: \(reply.messages)")
    }
}
