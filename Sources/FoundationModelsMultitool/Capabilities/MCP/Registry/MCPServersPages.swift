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

    /// The count of the servers that match the request (`Page.total`): a
    /// number for the list, which holds each server, and `nil` for a search,
    /// because the page of the registry search gives no count.
    var total: Int?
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

/// The search of the servers.
enum MCPServerSearch {
    /// One page of the servers that match `query`, the best match first.
    ///
    /// - Parameters:
    ///   - servers: The servers.
    ///   - query: The query, in the syntax of the metadata registry.
    ///   - limit: The most items, or `nil` for the size of `ListPaging`.
    ///   - cursor: The cursor of the page before, or `nil`.
    /// - Returns: The page.
    /// - Throws: `SearchQueryError` for a query that does not parse, and
    ///   `PageError` for a cursor of another query and for a limit below 1.
    static func page(
        of servers: [MCPServerEntry], query: String, limit: Int?, cursor: String?
    ) async throws -> MCPServerPage {
        let parsed = try FoundationModelsMetadataRegistry.SearchQuery(parsing: query, timeZone: .current)
        let count = try PageRequest(size: limit, cursor: nil).size
        let place = cursor.map(SearchCursor.init)
        if case .some(.none) = place {
            throw PageError.invalidCursor
        }
        let searcher = MetadataSearcher(items: servers.map(MCPServerMetadata.init), mode: .retrieval, embedder: nil)
        do {
            let page = try await searcher.search(query: parsed, limit: count, snippetLength: nil, cursor: place ?? nil)
            return MCPServerPage(
                items: page.hits.map(\.item.entry), nextCursor: page.next?.description, unknownKeys: page.unknownKeys)
        } catch is SearchCursorMismatch {
            throw PageError.invalidCursor
        }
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
