// The `search sessions` operation of the `sessions` tool (D207 (g), D100: the
// agent can do what the UI can do).
//
// The operation searches the transcripts of the sessions that this server
// records, and answers plain text: for each session one line with its short
// id, its name, its folder, the date and the number of hits, then at most
// three snippets, then one line for each session of another agent whose
// index fields match, and at the end the limit of the search. It never gives a
// full transcript: the model reads more with `export session` and the file
// tools. The host gives the search through a ``SessionTranscriptSearcher``.
// With no searcher, the operation gives a corrective that names the UI
// command Search (⌘F).
//
// Each error is a corrective text, never a thrown model error.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import ULID

/// One session of the page of a search, with its facts from the directory.
struct SessionSearchMatch: Sendable {
    /// The result of the searcher.
    let result: SessionSearchResult

    /// The facts of the session, as the directory gives them now.
    let summary: SessionSummary
}

/// One external result of a search, with its session as the viewer of the
/// search can see it.
struct ExternalSessionSearchMatch: Sendable {
    /// The result of the searcher.
    let result: ExternalSessionSearchResult

    /// The session of ``result``.
    let session: SessionsVisibleExternalSession
}

/// One page of a session search, as the viewer of the search sees it: the
/// `search sessions` operation and the `searchSessions` field of the
/// `sessions` endpoint both read it.
struct SessionSearchOutcome: Sendable {
    /// The page of the searcher.
    let page: SessionSearchPage

    /// The results of ``page`` whose sessions the viewer can see, each with
    /// its facts from the directory, in the order of the page.
    let matches: [SessionSearchMatch]

    /// The external results of ``page``, in its order.
    let externalMatches: [ExternalSessionSearchMatch]
}

/// Searches the transcripts of the sessions of this server
/// (`search sessions`).
@Generable
@Operation(
    verb: "search", noun: "sessions",
    description: """
        Search the transcripts of the sessions on this server by their words or by their meaning. Gives for each \
        session its @<short id>, the date, the number of hits, its folder and its name, and at most three snippets. \
        To read more, use read session with the entry id of a snippet. Then gives the sessions of other agents, such \
        as Claude Code or Codex, whose title, prompts, folder or branch match.
        """,
    isReadOnly: true)
struct SearchSessions {
    /// The text of the query.
    @Guide(
        description: """
            The search text: words, "a phrase" and -word, and the tokens @<session>, #<tag>, agent:<id>, \
            folder:<path> (folder:. is your folder), from:user, from:agent, from:message, from:tool, from:plan, \
            from:thought, after:YYYY-MM-DD, before:YYYY-MM-DD and is:archived.
            """)
    var query: String

    /// The folder of the sessions.
    @Guide(description: SessionsToolText.foundFolder)
    var folder: String?

    /// True to include the archived sessions.
    @Guide(description: "Optional. True to also search the archived sessions. The default is false.")
    @OperationParam(aliases: ["includeArchived"])
    var archived: Bool?

    /// The most sessions to give.
    @Guide(
        description: """
            Optional. The most sessions of this server to give. 0 or less gives 1. The default is \
            \(SessionsToolInput.defaultPageSize). The sessions of other agents do not count. When the sessions do not \
            all fit in your context, the answer has the first ones that fit, and the next call for the rest.
            """)
    @OperationParam(aliases: ["first"])
    var limit: Int?

    /// The cursor of the page.
    @Guide(
        description: """
            Optional. The cursor that the answer before gives when more sessions match. Give the same query with it. \
            With no cursor, the search starts at the best session.
            """)
    var cursor: String?
}

extension SearchSessions {
    /// Searches the sessions that the caller can see.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: One line for each session with at most three snippets,
    ///   and the limit of the search; or the line that no session matches.
    ///   A corrective for a server with no searcher, a query with no term or
    ///   a wrong token, a reference that names no session or more than one
    ///   session, a relative folder, and a search that fails.
    func execute(in context: SessionsToolContext) async throws -> String {
        do {
            let arguments = SessionSearchArguments(
                text: query, folder: folder, includeArchived: archived ?? false,
                limit: limit ?? SessionsToolInput.defaultPageSize, callerFolder: try await context.callerFolder(),
                cursor: SessionsToolInput.nonBlank(cursor))
            return try await context.search(arguments)
        } catch {
            return SessionsToolText.corrective(for: error)
        }
    }
}

extension SessionsToolContext {
    /// The working folder of the caller session, or `nil` for a call with no
    /// caller session.
    ///
    /// - Returns: The folder.
    /// - Throws: Each error of the directory.
    func callerFolder() async throws -> URL? {
        guard let callerID else {
            return nil
        }
        return try await sessions.workingFolder(of: .session(callerID))
    }

    /// Searches the sessions for `search sessions`.
    ///
    /// Only the searcher can read and make its cursor. Thus a page with fewer
    /// sessions than the page of the searcher is a page that the searcher
    /// makes again with that number as its limit, and the cursor of the answer
    /// is the cursor of that page.
    ///
    /// - Parameter arguments: What the search asks for.
    /// - Returns: The answer of the operation.
    /// - Throws: Each error of ``SessionsVisibility/search(_:with:)``.
    func search(_ arguments: SessionSearchArguments) async throws -> String {
        let page = { (arguments: SessionSearchArguments) async throws -> (Int, SessionsToolPageText) in
            let outcome = try await self.sessions.search(arguments, with: self.searcher)
            return (outcome.matches.count, SessionsToolText.searchPage(outcome, arguments: arguments))
        }
        let (count, whole) = try await page(arguments)
        return try await SessionsToolPageText.fitted(count: count, whole: whole) { count in
            var part = arguments
            part.limit = count
            return try await page(part).1
        }
    }

