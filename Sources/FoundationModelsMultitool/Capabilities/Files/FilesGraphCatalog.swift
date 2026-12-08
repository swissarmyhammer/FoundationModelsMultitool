// The root fields of the `files` endpoint in the standard form of a noun
// keyed by a path (Extras `docs/SHARED-SURFACES.md`, "The unified namespace",
// part 4; step 3, card 01M9B5X64DK068DCEC7DGYHW6Q): the page of one level of
// the tree (`files`), the text of a file with an optional range of lines
// (`File.text`), the search (`searchFiles`), and the types of these fields.
//
// The id of a file is its path, as a client sees it. The search does its work
// with the engine of the `files` noun tool (`SearchFiles` of
// `FilesToolOperations.swift`), so the tool and the endpoint give the same
// hits. A read of a file is not a page (the decision of the user): `text` is
// the whole text, or the lines from `start` to `end`.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Graphiti
import GraphQL

// MARK: - Types

/// The `FilePage` object: one page of the items of the tree.
struct FilesGraphPage: Codable, Sendable {
    /// The items of the page, in path order.
    let items: [FilesGraphFile]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The keys of the filter that no item has. A page that is not empty has
    /// none.
    let unknownKeys: [String]

    /// The number of the items of the whole list after the filter.
    let total: Int?
}

/// The `FileSearchHit` object: one hit of a search, a file or one line of a
/// file.
struct FilesGraphSearchHit: Codable, Sendable {
    /// The path of the file.
    let path: String

    /// The 1-based number of the line, or `nil` for a hit of a name search.
    let line: Int?

    /// The text of the line, or `nil` for a hit of a name search.
    let text: String?

    /// Whether the line matched, and is not a context line, or `nil` for a
    /// hit of a name search.
    let isMatch: Bool?

    /// Makes the hit of one item of the search of the `files` tool.
    ///
    /// - Parameter item: The item.
    init(_ item: FileSearchItem) {
        switch item {
        case .path(let path):
            self.path = path
            line = nil
            text = nil
            isMatch = nil
        case .line(let match):
            path = match.file
            line = match.line
            text = match.text
            isMatch = match.isMatch
        }
    }
}

/// The `FileSearchPage` object: one page of the hits of a search.
struct FilesGraphSearchPage: Codable, Sendable {
    /// The hits of the page, in the order of the search.
    let items: [FilesGraphSearchHit]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The keys of the filter that no hit has. A page that is not empty has
    /// none.
    let unknownKeys: [String]

    /// The number of the hits of the whole search after the filter.
    let total: Int?

    /// The rows of the unified search: one row for each hit of the page, in
    /// the same order.
    let rows: [SearchRow]
}

// MARK: - Arguments

/// The arguments of `Query.searchFiles`.
struct FilesGraphSearchFilesArguments: Codable, Sendable {
    /// The text or the regular expression that each line must match.
    let query: String

    /// The name pattern that each file must match, or `nil` for each file.
    let glob: String?

    /// The folder or the file to search, or `nil` for the session folder.
    let path: String?

    /// The query that each hit must match, or `nil` for each hit.
    let filter: String?

    /// The most hits of the page, or `nil` for the size of `ListPaging`.
    let first: Int?

    /// The cursor of the page before, or `nil` for the first page.
    let after: String?
}

// MARK: - Metadata

/// The metadata of one item of the tree for the filter of `Query.files`.
struct FilesGraphItemMetadata: SearchableMetadata {
    /// The key of the folders that hold the item: the filter term
    /// `under:<path>` names one of them.
    static let underKey = "under"

    /// The key of the path of the item.
    static let pathKey = "path"

    /// The key of the kind of the item.
    static let kindKey = "kind"

    /// The id of the item: its path.
    let id: String

    /// The metadata of the item: its name, its path, its kind and the folders
    /// that hold it.
    let searchMetadata: SearchMetadata

    /// The item.
    let file: FilesGraphFile

