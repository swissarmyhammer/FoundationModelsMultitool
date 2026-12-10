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

    /// One page of the sessions that match `query`, the newest id first,
    /// each with an id older than `cursor`.
    ///
    /// The id order is stable: a session that starts later has a newer id,
    /// thus it comes before the cursor and does not move the next pages. The
    /// directory gives each match, and the size cuts them.
    ///
    /// - Parameters:
    ///   - query: The filter, with no limit.
    ///   - cursor: The id that each summary must be older than, or `nil` for
    ///     the first summaries.
    ///   - size: The most summaries of the page, 1 or more.
    /// - Returns: The summaries, and the cursor of the next page, or `nil`
    ///   when no summary comes after this page.
    /// - Throws: The error of the directory.
    func page(
        matching query: SessionQuery, after cursor: ULID?, size: Int
    ) async throws -> (summaries: [SessionSummary], nextCursor: ULID?) {
        let candidates = try await directory.sessions(matching: query)
            .filter { summary in cursor.map { summary.id < $0 } ?? true }
            .sorted { $0.id > $1.id }
        // One session more than the page tells if a next page exists.
        let summaries = Array(candidates.prefix(size))
        return (summaries, candidates.count > size ? summaries.last?.id : nil)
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

// MARK: - Notices

extension SessionsVisibility {
    /// The noun of a session in the text of a notice for the person.
    static let noticeNoun = "session"

    /// Notes a change of a session for the person (D78 (c)) after it is written. A change of a client, the person's
    /// own change, gives no notice. The `sessions` tool has no viewer, so each change of the tool gives a notice.
    ///
    /// - Parameters:
    ///   - summary: The session after the change.
    ///   - kind: What the change did.
    func noteChange(of summary: SessionSummary, as kind: PersonNotice.Kind) {
        noteChange(ofSession: summary.id, named: SessionsToolText.name(of: summary), as: kind)
    }

    /// Notes a change of a session for the person (D78 (c)) after it is written. A change of a client, the person's
    /// own change, gives no notice.
    ///
    /// - Parameters:
    ///   - id: The id of the session.
    ///   - name: The name of the session that the person sees.
    ///   - kind: What the change did.
    func noteChange(ofSession id: ULID, named name: String, as kind: PersonNotice.Kind) {
        note(Self.noticeNoun, ofSession: id, named: name, as: kind)
    }

    /// Notes a change of an item of a session for the person (D78 (c)) after it is written. A change of a client, the
    /// person's own change, gives no notice.
    ///
    /// - Parameters:
    ///   - noun: The noun of the item in the text for the person.
    ///   - id: The id of the session, which is the id of the item.
    ///   - name: The name of the session that the person sees.
    ///   - kind: What the change did.
    private func note(_ noun: String, ofSession id: ULID, named name: String, as kind: PersonNotice.Kind) {
        ResolverNotices.noteModelChange(
            viewer: viewer, PersonNotice(noun: noun, itemID: id.ulidString, itemName: name, kind: kind))
    }

    /// Runs a delete of sessions for good, and notes each deleted session for the person (D78 (c)), in the order of
    /// the delete. The name of each session is read before the delete, because a deleted session has no summary. A
    /// client's change gives no notice, so it reads nothing more than the delete.
    ///
    /// - Parameter delete: The delete. It gives the ids of the deleted sessions.
    /// - Returns: The ids that `delete` gave.
    /// - Throws: Each error of the directory, and the error of `delete`. A delete that fails notes nothing.
    func notingEachDelete(_ delete: () async throws -> [ULID]) async throws -> [ULID] {
        let names = try await sessionNamesForNotices()
        let deleted = try await delete()
        // A session that came after the read of the names has no name there: its id names it.
        for id in deleted {
            noteChange(ofSession: id, named: names[id] ?? id.ulidString, as: .deletedForGood)
        }
        return deleted
    }

    /// The name of the session `id`, for the notice of a change of the agent. A session that the directory does not
    /// hold has its id as its name.
    ///
    /// - Parameter id: The id of the session.
    /// - Returns: The name of the session, its id when the directory does not hold it, or `nil` for a client, whose
    ///   change gives no notice.
    /// - Throws: Each error of the directory.
    private func sessionNameForNotice(of id: ULID) async throws -> String? {
        guard viewer == nil else {
            return nil
        }
        return try await summary(of: id).map(SessionsToolText.name(of:)) ?? id.ulidString
    }

    /// The name of each session that the directory holds, for the notices of a change of the agent that deletes
    /// sessions.
    ///
    /// - Returns: The name of each session by its id, or none for a client.
    /// - Throws: Each error of the directory.
    private func sessionNamesForNotices() async throws -> [ULID: String] {
        guard viewer == nil else {
            return [:]
        }
        let all = try await eachSession()
        return Dictionary(all.map { summary in (summary.id, SessionsToolText.name(of: summary)) }) { first, _ in first }
    }
}

// MARK: - Share notices

extension SessionsVisibility {
    /// The noun of the share of a session in the text of a notice for the person. The name of the item is the name of
    /// the session, so that the text reads, for example, `The agent added the share of the session “Parser review”.`
    static let shareNoticeNoun = "share of the session"

    /// Notes a change of the share of a session for the person (D78 (c)) after it is written. A share publishes the
    /// content of the session as an iCloud link outside the Mac, so the person must see a change of the agent. A
    /// change of a client, the person's own change, gives no notice. The id of the item is the id of the session,
    /// which is the key of its share.
    ///
    /// - Parameters:
    ///   - summary: The shared session.
    ///   - kind: What the change did: `added` for a new share, `changed` for an update, and `deletedForGood` for the
    ///     stop of a share, which has no undo.
    func noteShareChange(of summary: SessionSummary, as kind: PersonNotice.Kind) {
        note(Self.shareNoticeNoun, ofSession: summary.id, named: SessionsToolText.name(of: summary), as: kind)
    }

    /// Runs a change of the share of a session, and notes it for the person (D78 (c)) after the write. The name of the
    /// session is read before the change. A client's change gives no notice, so it reads nothing more than the
    /// change.
    ///
    /// - Parameters:
    ///   - id: The id of the shared session.
    ///   - kind: What the change does.
    ///   - change: The change.
    /// - Returns: What `change` gave.
    /// - Throws: Each error of the directory, and the error of `change`. A change that fails notes nothing.
    func notingShareChange<Value: Sendable>(
        of id: ULID, as kind: PersonNotice.Kind, _ change: () async throws -> Value
    ) async throws -> Value {
        let name = try await sessionNameForNotice(of: id)
        let value = try await change()
        if let name {
            note(Self.shareNoticeNoun, ofSession: id, named: name, as: kind)
        }
        return value
    }
}
