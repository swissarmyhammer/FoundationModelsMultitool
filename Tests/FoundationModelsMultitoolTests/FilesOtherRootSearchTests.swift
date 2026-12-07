// `FilesOtherRootSearchTests` — `glob` and `grep` of a folder in another root
// of the session: they give each file of the folder, and they agree with
// `list` and with `files(path:)`.

import Foundation
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests for the searches in another root of the session.
@Suite("FilesOtherRootSearchTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesOtherRootSearchTests {

    /// A session folder and its endpoint.
    typealias Setup = FilesGraphTests.Setup

    /// The place of the other root.
    enum Place: CaseIterable {
        /// The other root holds the session folder.
        case holdsTheSessionFolder

        /// The other root is beside the session folder.
        case besideTheSessionFolder

        /// The other root is beside the session folder, and is the work folder
        /// of its own repository.
        case ownRepository
    }

    /// A search verb, which gives the paths of the files that it finds.
    enum Search: CaseIterable {
        /// The `glob` verb, with the pattern of each text file.
        case glob

        /// The `grep` verb, with the text of each file.
        case grep

        /// Runs the search.
        ///
        /// - Parameters:
        ///   - path: The folder to search, or `nil` for the session folder.
        ///   - context: The file context of the session.
        /// - Returns: The paths in text order, or the correction.
        func files(at path: String?, in context: FileContext) async throws -> (files: [String], correction: String?) {
            switch self {
            case .glob:
                let result = try await Glob(context: context).call(
                    arguments: GlobArguments(pattern: "*.txt", path: path))
                return (result.files.sorted(), result.correction)
            case .grep:
                let result = try await Grep(context: context).call(
                    arguments: GrepArguments(pattern: "hello", path: path, outputMode: "filesWithMatches"))
                return ((result.files ?? []).sorted(), result.correction)
            }
        }
    }

    /// The host patterns of each session. They name items of the session
    /// folder, and the other root has items with the same names.
    private static let patterns = ["/private/", "/key.txt"]

    /// The files that each root has below itself.
    private static let names = ["key.txt", "private/open.txt", "src/a.txt"]

    /// Makes an empty canonical folder.
    ///
    /// - Returns: The folder.
    private static func makeFolder() -> URL {
        TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "FilesOtherRootSearchTests"))
    }

    /// Writes a text file that each search finds.
    ///
    /// - Parameters:
    ///   - name: The path of the file, relative to the folder.
    ///   - folder: The folder.
    ///   - text: The text of the file.
    private static func write(_ name: String, in folder: URL, text: String = "hello\n") throws {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// Makes a session with another root. Each of the two has the same files.
    ///
    /// - Parameter place: The place of the other root.
    /// - Returns: The session, and the other root.
    private static func session(_ place: Place) throws -> (setup: Setup, other: URL) {
        let other = makeFolder()
        let folder = place == .holdsTheSessionFolder ? other.appendingPathComponent("Session") : makeFolder()
        for name in names {
            try write(name, in: other)
            try write(name, in: folder)
        }
        if place == .ownRepository {
            try GitFixture.initRepository(at: other)
            try write(".gitignore", in: other, text: "ignored/\n")
            try write("ignored/out.txt", in: other)
        }
        return (Setup(excludePatterns: patterns, additionalRoots: [other], folder: folder), other)
    }

    /// The absolute paths of files in a folder.
    ///
    /// - Parameters:
    ///   - names: The paths of the files, relative to the folder.
    ///   - folder: The folder.
    /// - Returns: The absolute paths, in the same order.
    private static func absolute(_ names: [String], in folder: URL) -> [String] {
        names.map { folder.path + "/" + $0 }
    }

    /// Reads the paths of the files, with no folder, that `files(path:)` gives.
    ///
    /// - Parameters:
    ///   - folder: The folder.
    ///   - setup: The session.
    /// - Returns: The paths, in text order.
    private static func treeFiles(below folder: URL, in setup: Setup) async throws -> [String] {
        let reply = try await setup.run(
            "query($path: String) { files(path: $path) { path kind } }", variables: ["path": .string(folder.path)])
        try #require(reply.codes.isEmpty, "errors: \(reply.messages)")
        return try reply.list("files").filter { $0["kind"] as? String == "FILE" }
            .compactMap { $0["path"] as? String }.sorted()
    }

    // MARK: - The files of the other root

    @Test("a search of another root gives each file of it, and the patterns apply in the session folder only",
        arguments: Place.allCases, Search.allCases)
    func aSearchGivesEachFileOfTheRoot(place: Place, search: Search) async throws {
        let (setup, other) = try Self.session(place)

        let result = try await search.files(at: other.path, in: setup.context)

        let sessionFiles = place == .holdsTheSessionFolder ? ["src/a.txt"] : []
        #expect(result.correction == nil)
        #expect(result.files == Self.absolute(Self.names, in: other) + sessionFiles)
    }

    @Test("a search of an inner folder of another root gives the files of that folder",
        arguments: Place.allCases, Search.allCases)
    func aSearchGivesTheFilesOfAnInnerFolder(place: Place, search: Search) async throws {
        let (setup, other) = try Self.session(place)

        let result = try await search.files(at: other.path + "/private", in: setup.context)

        #expect(result.files == Self.absolute(["private/open.txt"], in: other))
    }

    @Test("the lines of grep in another root have the absolute path of the file")
    func theLinesOfGrepHaveTheAbsolutePath() async throws {
        let (setup, other) = try Self.session(.besideTheSessionFolder)

        let result = try await Grep(context: setup.context).call(
            arguments: GrepArguments(pattern: "hello", path: other.path + "/src"))

        #expect(result.matches?.map(\.file) == Self.absolute(["src/a.txt"], in: other))
    }

    /// A folder of the other root that has also another repository, `nested`.
    enum Folder: String, CaseIterable {
        /// The other root.
        case root = ""

        /// A folder that is in no other repository.
        case inner = "/src"

        /// The work folder of the other repository.
        case repository = "/nested"

        /// A folder in the other repository.
        case innerOfRepository = "/nested/src"

        /// The names that `list` gives for the folder, and maybe more names.
        var entries: Set<String> {
            switch self {
            case .root: ["key.txt", "private/", "src/", "nested/"]
            case .inner: ["a.txt"]
            case .repository: ["a.txt", "src/"]
            case .innerOfRepository: ["b.txt"]
            }
        }

        /// The files that the other verbs give for the folder, relative to the
        /// other root, or `nil` when they depend on the place of the root.
        var files: [String]? {
            switch self {
            case .root: nil
            case .inner: ["src/a.txt"]
            case .repository: ["nested/a.txt", "nested/src/b.txt"]
            case .innerOfRepository: ["nested/src/b.txt"]
            }
        }
    }

    @Test("glob, grep and files(path:) give the same files of another root, and list gives each name",
        arguments: Place.allCases, Folder.allCases)
    func theVerbsAgree(place: Place, folder: Folder) async throws {
        let (setup, other) = try Self.session(place)
        let nested = other.appendingPathComponent("nested", isDirectory: true)
        for name in ["a.txt", "src/b.txt", "build/o.txt"] {
            try Self.write(name, in: nested)
        }
        try Self.write(".gitignore", in: nested, text: "build/\n")
        try GitFixture.initRepository(at: nested)
        let path = other.path + folder.rawValue

        let tree = try await Self.treeFiles(below: URL(fileURLWithPath: path), in: setup)
        let glob = try await Search.glob.files(at: path, in: setup.context).files
        let grep = try await Search.grep.files(at: path, in: setup.context).files
        let listed = try await List(context: setup.context).call(arguments: ListArguments(path: path)).entries

        #expect(!tree.isEmpty && glob == tree && grep == tree)
        #expect(folder.files.map { Self.absolute($0, in: other) == tree } ?? true, "files: \(tree)")
        #expect(Set(listed).isSuperset(of: folder.entries))
    }

    // MARK: - The letter case of the git index

    /// Makes a folder `Docs` with one file, where the git index has `docs`.
    ///
    /// - Returns: The work folder of the repository.
    private static func renamedFolder() throws -> URL {
        let repository = makeFolder()
        try write("docs/inner/a.txt", in: repository)
        try GitFixture.initRepository(at: repository)
        try GitFixture.stageAll(in: repository)
        try Setup(folder: repository).renameFolder("docs", to: "Docs")
        return repository
    }

    /// A path in the session folder has the names of the git index, the same as
    /// a call with no path and the tree, thus a host pattern sees the names that
    /// main gives it. A path in another root starts with the folder of the call,
    /// as the disk names it.
    @Test("a search of a folder gives its tracked files when the git index has another letter case of the folder",
        .enabled(if: try !Setup.hasCaseSensitiveNames()), arguments: Search.allCases)
    func aSearchFindsTheFolderInTheIndex(search: Search) async throws {
        let repository = try Self.renamedFolder()
        let beside = Setup(additionalRoots: [repository], folder: Self.makeFolder())
        let session = Setup(folder: repository)

        for folder in ["Docs", "Docs/inner"] {
            let files = try await search.files(at: repository.path + "/" + folder, in: beside.context).files
            let sessionFiles = try await search.files(at: folder, in: session.context).files
            #expect(files == [repository.path + "/Docs/inner/a.txt"], "folder: \(folder)")
            #expect(sessionFiles == ["docs/inner/a.txt"], "folder: \(folder)")
        }
        #expect(try await search.files(at: nil, in: session.context).files == ["docs/inner/a.txt"])
        #expect(try await session.treePaths() == ["docs", "docs/inner", "docs/inner/a.txt"])
    }

    /// A folder with one name in the git index and another name on the disk.
    /// The volume finds the two names equal, but the comparison of the host
    /// patterns does not join them.
    struct IndexNames: Sendable {
        /// The folder that holds the folder, relative to the session folder,
        /// or empty for the session folder. The owner can enter it, but cannot
        /// read it.
        let parent: String

        /// The name of the folder in the git index.
        let index: String

        /// The name of the folder on the disk.
        let disk: String

        /// The host pattern, which names the path of the index.
        let pattern: String

        /// The path of the folder in the index, relative to the session folder.
        var indexPath: String { parent.isEmpty ? index : parent + "/" + index }

        /// The path of the folder on the disk, relative to the session folder.
        var diskPath: String { parent.isEmpty ? disk : parent + "/" + disk }
    }

    /// The cases of the review of 2026-12-07 07:29: the long s, a Cyrillic
    /// letter that the case folding does not join with its usual letter, and
    /// the long s below a folder that the owner cannot read.
    private static let indexNames = [
        IndexNames(parent: "", index: "secret", disk: "\u{17F}ecret", pattern: "/secret/"),
        IndexNames(parent: "", index: "\u{1C80}x", disk: "\u{432}x", pattern: "/\u{1C80}x/"),
        IndexNames(parent: "top", index: "secret", disk: "\u{17F}ecret", pattern: "/top/secret/"),
    ]

    /// The mode of a folder that the owner can write and enter, but not read.
    private static let enterOnlyFolderMode = 0o311

    /// The mode of a folder that the owner can read, write and enter.
    private static let openFolderMode = 0o755

    /// Makes a session folder that is a repository, where the index has the
    /// file `k.txt` in a folder with the name of the index and the disk has
    /// that folder with the name of the disk. The case calls
    /// ``openParent(of:in:)`` at its end, so the temporary folder can be
    /// removed.
    ///
    /// - Parameter names: The two names of the folder, and the host pattern.
    /// - Returns: The session, with the host pattern.
    private static func indexNamedFolder(_ names: IndexNames) throws -> Setup {
        let repository = makeFolder()
        for name in [names.indexPath + "/k.txt", "keep.txt"] { try write(name, in: repository) }
        // The untracked name of the disk is ignored, thus the listing has only
        // the name of the index, as on main.
        try write(".gitignore", in: repository, text: names.disk + "/\n")
        try GitFixture.initRepository(at: repository)
        try GitFixture.stageAll(in: repository)
        try Setup(folder: repository).renameFolder(names.indexPath, to: names.diskPath)
        if !names.parent.isEmpty {
            try FileManager.default.setAttributes(
                [.posixPermissions: enterOnlyFolderMode], ofItemAtPath: repository.path + "/" + names.parent)
        }
        return Setup(excludePatterns: [names.pattern], folder: repository)
    }

    /// Opens the folder that holds the folder with two names.
    ///
    /// - Parameters:
    ///   - names: The two names of the folder.
    ///   - setup: The session.
    private static func openParent(of names: IndexNames, in setup: Setup) {
        if !names.parent.isEmpty {
            try? FileManager.default.setAttributes(
                [.posixPermissions: openFolderMode], ofItemAtPath: setup.root.path + "/" + names.parent)
        }
    }

    /// The disk name and the name of the index of a folder are one folder, but
    /// the comparison of the host patterns (as on main) does not join them.
    /// Main gives the patterns the name of the index. The evidence of the review
    /// of 2026-12-07 07:29.
    @Test(
        "a host pattern sees the name of the git index for a search of a folder in the session folder",
        .enabled(if: try !Setup.hasCaseSensitiveNames()), arguments: Search.allCases, indexNames)
    func aHostPatternSeesTheNameOfTheIndex(search: Search, names: IndexNames) async throws {
        let setup = try Self.indexNamedFolder(names)
        defer { Self.openParent(of: names, in: setup) }

        for path in [nil, names.diskPath, names.indexPath] {
            let files = try await search.files(at: path, in: setup.context).files
            #expect(!files.contains { $0.hasSuffix("k.txt") }, "path \(path ?? "none"): \(files)")
        }
    }

    /// The tree of `files` gives the host patterns the name of the index, for
    /// a call with no path and for a call with the folder. The review of
    /// 2026-12-07 07:29 names `files(path:)` and `files` with no path too.
    @Test(
        "a host pattern sees the name of the git index in the tree of the session folder",
        .enabled(if: try !Setup.hasCaseSensitiveNames()), arguments: indexNames)
    func theTreeGivesTheNameOfTheIndexToTheHostPatterns(names: IndexNames) async throws {
        let setup = try Self.indexNamedFolder(names)
        defer { Self.openParent(of: names, in: setup) }
        let whole = try await setup.treePaths()
        let ofDisk = try await Self.treeFiles(below: setup.root.appendingPathComponent(names.diskPath), in: setup)
        let ofIndex = try await Self.treeFiles(below: setup.root.appendingPathComponent(names.indexPath), in: setup)

        let paths = whole + ofDisk + ofIndex
        #expect(!paths.contains { $0.hasSuffix("k.txt") }, "paths: \(paths)")
    }

    @Test("a root in a repository gives its tracked files when the git index has another letter case of the root",
        .enabled(if: try !Setup.hasCaseSensitiveNames()))
    func aRootIsFoundInTheIndex() async throws {
        let root = try Self.renamedFolder().appendingPathComponent("Docs", isDirectory: true)
        let beside = Setup(additionalRoots: [root], folder: Self.makeFolder())
        let session = Setup(folder: root)

        for search in Search.allCases {
            #expect(try await search.files(at: root.path, in: beside.context).files == [root.path + "/inner/a.txt"])
            #expect(try await search.files(at: nil, in: session.context).files == ["inner/a.txt"])
        }
        #expect(try await Self.treeFiles(below: root, in: beside) == [root.path + "/inner/a.txt"])
        #expect(try await session.treePaths() == ["inner", "inner/a.txt"])
    }

    @Test("the patterns apply when the git index has another letter case of the session folder",
        .enabled(if: try !Setup.hasCaseSensitiveNames()), arguments: Search.allCases)
    func thePatternsApplyWithTheNameOfTheIndex(search: Search) async throws {
        let (first, other) = try Self.session(.holdsTheSessionFolder)
        try GitFixture.initRepository(at: other)
        try GitFixture.stageAll(in: other)
        try first.renameFolder("../Session", to: "../SESSION")
        let setup = Setup(
            excludePatterns: Self.patterns, additionalRoots: [other], folder: other.appendingPathComponent("SESSION"))

        let result = try await search.files(at: other.path, in: setup.context)

        #expect(result.files == Self.absolute(Self.names, in: other) + ["src/a.txt"])
    }

    // MARK: - The limits of the roots

    @Test("a symbolic link that goes out of all the roots gives no file",
        arguments: Place.allCases, Search.allCases)
    func aLinkToTheOutsideGivesNoFile(place: Place, search: Search) async throws {
        let (setup, other) = try Self.session(place)
        let outside = Self.makeFolder()
        try Self.write("secret.txt", in: outside)
        let links = [("link.txt", outside.appendingPathComponent("secret.txt")), ("linked", outside)]
        for (name, target) in links {
            try FileManager.default.createSymbolicLink(
                at: other.appendingPathComponent(name), withDestinationURL: target)
        }

        let files = try await search.files(at: other.path, in: setup.context).files

        #expect(!files.isEmpty && !files.contains { $0.contains("link") })
    }

    @Test("a tracked folder that is now a symbolic link gives no file", arguments: Search.allCases)
    func aTrackedFolderThatIsNowALinkGivesNoFile(search: Search) async throws {
        let (setup, other) = try Self.session(.ownRepository)
        try GitFixture.stageAll(in: other)
        let outside = Self.makeFolder()
        try Self.write("a.txt", in: outside)
        let folder = other.appendingPathComponent("src")
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: outside)

        let files = try await search.files(at: other.path, in: setup.context).files
        let tree = try await Self.treeFiles(below: other, in: setup)

        let expected = Self.absolute(["key.txt", "private/open.txt"], in: other)
        #expect(files == expected)
        #expect(tree == expected)
    }

    @Test("a search of a folder that is not a root of the session is refused", arguments: Search.allCases)
    func aFolderOfNoRootIsRefused(search: Search) async throws {
        let (setup, _) = try Self.session(.besideTheSessionFolder)
        let outside = Self.makeFolder()
        try Self.write("secret.txt", in: outside)

        let result = try await search.files(at: outside.path, in: setup.context)

        #expect(result.files.isEmpty && result.correction != nil)
    }

    // MARK: - The session folder

    @Test("a search of the session folder gives relative paths, and no file of another root",
        arguments: Place.allCases, Search.allCases)
    func theSessionFolderStaysTheSame(place: Place, search: Search) async throws {
        let (setup, _) = try Self.session(place)

        for path in [nil, ".", setup.root.path, "src"] {
            let files = try await search.files(at: path, in: setup.context).files
            #expect(files == ["src/a.txt"], "path: \(path ?? "none")")
        }
        let excluded = try await search.files(at: "private", in: setup.context).files
        #expect(excluded.isEmpty)
    }
}
