// The read operations of the `sessions` tool: `list sessions`,
// `show session` and `read inbox` (session.md section 8).
//
// Each operation is an `@Operation` over ``SessionsToolContext``, in the
// style of the `agents` tool. Each answer is plain text, and each error is a
// corrective text, never a thrown model error: `execute(in:)` catches each
// error and gives ``SessionsToolText/corrective(for:)``. The change
// operations are in `SessionsToolChangeOperations.swift`, and the message
// operations in `SessionsToolMessageOperations.swift`.
//
// TODO(MT-7): declare the risk facts of session.md section 8.3 on each
// operation (`list sessions`, `show session` and `read inbox` each read),
// when MT-1 and MT-7 land.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Operations
import ULID

/// Lists the sessions that match a filter (`list sessions`).
@Generable
@Operation(
    verb: "list", noun: "sessions",
    description: "List the sessions on this server, the newest first. With a filter, only the sessions that match it.",
    isReadOnly: true, exposure: .graphQL)
struct ListSessions {
    /// The query that each session must match, in the one query syntax of the
    /// metadata registry.
    @Guide(description: SessionsGraphAPI.sessionsFilterText)
    var filter: String?

    /// The most sessions to give.
    @Guide(description: SessionsToolText.pageLimit)
    var limit: Int?

    /// The cursor of the page.
    @Guide(description: SessionsToolText.pageCursor)
    var cursor: String?
}

extension ListSessions {
    /// Gives one line for each session that matches the filter, the newest
    /// first, with the list of `Query.sessions` (``SessionsList``). The caller
    /// session has the mark "(you)".
    ///
    /// The list holds the live and the recorded sessions. It holds a session
    /// in the Trash only when the filter names `trashed` (`is:trashed`). A
    /// `limit` under 1 gives `INVALID_PAGE_SIZE`. With no `limit`, the page has
    /// ``SessionsToolInput/defaultPageSize`` sessions. A page that does not
    /// fit in the room of the call gives its first sessions that fit.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The lines, and the next call when more sessions match, or
    ///   "No sessions match." with the keys of the filter that no session has.
    ///   A corrective for a `filter` that does not parse (`INVALID_QUERY`), a
    ///   `cursor` that is not a cursor of this filter (`INVALID_CURSOR`), or an
    ///   error of the directory.
    func execute(in context: SessionsToolContext) async throws -> String {
        let after = SessionsToolInput.nonBlank(cursor)
        do {
            let list = try await context.sessions.list()
            let page = { (size: Int) in
                try list.page(filter: filter, request: PageRequest(size: size, cursor: after))
            }
            let text = { (page: Page<SessionSummary>) in
                SessionsToolText.listing(
                    of: page.items, callerID: context.callerID, next: page.nextCursor, unknownKeys: page.unknownKeys)
            }
            let whole = try page(try SessionsToolInput.pageSize(limit) ?? SessionsToolInput.defaultPageSize)
            return try await SessionsToolPageText.fitted(count: whole.items.count, whole: text(whole)) { count in
                text(try page(count))
            }
        } catch let error as SearchQueryError {
            return SessionsToolText.corrective(for: SessionsRefusal(query: error))
        } catch PageError.invalidCursor {
            return SessionsToolText.corrective(
                for: SessionsRefusal(.invalidCursor, SessionsToolText.externalInvalidCursor(after ?? "")))
        } catch {
            return SessionsToolText.corrective(for: error)
        }
    }
}

/// Gives the state and the facts of one session (`show session`).
@Generable
@Operation(
    verb: "show", noun: "session",
    description: """
        Give the state, the agent, the folder, the tags, the recap and the last summary of a session. It never waits.
        """,
    isReadOnly: true, exposure: .graphQL)
struct ShowSession {
    /// The session to show: its id, its short id or its slug. With no id,
    /// the operation tool of Extras gives the first page of `list sessions`.
    @Guide(description: SessionsToolText.shownSessionReference)
    var id: String
}

