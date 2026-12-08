// `SessionTranscriptSearcher` — the full-text and semantic search of the
// session transcripts, which the host gives (D207 (b), (c), (g)).
//
// This package does not link FoundationModelsACP or the index of the
// transcripts. The chunks, the index and the `MetadataSearcher` of the
// transcripts are in FoundationModelsACPAgent. Thus the host gives the search
// through this protocol, and the `search sessions` operation of the
// `sessions` tool and the `searchSessions` field of the `sessions` endpoint
// call it. This package parses the query (``SessionSearchQuery``), so that
// the tool and the endpoint have one rule.
//
// A searcher that also conforms to ``SessionQuerySearcher`` gets the one query
// of the metadata registry, and the search never calls the port of this file.
//
// The searcher also finds the sessions of other agents, such as Claude Code
// or Codex, in the index of the host (D212, design section 5.2). It matches
// only the index fields of these sessions, not the text of their turns, and
// it gives them in ``SessionSearchPage/externalSessions``, apart from the
// sessions of this server, because they have no ULID.

import Foundation
import FoundationModelsExtras
import ULID

/// Searches the transcripts of the sessions that this server records.
///
/// A host gives one to ``SessionsTool/init(directory:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)``
/// and to ``SessionsGraph/endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)``. With no searcher, the
/// `search sessions` operation gives a corrective that names the UI command
/// Search (⌘F).
///
/// The searcher gives the intent of the query (``SessionSearchQuery/rankingText``)
/// to its `MetadataSearcher`, and then applies the phrases, the exclusions and
/// the tokens of the query to the matches, in their order (D207 (c), (e)). A
/// query with no ranking text lists the hits that pass the filters, newest
/// first.
///
/// A page has two lists: the sessions of this server
/// (``SessionSearchPage/sessions``) and the sessions of other agents
/// (``SessionSearchPage/externalSessions``). The searcher obeys these rules:
///
/// - ``SessionSearchRequest/limit`` is the maximum of each list.
/// - ``SessionSearchRequest/includesExternalSessions`` alone decides if the
///   page has sessions of other agents, on the first page and on a page that a
///   cursor names.
/// - ``SessionSearchRequest/sessions`` filters only the sessions of this server.
/// - ``SessionSearchPage/nextCursor`` has the place in the two lists. It is
///   `nil` only when the two lists have no more. On a later page, a list that is
///   at its end is empty.
/// - Each list has two groups: first the sessions of the preferred folder,
///   then the others. Each group is in rank order, the best match first. The
///   place of a result in its group is its rank. A result has no score.
/// - A query with no ranking text is the exception: each group is in the
///   order of the date, the newest hit first.
/// - The same request gives the same order. The same request, with the same
///   cursor and the same limit, gives the same page while the index does not
///   change.
public protocol SessionTranscriptSearcher: Sendable {
    /// One page of the sessions that match a query.
    ///
    /// - Parameter request: The query, the session filter of the directory,
    ///   and the page.
    /// - Returns: The page of sessions, each one with its hits.
    /// - Throws: ``SessionSearchError/invalidCursor(_:)`` for a cursor that the
    ///   searcher cannot use, which the endpoint gives as `INVALID_CURSOR`.
    ///   Each other error is `SEARCH_FAILED`.
    func search(_ request: SessionSearchRequest) async throws -> SessionSearchPage
}

/// An error of a ``SessionTranscriptSearcher`` that has its own error code.
public enum SessionSearchError: Error, Sendable, Equatable {
    /// The searcher cannot use the cursor: it cannot read it, the cursor is too
    /// old, or the cursor belongs to a different query.
    case invalidCursor(String)
}

/// One search of the session transcripts.
public struct SessionSearchRequest: Sendable, Equatable, Codable {
    /// The parsed query.
    public var query: SessionSearchQuery