    /// Makes the metadata of an item.
    ///
    /// - Parameters:
    ///   - file: The item.
    ///   - folders: The paths of the folders that hold the item, as a client
    ///     sees them, from the top.
    init(_ file: FilesGraphFile, folders: [String]) {
        self.file = file
        id = file.path
        searchMetadata = SearchMetadata([
            SearchMetadata.Key.name: .text(file.name),
            Self.pathKey: .text(file.path),
            Self.kindKey: .text(file.kind.rawValue.lowercased()),
            Self.underKey: .list(folders.map(MetadataValue.text)),
        ])
    }

    /// The text of the item for the index: its path.
    ///
    /// - Returns: The text.
    func renderBlock() -> String {
        file.path
    }

    /// Tells if a filter names the key ``underKey``: then the list gives each
    /// level below its folder, and not one level.
    ///
    /// - Parameter filter: The filter of the call, or `nil`.
    /// - Returns: `true` when a term of the filter tests `under`. A filter that
    ///   does not parse gives `false`; the page then refuses it with
    ///   `INVALID_QUERY`.
    static func namesUnder(_ filter: String?) -> Bool {
        guard let text = CatalogListFilter.text(of: filter),
            let query = try? FoundationModelsMetadataRegistry.SearchQuery(parsing: text, timeZone: .current)
        else {
            return false
        }
        return query.expression.terms.contains { term in
            guard case .field(let key, _) = term.test else {
                return false
            }
            return key == underKey
        }
    }
}

/// The metadata of one hit of a search for the filter of `Query.searchFiles`.
struct FilesGraphSearchHitMetadata: SearchableMetadata {
    /// The key of the path of the file of the hit.
    static let pathKey = "path"

    /// The key that is true for a matched line.
    static let matchKey = "match"

    /// The id of the hit in its list: the path, or the line number and the
    /// path of a line.
    let id: String

    /// The metadata of the hit: the name and the path of its file, and
    /// whether it is a matched line.
    let searchMetadata: SearchMetadata

    /// The hit.
    let hit: FilesGraphSearchHit

    /// The row of the hit for the unified search: its id, the noun `file`, its
    /// path as the title, and its line as the snippet.
    var row: SearchRow {
        SearchRow(id: ToolkitID(id), noun: FileNames.file.singular, title: hit.path, snippet: hit.text)
    }

    /// Makes the metadata of one item of the search.
    ///
    /// - Parameter item: The item.
    init(_ item: FileSearchItem) {
        hit = FilesGraphSearchHit(item)
        id = item.pageID
        searchMetadata = SearchMetadata([
            SearchMetadata.Key.name: .text((hit.path as NSString).lastPathComponent),
            Self.pathKey: .text(hit.path),
            Self.matchKey: .bool(hit.isMatch ?? false),
        ])
    }

    /// The text of the hit for the index: its path, and its line.
    ///
    /// - Returns: The text.
    func renderBlock() -> String {
        ([hit.path] + (hit.text.map { [$0] } ?? [])).joined(separator: "\n")
    }
}

// MARK: - Resolvers

extension FilesGraphResolver {
    /// The name of the list of the items in the identity of its cursors: the
    /// root field.
    static let listField = "files"

    /// The name of the list of a search in the identity of its cursors: the
    /// root field.
    static let searchField = FileNames.searchField

