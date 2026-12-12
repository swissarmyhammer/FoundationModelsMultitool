// `FilesTreeWalk` — the walk that reads a tree one level at a time, in the
// order of its list, and that starts again at the cursor of a page.
//
// The page of `files(filter: "under:.")` once read the whole tree for each
// page. With the pages of `ListPaging.defaultSize` items of the page
// standard, a tree of N items then cost about N² divided by the page size
// reads of a folder (card 01M9CF6FT99NGWJWYCKM8658A0, from
// TestudoApp and SnapshotViewKit).
//
// The list is in the order of the key of each item. The key of an item in a
// folder starts with the key of the folder and a `/`. Thus each item in a
// folder comes after the folder, but not always directly after it: `a-b`
// comes between `a` and `a/c`. The walk keeps the items that it read and did
// not give yet, in the order of the list, and it gives the first of them each
// time. It reads the items of a folder when it gives the folder. Thus it gives
// the items in the order of the list, and it reads a folder only when the page
// needs an item in it.
//
// A page after a cursor reads no folder whose items all come before the
// cursor. It reads the start folder, each folder above the item of the cursor,
// the item of the cursor when it is a folder, and the folders of the page.

import Foundation

/// The levels of a tree that ``FilesTreeWalk`` reads.
protocol FilesTreeLevels {
    /// One item of the tree.
    associatedtype Item

    /// The key of an item: the text that sorts the list. The key of an item
    /// in a folder starts with the key of the folder and a `/`.
    ///
    /// - Parameter item: The item.
    /// - Returns: The key.
    func key(of item: Item) -> String

    /// Tells if an item is a folder, whose items the walk reads.
    ///
    /// - Parameter item: The item.
    /// - Returns: `true` for a folder.
    func isFolder(_ item: Item) -> Bool

    /// Reads the items directly in a folder: each item that can be in the
    /// tree. ``isInTree(_:)`` tells if one of them is in the tree.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The items, in no fixed order.
    /// - Throws: An error of the read. The walk stops with it.
    func items(in folder: Item) throws -> [Item]

    /// Tells if an item that ``items(in:)`` gave is in the tree.
    ///
    /// The answer can need a read below the item. Thus the walk asks only for
    /// an item that the page can need: an item that the cursor does not pass.
    ///
    /// - Parameter item: The item.
    /// - Returns: `true` when the item is in the tree.
    /// - Throws: An error of the read. The walk stops with it.
    func isInTree(_ item: Item) throws -> Bool
}

/// One page that ``FilesTreeWalk`` read.
struct FilesTreeWalkPage<Item> {
    /// The item whose key is the cursor, or `nil` for a first page, and when
    /// the list has no item with the key of the cursor, or the filter does
    /// not keep it.
    let cursorItem: Item?

    /// The items after the cursor that the filter keeps, in the order of the
    /// list, at most the count of the page.
    let items: [Item]

    /// Each item of the list, in order, when the page has no cursor and the
    /// filter keeps no item of the list; else empty. The unknown keys of the
    /// filter come from them.
    let unkeptItems: [Item]
}

/// The walk that reads a tree one level at a time, in the order of its list.
struct FilesTreeWalk<Levels: FilesTreeLevels> {
    /// The levels of the tree.
    let levels: Levels

    /// Reads one page of the items below a folder.
    ///
    /// - Parameters:
    ///   - start: The folder. It is not in the list.
    ///   - cursor: The key of the last item of the page before, or `nil` for
    ///     the first page.
    ///   - count: The most items of the page after the cursor.
    ///   - isKept: Tells if the filter of the list keeps an item.
    /// - Returns: The page.
    /// - Throws: An error of a read of the levels or of `isKept`, and
    ///   `CancellationError` when the task is cancelled.
    func page(
        below start: Levels.Item, after cursor: String?, count: Int, keeping isKept: (Levels.Item) throws -> Bool
    ) throws -> FilesTreeWalkPage<Levels.Item> {
        let bound = cursor.map(FilesTreeCursor.init)
        var pending = FilesTreePendingItems<Levels.Item>()
        try pending.add(read(start, after: bound))
        var page = FilesTreePageState<Levels.Item>(cursor: cursor, count: count)
        while !page.isDone, let next = pending.next() {
            try Task.checkCancellation()
            guard try levels.isInTree(next.item) else {
                continue
            }
            page.take(next.item, key: next.key, isKept: try isKept(next.item))
            if !page.isDone, levels.isFolder(next.item) {
                try pending.add(read(next.item, after: bound))
            }
        }
        return page.result
    }

    /// Reads the items of a folder, and keeps each item that the page can
    /// need: each item that is not before the cursor, and each folder whose
    /// items are not all before the cursor.
    ///
    /// - Parameters:
    ///   - folder: The folder.
    ///   - cursor: The cursor of the page, or `nil`.
    /// - Returns: The items with their keys.
    private func read(
        _ folder: Levels.Item, after cursor: FilesTreeCursor?
    ) throws -> [FilesTreeKeyedItem<Levels.Item>] {
        try levels.items(in: folder)
            .map { item in FilesTreeKeyedItem(key: levels.key(of: item), item: item) }
            .filter { keyed in
                guard let cursor else { return true }
                return !cursor.passes(keyed.key, holdingItems: levels.isFolder(keyed.item))
            }
    }
}