    /// The sessions of this server to search: no other session of this server
    /// can be in the page. The set does not filter the sessions of other agents.
    ///
    /// They are the sessions that the caller can see and that the `@<session>`,
    /// `#tag`, `agent:` and `folder:` tokens of the query keep. For an external
    /// client, the set is there with no token too. The searcher must obey these
    /// rules, because a caller must learn nothing about another session:
    ///
    /// - The set applies before ``limit`` and ``cursor``: a session that is not
    ///   in the set takes no place in a page, and does not make a
    ///   ``SessionSearchPage/nextCursor``.
    /// - An empty set is no session. It is not the absence of a filter.
    /// - `nil` is each session of the server, with no filter. For the first page
    ///   of an external client, a second request can have `nil`, and only the
    ///   external sessions of its page are used.
    public var sessions: Set<ULID>?

    /// True to include the archived sessions (`is:archived`, or the
    /// `archived` argument), D204 (e).
    public var includeArchived: Bool

    /// The folder of the tab or of the caller session. Its sessions come
    /// first in the page, D207 (d).
    public var preferredFolder: URL?

    /// The one session whose hits the search gives, for Find Next Hit. `nil`
    /// searches each session of ``sessions``.
    public var session: ULID?

    /// The most sessions that each list of the page gives. With ``session``, the
    /// most hits.
    public var limit: Int

    /// The cursor of the page, as the last page gave it in
    /// ``SessionSearchPage/nextCursor``. `nil` is the first page.
    public var cursor: String?

    /// True when the page also gives the sessions of other agents that match
    /// (``SessionSearchPage/externalSessions``), and false when it gives none.
    ///
    /// It is true when the query has no `@<session>`, `#tag`, `agent:` or
    /// `folder:` token, the call has no folder filter, and ``session`` is `nil`.
    /// It does not depend on ``sessions``: an external client has a set there
    /// with no token too.
    public var includesExternalSessions: Bool

    /// Makes a request.
    ///
    /// - Parameters:
    ///   - query: The parsed query.
    ///   - sessions: The sessions to search, or `nil` for each session of the
    ///     server.
    ///   - includeArchived: True to include the archived sessions.
    ///   - preferredFolder: The folder whose sessions come first.
    ///   - session: The one session whose hits the search gives, or `nil`.
    ///   - limit: The most sessions of each list of the page.
    ///   - cursor: The cursor of the page, or `nil` for the first page.
    ///   - includesExternalSessions: True when the page also gives the sessions
    ///     of other agents. The default is false.
    public init(
        query: SessionSearchQuery,
        sessions: Set<ULID>?,
        includeArchived: Bool,
        preferredFolder: URL?,
        session: ULID?,
        limit: Int,
        cursor: String?,
        includesExternalSessions: Bool = false
    ) {
        self.query = query
        self.sessions = sessions
        self.includeArchived = includeArchived
        self.preferredFolder = preferredFolder
        self.session = session
        self.limit = limit
        self.cursor = cursor
        self.includesExternalSessions = includesExternalSessions
    }

    /// Decodes a request. A request with no `includesExternalSessions` key, as
    /// an older client writes it, asks for no session of another agent.
    ///
    /// - Parameter decoder: The decoder.
    /// - Throws: Each error of the decoder.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        query = try container.decode(SessionSearchQuery.self, forKey: .query)
        sessions = try container.decodeIfPresent(Set<ULID>.self, forKey: .sessions)
        includeArchived = try container.decode(Bool.self, forKey: .includeArchived)
        preferredFolder = try container.decodeIfPresent(URL.self, forKey: .preferredFolder)
        session = try container.decodeIfPresent(ULID.self, forKey: .session)
        limit = try container.decode(Int.self, forKey: .limit)
        cursor = try container.decodeIfPresent(String.self, forKey: .cursor)
        includesExternalSessions =
            try container.decodeIfPresent(Bool.self, forKey: .includesExternalSessions) ?? false
    }
}

/// One page of the sessions that match a search.
public struct SessionSearchPage: Sendable, Equatable, Codable {
    /// The sessions that match, in the order of the search: first the
    /// sessions of the preferred folder, then the others. Each group is in
    /// rank order, the best match first, and the place of a result in its
    /// group is its rank.
    public var sessions: [SessionSearchResult]

    /// The cursor of the next page, or `nil` when ``sessions`` and
    /// ``externalSessions`` have no more.
    public var nextCursor: String?

