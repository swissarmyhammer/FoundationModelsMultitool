// `FilesTreeWalkTests` — the walk that reads the file tree one level at a
// time, and that starts again at the cursor of a page.
//
// The page of `files(filter: "under:.")` once read the whole tree for each
// page. With the pages of 10 of the page standard, a tree of N items then cost
// about N²/10 reads of a folder. The walk reads the folders in the order of
// the list, and it reads no folder whose items all come before the cursor.
// These tests run the walk over trees in memory (``CountingTree``), which
// count each read of a folder. They compare each page with a reference (sort
// each item, then cut the pages) over many random trees, and they count the
// reads of a whole multi-page read. A seeded generator makes each tree, thus
// each run gives the same trees and no test reads the clock.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests of the walk of the file tree that starts again at the cursor.
@Suite struct FilesTreeWalkTests {
    // MARK: A tree in memory

    /// One item of a tree in memory.
    struct Item: Equatable {
        /// The path of the item, which is also its key in the list.
        let path: String

        /// Whether the item is a folder.
        let isFolder: Bool

        /// Whether the tree must read below the folder to tell that it is in
        /// the tree, as for an ignored folder that holds a tracked file.
        var needsARead = false
    }

    /// A tree in memory that counts each read of a folder.
    final class CountingTree: FilesTreeLevels {
        /// The items directly in each folder, by the path of the folder. The
        /// start folder has the empty path.
        private let children: [String: [Item]]

        /// The number of reads of a folder since the tree was made.
        private(set) var reads = 0

        /// Makes a tree.
        ///
        /// - Parameter children: The items directly in each folder, by the
        ///   path of the folder.
        init(children: [String: [Item]]) {
            self.children = children
        }

        /// The start folder of the walk.
        static let start = Item(path: "", isFolder: true)

        /// The key of an item: its path.
        ///
        /// - Parameter item: The item.
        /// - Returns: The path.
        func key(of item: Item) -> String {
            item.path
        }

        /// Tells if an item is a folder.
        ///
        /// - Parameter item: The item.
        /// - Returns: `true` for a folder.
        func isFolder(_ item: Item) -> Bool {
            item.isFolder
        }

        /// Reads the items directly in a folder, and counts the read.
        ///
        /// - Parameter folder: The folder.
        /// - Returns: The items, in no fixed order.
        func items(in folder: Item) -> [Item] {
            reads += 1
            return (children[folder.path] ?? []).reversed()
        }

        /// The paths of the items whose test ``isInTree(_:)`` read below
        /// them, in the order of the tests.
        private(set) var testedPaths: [String] = []

        /// Tells if an item is in the tree. The test of an item that needs a
        /// read counts as a read of a folder.
        ///
        /// - Parameter item: The item.
        /// - Returns: `true`: each item of this tree is in the tree.
        func isInTree(_ item: Item) -> Bool {
            if item.needsARead {
                reads += 1
                testedPaths.append(item.path)
            }
            return true
        }

        /// Each item of the tree below the start folder, in the order of the
        /// list: the reference of the walk.
        var sortedItems: [Item] {
            children.values.flatMap(\.self).sorted { $0.path < $1.path }
        }

        /// The number of folders of the tree, with the start folder.
        var folderCount: Int {
            sortedItems.filter(\.isFolder).count + 1
        }

        /// The most folders above one item, with the start folder.
        var depth: Int {
            sortedItems.map { item in item.path.split(separator: "/").count }.max() ?? 0
        }
    }

    // MARK: Random trees

    /// The fixed seed of the generator, thus each run makes the same trees.
    private static let seed: UInt64 = 0x6669_6C65_7377_616C

    /// The number of random trees of the comparison. It is a choice of this
    /// test: enough trees for each shape (an empty tree, a deep tree, names
    /// that sort around the slash) to come many times, in a run that stays
    /// short.
    private static let treeCount = 300

    /// The most items directly in one folder of a random tree.
    private static let widestFolder = 6

    /// The most folders above one item of a random tree.
    private static let deepestItem = 4

    /// The most page size of the comparison.
    private static let largestPage = 5

    /// The parts of a random name. The `-` and the `.` sort before the `/`
    /// that starts the path of an item in a folder, and the `0` sorts just
    /// after it. Thus a folder `a`, a file `a-b` and a file `a/c` come in the
    /// order `a`, `a-b`, `a/c`: the items of a folder are not all next to it.
    private static let nameParts = ["-", ".", "0", "a", "b", "A"]