/// The cursor of a page, as the walk compares the keys with it.
struct FilesTreeCursor {
    /// The separator of the folders of a key.
    private static let separator = "/"

    /// The key of the cursor.
    let key: String

    /// The scalars of the key in the composed form, for the test of a
    /// prefix: `String.hasPrefix` compares whole characters, and a name can
    /// start with a combining mark.
    private let scalars: [Unicode.Scalar]

    /// Makes the cursor of a key.
    ///
    /// - Parameter key: The key of the last item of the page before.
    init(_ key: String) {
        self.key = key
        scalars = Array(key.precomposedStringWithCanonicalMapping.unicodeScalars)
    }

    /// Tells if an item, and each item in it, comes before the cursor.
    ///
    /// The key of each item in a folder starts with the key of the folder and
    /// a `/`. When the cursor does not start with that text and comes after
    /// it, the cursor and that text differ at a place where the cursor has the
    /// larger character. Each key that starts with that text has the smaller
    /// character there, so it comes before the cursor.
    ///
    /// - Parameters:
    ///   - itemKey: The key of the item.
    ///   - holdsItems: Whether the item is a folder.
    /// - Returns: `true` when the page needs neither the item nor an item in
    ///   it.
    func passes(_ itemKey: String, holdingItems holdsItems: Bool) -> Bool {
        guard itemKey < key else {
            return false
        }
        guard holdsItems else {
            return true
        }
        let folderPrefix = itemKey + Self.separator
        let prefixScalars = folderPrefix.precomposedStringWithCanonicalMapping.unicodeScalars
        return key > folderPrefix && !scalars.starts(with: prefixScalars)
    }
}

/// An item of the walk with its key.
struct FilesTreeKeyedItem<Item> {
    /// The key of the item.
    let key: String

    /// The item.
    let item: Item
}

/// The items that the walk read and did not give yet, in the order of the
/// list.
struct FilesTreePendingItems<Item> {
    /// The items, the last item of the list first: the next item is the last
    /// element, which `popLast()` takes in constant time.
    private var items: [FilesTreeKeyedItem<Item>] = []

    /// Adds the items of a folder.
    ///
    /// - Parameter added: The items, in no fixed order.
    mutating func add(_ added: [FilesTreeKeyedItem<Item>]) {
        let sorted = added.sorted { $0.key > $1.key }
        var merged: [FilesTreeKeyedItem<Item>] = []
        merged.reserveCapacity(items.count + sorted.count)
        var old = items[...]
        var new = sorted[...]
        while let first = old.first, let second = new.first {
            if first.key > second.key {
                merged.append(old.removeFirst())
            } else {
                merged.append(new.removeFirst())
            }
        }
        items = merged + old + new
    }

    /// Takes the next item of the list.
    ///
    /// - Returns: The item, or `nil` when the walk gave each item.
    mutating func next() -> FilesTreeKeyedItem<Item>? {
        items.popLast()
    }
}

/// The page that the walk fills, one item at a time.
struct FilesTreePageState<Item> {
    /// The key of the cursor, or `nil` for a first page.
    private let cursor: String?

    /// The most items of the page after the cursor.
    private let count: Int

    /// The item of the cursor, when the walk gave it and the filter keeps it.
    private var cursorItem: Item?

    /// The kept items after the cursor.
    private var kept: [Item] = []

    /// Each item of a first page while the filter kept none.
    private var unkept: [Item] = []

    /// Whether the walk gave an item after the cursor while the page had no
    /// item of the cursor: the item of the cursor is not in the list.
    private var cursorIsGone = false

    /// Makes the state of an empty page.
    ///
    /// - Parameters:
    ///   - cursor: The key of the cursor, or `nil` for a first page.
    ///   - count: The most items of the page after the cursor.
    init(cursor: String?, count: Int) {
        self.cursor = cursor
        self.count = count
    }

    /// Whether the page needs no more item.
    var isDone: Bool {
        cursorIsGone || kept.count >= count
    }

    /// The page.
    var result: FilesTreeWalkPage<Item> {
        FilesTreeWalkPage(cursorItem: cursorItem, items: kept, unkeptItems: kept.isEmpty ? unkept : [])
    }

    /// Takes the next item of the list.
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - key: The key of the item.
    ///   - isKept: Whether the filter keeps the item.
    mutating func take(_ item: Item, key: String, isKept: Bool) {
        guard let cursor else {
            takeOnFirstPage(item, isKept: isKept)
            return
        }
        if key == cursor {
            cursorItem = isKept ? item : nil
        } else if key > cursor {
            takeAfterCursor(item, isKept: isKept)
        }
    }

    /// Takes an item of a first page.
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - isKept: Whether the filter keeps the item.
    private mutating func takeOnFirstPage(_ item: Item, isKept: Bool) {
        if isKept {
            kept.append(item)
            unkept = []
        } else if kept.isEmpty {
            unkept.append(item)
        }
    }

    /// Takes an item after the cursor.
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - isKept: Whether the filter keeps the item.
    private mutating func takeAfterCursor(_ item: Item, isKept: Bool) {
        guard cursorItem != nil else {
            cursorIsGone = true
            return
        }
        if isKept {
            kept.append(item)
        }
    }
}
