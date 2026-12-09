// `FilesGraphTreePage` — one page of `Query.files` of the `files` endpoint.
//
// A page reads the tree one level at a time (`FilesGraphLevels`). The page of
// one level reads one folder. The page of each level below a folder (the
// filter term `under:`) reads the tree with `FilesTreeWalk`, which starts
// again at the cursor of the page: it reads no folder whose items all come
// before the cursor. Thus a client that reads a tree of N items in pages of
// 10 reads each folder about one time, and not one time for each page.
//
// The items, their order, the cursors and the codes of a page that is not
// valid are the same as those of the full read of the tree
// (`FilesGraphTree.items(below:under:)`), which gave each page before the
// walk. The page of each level below a folder has no `total`: a count needs
// the full read, and the page standard gives `null` for a count that needs
// an extra read. The page of one level reads its whole folder, so its total
// is the count.
//
// When the full read can give a name with another spelling than the disk
// (`FilesGraphLevelsMismatch`), and when the root of the list holds the
// session folder below it, the page reads the whole tree, as before.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry

/// One page of `Query.files`.
struct FilesGraphTreePage {
    /// The resolver of the call.
    let resolver: FilesGraphResolver

    /// The canonical root of the session that holds the folder of the list.
    let base: URL

    /// The path of the folder of the list, relative to `base`; empty for
    /// `base`.
    let folder: String

    /// The arguments of the call.
    let arguments: FilesGraphFilesArguments

    /// The root of the tree of the list, with the host exclude patterns.
    private var treeRoot: FilesGraphTreeRoot {
        FilesGraphTreeRoot(base, sessionFolder: resolver.root, excluding: resolver.context.excludePatterns)
    }

    /// Whether the list has each level below the folder: the filter names
    /// `under`.
    private var eachLevel: Bool {
        FilesGraphItemMetadata.namesUnder(arguments.filter)
    }

    /// Reads the page.
    ///
    /// - Returns: The page, in path order.
    /// - Throws: `INVALID_CURSOR` or `INVALID_PAGE_SIZE` for a page that is
    ///   not valid, `INVALID_QUERY` for a filter that does not parse, and
    ///   `CancellationError` when the task of the call is cancelled.
    func read() async throws -> FilesGraphPage {
        let request = try PageRequest(size: arguments.first, cursor: arguments.after)
        let treeRoot = treeRoot
        guard !treeRoot.holdsTheSessionFolder else {
            return try await fullRead(request, in: treeRoot)
        }
        do {
            return try levelRead(request, in: treeRoot)
        } catch is FilesGraphLevelsMismatch {
            return try await fullRead(request, in: treeRoot)
        }
    }

    // MARK: - The read of one level at a time

    /// Reads the page one level at a time.
    ///
    /// - Parameters:
    ///   - request: The size and the cursor of the page.
    ///   - treeRoot: The root of the tree of the list.
    /// - Returns: The page.
    /// - Throws: The page codes, and ``FilesGraphLevelsMismatch`` when the
    ///   full read can give a name with another spelling.
    private func levelRead(_ request: PageRequest, in treeRoot: FilesGraphTreeRoot) throws -> FilesGraphPage {
        let query = try Self.query(of: arguments.filter)
        let cursor = try request.after(in: pageList)
        guard let start = try start(in: treeRoot) else {
            return try page(of: [], request: request)
        }
        guard eachLevel else {
            return try oneLevel(below: start, request: request, in: treeRoot)
        }
        let walked = try FilesTreeWalk(levels: start.levels)
            .page(below: start.item, after: cursor?.id, count: Self.count(after: request)) { item in
                query.matches(metadata(of: start.listPath(of: item), in: treeRoot), defaultQuery: nil)
            }
        let items =
            cursor == nil
            ? (walked.items.isEmpty ? walked.unkeptItems : walked.items)
            : [walked.cursorItem].compactMap(\.self) + walked.items
        let metadata = items.map { item in metadata(of: start.listPath(of: item), in: treeRoot) }
        return try page(of: metadata, request: request)
    }

    /// Reads the page of one level: the items directly in the folder.
    ///
    /// - Parameters:
    ///   - start: The folder of the list.
    ///   - request: The size and the cursor of the page.
    ///   - treeRoot: The root of the tree of the list.
    /// - Returns: The page.
    /// - Throws: The page codes, and ``FilesGraphLevelsMismatch``.
    private func oneLevel(
        below start: FilesGraphTreeStart, request: PageRequest, in treeRoot: FilesGraphTreeRoot
    ) throws -> FilesGraphPage {
        let items = try start.levels.items(in: start.item)
            .map { item in start.listPath(of: item) }
            .filter { item in isDirectlyInFolder(item.path) }
        try Task.checkCancellation()
        return try sortedPage(of: items, request: request, in: treeRoot)
    }

    /// The most items that the walk reads after the cursor: the size of the
    /// page and one more item, which tells that a next page follows.
    ///
    /// - Parameter request: The size and the cursor of the page.
    /// - Returns: The count, or `Int.max` for a size of `Int.max`.
    private static func count(after request: PageRequest) -> Int {
        let (sum, overflow) = request.size.addingReportingOverflow(1)
        return overflow ? Int.max : sum
    }