    /// The folders of matched sessions that the server cannot read now
    /// (D207 (b) (7)). Their results show the note "Folder not available".
    public var unavailableFolders: [URL]

    /// The sessions of other agents whose index fields match (D212, design
    /// section 5.2): first each session of the preferred folder, over all the
    /// pages, then the others, the best one of each group first. The place of
    /// a result in its group is its rank.
    ///
    /// Only ``SessionSearchRequest/includesExternalSessions`` decides if the
    /// page gives them. The page gives at most ``SessionSearchRequest/limit`` of
    /// them, and a later page continues the list.
    ///
    /// A host that does not read that field yet gives them only on the first
    /// page, and only for a request with no ``SessionSearchRequest/sessions``
    /// and no ``SessionSearchRequest/session``, at most
    /// ``ExternalSessionSearchResult/maximumCount``.
    public var externalSessions: [ExternalSessionSearchResult]

    /// Makes a page.
    ///
    /// - Parameters:
    ///   - sessions: The sessions that match.
    ///   - nextCursor: The cursor of the next page, or `nil`.
    ///   - unavailableFolders: The folders that the server cannot read now.
    ///   - externalSessions: The sessions of other agents that match. The
    ///     default is none.
    public init(
        sessions: [SessionSearchResult],
        nextCursor: String?,
        unavailableFolders: [URL],
        externalSessions: [ExternalSessionSearchResult] = []
    ) {
        self.sessions = sessions
        self.nextCursor = nextCursor
        self.unavailableFolders = unavailableFolders
        self.externalSessions = externalSessions
    }

    /// The keys of the coded page.
    private enum CodingKeys: String, CodingKey {
        case sessions
        case nextCursor
        case unavailableFolders
        case externalSessions
    }

    /// Decodes a page. A page with no `externalSessions` key, as an older
    /// server writes it, has no external session.
    ///
    /// - Parameter decoder: The decoder.
    /// - Throws: Each error of the decoder.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessions = try container.decode([SessionSearchResult].self, forKey: .sessions)
        nextCursor = try container.decodeIfPresent(String.self, forKey: .nextCursor)
        unavailableFolders = try container.decode([URL].self, forKey: .unavailableFolders)
        externalSessions =
            try container.decodeIfPresent([ExternalSessionSearchResult].self, forKey: .externalSessions) ?? []
    }
}

/// One session of another agent whose index fields match a search (D212,
/// design section 5.2).
///
/// The searcher matches only the index fields of the session: the title, the
/// first prompt, the last prompt, the folder and the branch. It does not
/// search the text of the turns. To read the session, a client uses
/// `read external session` or `externalSessionUpdates`.
public struct ExternalSessionSearchResult: Sendable, Equatable, Codable {
    /// The most external sessions that one search gives from a host that does
    /// not read ``SessionSearchRequest/includesExternalSessions`` yet.
    public static let maximumCount = 20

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

    /// The session, as the index of the host gives it.
    public var session: ExternalSessionSummary

    /// The index field of the best match: ``titleField``,
    /// ``firstPromptField``, ``lastPromptField``, ``folderField`` or
    /// ``branchField``. `nil` for a match with only the cosine signal.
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

/// One session that matches a search, with its hits.
public struct SessionSearchResult: Sendable, Equatable, Codable {
    /// The id of the session.
    public var session: ULID

    /// The number of hits of the session. It can be larger than the number
    /// of ``hits``.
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

/// One hit in the transcript of a session: one matched chunk, or the session
/// item of the session.
public struct SessionSearchHit: Sendable, Equatable, Codable {
    /// The kind of a chunk of a transcript (D207 (a)), or the session item.
    public enum Kind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
        /// A prompt of the user.
        case user

        /// The messages of the agent in a turn.
        case agent

        /// A message from another session.
        case message

        /// A tool call: its title, its content, its terminal output and its
        /// patch text.
        case tool

        /// A plan: the text of its items.
        case plan

        /// The thoughts of the agent in a turn (Q64).
        case thought