    /// Resolves `Query.files`: one page of one level of the tree, or of each
    /// level below a folder when the filter names `under`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The folder, the filter and the page.
    /// - Returns: The page, in path order. Each path is the path that
    ///   ``clientPath(of:)`` gives for the item.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses, and ``FilesGraphError/invalidFile(correction:)`` for
    ///   another path that the `list` verb refuses; `INVALID_CURSOR` or
    ///   `INVALID_PAGE_SIZE` for a page that is not valid, `INVALID_QUERY` for
    ///   a filter that does not parse; `CancellationError` when the task of the
    ///   call is cancelled, because a cancel stops the listing of the files.
    func files(context _: FilesGraphContext, arguments: FilesGraphFilesArguments) async throws -> FilesGraphPage {
        let sessionRoot = root
        let (base, folder) = try arguments.path.map(listedFolder(at:)) ?? (sessionRoot, "")
        let treeRoot = FilesGraphTreeRoot(base, sessionFolder: sessionRoot, excluding: context.excludePatterns)
        let below = await FilesGraphTree.items(below: folder, under: treeRoot)
        try Task.checkCancellation()
        let eachLevel = FilesGraphItemMetadata.namesUnder(arguments.filter)
        let listed = below.filter { item in
            item.path != folder && (eachLevel || (FilesGraphTree.folders(holding: item.path).last ?? "") == folder)
        }
        // The path of an item as a client sees it: the folder of the list for
        // the empty path, and `.` for the session folder, as `Query.file` gives.
        let shown = { (path: String) -> String in
            guard !path.isEmpty else {
                return clientPath(of: base)
            }
            let text = treeRoot.shownPath(of: path)
            return text.isEmpty ? clientPath(of: sessionRoot) : text
        }
        let metadata = listed.map { item in
            FilesGraphItemMetadata(
                FilesGraphFile(
                    path: shown(item.path), kind: item.kind, url: treeRoot.url.appendingPathComponent(item.path)),
                folders: ([""] + FilesGraphTree.folders(holding: item.path)).map(shown))
        }
        let page = try FoundationModelsMetadataRegistry.SearchQuery.listPage(
            of: metadata.sorted { $0.id < $1.id }, filter: arguments.filter, order: nil,
            request: try PageRequest(size: arguments.first, cursor: arguments.after), list: Self.listField,
            parts: [arguments.path ?? ""])
        return FilesGraphPage(
            items: page.items.map(\.file), nextCursor: page.nextCursor, unknownKeys: page.unknownKeys,
            total: page.total)
    }

    /// Resolves `Query.searchFiles`: one page of the hits of the search of the
    /// `files` tool (`search files`), with `query` as its pattern.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The pattern, the name pattern, the folder, the filter
    ///     and the page.
    /// - Returns: The page, in the order of the search.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses; ``FilesGraphError/invalidFile(correction:)`` for a
    ///   correction of the search; `INVALID_CURSOR` or `INVALID_PAGE_SIZE` for
    ///   a page that is not valid, and `INVALID_QUERY` for a filter that does
    ///   not parse.
    func searchFiles(
        context _: FilesGraphContext, arguments: FilesGraphSearchFilesArguments
    ) async throws -> FilesGraphSearchPage {
        try guardSearchPath(arguments.path)
        let hits = try await SearchFiles(pattern: arguments.query, glob: arguments.glob, path: arguments.path)
            .hits(in: context)
        try Self.require(no: hits.correction)
        let page = try FoundationModelsMetadataRegistry.SearchQuery.listPage(
            of: hits.items.map(FilesGraphSearchHitMetadata.init), filter: arguments.filter, order: nil,
            request: try PageRequest(size: arguments.first, cursor: arguments.after), list: Self.searchField,
            parts: [arguments.query, arguments.glob ?? "", arguments.path ?? ""])
        return FilesGraphSearchPage(
            items: page.items.map(\.hit), nextCursor: page.nextCursor, unknownKeys: page.unknownKeys,
            total: page.total,
            rows: page.items.map(\.row))
    }
}

/// The arguments of `File.text`: the lines to give, as `read shell` takes
/// them.
struct FilesGraphTextArguments: Codable, Sendable {
    /// The 1-based number of the first line, or `nil` for the first line of
    /// the file.
    let start: Int?

    /// The 1-based number of the last line, or `nil` for the last line of the
    /// file.
    let end: Int?

    /// The correction of a range that names no line, or `nil` for a range
    /// that is correct.
    var rangeCorrection: String? {
        if let start, start < 1 {
            return "start is the 1-based number of the first line, so it is 1 or more. Leave it out for line 1."
        }
        if let end, end < max(start ?? 1, 1) {
            return "end is the 1-based number of the last line, so it is not before start. Leave it out for the "
                + "last line."
        }
        return nil
    }
}

