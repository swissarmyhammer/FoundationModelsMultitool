// `SessionQuerySearcher` — the search of the session transcripts with the one
// query of the metadata registry (^3szpszn).
//
// The registry has the one query syntax and the one search, for each noun
// (`QUERY.md` of FoundationModelsMetadataRegistry). This port gives the parsed
// query and the parsed filter to the host, and this package applies no filter
// of its own. It is the one port of the session search: the host gives the
// chunks, the index and the order, and this package gives no order of its own.
//
// The searcher also finds the sessions of other agents, such as Claude Code
// or Codex, in the index of the host (D212, design section 5.2). It matches
// only the index fields of these sessions, not the text of their turns, and
// it gives them in ``SessionQueryPage/externalSessions``, apart from the
// sessions of this server, because they have no ULID.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import ULID

/// Searches the session transcripts with the query of the metadata registry.
///
/// A host gives one to ``SessionsTool/init(directory:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)``
/// and to ``SessionsGraph/endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)``.
/// The `search sessions` operation and the `searchSessions` field call
/// ``search(_:)``. With no searcher, the operation gives a corrective that names
/// the UI command Search (⌘F).
///
/// The searcher gives ``SessionQueryRequest/query`` and
/// ``SessionQueryRequest/filter`` to its `MetadataSearcher` as they are: the
/// query as the query, and the filter as the `filter` of the search. It obeys
/// these rules:
///
/// - The order of each list is the order of the registry. The searcher adds no
///   order of its own, also not for a query with no ranking text.
/// - The registry hides a session in the Trash (`not:trashed`), unless the
///   query or the filter names the key `trashed` (`SearchMetadata.Key.trashed`).
///   So `is:trashed` gives only the sessions in the Trash.
/// - ``SessionQueryRequest/limit`` is the maximum of each of the two lists of the
///   page. With ``SessionQueryRequest/session`` it is the maximum of the hits.
/// - ``SessionQueryRequest/includesExternalSessions`` alone decides if the page
///   has sessions of other agents, on the first page and on a page that a cursor
///   names.
/// - ``SessionQueryRequest/visible`` filters only the sessions of this server. It
///   applies before the limit, the cursor and
///   ``SessionQueryPage/unknownKeys``.
/// - With a ``SessionQueryRequest/preferredFolder``, each of the two lists is two
///   groups: first the sessions of that folder, then the others. The order in a
///   group is the order of the registry. A session is in one group only, and it
///   never comes two times, also not on two pages. The groups are over all the
///   pages: no session of the second group comes before the last session of the
///   first group. So a searcher does not sort each page, and one page can have the
///   end of the first group and the start of the second group. With no preferred
///   folder, a list is one group.
/// - One cursor has the place in the two lists: the group and the place in the
///   group. On a later page, a list that is at its end is empty.
/// - A cursor of a different query, of a different filter or of a different
///   preferred folder gives ``SessionSearchError/invalidCursor(_:)``.
/// - The same request gives the same page while the index does not change.
/// - ``SessionQueryRequest/canSeeTarget`` goes to each search and each test of
///   the registry (`canSeeTarget:`). It is the one protection of a session that
///   the caller cannot see: a reference to it is not there for any term, with its
///   id or its moniker.
/// - The references of a hit come from `SearchHit.metadata`, which has no hidden
///   reference. The searcher never shows a reference from `SearchHit.item` or
///   from its block.
/// - A cross reference of an item to a session has the id of that session in
///   upper case. A moniker adds nothing, because the query has ids in the place
///   of the names of sessions.
public protocol SessionQuerySearcher: Sendable {
    /// One page of the sessions that match a query.
    ///
    /// - Parameter request: The query, the sessions that the caller can see, and
    ///   the page.
    /// - Returns: The page of sessions, each one with its hits.
    /// - Throws: ``SessionSearchError/invalidCursor(_:)`` for a cursor that the
    ///   searcher cannot use, which the endpoint gives as `INVALID_CURSOR`. This
    ///   includes a text that `SearchCursor(_:)` does not read, a cursor of a
    ///   different query and a cursor of an earlier version of the registry,
    ///   which gives `SearchCursorMismatch`. Each other error is `SEARCH_FAILED`.
    func search(_ request: SessionQueryRequest) async throws -> SessionQueryPage
}

