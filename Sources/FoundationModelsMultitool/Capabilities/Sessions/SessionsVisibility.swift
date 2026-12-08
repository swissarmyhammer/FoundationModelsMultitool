// `SessionsVisibility` — the one visibility rule of the sessions of the
// server (session.md section 11.3, EXTRAS-9 rule 4), which the `sessions`
// tool and the `sessions` GraphQL endpoint share (MT-10).

import FoundationModelsExtras
import ULID

/// The sessions of a directory as one viewer sees them.
///
/// | Viewer | Sees |
/// |--------|------|
/// | none: the agent of the session | each session |
/// | `userDevice` | each session |
/// | `external` | the sessions that it owns or that its connection started, their subagents, and the sessions that they started, to any depth |
///
/// A session is thus visible to an external client when the client owns it or
/// its connection started it, or the same holds for a session up its chain of
/// anchors: the anchor of a subagent is its parent, and the anchor of each
/// other session is the session that started it. A fork has the original as
/// its parent, but it is not a subagent, thus the original does not make it
/// visible. A session that the connection started stays visible after another
/// client takes it over; a tag, an untag, a rename, a send and a reply still
/// need the client to own it.
///
/// The `sessions` tool reads the directory through it with no viewer: the
/// agent of the session sees each session. The `sessions` endpoint reads it
/// with the viewer of each call.
struct SessionsVisibility: Sendable, GraphQLViewerScoping {
    /// The session directory.
    let directory: any SessionDirectory

    /// The client of the call or the subscription.
    private let client: GraphQLClient

    /// The client that reads the directory, or `nil` for the agent. In a
    /// subscription, each read can give different sessions of the client.
    var viewer: GraphQLViewer? {
        client.viewer
    }

    /// Makes the view of one client, with the sessions that it has now.
    ///
    /// - Parameters:
    ///   - directory: The session directory.
    ///   - viewer: The client, or `nil` for the agent.
    init(directory: any SessionDirectory, viewer: GraphQLViewer?) {
        self.init(directory: directory, client: GraphQLClient(start: viewer))
    }

    /// Makes the view of a client whose sessions can change, for a
    /// subscription.
    ///
    /// - Parameters:
    ///   - directory: The session directory.
    ///   - client: The client.
    init(directory: any SessionDirectory, client: GraphQLClient) {
        self.directory = directory
        self.client = client
    }

    /// This view with the sessions that the client has now. An event of a
    /// subscription that asks more than one question uses it, so that each
    /// answer is for the same sessions of the client.
    var now: SessionsVisibility {
        SessionsVisibility(directory: directory, viewer: viewer)
    }

    /// The summaries of the sessions that match `query` and that the viewer
    /// can see, at most ``SessionQuery/limit`` of them, the newest first.
    ///
    /// For an external client the directory gives each match, and the limit
    /// cuts the visible ones, thus a visible session is never lost behind
    /// newer sessions that the client cannot see.
    ///
    /// - Parameter query: The filter.
    /// - Returns: The summaries.
    /// - Throws: The error of the directory.
    func sessions(matching query: SessionQuery) async throws -> [SessionSummary] {
        guard externalViewer != nil else {
            return try await directory.sessions(matching: query)
        }
        guard try await seesLinks(of: query) else {
            return []
        }
        return try await visible(among: directory.sessions(matching: Self.unbounded(query)), limit: query.limit)
    }

