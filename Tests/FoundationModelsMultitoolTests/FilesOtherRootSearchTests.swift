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

    /// A path has the names of the git index, the same as a call with no path
    /// and the tree, thus a host pattern sees the names that main gives it. In
    /// another root, the searches give the path that `files(path:)` gives.
    @Test("a search of a folder gives its tracked files when the git index has another letter case of the folder",
        .enabled(if: try !Setup.hasCaseSensitiveNames()), arguments: Search.allCases)
    func aSearchFindsTheFolderInTheIndex(search: Search) async throws {
        let repository = try Self.renamedFolder()
        let beside = Setup(additionalRoots: [repository], folder: Self.makeFolder())
        let session = Setup(folder: repository)

        for folder in ["Docs", "Docs/inner"] {
            let files = try await search.files(at: repository.path + "/" + folder, in: beside.context).files
            let sessionFiles = try await search.files(at: folder, in: session.context).files
            let tree = try await Self.treeFiles(below: repository.appendingPathComponent(folder), in: beside)
            #expect(files == [repository.path + "/docs/inner/a.txt"], "folder: \(folder)")
            #expect(files == tree, "folder: \(folder)")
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

        /// Whether the case folding joins the two names. A search and a tree of
        /// the folder then find the file of the index. Else only a call with no
        /// path finds it, as on main.
        let foldingJoins: Bool

        /// The path of the folder in the index, relative to the session folder.
        var indexPath: String { parent.isEmpty ? index : parent + "/" + index }

        /// The path of the folder on the disk, relative to the session folder.
        var diskPath: String { parent.isEmpty ? disk : parent + "/" + disk }
    }

    /// The cases of the review of 2026-12-07 07:29: the long s, a Cyrillic
    /// letter that the case folding does not join with its usual letter, and
    /// the long s below a folder that the owner cannot read.
    private static let indexNames = [
        IndexNames(parent: "", index: "secret", disk: "\u{17F}ecret", pattern: "/secret/", foldingJoins: true),
        IndexNames(parent: "", index: "\u{1C80}x", disk: "\u{432}x", pattern: "/\u{1C80}x/", foldingJoins: false),
        IndexNames(
            parent: "top", index: "secret", disk: "\u{17F}ecret", pattern: "/top/secret/", foldingJoins: true),
    ]

    /// The pairs of names that the volume must find equal for the cases of the
    /// names of the index: the long s and `s`, the Cyrillic letters U+1C80
    /// and U+0432, and two ASCII letter cases.
    private static let joinedNames = [("\u{17F}ecret", "secret"), ("\u{1C80}x", "\u{432}x"), ("Sess", "sess")]

    /// Tells if the volume of the test folders finds each pair of
    /// ``joinedNames`` equal: the first name of a pair then opens the folder
    /// that has the second name.
    ///
    /// - Returns: `true` when the volume joins each pair.
    static func volumeJoinsTheNames() throws -> Bool {
        let folder = TestRunFolder.temporary.appendingPathComponent("names-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (_, second) in joinedNames {
            try FileManager.default.createDirectory(
                at: folder.appendingPathComponent(second), withIntermediateDirectories: true)
        }
        return joinedNames.allSatisfy { pair in FilesGraphTree.isSameFolder(pair.0, pair.1, under: folder) }
    }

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
    /// - Returns: The session folder.
    private static func indexNamedFolder(_ names: IndexNames) throws -> URL {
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
        return repository
    }

    /// Opens the folder that holds the folder with two names.
    ///
    /// - Parameters:
    ///   - names: The two names of the folder.
    ///   - folder: The session folder.
    private static func openParent(of names: IndexNames, in folder: URL) {
        if !names.parent.isEmpty {
            try? FileManager.default.setAttributes(
                [.posixPermissions: openFolderMode], ofItemAtPath: folder.path + "/" + names.parent)
        }
    }

    /// Tells if a list of paths has the file `k.txt`.
    ///
    /// - Parameter paths: The paths.
    /// - Returns: `true` when a path ends with `k.txt`.
    private static func holdsTheFile(_ paths: [String]) -> Bool {
        paths.contains { $0.hasSuffix("k.txt") }
    }

    /// The disk name and the name of the index of a folder are one folder, but
    /// the comparison of the host patterns (as on main) does not join them.
    /// Main gives the patterns the name of the index. The evidence of the review
    /// of 2026-12-07 07:29. With no pattern, the search finds the file, thus the
    /// pattern hides it.
    @Test(
        "a host pattern sees the name of the git index for a search of a folder in the session folder",
        .enabled(if: try FilesOtherRootSearchTests.volumeJoinsTheNames()), arguments: Search.allCases, indexNames)
    func aHostPatternSeesTheNameOfTheIndex(search: Search, names: IndexNames) async throws {
        let folder = try Self.indexNamedFolder(names)
        defer { Self.openParent(of: names, in: folder) }
        let hidden = Setup(excludePatterns: [names.pattern], folder: folder)
        let open = Setup(folder: folder)

        for path in [nil, names.diskPath, names.indexPath] {
            let hiddenFiles = try await search.files(at: path, in: hidden.context).files
            let openFiles = try await search.files(at: path, in: open.context).files
            #expect(!Self.holdsTheFile(hiddenFiles), "path \(path ?? "none"): \(hiddenFiles)")
            #expect(Self.holdsTheFile(openFiles) == (path == nil || names.foldingJoins), "path \(path ?? "none")")
        }
    }

    /// The tree of `files` gives the host patterns the name of the index, for
    /// a call with no path and for a call with the folder. The review of
    /// 2026-12-07 07:29 names `files(path:)` and `files` with no path too.
    @Test(
        "a host pattern sees the name of the git index in the tree of the session folder",
        .enabled(if: try FilesOtherRootSearchTests.volumeJoinsTheNames()), arguments: indexNames)
    func theTreeGivesTheNameOfTheIndexToTheHostPatterns(names: IndexNames) async throws {
        let folder = try Self.indexNamedFolder(names)
        defer { Self.openParent(of: names, in: folder) }

        for (patterns, isOpen) in [([names.pattern], false), ([], true)] {
            let setup = Setup(excludePatterns: patterns, folder: folder)
            let whole = try await setup.treePaths()
            let ofDisk = try await Self.treeFiles(below: folder.appendingPathComponent(names.diskPath), in: setup)
            let ofIndex = try await Self.treeFiles(below: folder.appendingPathComponent(names.indexPath), in: setup)
            #expect(Self.holdsTheFile(whole) == isOpen, "tree: \(whole)")
            let ofFolder = ofDisk + ofIndex
            #expect(Self.holdsTheFile(ofFolder) == (isOpen && names.foldingJoins), "folders: \(ofFolder)")
        }
    }

    @Test("a root in a repository gives its tracked files when the git index has another letter case of the root",
        .enabled(if: try !Setup.hasCaseSensitiveNames()))
    func aRootIsFoundInTheIndex() async throws {
        let root = try Self.renamedFolder().appendingPathComponent("Docs", isDirectory: true)
        let beside = Setup(additionalRoots: [root], folder: Self.makeFolder())

        for search in Search.allCases {
            #expect(try await search.files(at: root.path, in: beside.context).files == [root.path + "/inner/a.txt"])
        }
        #expect(try await Self.treeFiles(below: root, in: beside) == [root.path + "/inner/a.txt"])
    }

    /// The listing joins no spelling of the session folder, as on main: the
    /// host patterns can find two names different that the volume finds equal.
    @Test("a session folder that the git index names with another letter case gives no listed file, as on main",
        .enabled(if: try !Setup.hasCaseSensitiveNames()))
    func aSessionFolderWithAnotherNameInTheIndexGivesNoListedFile() async throws {
        let session = Setup(folder: try Self.renamedFolder().appendingPathComponent("Docs", isDirectory: true))

        for search in Search.allCases {
            #expect(try await search.files(at: nil, in: session.context).files.isEmpty)
        }
        #expect(try await session.treePaths() == ["inner"])
    }

    /// A search of another root that holds the session folder does not show a
    /// file that the git index names in the session folder with another letter
    /// case, as main skips it.
    @Test("a search of another root skips a file of the session folder with another letter case in the git index",
        .enabled(if: try !Setup.hasCaseSensitiveNames()), arguments: Search.allCases)
    func anotherRootSkipsTheSessionFolderWithAnotherLetterCase(search: Search) async throws {
        let (first, other) = try Self.session(.holdsTheSessionFolder)
        try GitFixture.initRepository(at: other)
        try GitFixture.stageAll(in: other)
        try first.renameFolder("../Session", to: "../SESSION")
        let setup = Setup(
            excludePatterns: Self.patterns, additionalRoots: [other], folder: other.appendingPathComponent("SESSION"))

        let result = try await search.files(at: other.path, in: setup.context)

        #expect(result.files == Self.absolute(Self.names, in: other))
    }

    // MARK: - The session folder with another name in the git index

    /// The review of origin/main..other-root-index-names, blocker 1: the volume
    /// finds U+1C80 and U+0432 equal, and the case folding does not. Main skips
    /// the file of the index.
    @Test("a search and the tree of another root skip a file that the git index names in the session folder",
        .enabled(if: try FilesOtherRootSearchTests.volumeJoinsTheNames()), arguments: Search.allCases)
    func anotherRootSkipsTheSessionFolderWithAnotherName(search: Search) async throws {
        let other = Self.makeFolder()
        for name in ["\u{1C80}x/private/k.txt", "\u{1C80}x/a.txt", "keep.txt"] { try Self.write(name, in: other) }
        try Self.write(".gitignore", in: other, text: "\u{432}x/\n")
        try GitFixture.initRepository(at: other)
        try GitFixture.stageAll(in: other)
        try Setup(folder: other).renameFolder("\u{1C80}x", to: "\u{432}x")
        let setup = Setup(
            excludePatterns: ["/private/"], additionalRoots: [other], folder: other.appendingPathComponent("\u{432}x"))

        #expect(try await search.files(at: other.path, in: setup.context).files == [other.path + "/keep.txt"])
        #expect(try await Self.treeFiles(below: other, in: setup) == [other.path + "/keep.txt"])
    }

    /// Makes a repository with the session folder `sess`, where the index has
    /// `Sess/ſecret/k.txt` (U+017F) and the disk has `sess/secret/k.txt`. The
    /// untracked name of the disk is ignored.
    ///
    /// - Returns: The session folder.
    private static func sessionFolderWithAnotherName() throws -> URL {
        let repository = makeFolder()
        for name in ["Sess/\u{17F}ecret/k.txt", "Sess/keep.txt"] { try write(name, in: repository) }
        try GitFixture.initRepository(at: repository)
        try GitFixture.stageAll(in: repository)
        try write(".gitignore", in: repository, text: "secret/\n")
        let names = Setup(folder: repository)
        try names.renameFolder("Sess", to: "sess")
        try names.renameFolder("sess/\u{17F}ecret", to: "sess/secret")
        return repository.appendingPathComponent("sess", isDirectory: true)
    }

    /// The review of origin/main..other-root-index-names, blocker 2: the
    /// listing joined the index name `Sess` of the session folder `sess`, so
    /// the pattern `/secret/` did not see the file `ſecret/k.txt`.
    @Test("the verbs give no file that the git index names in the session folder with another name",
        .enabled(if: try FilesOtherRootSearchTests.volumeJoinsTheNames()))
    func theVerbsSkipTheSessionFolderWithAnotherName() async throws {
        let setup = Setup(excludePatterns: ["/secret/"], folder: try Self.sessionFolderWithAnotherName())

        for search in Search.allCases {
            let files = try await search.files(at: nil, in: setup.context).files
            #expect(!Self.holdsTheFile(files), "\(search): \(files)")
        }
        let tree = try await setup.treePaths()
        #expect(!Self.holdsTheFile(tree), "tree: \(tree)")
    }

    @Test("the changes feed gives no file that the git index names in the session folder with another name",
        .enabled(if: try FilesOtherRootSearchTests.volumeJoinsTheNames()))
    func theChangesSkipTheSessionFolderWithAnotherName() async throws {
        let folder = try Self.sessionFolderWithAnotherName()
        let file = folder.appendingPathComponent("secret/k.txt")
        try FileManager.default.removeItem(at: file)
        let setup = Setup(excludePatterns: ["/secret/"], folder: folder)
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        try Self.write("secret/k.txt", in: folder)
        try Self.write("marker.txt", in: folder)
        await setup.graph.changes.rescan()

        var iterator = try await FilesGraphChangesTests.subscribe(to: setup.graph, after: cursor).makeAsyncIterator()
        let change = try await FilesGraphChangesTests.nextChange(of: &iterator)

        let added = try #require(change["added"] as? [String])
        #expect(added.contains("marker.txt"))
        #expect(!Self.holdsTheFile(added), "added: \(added)")
    }

    // MARK: - The listing of the git index

    /// One file with two index names below the folder of the call stays two
    /// items, as on main: the listing joins only the spelling of the folder of
    /// the call.
    @Test("a file with two names in the git index below the folder of the call gives the two names",
        .enabled(if: try FilesOtherRootSearchTests.volumeJoinsTheNames()), arguments: Search.allCases)
    func aFileWithTwoIndexNamesGivesTwoPaths(search: Search) async throws {
        let repository = Self.makeFolder()
        try Self.write("docs/secret/k.txt", in: repository)
        try GitFixture.initRepository(at: repository)
        try GitFixture.stageAll(in: repository)
        try Setup(folder: repository).renameFolder("docs/secret", to: "docs/\u{17F}ecret")
        try GitFixture.addPath("docs/\u{17F}ecret/k.txt", in: repository)
        let setup = Setup(folder: repository)

        let files = try await search.files(at: "docs", in: setup.context).files

        #expect(files == ["docs/secret/k.txt", "docs/\u{17F}ecret/k.txt"])
    }

    /// The review of origin/main..other-root-index-names, finding 4: a `.git`
    /// file whose `gitdir:` names an absent folder gives no repository. The
    /// searches then walk the folder, and `files(path:)` gives the same files.
    @Test("a folder whose .git file names an absent repository gives the same files in each verb")
    func aGitFileWithAnAbsentRepositoryGivesTheSameFiles() async throws {
        let repository = Self.makeFolder()
        for name in ["n/a.txt", "n/src/b.txt", "keep.txt"] { try Self.write(name, in: repository) }
        try GitFixture.initRepository(at: repository)
        try Self.write("n/.git", in: repository, text: "gitdir: " + repository.path + "/absent\n")
        let setup = Setup(folder: repository)

        let tree = try await Self.treeFiles(below: repository.appendingPathComponent("n"), in: setup)
        for search in Search.allCases {
            #expect(try await search.files(at: "n", in: setup.context).files == ["n/a.txt", "n/src/b.txt"])
        }
        #expect(tree == ["n/a.txt", "n/src/b.txt"])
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
