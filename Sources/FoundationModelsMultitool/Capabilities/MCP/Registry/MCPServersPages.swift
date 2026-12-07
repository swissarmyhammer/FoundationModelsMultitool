// The pages, the search and the connection states of the `mcpServers` tool
// and endpoint. The tool and the endpoint call the same functions, so they
// give the same items, the same cursors and the same refusals.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL

/// One page of servers.
struct MCPServerPage: Sendable {
    /// The servers of the page.
    let items: [MCPServerEntry]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The metadata keys of the query that no server has. A list has none.
    var unknownKeys: [String] = []
}

/// A refusal of a page: a limit that is not 1 or more, a cursor that names no
/// item, or a query that does not parse.
struct MCPServersPageError: CodedError, Equatable, CustomStringConvertible {
    /// The code of a cursor that is not valid (the catalog contract).
    static let invalidCursorCode = "INVALID_CURSOR"

    /// The code of a query that does not parse (the catalog contract).
    static let invalidQueryCode = "INVALID_QUERY"

    /// The code of the refusal.
    let code: String

    /// The text of the refusal.
    let message: String

    /// The code and the text, as the tool gives them.
    var description: String {
        "\(code): \(message)"
    }

    /// The refusal of a limit that is not 1 or more.
    ///
    /// - Parameter limit: The limit.
    /// - Returns: The refusal.
    static func invalidLimit(_ limit: Int) -> Self {
        Self(
            code: MCPServerNames.server.errorCodes.invalid,
            message: "A page cannot have \(limit) MCP servers. Give a number that is 1 or more.")
    }

    /// The refusal of a cursor that is not valid.
    static let invalidCursor = Self(
        code: invalidCursorCode,
        message: "The cursor names no MCP server of this list. Call again with no cursor.")
}

/// The pages of a list of servers.
enum MCPServerPages {
    /// The count of a page with no limit: 10, a decision of the user
    /// (2026-12-07, "these gets should all be in nice normal pages of 10 with a cursor").
    static let defaultLimit = 10

    /// The size of a page of the list and of the search: the limit of the
    /// call, or ``defaultLimit``. One rule for the two.
    ///
    /// - Parameter limit: The limit of the call, or `nil`.
    /// - Returns: The size.
    /// - Throws: ``MCPServersPageError`` for a limit below 1.
    static func size(_ limit: Int?) throws -> Int {
        let count = limit ?? defaultLimit
        guard count >= 1 else {
            throw MCPServersPageError.invalidLimit(count)
        }
        return count
    }

    /// One page of `servers`, after the item that `cursor` names.
    ///
    /// The cursor of a page is the id of its last item. The next page starts
    /// after that item in the list as it is now.
    ///
    /// - Parameters:
    ///   - servers: The servers, in their stored order.
    ///   - limit: The most items, or `nil` for ``defaultLimit``.
    ///   - cursor: The cursor of the page before, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: ``MCPServersPageError`` for a limit below 1, or a cursor that
    ///   names no server of the list.
    static func page(of servers: [MCPServerEntry], limit: Int?, cursor: String?) throws -> MCPServerPage {
        let count = try size(limit)
        var start = servers.startIndex
        if let cursor {
            guard let index = servers.firstIndex(where: { $0.name == cursor }) else {
                throw MCPServersPageError.invalidCursor
            }
            start = servers.index(after: index)
        }
        let items = Array(servers[start...].prefix(count))
        let hasMore = start + items.count < servers.endIndex
        return MCPServerPage(items: items, nextCursor: hasMore ? items.last?.name : nil)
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
    ///   - limit: The most items, or `nil` for ``MCPServerPages/defaultLimit``.
    ///   - cursor: The cursor of the page before, or `nil`.
    /// - Returns: The page.
    /// - Throws: ``MCPServersPageError`` for a query that does not parse, a
    ///   limit below 1, or a cursor of another query.
    static func page(
        of servers: [MCPServerEntry], query: String, limit: Int?, cursor: String?
    ) async throws -> MCPServerPage {
        let parsed: FoundationModelsMetadataRegistry.SearchQuery
        do {
            parsed = try FoundationModelsMetadataRegistry.SearchQuery(parsing: query, timeZone: .current)
        } catch {
            throw MCPServersPageError(
                code: MCPServersPageError.invalidQueryCode,
                message: "\(error.localizedDescription) The place in the query is "
                    + "\(error.position.lowerBound)..\(error.position.upperBound).")
        }
        let count = try MCPServerPages.size(limit)
        let place = cursor.map(SearchCursor.init)
        if case .some(.none) = place {
            throw MCPServersPageError.invalidCursor
        }
        let searcher = MetadataSearcher(items: servers.map(MCPServerMetadata.init), mode: .retrieval, embedder: nil)
        do {
            let page = try await searcher.search(query: parsed, limit: count, snippetLength: nil, cursor: place ?? nil)
            return MCPServerPage(
                items: page.hits.map(\.item.entry), nextCursor: page.next?.description, unknownKeys: page.unknownKeys)
        } catch is SearchCursorMismatch {
            throw MCPServersPageError.invalidCursor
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
