// The session search of the `sessions` GraphQL endpoint (D207 (d), (h)): the
// `searchSessions` query, which gives the sessions whose transcripts match a
// query, each with its hits.
//
// The field and the `search sessions` operation of the `sessions` tool share
// one search, `SessionsVisibility.search(_:with:)`: one request builder, one
// searcher check and one visibility rule. A client asks this field through
// the tunnel (D207 (h)); a kit only shows a hit.
//
// The endpoint has no caller session. Thus the `folder` argument is the
// folder of the tab of the client: its sessions come first (D207 (d)), and
// the `folder:.` token of the query names it.
//
// The field has the page standard of Extras for a search (`docs/SHARED-
// SURFACES.md`, "The unified namespace", part 4): `query`, `filter`, `first`
// with the default of `ListPaging` and `after`, and a page with `items`,
// `nextCursor`, `unknownKeys` and `total`. The page also has `rows`: the
// shared `SearchRow` of each item, in the order of the items. The root
// `search` of `sah` reads them, so `sessions` is a section of the unified
// search. The page also has `rowHits`: the hits of each row, in the order of
// the rows, in the hit types of the unified search. So a row of a session in
// the root `search` has the entry of each hit, and a client scrolls to it.

import Foundation
import FoundationModelsExtras
import GraphQL
import Graphiti
import ULID

// MARK: - Arguments and the types

/// The arguments of `Query.searchSessions`.
struct SessionsGraphSearchArguments: Codable, Sendable {
    /// The text of the query, in the one query syntax of the metadata
    /// registry.
    let query: String

    /// The text of the filter, or `nil` for no filter.
    let filter: String?

    /// The folder of the tab of the client, or `nil` for none.
    let folder: String?

    /// The one session whose hits the search gives, or `nil`.
    let session: ToolkitID?

    /// True to also search the sessions in the Trash, or `nil` for false.
    let trashed: Bool?

    /// The most sessions of the page, or `nil` for the default.
    let first: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    let after: String?

    /// The arguments of the shared search.
    ///
    /// - Returns: The arguments.
    /// - Throws: `PageError.pageSizeBelowOne` (`INVALID_PAGE_SIZE`) for a
    ///   `first` below 1, as each list of the page standard; ``SessionsRefusal``
    ///   for a folder that is not absolute, or for a session that is not a
    ///   session id.
    func searchArguments() throws -> SessionSearchArguments {
        // The cursor of a search is the text of the host, not a cursor of the
        // page standard, so only the size goes through the page request.
        let size = try PageRequest(size: first, cursor: nil).size
        return SessionSearchArguments(
            text: query, filter: filter, includeTrashed: trashed ?? false, limit: size,
            callerFolder: try SessionsToolInput.folder(folder, parameter: SessionsToolText.folderParameter),
            session: try SessionsToolInput.sessionID(session?.text, parameter: "session"),
            cursor: after)
    }
}

/// The `SessionSearchHitKind` enum: the kind of the matched chunk of a hit.
enum SessionsGraphSearchHitKind: String, Codable, CaseIterable, Sendable {
    /// A prompt of the user.
    case user = "USER"

    /// The messages of the agent in a turn.
    case agent = "AGENT"

    /// A message from another session.
    case message = "MESSAGE"

    /// A tool call.
    case tool = "TOOL"

    /// A plan.
    case plan = "PLAN"

    /// The thoughts of the agent in a turn.
    case thought = "THOUGHT"

    /// The session item: the name, the tags, the folder, the agent and the
    /// recap.
    case session = "SESSION"

    /// Makes the enum value of a kind of the searcher.
    ///
    /// - Parameter kind: The kind of the searcher.
    init(_ kind: SessionSearchHit.Kind) {
        switch kind {
        case .user: self = .user
        case .agent: self = .agent
        case .message: self = .message
        case .tool: self = .tool
        case .plan: self = .plan
        case .thought: self = .thought
        case .session: self = .session
        }
    }
}