/// One search of the session transcripts, with the query of the metadata
/// registry.
public struct SessionQueryRequest: Sendable, Equatable, Codable {
    /// The query, with each value that depends on the caller resolved.
    ///
    /// The value of each `folder` term is an absolute path, and the name of each
    /// `@` term is a full session id in upper case. The `folder` argument and
    /// the `trashed` argument of `search sessions` are terms of the query.
    public var query: SearchQuery

    /// The filter, with each value that depends on the caller resolved as in
    /// ``query``, or `nil` for no filter.
    ///
    /// The filter only tests: a session that does not pass it is not in the
    /// page, and its plain words do not rank. The searcher gives it to the
    /// `filter` of the search of the registry, apart from ``query``.
    public var filter: SearchQuery?

    /// The sessions of this server that the caller can see. `nil` is each
    /// session, and an empty set is no session.
    ///
    /// This is the access rule. No term of ``query`` can make it wider, so the
    /// searcher applies it apart from the query. It does not filter the sessions
    /// of other agents. Each caller sees each session, so the `sessions` tool
    /// and endpoint of this package give `nil`.
    public var visible: Set<ULID>?

    /// Whether the caller can see the target of a cross reference, for the
    /// `canSeeTarget:` argument of the search of the registry. `nil` when the
    /// caller can see each session.
    ///
    /// The searcher gives it to each search and each test of the registry. The
    /// registry then removes each reference to a session out of ``visible``
    /// before it tests an item, so a term with the id or the moniker of a hidden
    /// session matches as one of a session that does not exist. A reference to
    /// an item of another noun stays.
    public var canSeeTarget: TargetVisibility? {
        guard let visible else {
            return nil
        }
        let ids = Set(visible.map(\.ulidString))
        return { reference in
            reference.noun != SessionQueryRequest.sessionNoun || ids.contains(reference.id.uppercased())
        }
    }

    /// The noun of a cross reference to a session.
    public static let sessionNoun = "session"

    /// The folder of the tab or of the caller session, or `nil` for none. Its
    /// sessions are the first group of each list, before the sessions of each
    /// other folder, D207 (d).
    ///
    /// It only orders, and it removes no session. A `folder` term of ``query``
    /// is the filter, and a request can have the two.
    public var preferredFolder: URL?

    /// The one session whose hits the search gives, for Find Next Hit. `nil`
    /// searches each session of ``visible``.
    public var session: ULID?

    /// The most sessions that each list of the page gives. With ``session``, the
    /// most hits.
    public var limit: Int

    /// The cursor of the page, as the last page gave it in
    /// ``SessionQueryPage/nextCursor``. `nil` is the first page.
    public var cursor: String?

    /// True when the page also gives the sessions of other agents that match
    /// (``SessionQueryPage/externalSessions``), and false when it gives none.
    ///
    /// It is true when the query and the filter can match a session of another
    /// agent. This means: the query and the filter have no `@` term and no term
    /// with the key `tags`, `agent` or `folder`, in any position, and ``session``
    /// is `nil`. A
    /// ``preferredFolder`` does not change it. A session of another agent has none of these facts
    /// as a session of this server has them.
    ///
    /// Each key that the metadata of a session gets later needs a decision: can
    /// a term with it match a session of another agent?
    public var includesExternalSessions: Bool

    /// Makes a request.
    ///
    /// - Parameters:
    ///   - query: The query, with each value that depends on the caller resolved.
    ///   - visible: The sessions that the caller can see, or `nil` for each
    ///     session.
    ///   - preferredFolder: The folder whose sessions come first, or `nil`.
    ///   - session: The one session whose hits the search gives, or `nil`.
    ///   - limit: The most sessions of each list of the page.
    ///   - cursor: The cursor of the page, or `nil` for the first page.
    ///   - includesExternalSessions: True when the page also gives the sessions
    ///     of other agents.
    ///   - filter: The filter, or `nil` for no filter. The default is `nil`.
    public init(
        query: SearchQuery,
        visible: Set<ULID>?,
        preferredFolder: URL?,
        session: ULID?,
        limit: Int,
        cursor: String?,
        includesExternalSessions: Bool,
        filter: SearchQuery? = nil
    ) {
        self.query = query
        self.filter = filter
        self.visible = visible
        self.preferredFolder = preferredFolder
        self.session = session
        self.limit = limit
        self.cursor = cursor
        self.includesExternalSessions = includesExternalSessions
    }
}

