// `SessionsList` — the one list of the sessions of the server, which
// `list sessions` of the `sessions` tool and `Query.sessions` of the
// `sessions` endpoint both read.
//
// The list holds each session of the directory: live, recorded and in the
// Trash. Its `filter` is the one query text of the metadata registry, and
// `SearchQuery.listPage` parses it, tests each session as a
// `SearchableSession` of the registry, and puts the filter in the identity of
// the list. So the default of the registry hides a session in the Trash, and
// only a filter that names `trashed` (`is:trashed`) shows it.
//
// The order is the order of the session ids, the newest first. The cursor is
// a keyset on the id, so a session that starts during a read comes before the
// cursor and does not move the next pages.

import FoundationModelsExtras
import FoundationModelsMetadataRegistry

/// The sessions of one read of the directory, as a list with a filter.
///
/// The directory is read one time, so each page of one call comes from the
/// same sessions.
struct SessionsList: Sendable {
    /// The name of the list in the identity of its cursors: the root field of
    /// the endpoint.
    static let name = "sessions"

    /// The order of the list: the session ids, the newest first. A session id
    /// is a ULID, and the text order of ULIDs is their time order.
    private static let newestFirst = PageOrder<SearchableSession>(descending: true) { session in
        .text(session.id)
    }

    /// The sessions, in the order of the list.
    private let items: [SearchableSession]

    /// Makes the list of some sessions.
    ///
    /// - Parameter summaries: The sessions, in any order.
    init(_ summaries: [SessionSummary]) {
        items = summaries.map(SearchableSession.init).sorted { $0.id > $1.id }
    }

    /// One page of the sessions that match a filter.
    ///
    /// - Parameters:
    ///   - filter: The query text, or `nil` for no filter. A blank text is no
    ///     filter.
    ///   - request: The size and the cursor of the page.
    /// - Returns: The page.
    /// - Throws: `SearchQueryError` (`INVALID_QUERY`) for a filter that does
    ///   not parse, and `PageError.invalidCursor` for a cursor of another
    ///   filter.
    func page(filter: String?, request: PageRequest) throws -> Page<SessionSummary> {
        try FoundationModelsMetadataRegistry.SearchQuery.listPage(
            of: items, filter: filter, order: Self.newestFirst, request: request, list: Self.name
        ).map(\.summary)
    }
}

extension SessionsVisibility {
    /// The list of each session of the directory.
    ///
    /// - Returns: The list.
    /// - Throws: The error of the directory.
    func list() async throws -> SessionsList {
        SessionsList(try await eachSession())
    }
}