extension FilesGraphFile {
    /// Resolves `File.text`: the whole text of a file that is UTF-8 text, or
    /// the lines from `start` to `end`, each with its line end.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The lines to give.
    /// - Returns: The text, empty for a range after the last line, or `nil`
    ///   for a folder, a package and a file that is not UTF-8 text.
    /// - Throws: ``FilesGraphError/invalidFile(correction:)`` for a range that
    ///   names no line, and ``FilesGraphError/unreadableFile(path:reason:)``
    ///   when the file cannot be read.
    func text(context _: FilesGraphContext, arguments: FilesGraphTextArguments) throws -> String? {
        try FilesGraphResolver.require(no: arguments.rangeCorrection)
        guard kind == .file else {
            return nil
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw FilesGraphError.unreadableFile(path: path, reason: error.localizedDescription)
        }
        guard let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        guard arguments.start != nil || arguments.end != nil else {
            return text
        }
        let start = arguments.start ?? 1
        return Read.windowText(of: text, offset: start, limit: arguments.end.map { end in end - start + 1 })
    }
}

// MARK: - The schema

extension FilesGraphAPI {
    /// The `FilePage` type.
    ///
    /// - Returns: The type.
    static func pageType() -> SchemaType {
        Type(FilesGraphPage.self, as: "FilePage") {
            Field("items", at: \.items).description("The items of the page, in path order.")
            Field("nextCursor", at: \.nextCursor).description("The cursor of the next page, or null on the last page.")
            Field(GraphQLPage.unknownKeysField, at: \.unknownKeys)
                .description("The keys of the filter that no item has. Show them when the page is empty.")
            Field(GraphQLPage.totalField, at: \.total).description(PageTotal.text)
        }
        .description("One page of the items of the file tree.")
    }

    /// The `FileSearchHit` type.
    ///
    /// - Returns: The type.
    static func searchHitType() -> SchemaType {
        Type(FilesGraphSearchHit.self, as: "FileSearchHit") {
            Field("path", at: \.path)
                .description(
                    "The path of the file, relative to the session folder; absolute for a file of another folder of "
                        + "the session.")
            Field("line", at: \.line).description("The 1-based number of the line, or null for a name search.")
            Field("text", at: \.text).description("The text of the line, with no line end, or null for a name search.")
            Field("isMatch", at: \.isMatch)
                .description("Whether the line matched, and is not a context line, or null for a name search.")
        }
        .description("One hit of a search of the files: a file, or one line of a file.")
    }

    /// The `FileSearchPage` type.
    ///
    /// - Returns: The type.
    static func searchPageType() -> SchemaType {
        Type(FilesGraphSearchPage.self, as: "FileSearchPage") {
            Field("items", at: \.items).description("The hits of the page, in the order of the search.")
            Field("nextCursor", at: \.nextCursor).description("The cursor of the next page, or null on the last page.")
            Field(GraphQLPage.unknownKeysField, at: \.unknownKeys)
                .description("The keys of the filter that no hit has. Show them when the page is empty.")
            Field(GraphQLPage.totalField, at: \.total).description(PageTotal.text)
            Field("rows", at: \.rows)
                .description("The rows of the unified search: one row for each hit of the page, in the same order.")
        }
        .description("One page of the hits of a search of the files.")
    }

    /// The `Query.searchFiles` field.
    ///
    /// - Returns: The field.
    static func searchFilesField() -> SchemaField {
        Field(FilesGraphResolver.searchField, at: FilesGraphResolver.searchFiles) {
            Argument("query", at: \.query)
                .description("The text or the regular expression, in Swift Regex syntax, that each line must match.")
            Argument("glob", at: \.glob).description("A filter of the file names, such as *.swift. None: each file.")
            Argument("path", at: \.path)
                .description(
                    "The file or the folder to search, relative to the session folder. None: the session folder. A "
                        + "path outside the folders of the session gives PATH_REFUSED.")
            Argument("first", at: \.first).defaultValue(ListPaging.defaultSize)
                .description("The most hits of the page. The default is \(ListPaging.defaultSize).")
            Argument("after", at: \.after).description("The nextCursor of the page before. None: the first page.")
            Argument(PageList.filterArgument, at: \.filter)
                .description(
                    "Optional. Only the hits that match this query; none gives each hit. Keys: name, path, and "
                        + "is:match for a matched line. INVALID_QUERY for a filter that does not parse. "
                        + FoundationModelsMetadataRegistry.SearchQuery.syntaxSummary)
        }
        .description(
            "One page of the lines of the files that match a text or a regular expression, as the search of "
                + "tools.files does. A correction of the search gives INVALID_FILE.")
    }
}