    /// One page of the sessions that match `query`, that `accepts` keeps, and
    /// that the viewer can see, in the order of their ids, each with an id
    /// after `cursor` in that order.
    ///
    /// The id order is stable: a session that starts later has a newer id,
    /// thus it comes after each session that a reader already got. The
    /// directory gives each match, and the limit cuts the visible ones.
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
    /// - Returns: The summaries, and the cursor of the next page, or `nil` when
    ///   no summary comes after this page.
    /// - Throws: The error of the directory.
    func page(
        matching query: SessionQuery, after cursor: ULID?, size: Int?, newestFirst: Bool = false,
        where accepts: (SessionSummary) -> Bool
    ) async throws -> (summaries: [SessionSummary], nextCursor: ULID?) {
        guard try await seesLinks(of: query) else {
            return ([], nil)
        }
        let comesBefore: (ULID, ULID) -> Bool = newestFirst ? { $0 > $1 } : { $0 < $1 }
        let candidates = try await directory.sessions(matching: Self.unbounded(query))
            .filter { summary in accepts(summary) && cursor.map { comesBefore($0, summary.id) } ?? true }
            .sorted { comesBefore($0.id, $1.id) }
        guard let size, size < Int.max else {
            return (try await visible(among: candidates, limit: size), nil)
        }
        // One session more than the page tells if a next page exists.
        let found = try await visible(among: candidates, limit: size + 1)
        let summaries = Array(found.prefix(size))
        return (summaries, found.count > size ? summaries.last?.id : nil)
    }

    /// Tells if an external client can see the parent and the starter that
    /// `query` names.
    ///
    /// A visible fork can have a hidden original, and a visible session can
    /// have a hidden starter. `Session.parent` and `Session.startedBy` then
    /// give no session, and a filter on the hidden id finds no session. Thus
    /// a hidden id gives the same answer as an id that no session has.
    ///
    /// - Parameter query: The filter.
    /// - Returns: `false` when the viewer is an external client, and it
    ///   cannot see a session that the filter names.
    /// - Throws: The error of the directory.
    private func seesLinks(of query: SessionQuery) async throws -> Bool {
        guard externalViewer != nil else {
            return true
        }
        // A loop and not an `allSatisfy`: each check awaits the directory.
        for id in [query.parentID, query.startedBy].compactMap(\.self) where try await summary(of: id) == nil {
            return false
        }
        return true
    }

    /// The query with no limit, so the directory gives each match: a list for
    /// an external client is cut after the visibility rule, not before.
    ///
    /// - Parameter query: The filter.
    /// - Returns: The query with no limit.
    private static func unbounded(_ query: SessionQuery) -> SessionQuery {
        var unbounded = query
        unbounded.limit = nil
        return unbounded
    }

    /// Each session that the viewer can see: live, recorded and archived.
    ///
    /// - Returns: The sessions, the newest first.
    /// - Throws: The error of the directory.
    func eachSession() async throws -> [SessionSummary] {
        let sessions = try await directory.sessions(matching: Self.eachSessionQuery)
        return visible(among: sessions, limit: nil, anchors: sessions)
    }

    /// The ids of the sessions that the viewer can see: the access rule of a
    /// search that the directory does not run.
    ///
    /// - Returns: For an external client always a set, which is empty when the
    ///   client can see no session. `nil` for the agent and for a device of the
    ///   user, which see each session.
    /// - Throws: The error of the directory.
    func visibleSessionIDs() async throws -> Set<ULID>? {
        externalViewer == nil ? nil : Set(try await eachSession().map(\.id))
    }

    /// The query that gives each session of the directory: live, recorded
    /// and in the Trash.
    private static let eachSessionQuery = SessionQuery(trashed: nil, includesRecorded: true)

    /// The first `limit` summaries of `candidates` that the viewer can see,
    /// in the order of `candidates`.
    ///
    /// When an anchor is not a candidate, the directory gives all the anchors
    /// in one read.
    ///
    /// - Parameters:
    ///   - candidates: The summaries, in the order of the result.
    ///   - limit: The most summaries to give, or `nil` for each summary.
    /// - Returns: The summaries.
    /// - Throws: The error of the directory.
    private func visible(among candidates: [SessionSummary], limit: Int?) async throws -> [SessionSummary] {
        let candidateIDs = Set(candidates.map(\.id))
        let needsRead = externalViewer != nil
            && !candidateIDs.isSuperset(of: candidates.compactMap(Self.anchorID))
        let anchors = needsRead ? try await directory.sessions(matching: Self.eachSessionQuery) : candidates
        return visible(among: candidates, limit: limit, anchors: anchors)
    }