/// The `TextRange` type: the character offsets of matched words in a
/// snippet.
struct SessionsGraphTextRange: Sendable {
    /// The offset of the first character.
    let start: Int

    /// The offset after the last character.
    let end: Int

    /// Makes the object of a range of the searcher.
    ///
    /// - Parameter range: The range.
    init(_ range: Range<Int>) {
        start = range.lowerBound
        end = range.upperBound
    }
}

/// The `SessionSearchHit` type: one hit in the transcript of a session.
struct SessionsGraphSearchHit: Sendable {
    /// The wire id of the entry that holds the snippet, or `nil` for none.
    let entryId: String?

    /// The kind of the matched chunk.
    let kind: SessionsGraphSearchHitKind

    /// The author of the chunk, or `nil`.
    let author: String?

    /// The date of the chunk, or `nil`.
    let at: DateTime?

    /// The text around the matched words.
    let snippet: String

    /// The ranges of the matched words in ``snippet``.
    let ranges: [SessionsGraphTextRange]

    /// The matched words.
    let terms: [String]

    /// The number of the message that holds the snippet, or `nil`.
    let messageNumber: Int?

    /// The metadata keys that the hit matched, in sorted order.
    let matchedKeys: [String]

    /// Makes the object of a hit of the searcher.
    ///
    /// - Parameter hit: The hit.
    init(_ hit: SessionSearchHit) {
        entryId = hit.entryID
        kind = SessionsGraphSearchHitKind(hit.kind)
        author = hit.author
        at = hit.date.map(DateTime.init)
        snippet = hit.snippet
        ranges = hit.ranges.map(SessionsGraphTextRange.init)
        terms = hit.terms
        messageNumber = hit.messageNumber
        matchedKeys = hit.matchedKeys
    }
}

/// The `SessionSearchResult` type: one session that matches a search, with
/// its hits.
struct SessionsGraphSearchResult: Sendable {
    /// The session, with its facts from the directory.
    let session: SessionsGraphSession

    /// The number of hits of the session.
    let hitCount: Int

    /// The hits of the session, the best hit first.
    let hits: [SessionsGraphSearchHit]

    /// Makes the object of one visible result.
    ///
    /// - Parameter match: The result and the facts of its session.
    init(_ match: SessionSearchMatch) {
        session = SessionsGraphSession(match.summary)
        hitCount = match.result.hitCount
        hits = match.result.hits.map(SessionsGraphSearchHit.init)
    }
}

/// The `ExternalSessionSearchResult` type: one session of another agent
/// whose index fields match a search.
struct SessionsGraphExternalSearchResult: Sendable {
    /// The session, as the index of the host gives it.
    let session: SessionsGraphExternalSession

    /// The index field of the best match, or `nil`.
    let field: String?

    /// Makes the object of one external result of the searcher.
    ///
    /// - Parameter result: The result, with its session.
    init(_ result: ExternalSessionQueryResult) {
        session = SessionsGraphExternalSession(result.session)
        field = result.field
    }
}

/// The `SessionSearchConnection` type: one page of the sessions that match a
/// search, with the four fields of the page standard, the rows of the unified
/// search, and two fields of its own.
struct SessionsGraphSearchConnection: Sendable {
    /// The sessions that match and that the viewer can see.
    let items: [SessionsGraphSearchResult]

    /// The cursor of the next page, or `nil` when this page is the last.
    let nextCursor: String?

    /// The paths of the folders of ``items`` that the server cannot read
    /// now.
    let unavailableFolders: [String]

    /// The sessions of other agents whose index fields match, the best one
    /// first.
    let externalSessions: [SessionsGraphExternalSearchResult]

    /// The metadata keys of the query that no item has which the viewer can
    /// see.
    let unknownKeys: [String]

    /// The count of the sessions of this server that match, or `nil` when the
    /// host does not count them.
    let total: Int?

    /// The row of each item of ``items``, in the order of the items, in the
    /// form of the unified search (``row(of:)``).
    let rows: [SearchRow]

