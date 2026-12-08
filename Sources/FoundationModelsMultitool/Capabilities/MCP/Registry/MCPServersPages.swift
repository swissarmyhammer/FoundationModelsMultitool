// The pages, the search and the connection states of the `mcpServers` tool
// and endpoint. The tool and the endpoint call the same functions, so they
// give the same items, the same cursors and the same refusals.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL

/// One page of servers: of the list or of a search.
struct MCPServerPage: Sendable {
    /// The servers of the page.
    let items: [MCPServerEntry]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The metadata keys of the query or of the filter that no server has.
    /// A page that is not empty has none.
    var unknownKeys: [String] = []

    /// The count of the servers that match the request (`Page.total`): of
    /// the list, or of the search, which counts its matches before the cut.
    var total: Int?

    /// The row of each server of a search in the unified search, in the order
    /// of `items`. The list has none.
    var rows: [SearchRow] = []
}

/// The list of the servers: the pages of `list mcp servers` and of
/// `Query.mcpServers`. The tool and the endpoint call the same function, so
/// they give the same items, the same cursors and the same refusals.
enum MCPServerList {
    /// The name of the list in the identity of its cursors: the root field.
    static let name = "mcpServers"

    /// The one text of the argument `filter`, in the tool and in the endpoint.
    static let filterText =
        "Optional. Only the MCP servers that match this query; none gives each server. INVALID_QUERY for a filter "
        + "that does not parse, INVALID_CURSOR for a cursor of another filter. "
        + FoundationModelsMetadataRegistry.SearchQuery.syntaxSummary

    /// One page of the servers that match `filter`, in their stored order,
    /// with `SearchQuery.listPage` of the registry.
    ///
    /// The filter is a test of each server; it does not rank. The filter is a
    /// part of the identity of the list, so a cursor of another filter gives
    /// `INVALID_CURSOR`. A filter that is `nil` or blank is no filter.
    ///
    /// - Parameters:
    ///   - servers: The servers, in their stored order.
    ///   - filter: The query that each server must match, or `nil` for each
    ///     server.
    ///   - limit: The most servers of the page, or `nil` for the size of
    ///     `ListPaging`.
    ///   - cursor: The cursor of the page before, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: `PageError` for a limit below 1 and for a cursor of another
    ///   list; `SearchQueryError` (`INVALID_QUERY`) for a filter that does not
    ///   parse.
    static func page(
        of servers: [MCPServerEntry], filter: String?, limit: Int?, cursor: String?
    ) throws -> MCPServerPage {
        let page = try FoundationModelsMetadataRegistry.SearchQuery.listPage(
            of: servers.map(MCPServerMetadata.init), filter: filter, order: nil,
            request: try PageRequest(size: limit, cursor: cursor), list: name)
        return MCPServerPage(
            items: page.items.map(\.entry), nextCursor: page.nextCursor, unknownKeys: page.unknownKeys,
            total: page.total)
    }
}

/// The metadata of one server for the search of the metadata registry.
struct MCPServerMetadata: SearchableMetadata, Hashable {
    /// The id: the name of the server.
    let id: String

    /// The metadata of the server.
    let searchMetadata: SearchMetadata

    /// The server.
    let entry: MCPServerEntry

    /// Makes the metadata of a server: its name, its transport, what runs,
    /// its switch and its tags. A server has no description.
    ///
    /// - Parameter entry: The server.
    init(_ entry: MCPServerEntry) {
        self.entry = entry
        id = entry.name
        var facts: [String: MetadataValue] = [
            SearchMetadata.Key.name: .text(entry.name),
            "transport": .text(entry.transport.kind),
            "enabled": .bool(entry.enabled),
            SearchMetadata.Key.tags: .list(entry.tags.map(MetadataValue.text)),
        ]
        switch entry.transport {
        case .stdio(let command, let args, _):
            facts["command"] = .text(([command] + args).joined(separator: " "))
        case .http(let url, _):
            facts["url"] = .text(url)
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

    /// The one text of the argument `filter` of the search, in the tool and in
    /// the endpoint.
    static let filterText =
        "Optional. A query that only tests: a server that does not match it is not in the result, and its "
        + "words do not rank. INVALID_QUERY for a filter that does not parse, INVALID_CURSOR for a cursor of "
        + "another query or filter."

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
    ///   does not parse, `PageError` (`INVALID_CURSOR`) for a cursor of another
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
            total: page.total, rows: page.items.map { $0.row(noun: noun) })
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