    /// The most parts of one random name.
    private static let longestName = 2

    /// Makes a random tree.
    ///
    /// - Parameter generator: The seeded generator.
    /// - Returns: The tree.
    static func randomTree(using generator: inout SplitMix64) -> CountingTree {
        var children: [String: [Item]] = [:]
        var pending = [(path: "", depth: 0)]
        while let next = pending.popLast() {
            let (folder, depth) = next
            let names = Set(
                (0..<Int.random(in: 0...widestFolder, using: &generator)).map { _ in
                    (0..<Int.random(in: 1...longestName, using: &generator))
                        .map { _ in nameParts.randomElement(using: &generator) ?? "" }.joined()
                })
            children[folder] = names.sorted().map { name in
                let path = folder.isEmpty ? name : folder + "/" + name
                let isFolder = depth + 1 < deepestItem && Bool.random(using: &generator)
                if isFolder { pending.append((path, depth + 1)) }
                return Item(path: path, isFolder: isFolder)
            }
        }
        return CountingTree(children: children)
    }

    /// Reads each page of a tree with the walk, to the last page.
    ///
    /// - Parameters:
    ///   - tree: The tree.
    ///   - size: The size of a page.
    ///   - isKept: Tells if an item is in the list.
    /// - Returns: Each page of the walk, in order.
    static func pages(
        of tree: CountingTree, size: Int, keeping isKept: (Item) -> Bool = { _ in true }
    ) throws -> [FilesTreeWalkPage<Item>] {
        let walk = FilesTreeWalk(levels: tree)
        var pages: [FilesTreeWalkPage<Item>] = []
        var cursor: String?
        repeat {
            let page = try walk.page(below: CountingTree.start, after: cursor, count: size + 1, keeping: isKept)
            pages.append(page)
            cursor = page.items.count > size ? page.items[size - 1].path : nil
        } while cursor != nil
        return pages
    }

    /// The items of each page, joined: the items up to the size of each page.
    ///
    /// - Parameters:
    ///   - pages: The pages.
    ///   - size: The size of a page.
    /// - Returns: The items.
    static func joined(_ pages: [FilesTreeWalkPage<Item>], size: Int) -> [Item] {
        pages.flatMap { page in page.items.prefix(size) }
    }

    // MARK: The pages

    /// The pages of the walk, joined, are the reference list of each random
    /// tree.
    @Test("the pages of the walk, joined, are the sorted list of each random tree")
    func thePagesJoinedAreTheSortedList() throws {
        var generator = SplitMix64(seed: Self.seed)
        for _ in 0..<Self.treeCount {
            let tree = Self.randomTree(using: &generator)
            let size = Int.random(in: 1...Self.largestPage, using: &generator)

            let joined = Self.joined(try Self.pages(of: tree, size: size), size: size)

            #expect(joined == tree.sortedItems, "size: \(size)")
        }
    }

    /// Each page after the first finds the item of its cursor.
    @Test("each page after the first finds the item of its cursor")
    func eachPageFindsTheItemOfItsCursor() throws {
        var generator = SplitMix64(seed: Self.seed)
        for _ in 0..<Self.treeCount {
            let tree = Self.randomTree(using: &generator)
            let size = Int.random(in: 1...Self.largestPage, using: &generator)
            let pages = try Self.pages(of: tree, size: size)

            let cursorItems = pages.dropFirst().map(\.cursorItem)
            let expected = pages.dropLast().map { page in page.items[size - 1] }

            #expect(cursorItems == expected, "size: \(size)")
        }
    }

    /// A filter keeps the same items in the walk as in the reference list.
    @Test("the pages of the walk with a filter, joined, are the sorted items that the filter keeps")
    func thePagesWithAFilterAreTheKeptItems() throws {
        var generator = SplitMix64(seed: Self.seed)
        for _ in 0..<Self.treeCount {
            let tree = Self.randomTree(using: &generator)
            let size = Int.random(in: 1...Self.largestPage, using: &generator)
            let isKept = { (item: Item) in !item.isFolder }

            let joined = Self.joined(try Self.pages(of: tree, size: size, keeping: isKept), size: size)

            #expect(joined == tree.sortedItems.filter(isKept), "size: \(size)")
        }
    }