    /// The hits of each row of ``rows``, in the order of the rows, in the
    /// form of the unified search (``rowHits(of:)``).
    let rowHits: [UnifiedSearchRowHits]

    /// Makes the page of one search.
    ///
    /// A folder of a session that the viewer cannot see is not in
    /// ``unavailableFolders``, so the page does not tell that the session
    /// exists.
    ///
    /// - Parameter outcome: The page of the searcher and its visible results.
    init(_ outcome: SessionSearchOutcome) {
        // By the bytes: a hidden folder whose path Swift calls equal to a visible one must stay hidden.
        let visibleFolders = Set(outcome.matches.map { Array(Self.path(of: $0.summary.workingDirectory).utf8) })
        items = outcome.matches.map(SessionsGraphSearchResult.init)
        nextCursor = outcome.page.nextCursor
        unavailableFolders = outcome.page.unavailableFolders.map(Self.path(of:))
            .filter { folder in visibleFolders.contains(Array(folder.utf8)) }
        externalSessions = outcome.externalMatches.map(SessionsGraphExternalSearchResult.init)
        unknownKeys = outcome.page.unknownKeys
        total = outcome.page.total
        rows = outcome.matches.map(Self.row(of:))
        rowHits = outcome.matches.map(Self.rowHits(of:))
    }

    /// The hits of the row of one session in the unified search: the count
    /// of the hits of the session, and each hit of the page, the best one
    /// first, with the values of the same fields of `SessionSearchHit`.
    ///
    /// - Parameter match: The result and the facts of its session.
    /// - Returns: The hits of the row.
    private static func rowHits(of match: SessionSearchMatch) -> UnifiedSearchRowHits {
        UnifiedSearchRowHits(
            hitCount: match.result.hitCount,
            hits: match.result.hits.map { hit in
                UnifiedSearchHit(
                    entryId: hit.entryID, kind: SessionsGraphSearchHitKind(hit.kind).rawValue, author: hit.author,
                    at: hit.date.map { date in DateTime(date).rfc3339 }, snippet: hit.snippet,
                    ranges: hit.ranges.map { range in
                        UnifiedSearchHitRange(start: range.lowerBound, end: range.upperBound)
                    },
                    terms: hit.terms)
            })
    }

    /// The row of one session in the unified search. Each value comes from
    /// the search: the id of the session, the noun `session`, the name of the
    /// session (its title, or its slug when it has no title), the snippet of
    /// its best hit, and the matched keys of its hits, sorted.
    ///
    /// - Parameter match: The result and the facts of its session.
    /// - Returns: The row.
    private static func row(of match: SessionSearchMatch) -> SearchRow {
        SearchRow(
            id: ToolkitID(match.summary.id.ulidString), noun: SessionNames.session.singular,
            title: SessionsToolText.name(of: match.summary), snippet: match.result.hits.first?.snippet,
            matchedKeys: Set(match.result.hits.flatMap(\.matchedKeys)).sorted())
    }

    /// The path of a folder, in one form for each spelling of the folder.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The standardized path.
    private static func path(of folder: URL) -> String {
        folder.standardizedFileURL.path
    }
}

// MARK: - Resolver

extension SessionsGraphResolver {
    /// Resolves `Query.searchSessions`: the sessions whose transcripts match
    /// the query and that the viewer can see, each with its hits.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the visibility and
    ///     the searcher.
    ///   - arguments: The query, the filter, the folder of the tab, the
    ///     session, the trashed flag and the page.
    /// - Returns: The page.
    /// - Throws: `PageError.pageSizeBelowOne` for a `first` below 1;
    ///   ``SessionsRefusal`` with the code `MISSING_SEARCHER` when the endpoint
    ///   has no searcher, each other refusal of the search, and an error of the
    ///   directory.
    func searchSessions(
        context: SessionsGraphContext, arguments: SessionsGraphSearchArguments
    ) async throws -> SessionsGraphSearchConnection {
        let outcome = try await context.sessions.search(try arguments.searchArguments(), with: context.searcher)
        return SessionsGraphSearchConnection(outcome)
    }
}

