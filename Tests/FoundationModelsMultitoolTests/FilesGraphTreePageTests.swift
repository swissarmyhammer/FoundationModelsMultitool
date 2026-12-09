// `FilesGraphTreePageTests` — the pages of `Query.files` that read the tree
// one level at a time (`FilesGraphLevels` and `FilesTreeWalk`).
//
// The pages of each level below a folder (`filter: "under:<folder>"`) start
// the walk again at the cursor. These tests make random trees on the disk
// with a seeded generator: plain folders, and repositories with tracked,
// untracked and ignored files, packages, hidden names, symbolic links, host
// exclude patterns and other repositories in them. They compare the pages,
// joined, with the full read of the tree (`FilesGraphTree.items(below:under:)`),
// which gave each page before the walk. They also check that each code of a
// page that is not valid stays the same. No test reads the clock.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests of the pages of the file tree that read one level at a time.
@Suite("FilesGraphTreePageTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesGraphTreePageTests {

    /// A session folder and its endpoint.
    typealias Setup = FilesGraphTests.Setup

    // MARK: - Random trees

    /// The fixed seed of the generator, thus each run makes the same trees.
    private static let seed: UInt64 = 0x7472_6565_7061_6765

    /// The number of random trees of the comparison. It is a choice of this
    /// test: enough trees for each shape (a plain folder, a repository, an
    /// ignored folder with a tracked file, another repository, a package) to
    /// come many times, in a run that stays short.
    private static let treeCount = 24

    /// The most items directly in one folder of a random tree.
    private static let widestFolder = 4

    /// The most folders above one file of a random tree.
    private static let deepestFolder = 3

    /// The most page size of the comparison.
    private static let largestPage = 4

    /// The parts of a random name. A name that starts with `.` is hidden. The
    /// `-` sorts before the `/` that starts the path of an item in a folder,
    /// and the `0` just after it.
    private static let nameParts = ["a", "b", "-", "0", "."]

    /// The most parts of one random name.
    private static let longestName = 2

    /// The ends of a random name: none, a package, a file that the ignore
    /// rules exclude, and a file that a host pattern excludes.
    private static let nameEnds = ["", "", "", ".rtfd", ".log", ".tmp"]

    /// The ignore rules of each random repository.
    private static let ignoreRules = "*.log\nb/\na0/\n"

    /// The host exclude patterns of each random tree.
    private static let excludePatterns = ["*.tmp", "-a/"]

    /// The folder of the second part of a random repository. No random name
    /// has its letters.
    private static let laterFolder = "later"

    /// The chance, as one in this number, that a random tree is a plain
    /// folder and not a repository.
    private static let plainTreeChance = 3

    /// Makes a random name.
    ///
    /// - Parameter generator: The seeded generator.
    /// - Returns: The name.
    private static func randomName(using generator: inout SplitMix64) -> String {
        let parts = (0..<Int.random(in: 1...longestName, using: &generator))
            .map { _ in nameParts.randomElement(using: &generator) ?? "" }
        return parts.joined() + (nameEnds.randomElement(using: &generator) ?? "")
    }

    /// Writes random files and folders below a folder.
    ///
    /// - Parameters:
    ///   - folder: The folder, relative to the session folder.
    ///   - setup: The session folder.
    ///   - generator: The seeded generator.
    /// - Returns: The folders that the call made, relative to the session
    ///   folder.
    private static func writeRandomItems(
        below folder: String, in setup: Setup, using generator: inout SplitMix64
    ) throws -> [String] {
        try setup.makeFolder(folder)
        var folders: [String] = []
        var pending = [(path: folder, depth: 0)]
        while let next = pending.popLast() {
            for _ in 0..<Int.random(in: 0...widestFolder, using: &generator) {
                let path = (next.path.isEmpty ? "" : next.path + "/") + randomName(using: &generator)
                let isFolder = next.depth < deepestFolder && Bool.random(using: &generator)
                if FileManager.default.fileExists(atPath: setup.root.appendingPathComponent(path).path) {
                    continue
                }
                if isFolder {
                    try setup.makeFolder(path)
                    pending.append((path, next.depth + 1))
                    folders.append(path)
                } else {
                    try setup.write(path)
                }
            }
        }
        return folders
    }

    /// Makes a random tree in a new session folder.
    ///
    /// A repository tracks each file of its first part. The ignore rules
    /// then exclude some of them, and a second part adds files that the index
    /// does not hold. A folder of the first part can become another
    /// repository, and so can a new folder of the second part. A symbolic
    /// link can point at a folder.
    ///
    /// - Parameter generator: The seeded generator.
    /// - Returns: The session folder and its endpoint.
    private static func randomTree(using generator: inout SplitMix64) throws -> Setup {
        let setup = Setup(excludePatterns: excludePatterns)
        let folders = try writeRandomItems(below: "", in: setup, using: &generator)
        if Int.random(in: 0..<plainTreeChance, using: &generator) != 0 {
            try makeRepository(in: setup, holding: folders, using: &generator)
        }
        return setup
    }

    /// Makes the session folder of a random tree into a repository.
    ///
    /// - Parameters:
    ///   - setup: The session folder.
    ///   - folders: The folders of the first part of the tree.
    ///   - generator: The seeded generator.
    private static func makeRepository(
        in setup: Setup, holding folders: [String], using generator: inout SplitMix64
    ) throws {
        try GitFixture.initRepository(at: setup.root)
        try GitFixture.stageAll(in: setup.root)
        try setup.write(".gitignore", text: ignoreRules)
        if let inner = folders.randomElement(using: &generator) {
            try GitFixture.initRepository(at: setup.root.appendingPathComponent(inner, isDirectory: true))
        }
        let later = try writeRandomItems(below: laterFolder, in: setup, using: &generator)
        if let inner = later.randomElement(using: &generator) {
            try GitFixture.initRepository(at: setup.root.appendingPathComponent(inner, isDirectory: true))
        }
        if let target = folders.randomElement(using: &generator) {
            try FileManager.default.createSymbolicLink(
                at: setup.root.appendingPathComponent("link"),
                withDestinationURL: setup.root.appendingPathComponent(target))
        }
    }

    // MARK: - The full read

    /// The items below a folder that the full read of the tree gives, in the
    /// order of the list: each item at each level, or each item directly in
    /// the folder.
    ///
    /// - Parameters:
    ///   - folder: The folder, relative to the session folder.
    ///   - eachLevel: Whether the list has each level below the folder.
    ///   - setup: The session folder.
    /// - Returns: The path and the kind of each item.
    private static func fullRead(below folder: String, eachLevel: Bool, in setup: Setup) async -> [String] {
        let root = FilesGraphTreeRoot(
            setup.root, sessionFolder: setup.root, excluding: setup.context.excludePatterns)
        return await FilesGraphTree.items(below: folder, under: root)
            .filter { item in
                item.path != folder
                    && (eachLevel || (FilesGraphTree.folders(holding: item.path).last ?? "") == folder)
            }
            .sorted { $0.path < $1.path }
            .map { item in item.path + " " + item.kind.rawValue }
    }

    // MARK: - The pages

    /// The items and the totals of each page of a list.
    struct Pages {
        /// The path and the kind of each item, in the order of the pages.
        var items: [String] = []

        /// The total of each page, `nil` for a null total.
        var totals: [Int?] = []
    }

    /// Reads each page of `Query.files` to the last page.
    ///
    /// - Parameters:
    ///   - folder: The folder of the list, or `nil` for the session folder.
    ///   - filter: The filter of the list, or `nil`.
    ///   - size: The size of each page.
    ///   - setup: The session folder and its endpoint.
    /// - Returns: The items and the totals.
    /// - Throws: An error when a response has no page.
    private static func pages(
        of folder: String?, filter: String?, size: Int, in setup: Setup
    ) async throws -> Pages {
        let document =
            "query($path: String, $filter: String, $first: Int, $after: String) { files(path: $path, "
            + "filter: $filter, first: $first, after: $after) { items { path kind } nextCursor total } }"
        var pages = Pages()
        var after: Map = .null
        repeat {
            let variables: [String: Map] = [
                "path": folder.map(Map.string) ?? .null, "filter": filter.map(Map.string) ?? .null,
                "first": .number(Number(size)), "after": after,
            ]
            let reply = try await setup.run(document, variables: variables)
            let page = try reply.object("files")
            let items = try #require(page["items"] as? [[String: Any]])
            pages.items += items.compactMap { item in [item["path"], item["kind"]] as? [String] }
                .map { pair in pair.joined(separator: " ") }
            pages.totals.append(page["total"] as? Int)
            after = (page["nextCursor"] as? String).map(Map.string) ?? .null
        } while after != .null
        return pages
    }

    /// The folders of a random tree, with the session folder as `.`.
    ///
    /// - Parameter items: The path and the kind of each item of the tree.
    /// - Returns: The paths of the folders.
    private static func folders(of items: [String]) -> [String] {
        ["."] + items.filter { $0.hasSuffix(" " + FilesGraphKind.folder.rawValue) }.map { item in
            String(item.dropLast(FilesGraphKind.folder.rawValue.count + 1))
        }
    }

    @Test("the pages of each level below the session folder, joined, are the full read of each random tree")
    func thePagesBelowTheSessionFolderAreTheFullRead() async throws {
        var generator = SplitMix64(seed: Self.seed)
        for _ in 0..<Self.treeCount {
            let setup = try Self.randomTree(using: &generator)
            let size = Int.random(in: 1...Self.largestPage, using: &generator)

            let pages = try await Self.pages(of: nil, filter: "under:.", size: size, in: setup)

            #expect(pages.items == (await Self.fullRead(below: "", eachLevel: true, in: setup)), "size: \(size)")
        }
    }

    @Test("the pages of each level below a folder of each random tree, joined, are the full read")
    func thePagesBelowAFolderAreTheFullRead() async throws {
        var generator = SplitMix64(seed: Self.seed)
        for _ in 0..<Self.treeCount {
            let setup = try Self.randomTree(using: &generator)
            let size = Int.random(in: 1...Self.largestPage, using: &generator)
            let tree = await Self.fullRead(below: "", eachLevel: true, in: setup)
            let folder = Self.folders(of: tree).randomElement(using: &generator) ?? "."

            let pages = try await Self.pages(of: folder, filter: "under:\(folder)", size: size, in: setup)
            let path = folder == "." ? "" : folder

            #expect(pages.items == (await Self.fullRead(below: path, eachLevel: true, in: setup)), "folder: \(folder)")
        }
    }

    @Test("the pages of one level of a folder of each random tree, joined, are the full read")
    func thePagesOfOneLevelAreTheFullRead() async throws {
        var generator = SplitMix64(seed: Self.seed)
        for _ in 0..<Self.treeCount {
            let setup = try Self.randomTree(using: &generator)
            let size = Int.random(in: 1...Self.largestPage, using: &generator)
            let tree = await Self.fullRead(below: "", eachLevel: true, in: setup)
            let folder = Self.folders(of: tree).randomElement(using: &generator) ?? "."

            let pages = try await Self.pages(of: folder, filter: nil, size: size, in: setup)
            let path = folder == "." ? "" : folder

            #expect(pages.items == (await Self.fullRead(below: path, eachLevel: false, in: setup)), "folder: \(folder)")
        }
    }

    // MARK: - The total

    /// Makes a session folder with three files in two levels.
    ///
    /// - Returns: The setup.
    private static func smallTree() throws -> Setup {
        let setup = Setup()
        for path in ["a.txt", "b.txt", "c/d.txt"] {
            try setup.write(path)
        }
        return setup
    }

    @Test("each page of each level below a folder has a null total, because a count needs the full read")
    func eachPageBelowAFolderHasANullTotal() async throws {
        let setup = try Self.smallTree()

        let pages = try await Self.pages(of: nil, filter: "under:.", size: 1, in: setup)

        #expect(pages.totals == [nil, nil, nil, nil])
    }

    @Test("each page of one level has the count of the level as its total")
    func eachPageOfOneLevelHasTheCountAsItsTotal() async throws {
        let setup = try Self.smallTree()

        let pages = try await Self.pages(of: nil, filter: nil, size: 1, in: setup)

        #expect(pages.totals == [3, 3, 3])
    }

    // MARK: - The codes of a page that is not valid

    /// The document of one page of each level below the session folder.
    private static let underDocument =
        "query($filter: String, $first: Int, $after: String) { files(filter: $filter, first: $first, "
        + "after: $after) { items { path } nextCursor } }"

    /// Reads the cursor of the first page of one item.
    ///
    /// - Parameters:
    ///   - filter: The filter of the list.
    ///   - setup: The session folder and its endpoint.
    /// - Returns: The cursor.
    private static func firstCursor(filter: String, in setup: Setup) async throws -> String {
        let reply = try await setup.run(underDocument, variables: ["filter": .string(filter), "first": .number(1)])
        return try #require(try reply.object("files")["nextCursor"] as? String, "errors: \(reply.messages)")
    }

    @Test("a cursor whose item went away gives INVALID_CURSOR")
    func aCursorWhoseItemWentAwayIsInvalid() async throws {
        let setup = try Self.smallTree()
        let cursor = try await Self.firstCursor(filter: "under:.", in: setup)
        try FileManager.default.removeItem(at: setup.root.appendingPathComponent("a.txt"))

        let reply = try await setup.run(
            Self.underDocument, variables: ["filter": .string("under:."), "after": .string(cursor)])

        #expect(reply.codes == [PageError.invalidCursor.code])
    }

    @Test("a cursor of the list with another filter gives INVALID_CURSOR")
    func aCursorOfAnotherFilterIsInvalid() async throws {
        let setup = try Self.smallTree()
        let cursor = try await Self.firstCursor(filter: "under:.", in: setup)

        let reply = try await setup.run(
            Self.underDocument, variables: ["filter": .string("under:. kind:file"), "after": .string(cursor)])

        #expect(reply.codes == [PageError.invalidCursor.code])
    }

    @Test("a page size below 1 gives INVALID_PAGE_SIZE")
    func aPageSizeBelowOneIsInvalid() async throws {
        let setup = try Self.smallTree()

        let reply = try await setup.run(
            Self.underDocument, variables: ["filter": .string("under:."), "first": .number(0)])

        #expect(reply.codes == [PageError.pageSizeBelowOne.code])
    }

    @Test("a filter that does not parse gives INVALID_QUERY")
    func aFilterThatDoesNotParseIsInvalid() async throws {
        let setup = try Self.smallTree()

        let reply = try await setup.run(Self.underDocument, variables: ["filter": .string("under:. (")])

        #expect(reply.codes == [SearchQueryError.code])
    }
}