    /// A cursor whose item is not in the tree gives no cursor item.
    @Test("a cursor whose item is gone gives no cursor item")
    func aGoneCursorGivesNoCursorItem() throws {
        let tree = CountingTree(children: ["": [Item(path: "a", isFolder: false), Item(path: "c", isFolder: false)]])

        let page = try FilesTreeWalk(levels: tree)
            .page(below: CountingTree.start, after: "b", count: Self.smallCount, keeping: { _ in true })

        #expect(page.cursorItem == nil)
    }

    /// A first page whose filter keeps no item gives each item of the list.
    @Test("a first page with no kept item gives each item of the list, for the unknown keys")
    func aFirstPageWithNoKeptItemGivesEachItem() throws {
        var generator = SplitMix64(seed: Self.seed)
        let tree = Self.randomTree(using: &generator)

        let page = try FilesTreeWalk(levels: tree)
            .page(below: CountingTree.start, after: nil, count: Self.smallCount, keeping: { _ in false })

        #expect(page.unkeptItems == tree.sortedItems)
    }

    /// The count of a page of the tests with a small tree. It is a choice of
    /// these tests: a count above 1, so a page can hold more than one item.
    private static let smallCount = 2

    // MARK: The reads of a folder

    /// The number of items directly in each folder of the tree of the count:
    /// 4 folders of 4 folders of 4 folders, each with 10 files. It is a
    /// choice of this test: a tree of many pages of 10, with folders at each
    /// level.
    private static let countedFolderWidth = 4

    /// The number of files directly in each folder of the tree of the count.
    private static let countedFileCount = 10

    /// The number of folder levels of the tree of the count.
    private static let countedDepth = 3

    /// The page size of the page standard, which a client of the files tree
    /// reads with no larger `first`.
    private static let standardPage = 10

    /// Makes the tree of the count.
    ///
    /// - Returns: The tree.
    static func countedTree() -> CountingTree {
        var children: [String: [Item]] = [:]
        var pending = [(path: "", depth: 0)]
        while let next = pending.popLast() {
            let (folder, depth) = next
            let prefix = folder.isEmpty ? "" : folder + "/"
            let files = (0..<countedFileCount).map { index in Item(path: prefix + "file\(index)", isFolder: false) }
            let folders =
                depth < countedDepth
                ? (0..<countedFolderWidth).map { index in Item(path: prefix + "folder\(index)", isFolder: true) } : []
            pending += folders.map { item in (item.path, depth + 1) }
            children[folder] = files + folders
        }
        return CountingTree(children: children)
    }

    /// A read of each page of a tree reads each folder about one time.
    @Test("a multi-page read reads each folder about one time: at most the folders plus, for each page, the depth + 1")
    func aMultiPageReadReadsEachFolderAboutOneTime() throws {
        let tree = Self.countedTree()
        let itemCount = tree.sortedItems.count
        let pageCount = (itemCount + Self.standardPage - 1) / Self.standardPage
        // The folders of the cursor are read on each page: the start folder,
        // each folder above the item of the cursor, and the item itself.
        // Each other folder is read on the one page whose items it holds.
        let bound = tree.folderCount + pageCount * (tree.depth + 1)
        let pages = try Self.pages(of: tree, size: Self.standardPage)

        #expect(Self.joined(pages, size: Self.standardPage).count == itemCount)
        #expect(
            tree.reads <= bound,
            "\(tree.reads) reads for \(itemCount) items, \(tree.folderCount) folders and \(pageCount) pages")
    }

    /// The path of the folder that needs a read in the tree of the test of
    /// the cursor. Its items all come before the cursor.
    private static let testedFolder = "a"

    /// The cursor of the test of the folder that needs a read: an item after
    /// each item of that folder.
    private static let laterCursor = "b"

    /// A folder whose test needs a read, and whose items all come before
    /// the cursor, is not read on a page after the cursor.
    @Test("a folder that needs a read and whose items all come before the cursor is not read")
    func aFolderBeforeTheCursorIsNotTested() throws {
        let tree = CountingTree(children: [
            "": [
                Item(path: Self.testedFolder, isFolder: true, needsARead: true),
                Item(path: Self.laterCursor, isFolder: false), Item(path: "c", isFolder: false),
            ],
            Self.testedFolder: [Item(path: Self.testedFolder + "/x", isFolder: false)],
        ])

        _ = try FilesTreeWalk(levels: tree)
            .page(below: CountingTree.start, after: Self.laterCursor, count: Self.smallCount, keeping: { _ in true })

        #expect(tree.testedPaths.isEmpty)
    }
}