// MARK: - Schema

extension SessionsGraphAPI {
    /// The `Query.searchSessions` field.
    ///
    /// - Returns: The field.
    static func searchSessionsField() -> SchemaField {
        Field("searchSessions", at: SessionsGraphResolver.searchSessions) {
            Argument("query", at: \.query)
                .description(
                    "The search text: words, \"a phrase\" and -word, and the tokens @<session>, #<tag>, agent:<id>, "
                        + "folder:<path> (folder:. is the folder argument), from:<kind>, after:YYYY-MM-DD, "
                        + "before:YYYY-MM-DD and is:trashed (only the sessions in the Trash).")
            Argument(PageList.filterArgument, at: \.filter).description(SessionsToolText.searchFilter)
            Argument("folder", at: \.folder)
                .description(
                    "The absolute path of the folder of your tab. Each of its sessions comes before the sessions of "
                        + "the other folders, over all the pages, and folder:. names it. A cursor is only for the "
                        + "folder of its first page. ~ expands.")
            Argument("session", at: \.session)
                .description("One session id. The field then gives each hit of that session, up to first.")
            Argument("trashed", at: \.trashed)
                .defaultValue(false)
                .description(SessionsToolText.searchTrashed)
            Argument(GraphQLPage.firstArgument, at: \.first)
                .defaultValue(ListPaging.defaultSize)
                .description(
                    "The most sessions to give, or with session the most hits. The default is "
                        + "\(ListPaging.defaultSize). \(PageError.pageSizeBelowOne.code) below 1.")
            Argument(GraphQLPage.afterArgument, at: \.after).description(ListPaging.afterText)
        }
        .description(
            "The sessions on this server whose transcripts match the query by their words or by their meaning, "
                + "each with its hits. The sessions of the folder argument come first. The search "
                + "covers only the sessions that this server records, and not the Trash unless the query or the "
                + "filter names trashed. MISSING_SEARCHER when this server cannot search. INVALID_QUERY for a "
                + "query or a filter that does not parse. INVALID_CURSOR for a wrong after. SEARCH_FAILED when the "
                + "search fails.")
    }

    /// The `SessionSearchHitKind` enum.
    ///
    /// - Returns: The enum.
    static func searchHitKindEnum() -> SchemaType {
        Enum(SessionsGraphSearchHitKind.self, as: "SessionSearchHitKind") {
            Value(.user).description("A prompt of the user.")
            Value(.agent).description("The messages of the agent in a turn.")
            Value(.message).description("A message from another session.")
            Value(.tool).description("A tool call: its title, its content and its output.")
            Value(.plan).description("A plan: the text of its items.")
            Value(.thought).description("The thoughts of the agent in a turn.")
            Value(.session).description(
                "The session item: the name, the slug, the tags, the folder, the agent, the recap and the last "
                    + "summary.")
        }
        .description("The kind of the matched chunk of a hit.")
    }

    /// The `TextRange` type.
    ///
    /// - Returns: The type.
    static func textRangeType() -> SchemaType {
        Type(SessionsGraphTextRange.self, as: "TextRange") {
            Field("start", at: \.start).description("The character offset of the first matched character.")
            Field("end", at: \.end).description("The character offset after the last matched character.")
        }
        .description("The character offsets of matched words in a snippet.")
    }