    /// The query of a filter, as `SearchQuery.listPage` makes it.
    ///
    /// - Parameter filter: The filter of the call, or `nil`.
    /// - Returns: The query; a query with no term for no filter.
    /// - Throws: `SearchQueryError` (`INVALID_QUERY`) for a filter that does
    ///   not parse.
    private static func query(of filter: String?) throws -> FoundationModelsMetadataRegistry.SearchQuery {
        guard let text = CatalogListFilter.text(of: filter) else {
            return FoundationModelsMetadataRegistry.SearchQuery(expression: .and([]), timeZone: .current)
        }
        return try FoundationModelsMetadataRegistry.SearchQuery(parsing: text, timeZone: .current)
    }

    /// The identity of the list, for its cursors: the same identity as
    /// `SearchQuery.listPage` gives it.
    private var pageList: PageList {
        PageList(FilesGraphResolver.listField, filter: arguments.filter, parts: [arguments.path ?? ""])
    }

    /// Finds the folder of the list, with the rules of
    /// `FilesGraphTree.items(below:under:)`.
    ///
    /// The nearest repository that contains the folder gives the levels. When
    /// its work folder is below the root, the levels start at that work
    /// folder. A work folder in a hidden folder, in a package or in an
    /// excluded folder gives no item.
    ///
    /// - Parameter treeRoot: The root of the tree of the list.
    /// - Returns: The levels and the folder, or `nil` when the folder is not a
    ///   folder of the tree: then the list has no item.
    /// - Throws: ``FilesGraphLevelsMismatch`` from a read of a level.
    private func start(in treeRoot: FilesGraphTreeRoot) throws -> FilesGraphTreeStart? {
        let key = { (path: String) in shownPath(of: path, in: treeRoot) }
        let found = folder.isEmpty ? "" : FileWalker.innerRepository(containing: folder, under: treeRoot.url)
        // A repository that does not open gives the plain read of the folder.
        let repository = found ?? folder
        guard !repository.isEmpty else {
            return try FilesGraphTreeStart.find(folder, of: treeRoot, repository: "", key: key)
        }
        var packages = PackageFinder(root: treeRoot.url)
        guard !FileWalker.isHidden(repository), !treeRoot.excludes(folder: repository),
            packages.package(at: repository) == nil
        else {
            return nil
        }
        return try FilesGraphTreeStart.find(
            String(folder.dropFirst(repository.count + 1)), of: treeRoot.root(at: repository),
            repository: repository, key: key)
    }

    // MARK: - The full read

    /// Reads the page with the full read of the tree.
    ///
    /// - Parameters:
    ///   - request: The size and the cursor of the page.
    ///   - treeRoot: The root of the tree of the list.
    /// - Returns: The page.
    /// - Throws: The page codes, and `CancellationError` when the task of the
    ///   call is cancelled, because a cancel stops the listing of the files.
    private func fullRead(_ request: PageRequest, in treeRoot: FilesGraphTreeRoot) async throws -> FilesGraphPage {
        let below = await FilesGraphTree.items(below: folder, under: treeRoot)
        try Task.checkCancellation()
        let eachLevel = eachLevel
        let listed = below.filter { item in item.path != folder && (eachLevel || isDirectlyInFolder(item.path)) }
        let items = listed.map { item in FilesGraphTreeListPath(path: item.path, kind: item.kind) }
        return try sortedPage(of: items, request: request, in: treeRoot)
    }

    /// Tells if an item is directly in the folder of the list.
    ///
    /// - Parameter path: The path of the item, relative to `base`.
    /// - Returns: `true` when the folder that holds the item is the folder of
    ///   the list.
    private func isDirectlyInFolder(_ path: String) -> Bool {
        (FilesGraphTree.folders(holding: path).last ?? "") == folder
    }

    /// Cuts the page from each item of the list, which the call sorts.
    ///
    /// - Parameters:
    ///   - items: Each item of the list, in no fixed order.
    ///   - request: The size and the cursor of the page.
    ///   - treeRoot: The root of the tree of the list.
    /// - Returns: The page.
    /// - Throws: The page codes.
    private func sortedPage(
        of items: [FilesGraphTreeListPath], request: PageRequest, in treeRoot: FilesGraphTreeRoot
    ) throws -> FilesGraphPage {
        let metadata = items.map { item in metadata(of: item, in: treeRoot) }
        return try page(of: metadata.sorted { $0.id < $1.id }, request: request)
    }

    // MARK: - The page

    /// The path of an item as a client sees it: the folder of the list for
    /// the empty path, and `.` for the session folder, as `Query.file` gives.
    ///
    /// - Parameters:
    ///   - path: The path of the item, relative to `base`.
    ///   - treeRoot: The root of the tree of the list.
    /// - Returns: The path.
    private func shownPath(of path: String, in treeRoot: FilesGraphTreeRoot) -> String {
        guard !path.isEmpty else {
            return resolver.clientPath(of: base)
        }
        let text = treeRoot.shownPath(of: path)
        return text.isEmpty ? resolver.clientPath(of: resolver.root) : text
    }

