// The pages, the search and the connection states of the `mcpServers` tool
// and endpoint. The tool and the endpoint call the same functions, so they
// give the same items, the same cursors and the same refusals.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL

/// One page of a search of the servers. The list gives a `Page` of
/// ``MCPServerMetadata``, because its items can be records of the Trash.
struct MCPServerPage: Sendable {
    /// The servers of the page.
    let items: [MCPServerEntry]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The metadata keys of the query or of the filter that no server has.
    /// A page that is not empty has none.
    var unknownKeys: [String] = []

    /// The count of the servers that match the request (`Page.total`): the
    /// search counts its matches before the cut.
    var total: Int?

    /// The row of each server of a search in the unified search, in the order
    /// of `items`.
    var rows: [SearchRow] = []

    /// The page of the servers with the cursor after each of them, so that a
    /// page that does not fit the room of the call is cut to its first servers
    /// and still names the next call.
    var entries: Page<MCPServerEntry>
}

/// The list of the servers: the pages of `list mcp servers` and of
/// `Query.mcpServers`. The tool and the endpoint call the same function, so
/// they give the same items, the same cursors and the same refusals.
enum MCPServerList {
    /// The name of the list in the identity of its cursors: the root field.
    static let name = "mcpServers"

    /// The one text of the argument `filter`, in the tool and in the endpoint.
    /// It names the keys of ``MCPServerMetadata``: `updated` is only on a
    /// record of the Trash.
    static let filterText =
        "Optional. Only the MCP servers that match this query; none gives each live server, and `is:trashed` gives "
        + "the Trash, the newest first. `updated` is the time that a record went to the Trash. "
        + CatalogListFilter.refusalText
        + FoundationModelsMetadataRegistry.SearchQuery.syntaxText(
            keys: MCPServerMetadata.liveKeys + [SearchMetadata.Key.trashed], dateKeys: [SearchMetadata.Key.updated])

    /// One page of the servers that match `filter`, with
    /// `SearchQuery.listPage` of the registry: the live servers in their
    /// stored order, then the records of the Trash, the newest first.
    ///
    /// The filter is a test of each server; it does not rank. The default of
    /// the registry hides a record of the Trash unless the filter names
    /// `trashed`, so `is:trashed` shows the Trash. The filter is a part of the
    /// identity of the list, so a cursor of another filter gives
    /// `INVALID_CURSOR`. A filter that is `nil` or blank is no filter.
    ///
    /// - Parameters:
    ///   - servers: The live servers, in their stored order.
    ///   - trashed: The records of the Trash, the newest first.
    ///   - filter: The query that each server must match, or `nil` for each
    ///     live server.
    ///   - limit: The most servers of the page, or `nil` for the size of
    ///     `ListPaging`.
    ///   - cursor: The cursor of the page before, or `nil` for the first page.
    /// - Returns: The page: each item is a live server or a record of the
    ///   Trash.
    /// - Throws: `PageError` for a limit below 1 and for a cursor of another
    ///   list; `SearchQueryError` (`INVALID_QUERY`) for a filter that does not
    ///   parse.
    static func page(
        of servers: [MCPServerEntry], trashed: [TrashedItem<MCPServerEntry>], filter: String?, limit: Int?,
        cursor: String?
    ) throws -> Page<MCPServerMetadata> {
        try FoundationModelsMetadataRegistry.SearchQuery.listPage(
            of: servers.map(MCPServerMetadata.init) + trashed.map(MCPServerMetadata.init), filter: filter,
            order: nil, request: try PageRequest(size: limit, cursor: cursor), list: name)
    }
}

/// The metadata of one server for the search of the metadata registry: a
/// live server, or a record of the Trash for the list.
struct MCPServerMetadata: SearchableMetadata, Hashable {
    /// The key of the transport of a server: `stdio` or `http`.
    static let transportKey = "transport"

    /// The key of the switch of a server.
    static let enabledKey = "enabled"

    /// The key of the command and the arguments of a `stdio` server.
    static let commandKey = "command"

    /// The key of the URL of an `http` server.
    static let urlKey = "url"

    /// The keys that a live server can have, for the text of a filter. A
    /// server has `command` or `url`, by its transport.
    static let liveKeys = [
        SearchMetadata.Key.name, transportKey, enabledKey, commandKey, urlKey, SearchMetadata.Key.tags,
    ]

    /// The key of the item in a page: the name of a live server, or the trash
    /// id of a record of the Trash. A record can have the name of a live
    /// server, and one name can be in the Trash more than one time, so a page
    /// keys a record by its trash id.
    let id: String

    /// The metadata of the server.
    let searchMetadata: SearchMetadata

    /// The server.
    let entry: MCPServerEntry

    /// The record of the Trash, or `nil` for a live server.
    let trash: TrashedItem<MCPServerEntry>?

    /// Makes the metadata of a live server.
    ///
    /// - Parameter entry: The server.
    init(_ entry: MCPServerEntry) {
        self.init(entry, trash: nil)
    }

    /// Makes the metadata of a record of the Trash. Its `updated` is the time
    /// of the trash (`Trash`, answer 9).
    ///
    /// - Parameter record: The record.
    init(_ record: TrashedItem<MCPServerEntry>) {
        self.init(record.item, trash: record)
    }