/// One page of the sessions that match a ``SessionQueryRequest``.
///
/// The order of each list is the order of the search. A result has no score, and
/// a client must not make one (`QUERY.md`, "Short metadata and long text").
public struct SessionQueryPage: Sendable, Equatable, Codable {
    /// The sessions that match: first the sessions of the preferred folder, then
    /// the others. This package gives them in this order, and it only removes the
    /// sessions that the caller cannot see.
    public var sessions: [SessionQueryResult]

    /// The sessions of other agents whose index fields match (D212, design section
    /// 5.2): first the sessions of the preferred folder, then the others, the best
    /// one of each group first. This package gives them in this order.
    public var externalSessions: [ExternalSessionQueryResult]

    /// The cursor of the next page, or `nil` when ``sessions`` and
    /// ``externalSessions`` have no more.
    public var nextCursor: String?

    /// The folders of matched sessions that the server cannot read now
    /// (D207 (b) (7)).
    public var unavailableFolders: [URL]

    /// The metadata keys that the query names and that no item has which the
    /// caller can see. A `key:value` term with such a key matches nothing, so the
    /// caller can tell why a page is empty. `not:<key>` matches each item.
    ///
    /// The answer of this package has only the keys that the caller wrote. The
    /// keys that an argument added to the query are not in it.
    public var unknownKeys: [String]

    /// The count of the sessions of this server that match the query, or `nil`
    /// when the searcher does not count them. It counts the matching sessions,
    /// not the matches of the registry: a session with many matched items
    /// counts one time. It is a count, not a score.
    public var total: Int?

    /// Makes a page.
    ///
    /// - Parameters:
    ///   - sessions: The sessions that match.
    ///   - externalSessions: The sessions of other agents that match.
    ///   - nextCursor: The cursor of the next page, or `nil`.
    ///   - unavailableFolders: The folders that the server cannot read now.
    ///   - unknownKeys: The keys of the query that no visible item has.
    ///   - total: The count of the sessions of this server that match, or `nil`
    ///     when the searcher does not count them. The default is `nil`.
    public init(
        sessions: [SessionQueryResult],
        externalSessions: [ExternalSessionQueryResult],
        nextCursor: String?,
        unavailableFolders: [URL],
        unknownKeys: [String],
        total: Int? = nil
    ) {
        self.sessions = sessions
        self.externalSessions = externalSessions
        self.nextCursor = nextCursor
        self.unavailableFolders = unavailableFolders
        self.unknownKeys = unknownKeys
        self.total = total
    }
}

/// One session that matches a ``SessionQueryRequest``, with its hits.
public struct SessionQueryResult: Sendable, Equatable, Codable {
    /// The id of the session.
    public var session: ULID

    /// The number of hits of the session. It can be larger than the number of
    /// ``hits``.
    public var hitCount: Int

    /// The hits of the session, the best hit first.
    public var hits: [SessionSearchHit]

    /// Makes a result.
    ///
    /// - Parameters:
    ///   - session: The id of the session.
    ///   - hitCount: The number of hits of the session.
    ///   - hits: The hits of the session, the best hit first.
    public init(session: ULID, hitCount: Int, hits: [SessionSearchHit]) {
        self.session = session
        self.hitCount = hitCount
        self.hits = hits
    }
}

/// One session of another agent whose index fields match a
/// ``SessionQueryRequest`` (D212, design section 5.2).
///
/// The searcher matches only the index fields of the session: the title, the
/// first prompt, the last prompt, the folder and the branch. It does not
/// search the text of the turns. To read the session, a client uses
/// `read external session` or `externalSessionUpdates`.
public struct ExternalSessionQueryResult: Sendable, Equatable, Codable {
    /// The session, as the index of the host gives it.
    public var session: ExternalSessionSummary

    /// The index field of the title.
    public static let titleField = "title"

    /// The index field of the first prompt.
    public static let firstPromptField = "firstPrompt"

    /// The index field of the last prompt.
    public static let lastPromptField = "lastPrompt"

    /// The index field of the folder.
    public static let folderField = "cwd"

    /// The index field of the git branch.
    public static let branchField = "gitBranch"

    /// The index field of the best match: ``titleField``,
    /// ``firstPromptField``, ``lastPromptField``, ``folderField`` or
    /// ``branchField``. `nil` for a match by meaning only.
    public var field: String?

    /// Makes a result.
    ///
    /// - Parameters:
    ///   - session: The session, as the index gives it.
    ///   - field: The index field of the best match, or `nil`.
    public init(session: ExternalSessionSummary, field: String?) {
        self.session = session
        self.field = field
    }
}