    /// The `SessionSearchHit` type.
    ///
    /// - Returns: The type.
    static func searchHitType() -> SchemaType {
        Type(SessionsGraphSearchHit.self, as: "SessionSearchHit") {
            Field("entryId", at: \.entryId)
                .description(
                    """
                    The entry id of the message that holds it, the same text as entryId of the message, or null. \
                    Null is no entry id: the hit is in the facts of the session and in no message, or the message \
                    has no entry id. Then use messageNumber as the offset of messages when it is not null.
                    """)
            Field("kind", at: \.kind).description("The kind of the matched chunk.")
            Field("author", at: \.author).description("The author of the chunk, or null.")
            Field("at", at: \.at).description("The time of the chunk, or null.")
            Field("snippet", at: \.snippet).description("The text around the matched words.")
            Field("ranges", at: \.ranges)
                .description("The matched words in the snippet. Empty for a match by meaning only.")
            Field("terms", at: \.terms)
                .description("The matched words, for the marks of the transcript. Empty for a match by meaning only.")
            Field("messageNumber", at: \.messageNumber)
                .description(
                    """
                    The number of the message that holds it, for the offset of messages, or null. The number can \
                    change later, so also give entryId as the entry of messages. For a hit in a thought, also give \
                    thoughts true to messages.
                    """)
            Field("matchedKeys", at: \.matchedKeys)
                .description(
                    "The metadata keys that the hit matched, for example title or tag, in sorted order. Empty when "
                        + "the hit matched no key.")
        }
        .description("One hit in the transcript of a session.")
    }

    /// The `SessionSearchResult` type.
    ///
    /// - Returns: The type.
    static func searchResultType() -> SchemaType {
        Type(SessionsGraphSearchResult.self, as: "SessionSearchResult") {
            Field("session", at: \.session)
                .description(
                    "The session, with its facts from this server now: the name, the folder, the state and the recap.")
            Field("hitCount", at: \.hitCount).description("The number of hits. It can be more than the hits given.")
            Field("hits", at: \.hits).description("The hits of the session, the best hit first.")
        }
        .description("One session that matches a search, with its hits.")
    }

    /// The `ExternalSessionSearchResult` type.
    ///
    /// - Returns: The type.
    static func externalSearchResultType() -> SchemaType {
        Type(SessionsGraphExternalSearchResult.self, as: "ExternalSessionSearchResult") {
            Field("session", at: \.session).description("The session of the other agent, as the index gives it.")
            Field("field", at: \.field)
                .description(
                    "The index field of the best match: title, firstPrompt, lastPrompt, cwd or gitBranch. Null for "
                        + "a match by meaning only.")
        }
        .description(
            "One session of another agent, such as Claude Code or Codex, whose index fields match a search. The "
                + "search matches only the title, the prompts, the folder and the branch, not the text of the turns. "
                + "Read the session with externalSessionUpdates.")
    }

    /// The `SessionSearchConnection` type.
    ///
    /// - Returns: The type.
    static func searchConnectionType() -> SchemaType {
        Type(SessionsGraphSearchConnection.self, as: "SessionSearchConnection") {
            Field(GraphQLPage.itemsField, at: \.items)
                .description(
                    "The sessions that match: first each session of the folder argument, over all the pages, then the "
                        + "others, the best one of each group first.")
            Field(GraphQLPage.nextCursorField, at: \.nextCursor).description(GraphQLPage.nextCursorText)
            Field("unavailableFolders", at: \.unavailableFolders)
                .description("The paths of the folders of the results that this server cannot read now.")
            Field("externalSessions", at: \.externalSessions)
                .description(
                    "The sessions of other agents whose title, prompts, folder or branch match: first each session "
                        + "of the folder argument, over all the pages, then the others, the best one of each group "
                        + "first. A query with a @<session>, #<tag>, agent: or folder: token, or with the session argument, "
                        + "gives none.")
            Field(GraphQLPage.unknownKeysField, at: \.unknownKeys)
                .description(
                    "The keys of the query and of the filter, as in key:value, that no session has which you can "
                        + "see. archived is such a key: the Trash is trashed. A term "
                        + "key:value with such a key matches no session, and not:key matches each session. "
                        + "To search for the text, write the term in quotes.")
            Field(GraphQLPage.totalField, at: \.total)
                .description(
                    "The count of the sessions of this server that match, or null when the host does not count "
                        + "them. It counts sessions, not the matches of the search.")
            Field(GraphQLPage.rowsField, at: \.rows).description(GraphQLPage.rowsText)
            Field(UnifiedSearchHits.pageField.name, at: \.rowHits).description(UnifiedSearchHits.pageField.text)
        }
        .description("One page of the sessions that match a search.")
    }
}