    /// Makes the metadata of a server: its name, its transport, what runs,
    /// its switch, its tags, and whether it is in the Trash. A server has no
    /// description.
    ///
    /// - Parameters:
    ///   - entry: The server.
    ///   - trash: The record of the Trash, or `nil` for a live server.
    private init(_ entry: MCPServerEntry, trash: TrashedItem<MCPServerEntry>?) {
        self.entry = entry
        self.trash = trash
        id = trash?.trashID ?? entry.name
        var facts: [String: MetadataValue] = [
            SearchMetadata.Key.trashed: .bool(trash != nil),
            SearchMetadata.Key.name: .text(entry.name),
            Self.transportKey: .text(entry.transport.kind),
            Self.enabledKey: .bool(entry.enabled),
            SearchMetadata.Key.tags: .list(entry.tags.map(MetadataValue.text)),
        ]
        switch entry.transport {
        case .stdio(let command, let args, _):
            facts[Self.commandKey] = .text(([command] + args).joined(separator: " "))
        case .http(let url, _):
            facts[Self.urlKey] = .text(url)
        }
        if let trash {
            facts[SearchMetadata.Key.updated] = .date(trash.trashed)
        }
        searchMetadata = SearchMetadata(facts)
    }

    /// The text of the server for the index: its name and what runs.
    ///
    /// - Returns: The text.
    func renderBlock() -> String {
        MCPServersToolText.line(entry)
    }
}

/// The search of the servers: the standard `search` of the group, through
/// `searchPage` of the metadata registry.
enum MCPServerSearch {
    /// The name of the search in the identity of its cursors: the root field.
    static let name = "searchMCPServers"

    /// The noun of a row of the unified search: the singular noun of the tool table.
    static let noun = "mcp server"

    /// The text of the syntax of the search: the keys of a live server. The
    /// search refuses a query or a filter that asks for the Trash, so the
    /// text does not name `trashed`. ``filterText`` and ``queryText`` use it.
    private static let syntaxText = FoundationModelsMetadataRegistry.SearchQuery.syntaxText(
        keys: MCPServerMetadata.liveKeys)

    /// The one text of the argument `filter` of the search, in the tool and in
    /// the endpoint.
    static let filterText =
        "Optional. A query that only tests: a server that does not match it is not in the result, and its "
        + "words do not rank. INVALID_QUERY for a filter that does not parse, or for a query or a filter "
        + "that asks for the Trash: list mcp servers gives the Trash. INVALID_CURSOR for a cursor of another query "
        + "or filter. " + syntaxText

    /// The one text of the argument `query` of the search, in the tool and in
    /// the endpoint.
    static let queryText = "The query. " + syntaxText

    /// One page of the servers that match `query` and `filter`, the best match
    /// first, with the one searcher of `registry`
    /// (``MCPServerRegistry/searchPage(query:filter:first:after:)``).
    ///
    /// - Parameters:
    ///   - registry: The registry of the servers, which keeps the searcher.
    ///   - query: The query, in the syntax of the metadata registry.
    ///   - filter: A query that only tests, or `nil` or a blank text for none.
    ///   - limit: The most items, or `nil` for the size of `ListPaging`.
    ///   - cursor: The cursor of the page before, or `nil`.
    /// - Returns: The page, with `total` and one row of the unified search for
    ///   each server.
    /// - Throws: `SearchQueryError` (`INVALID_QUERY`) for a query or a filter that
    ///   does not parse or that asks for the Trash (with the Trash corrective),
    ///   `PageError` (`INVALID_CURSOR`) for a cursor of another
    ///   query, filter or list and (`INVALID_PAGE_SIZE`) for a size below 1, and
    ///   an error of the storage.
    static func page(
        in registry: MCPServerRegistry, query: String, filter: String?, limit: Int?, cursor: String?
    ) async throws -> MCPServerPage {
        let parsed = try FoundationModelsMetadataRegistry.SearchQuery(parsing: query, timeZone: .current)
        let filterQuery = try CatalogListFilter.text(of: filter).map {
            try FoundationModelsMetadataRegistry.SearchQuery(parsing: $0, timeZone: .current)
        }
        let page = try await registry.searchPage(query: parsed, filter: filterQuery, first: limit, after: cursor)
        return MCPServerPage(
            items: page.items.map(\.item.entry), nextCursor: page.nextCursor, unknownKeys: page.unknownKeys,
            total: page.total, rows: page.items.map { $0.row(noun: noun) }, entries: page.map(\.item.entry))
    }
}

/// The state of one live connection, as the endpoint and the tool name it.
enum MCPServerConnectionState: String, Codable, CaseIterable, Sendable {
    /// The connect runs.
    case connecting = "CONNECTING"

    /// The connection is up.
    case ready = "READY"

    /// The host disconnected the server.
    case disconnected = "DISCONNECTED"

    /// The last connect failed.
    case faulted = "FAULTED"

    /// The state of a connection of Multitool.
    ///
    /// - Parameter state: The state.
    init(_ state: MCPServerState) {
        switch state {
        case .connecting: self = .connecting
        case .ready: self = .ready
        case .disconnected: self = .disconnected
        case .faulted: self = .faulted
        }
    }

    /// The word of the state in a text of the tool.
    var word: String {
        rawValue.lowercased()
    }

    /// The reason of a fault, or `nil` for another state.
    ///
    /// - Parameter state: The state.
    /// - Returns: The reason.
    static func reason(of state: MCPServerState) -> String? {
        guard case .faulted(let reason) = state else {
            return nil
        }
        return reason
    }
}