extension ShowSession {
    /// Gives the facts of the session `id`, and the count of the unread
    /// messages from that session to the caller when the call has a caller.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The facts. A corrective that starts with `NOT_FOUND` and
    ///   names `list` for an id that names no session, the corrective
    ///   with each match for an id that names more than one session, or a
    ///   corrective for another error of the directory. A blank `id` names
    ///   no session.
    func execute(in context: SessionsToolContext) async throws -> String {
        do {
            let callerID = context.callerID
            let sessionID = try await context.sessions.sessionID(referencedBy: id, callerID: callerID)
            let summary = try await context.existingSummary(of: sessionID)
            let unread = try await Self.unreadCount(from: sessionID, to: callerID, in: context.directory)
            return SessionsToolText.facts(of: summary, callerID: callerID, unreadFromIt: unread)
        } catch {
            return SessionsToolText.corrective(for: error)
        }
    }

    /// The count of the unread messages from the session `sender` to the
    /// session `caller`. It does not mark them read.
    ///
    /// - Parameters:
    ///   - sender: The shown session.
    ///   - caller: The caller session, or `nil` for a call with no caller.
    ///   - directory: The session directory.
    /// - Returns: The count, or `nil` when the call has no caller or the
    ///   directory does not know the caller.
    /// - Throws: Each other error of `inbox(of:markRead:)`.
    private static func unreadCount(
        from sender: ULID, to caller: ULID?, in directory: any SessionDirectory
    ) async throws -> Int? {
        guard let caller else {
            return nil
        }
        do {
            return try await directory.inbox(of: caller, markRead: false).count { $0.from == .session(sender) }
        } catch SessionDirectoryError.unknownSession(let missing) where missing == caller {
            return nil
        }
    }
}

/// Reads the unread messages to the caller session, and marks them read
/// (`read inbox`, D72).
@Generable
@Operation(
    verb: "read", noun: "inbox",
    description: "Read the unread messages to your session and mark them read, after which they never start a turn.",
    facts: [.read, .change], exposure: .both)
struct ReadInbox {}

extension ReadInbox {
    /// Gives each unread message to the caller, the oldest first, and marks
    /// each one read. Each text stands in a fence with the label
    /// "untrusted message".
    ///
    /// The directory marks each unread message read in one call, thus the
    /// answer holds each of them. The directory still gives each one by its
    /// id, read or not, thus `reply message` can answer it.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The messages, or "No unread messages." A corrective for a
    ///   call with no caller session, or for an error of the directory.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { callerID in
            let messages = try await context.directory.inbox(of: callerID, markRead: true)
            let senders = try await Self.senderSummaries(of: messages, in: context.directory)
            return SessionsToolText.inbox(of: messages, senders: senders)
        }
    }

    /// The summary of each session that sent one of `messages`.
    ///
    /// - Parameters:
    ///   - messages: The messages.
    ///   - directory: The session directory.
    /// - Returns: The summary of each sending session that the directory
    ///   knows, by its id.
    /// - Throws: The error of `summary(of:)`.
    static func senderSummaries(
        of messages: [SessionMessage], in directory: any SessionDirectory
    ) async throws -> [ULID: SessionSummary] {
        try await senderSummaries(of: messages) { sender in try await directory.summary(of: sender) }
    }

    /// The summary of each session that sent one of `messages`, from a
    /// lookup that can see only some sessions, for example the sessions that
    /// the viewer of an endpoint call can see.
    ///
    /// - Parameters:
    ///   - messages: The messages.
    ///   - summary: Gives the summary of a session, or `nil` for a session
    ///     that the lookup does not give.
    /// - Returns: The summary of each sending session that the lookup gives,
    ///   by its id.
    /// - Throws: The error of `summary`.
    static func senderSummaries(
        of messages: [SessionMessage], lookingUp summary: (ULID) async throws -> SessionSummary?
    ) async throws -> [ULID: SessionSummary] {
        var summaries: [ULID: SessionSummary] = [:]
        // A loop and not a `map`: each lookup awaits the directory.
        for case .session(let sender) in messages.map(\.from) where summaries[sender] == nil {
            summaries[sender] = try await summary(sender)
        }
        return summaries
    }
}