    /// The first `limit` summaries of `candidates` that the viewer can see,
    /// with no read of the directory.
    ///
    /// - Parameters:
    ///   - candidates: The summaries, in the order of the result.
    ///   - limit: The most summaries to give, or `nil` for each summary.
    ///   - anchors: The sessions that can be an anchor of a candidate.
    /// - Returns: The summaries.
    private func visible(
        among candidates: [SessionSummary], limit: Int?, anchors: [SessionSummary]
    ) -> [SessionSummary] {
        let limit = limit ?? candidates.count
        guard externalViewer != nil else {
            return Array(candidates.prefix(limit))
        }
        let sessions = Dictionary(anchors.map { ($0.id, $0) }) { first, _ in first }
        return Array(
            candidates.lazy
                .filter { summary in
                    sees(anchorChain: Self.anchorChain(of: summary) { id in sessions[id] })
                }
                .prefix(limit))
    }

    /// The summary of the session `id` when the viewer can see it.
    ///
    /// - Parameter id: The session id.
    /// - Returns: The summary, or `nil` when no session has the id or the
    ///   viewer cannot see it.
    /// - Throws: The error of the directory.
    func summary(of id: ULID) async throws -> SessionSummary? {
        guard let summary = try await directory.summary(of: id) else {
            return nil
        }
        guard externalViewer != nil else {
            return summary
        }
        return try await isVisible(summary) ? summary : nil
    }

    /// Tells if the viewer can see a session, from its chain of anchors.
    ///
    /// This is the rule itself, with no read of the directory, so a reader
    /// that holds the chain, for example the change feed of the `sessions`
    /// endpoint, applies it at once. The agent and a device of the user see
    /// each session; an external client sees a session when it owns a
    /// session of the chain, or its connection started one.
    ///
    /// - Parameter chain: The session and its anchors, as
    ///   ``anchorChain(of:)`` gives them.
    /// - Returns: `true` when the viewer can see the session.
    func sees(anchorChain chain: [ULID]) -> Bool {
        sees(anchorChain: chain.map(\.ulidString))
    }

    /// Tells if the viewer can see a session, from the texts of its chain of
    /// anchors. This is the one place of the rule, for each endpoint.
    ///
    /// - Parameter chain: The texts of the ids of the chain, as
    ///   ``anchorChain(ofSessionText:)`` gives them.
    /// - Returns: `true` when the viewer can see the session.
    func sees(anchorChain chain: [String]) -> Bool {
        admits { client in chain.contains(where: client.isOwnerOrStarter(of:)) }
    }

    /// Tells if the viewer can see the session that a text names, for an
    /// endpoint that has the ids of the host. For the agent and a device of the
    /// user, the call does not read the directory.
    ///
    /// - Parameter text: The session id.
    /// - Returns: `true` when the viewer can see the session.
    func sees(sessionText text: String) async -> Bool {
        guard externalViewer != nil else {
            return true
        }
        return sees(anchorChain: await anchorChain(ofSessionText: text))
    }

    /// The chain of anchors of the session that a text names, as texts.
    ///
    /// - Parameter text: The session id. A text that is not a ULID has a chain
    ///   of the text alone.
    /// - Returns: The ids of the chain, the session first.
    func anchorChain(ofSessionText text: String) async -> [String] {
        guard let id = ULID(ulidString: text) else {
            return [text]
        }
        return [text] + (await anchorChain(ofSession: id)).dropFirst().map(\.ulidString)
    }

    /// The chain of anchors of a session, for a reader that goes on when the
    /// directory cannot give it.
    ///
    /// A session that the directory does not hold has a chain of the session
    /// alone. When the directory fails to read the chain, the chain is also the
    /// session alone. An external client then sees the session only when it owns
    /// or started it, and an error record tells of the failure.
    ///
    /// - Parameter id: The session id.
    /// - Returns: The session and its anchors, the session first.
    func anchorChain(ofSession id: ULID) async -> [ULID] {
        do {
            guard let summary = try await directory.summary(of: id) else {
                return [id]
            }
            return try await anchorChain(of: summary)
        } catch  where Task.isCancelled {
            // The reader is gone, and no client reads this answer.
            return [id]
        } catch {
            MultitoolTelemetry.logger.log(
                .sessionAnchorChainReadFailed, level: .error, metadata: MultitoolTelemetry.errorMetadata(of: error))
            return [id]
        }
    }

