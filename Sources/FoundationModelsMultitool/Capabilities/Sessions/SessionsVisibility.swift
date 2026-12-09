// `SessionsVisibility` — the one reader of the sessions of the server for
// one call, which the `sessions` tool and the `sessions` GraphQL endpoint
// share (MT-10).
//
// There is one kind of connection: a client with a valid token has full
// access. Thus each caller sees each session: the agent of a session, and
// each client.

import FoundationModelsExtras
import ULID

/// The sessions of a directory, for the caller of one call.
///
/// Each caller sees each session. The `sessions` tool reads the directory
/// through it with no viewer: the agent of the session. The `sessions`
/// endpoint reads it with the viewer of each call, which identifies the
/// client, for example as the sender of a message.
struct SessionsVisibility: Sendable {
    /// The session directory.
    let directory: any SessionDirectory

    /// The client that reads the directory, or `nil` for the agent.
    let viewer: GraphQLViewer?

    /// The summaries of the sessions that match `query`, at most
    /// ``SessionQuery/limit`` of them, the newest first.
    ///
    /// - Parameter query: The filter.
    /// - Returns: The summaries.
    /// - Throws: The error of the directory.
    func sessions(matching query: SessionQuery) async throws -> [SessionSummary] {
        try await directory.sessions(matching: query)
    }

    /// One page of the sessions that match `query` and that `accepts` keeps,
    /// in the order of their ids, each with an id after `cursor` in that
    /// order.
    ///
    /// The id order is stable: a session that starts later has a newer id,
    /// thus it comes after each session that a reader already got. The
    /// directory gives each match, and the size cuts the kept ones.
    ///
    /// - Parameters:
    ///   - query: The filter. Its order and its limit are not read.
    ///   - cursor: The id that each summary must come after, or `nil` for
    ///     the first summaries.
    ///   - size: The most summaries of the page, or `nil` for each summary.
    ///   - newestFirst: True for the order from the newest id to the oldest.
    ///     The default is from the oldest to the newest.
    ///   - accepts: Tells if a summary that matches `query` can be in the
    ///     result.
    /// - Returns: The summaries, the cursor of the next page, or `nil` when
    ///   no summary comes after this page, and the count of each summary that
    ///   matches `query` and that `accepts` keeps, also before `cursor`
    ///   (`Page.total`). The directory gives each match, so the count needs
    ///   no extra read.
    /// - Throws: The error of the directory.
    func page(
        matching query: SessionQuery, after cursor: ULID?, size: Int?, newestFirst: Bool = false,
        where accepts: (SessionSummary) -> Bool
    ) async throws -> (summaries: [SessionSummary], nextCursor: ULID?, total: Int) {
        let comesBefore: (ULID, ULID) -> Bool = newestFirst ? { $0 > $1 } : { $0 < $1 }
        let matches = try await directory.sessions(matching: Self.unbounded(query)).filter(accepts)
        let candidates = matches
            .filter { summary in cursor.map { comesBefore($0, summary.id) } ?? true }
            .sorted { comesBefore($0.id, $1.id) }
        guard let size, size < Int.max else {
            return (candidates, nil, matches.count)
        }
        // One session more than the page tells if a next page exists.
        let summaries = Array(candidates.prefix(size))
        return (summaries, candidates.count > size ? summaries.last?.id : nil, matches.count)
    }

    /// The query with no limit, so the directory gives each match: the page
    /// filters the matches and then cuts them.
    ///
    /// - Parameter query: The filter.
    /// - Returns: The query with no limit.
    private static func unbounded(_ query: SessionQuery) -> SessionQuery {
        var unbounded = query
        unbounded.limit = nil
        return unbounded
    }

    /// Each session: live, recorded and in the Trash.
    ///
    /// - Returns: The sessions, the newest first.
    /// - Throws: The error of the directory.
    func eachSession() async throws -> [SessionSummary] {
        try await directory.sessions(matching: Self.eachSessionQuery)
    }

    /// The query that gives each session of the directory: live, recorded
    /// and in the Trash.
    private static let eachSessionQuery = SessionQuery(trashed: nil, includesRecorded: true)

    /// The summary of the session `id`.
    ///
    /// - Parameter id: The session id.
    /// - Returns: The summary, or `nil` when no session has the id.
    /// - Throws: The error of the directory.
    func summary(of id: ULID) async throws -> SessionSummary? {
        try await directory.summary(of: id)
    }
}