    /// The searcher of the host, for a search.
    ///
    /// - Parameter searcher: The searcher of the host, or `nil`.
    /// - Returns: The searcher.
    /// - Throws: ``SessionsRefusal`` with the code `MISSING_SEARCHER` when
    ///   `searcher` is `nil`.
    static func requiredSearcher(
        _ searcher: (any SessionTranscriptSearcher)?
    ) throws(SessionsRefusal) -> any SessionTranscriptSearcher {
        guard let searcher else {
            throw SessionsRefusal(.missingSearcher, SessionsToolText.noSearcher)
        }
        return searcher
    }

    /// The page that the searcher gives for a request.
    ///
    /// - Parameters:
    ///   - request: The request.
    ///   - searcher: The searcher of the host.
    /// - Returns: The page.
    /// - Throws: ``SessionsRefusal`` with the code `INVALID_CURSOR` when the
    ///   searcher cannot use the cursor of the request, and with the code
    ///   `SEARCH_FAILED` for each other error. A request with no cursor never
    ///   gives `INVALID_CURSOR`, because the caller gave no cursor to correct.
    static func page(
        of request: SessionSearchRequest, from searcher: any SessionTranscriptSearcher
    ) async throws(SessionsRefusal) -> SessionSearchPage {
        do {
            return try await searcher.search(request)
        } catch SessionSearchError.invalidCursor(let cursor) where request.cursor != nil {
            throw SessionsRefusal(.invalidCursor, SessionsToolText.externalInvalidCursor(cursor))
        } catch {
            throw SessionsRefusal(.searchFailed, SessionsToolText.searchFailed(error))
        }
    }
}

extension SessionsVisibility {
    /// Searches the sessions that the viewer can see: the one search of the
    /// `search sessions` operation and of the `searchSessions` field.
    ///
    /// The search asks the searcher only after the directory read the query,
    /// so a call with a wrong query does no search.
    ///
    /// A search tells nothing about a session that the viewer cannot see. For
    /// the hits of one such session there is no search, as for a session that
    /// does not exist. For an external client, the searcher gets the visible
    /// sessions as its filter, so the limit and the cursor count only them.
    ///
    /// - Parameters:
    ///   - arguments: What the search asks for.
    ///   - searcher: The searcher of the host, or `nil` when the host gave
    ///     none.
    /// - Returns: The page of the searcher and its visible results.
    /// - Throws: ``SessionsRefusal`` for a server with no searcher, each error
    ///   of ``searchRequest(for:)`` and of
    ///   ``SessionsToolContext/page(of:from:)``, and each error of the
    ///   directory.
    func search(
        _ arguments: SessionSearchArguments, with searcher: (any SessionTranscriptSearcher)?
    ) async throws -> SessionSearchOutcome {
        let searcher = try SessionsToolContext.requiredSearcher(searcher)
        let request = try await searchRequest(for: arguments)
        if let session = request.session, try await summary(of: session) == nil {
            let page = SessionSearchPage(sessions: [], nextCursor: nil, unavailableFolders: [])
            return SessionSearchOutcome(page: page, matches: [], externalMatches: [])
        }
        let page = try await visiblePage(of: request, from: searcher)
        let externalSessions = try await hidingContinuations(of: page.externalSessions.map(\.session))
        return SessionSearchOutcome(
            page: page, matches: try await matches(in: page),
            externalMatches: zip(page.externalSessions, externalSessions).map(ExternalSessionSearchMatch.init))
    }

    /// The page that the searcher gives for the sessions that the viewer can
    /// see.
    ///
    /// A searcher that reads ``SessionSearchRequest/includesExternalSessions``
    /// gives the sessions of other agents in the one page. A searcher that does
    /// not read it yet gives them only for a first page with no session filter.
    /// So an external client with no filter whose first page has none gets them
    /// from a second search with no filter, which gives nothing else.
    ///
    /// - Parameters:
    ///   - request: The request, with the filter of the query.
    ///   - searcher: The searcher of the host.
    /// - Returns: The page.
    /// - Throws: What ``SessionsToolContext/page(of:from:)`` throws, and each
    ///   error of the directory.
    private func visiblePage(
        of request: SessionSearchRequest, from searcher: any SessionTranscriptSearcher
    ) async throws -> SessionSearchPage {
        guard externalViewer != nil, request.sessions == nil else {
            return try await SessionsToolContext.page(of: request, from: searcher)
        }
        var visibleRequest = request
        if let session = request.session {
            visibleRequest.sessions = [session]
            return try await SessionsToolContext.page(of: visibleRequest, from: searcher)
        }
        visibleRequest.sessions = Set(try await eachSession().map(\.id))
        var page = try await SessionsToolContext.page(of: visibleRequest, from: searcher)
        if request.cursor == nil, page.externalSessions.isEmpty {
            page.externalSessions = try await SessionsToolContext.page(of: request, from: searcher).externalSessions
        }
        return page
    }

    /// Each result of a page with the facts of its session. A result whose
    /// session the viewer cannot see now, for example a session that was
    /// deleted after the searcher indexed it, is not in the answer.
    ///
    /// - Parameter page: The page of the searcher.
    /// - Returns: The matches, in the order of the page.
    /// - Throws: Each error of the directory.
    private func matches(in page: SessionSearchPage) async throws -> [SessionSearchMatch] {
        guard !page.sessions.isEmpty else {
            return []
        }
        let summaries = Dictionary(try await eachSession().map { ($0.id, $0) }) { first, _ in first }
        return page.sessions.compactMap { result in
            summaries[result.session].map { SessionSearchMatch(result: result, summary: $0) }
        }
    }
}