    /// The chain of anchors of a session: the session first, then its
    /// anchor, the anchor of that anchor, and so on. The chain reads the
    /// directory, and does not depend on the viewer.
    ///
    /// A chain that loops back ends: each session is in it one time. A
    /// session whose anchor the directory does not hold ends the chain.
    ///
    /// - Parameter summary: The session.
    /// - Returns: The ids of the chain, the session first.
    /// - Throws: The error of the directory.
    func anchorChain(of summary: SessionSummary) async throws -> [ULID] {
        var sessions = [summary.id: summary]
        var next = Self.anchorID(of: summary)
        while let id = next, sessions[id] == nil, let anchor = try await directory.summary(of: id) {
            sessions[id] = anchor
            next = Self.anchorID(of: anchor)
        }
        return Self.anchorChain(of: summary) { id in sessions[id] }
    }

    /// The chain of anchors of a session, as ``anchorChain(of:)`` gives it,
    /// with no read of the directory.
    ///
    /// - Parameters:
    ///   - summary: The session.
    ///   - session: Gives the session of an id, or `nil` for an unknown id.
    /// - Returns: The ids of the chain, the session first.
    private static func anchorChain(of summary: SessionSummary, session: (ULID) -> SessionSummary?) -> [ULID] {
        var chain: [ULID] = []
        var current: SessionSummary? = summary
        while let link = current, !chain.contains(link.id) {
            chain.append(link.id)
            current = anchorID(of: link).flatMap(session)
        }
        return chain
    }

    /// Tells if the viewer can see a session: an external client sees it
    /// when it owns or started the session, or a session up its chain of
    /// anchors.
    ///
    /// - Parameter summary: The session.
    /// - Returns: `true` when the viewer can see the session.
    /// - Throws: The error of the directory.
    private func isVisible(_ summary: SessionSummary) async throws -> Bool {
        sees(anchorChain: try await anchorChain(of: summary))
    }

    /// The anchor of a session: the parent of a subagent, or the session
    /// that started each other session.
    ///
    /// - Parameter session: The session.
    /// - Returns: The id of the anchor, or `nil` when the session has none.
    private static func anchorID(of session: SessionSummary) -> ULID? {
        session.kind == .subagent ? session.parentID : session.startedBy
    }

    // MARK: - The external sessions

    /// External sessions with only the continued sessions that the viewer can
    /// see.
    ///
    /// - Parameter sessions: The external sessions, as the host gives them.
    /// - Returns: The sessions, in their order.
    /// - Throws: The error of the directory.
    func hidingContinuations(of sessions: [ExternalSessionSummary]) async throws -> [SessionsVisibleExternalSession] {
        guard externalViewer != nil, sessions.contains(where: { !$0.continuedSessions.isEmpty }) else {
            return sessions.map(SessionsVisibleExternalSession.init)
        }
        let visible = Set(try await eachSession().map(\.id))
        return sessions.map { session in
            var session = session
            session.continuedSessions.removeAll { !visible.contains($0.sessionID) }
            return SessionsVisibleExternalSession(summary: session)
        }
    }
}

/// An external session with only the continued sessions that one viewer can
/// see.
///
/// Only ``SessionsVisibility/hidingContinuations(of:)`` makes it, and the
/// endpoint gives only external sessions of this type. Thus no field of the
/// endpoint can give a hidden session.
struct SessionsVisibleExternalSession: Sendable {
    /// The external session.
    let summary: ExternalSessionSummary

    /// Makes the session after the check of its continued sessions.
    ///
    /// - Parameter summary: The external session.
    fileprivate init(summary: ExternalSessionSummary) {
        self.summary = summary
    }
}