        /// A match of the session item: the name, the slug, the tags, the
        /// folder, the agent, the recap and the last summary (D207 (c) (2)).
        case session
    }

    /// The entry id of the message that holds the snippet:
    /// `SessionEntry.ID.searchHitID` of FoundationModelsACP, the same text as
    /// ``SessionTranscriptMessage/entryID``. A read that starts at the hit gives
    /// it as `entry`, and it wins over ``messageNumber``.
    ///
    /// `nil` is no entry id: the hit is of the kind ``Kind/session``, which is
    /// in no message, or the message has no entry id, for example a plan with no
    /// plan id. A client then uses ``messageNumber`` as the offset of the read
    /// when the hit has one.
    ///
    /// An empty text is never a valid entry id, so the hit reads it as `nil`, in
    /// ``init(entryID:kind:author:date:snippet:ranges:terms:messageNumber:)`` and
    /// in the decode.
    public var entryID: String?

    /// The kind of the matched chunk.
    public var kind: Kind

    /// The author of the chunk, or `nil` when it has none.
    public var author: String?

    /// The date of the chunk, or `nil` when it has none.
    public var date: Date?

    /// About 200 characters around the part of the chunk with the most query
    /// words.
    public var snippet: String

    /// The matched words, as ranges of character offsets in ``snippet``. Empty
    /// for a match with only the cosine signal.
    public var ranges: [Range<Int>]

    /// The matched words, for the marks of the transcript. Empty for a match
    /// with only the cosine signal.
    public var terms: [String]

    /// The number of the message that holds the snippet, with the rule of
    /// ``SessionTranscriptMessageSource``, so a read can start at the hit. A
    /// read gives a hit in a thought only when it includes the thoughts. `nil`
    /// when the searcher does not know the number, and for the session item.
    public var messageNumber: Int?

    /// Makes a hit.
    ///
    /// - Parameters:
    ///   - entryID: The entry id of the message that holds the snippet, or `nil`
    ///     for none. An empty text is `nil`.
    ///   - kind: The kind of the matched chunk.
    ///   - author: The author of the chunk, or `nil`.
    ///   - date: The date of the chunk, or `nil`.
    ///   - snippet: The text around the matched words.
    ///   - ranges: The ranges of the matched words in `snippet`.
    ///   - terms: The matched words.
    ///   - messageNumber: The number of the message that holds the snippet, or
    ///     `nil`. The default is `nil`.
    public init(
        entryID: String?,
        kind: Kind,
        author: String?,
        date: Date?,
        snippet: String,
        ranges: [Range<Int>],
        terms: [String],
        messageNumber: Int? = nil
    ) {
        self.entryID = Self.validEntryID(entryID)
        self.kind = kind
        self.author = author
        self.date = date
        self.snippet = snippet
        self.ranges = ranges
        self.terms = terms
        self.messageNumber = messageNumber
    }

    /// The coded keys of a hit.
    private enum CodingKeys: String, CodingKey {
        case entryID, kind, author, date, snippet, ranges, terms, messageNumber
    }

    /// Decodes a hit. An empty entry id is `nil`, as in the initializer.
    ///
    /// - Parameter decoder: The decoder.
    /// - Throws: Each error of the decoder.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            entryID: try container.decodeIfPresent(String.self, forKey: .entryID),
            kind: try container.decode(Kind.self, forKey: .kind),
            author: try container.decodeIfPresent(String.self, forKey: .author),
            date: try container.decodeIfPresent(Date.self, forKey: .date),
            snippet: try container.decode(String.self, forKey: .snippet),
            ranges: try container.decode([Range<Int>].self, forKey: .ranges),
            terms: try container.decode([String].self, forKey: .terms),
            messageNumber: try container.decodeIfPresent(Int.self, forKey: .messageNumber))
    }

    /// An entry id, or `nil` for no id and for an empty text, which is never a
    /// valid entry id.
    ///
    /// - Parameter entryID: The entry id as a host gives it.
    /// - Returns: The entry id, or `nil`.
    private static func validEntryID(_ entryID: String?) -> String? {
        entryID?.isEmpty == false ? entryID : nil
    }
}