    /// The metadata of an item for the filter and the page.
    ///
    /// - Parameters:
    ///   - item: The path and the kind of the item.
    ///   - treeRoot: The root of the tree of the list.
    /// - Returns: The metadata.
    private func metadata(of item: FilesGraphTreeListPath, in treeRoot: FilesGraphTreeRoot) -> FilesGraphItemMetadata {
        FilesGraphItemMetadata(
            FilesGraphFile(
                path: shownPath(of: item.path, in: treeRoot), kind: item.kind,
                url: treeRoot.url.appendingPathComponent(item.path)),
            folders: ([""] + FilesGraphTree.folders(holding: item.path)).map { shownPath(of: $0, in: treeRoot) })
    }

    /// Cuts the page from the items of the list.
    ///
    /// - Parameters:
    ///   - items: The items of the list, in path order. A page of each level
    ///     below a folder gives only the item of the cursor and the items
    ///     after it that the page needs.
    ///   - request: The size and the cursor of the page.
    /// - Returns: The page, with a `null` total for each level below a
    ///   folder.
    /// - Throws: The page codes.
    private func page(of items: [FilesGraphItemMetadata], request: PageRequest) throws -> FilesGraphPage {
        let page = try FoundationModelsMetadataRegistry.SearchQuery.listPage(
            of: items, filter: arguments.filter, order: nil, request: request, list: FilesGraphResolver.listField,
            parts: [arguments.path ?? ""])
        return FilesGraphPage(
            items: page.items.map(\.file), nextCursor: page.nextCursor, unknownKeys: page.unknownKeys,
            total: eachLevel ? nil : page.total)
    }
}

/// The path and the kind of an item of the list, with its path relative to
/// the root of the session that holds the folder of the list.
struct FilesGraphTreeListPath {
    /// The path of the item.
    let path: String

    /// The kind of the item.
    let kind: FilesGraphKind
}

/// The levels of the tree of a list, and the item of the folder of the list.
struct FilesGraphTreeStart {
    /// The levels, from the root of the tree or from the work folder of
    /// another repository below it.
    let levels: FilesGraphLevels

    /// The folder of the list.
    let item: FilesGraphLevelItem

    /// The path of the root of the levels relative to the root of the tree;
    /// empty for the root of the tree.
    private let repository: String

    /// Finds the folder of a list in the levels of a root.
    ///
    /// The folder can have another letter case than the tree: the rule of
    /// ``FilesGraphFolderNames`` finds it, as in the full read.
    ///
    /// - Parameters:
    ///   - folder: The path of the folder, relative to `root`.
    ///   - root: The root of the levels.
    ///   - repository: The path of `root` relative to the root of the tree.
    ///   - key: Gives the key of an item from its path relative to the root
    ///     of the tree.
    /// - Returns: The start, or `nil` when the folder is not a folder of the
    ///   tree.
    /// - Throws: ``FilesGraphLevelsMismatch`` from a read of a level.
    static func find(
        _ folder: String, of root: FilesGraphTreeRoot, repository: String, key: @escaping (String) -> String
    ) throws -> FilesGraphTreeStart? {
        let levels = try FilesGraphLevels.open(root) { path in key(FilesGraphLevel.joined(repository, path)) }
        var item = try levels.rootItem()
        var requested = ""
        for name in folder.split(separator: "/").map(String.init) {
            requested = FilesGraphLevel.joined(requested, name)
            guard let next = try Self.folder(named: requested, in: item, of: levels) else {
                return nil
            }
            item = next
        }
        return FilesGraphTreeStart(levels: levels, item: item, repository: repository)
    }

    /// Finds a folder of the tree directly in another folder.
    ///
    /// - Parameters:
    ///   - requested: The path of the folder that the call names, relative to
    ///     the root of the levels.
    ///   - parent: The folder that holds it.
    ///   - levels: The levels.
    /// - Returns: The folder, or `nil` when no folder of the tree has the name.
    /// - Throws: ``FilesGraphLevelsMismatch`` from the read of the level.
    private static func folder(
        named requested: String, in parent: FilesGraphLevelItem, of levels: FilesGraphLevels
    ) throws -> FilesGraphLevelItem? {
        let folders = try levels.items(in: parent).filter { $0.kind == .folder }.sorted { $0.path < $1.path }
        let names = FilesGraphFolderNames(folders.map(\.path))
        let name = names.name(of: requested, expecting: requested) { first, second in
            FilesGraphTree.isSameFolder(first, second, under: levels.root.url)
        }
        return folders.first { folder in folder.path == name }
    }

    /// The path and the kind of an item of the levels in the list.
    ///
    /// - Parameter item: The item.
    /// - Returns: The path relative to the root of the tree, and the kind.
    func listPath(of item: FilesGraphLevelItem) -> FilesGraphTreeListPath {
        FilesGraphTreeListPath(path: FilesGraphLevel.joined(repository, item.path), kind: item.kind)
    }
}
