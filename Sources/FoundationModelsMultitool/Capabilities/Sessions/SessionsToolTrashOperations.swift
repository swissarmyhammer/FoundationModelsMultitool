// The Trash of the `sessions` tool: `trash session`, `restore session` and
// `empty trash` (Extras SHARED-SURFACES, the Trash, Form 3; D204). The verbs
// `remove`, `delete`, `rm` and `del` are aliases of `trash`, and `untrash` and
// `putBack` are aliases of `restore`, from the shared table of Extras
// (``SessionNames``).
//
// A trash deletes nothing: it stops all the work of the session and hides it
// from the lists. A restore shows it in the lists again. `empty trash` is the
// one delete of a session. Each operation acts for the caller session, and
// each error is a corrective text: ``SessionsToolContext/answer(asCallerOf:_:)``
// catches each error and gives ``SessionsToolText/corrective(for:)``. The
// mutations `trashSession`, `restoreSession` and `emptyTrash` of the
// `sessions` endpoint call the same work.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import ULID

/// Moves a session to the Trash (`trash session`). It deletes nothing.
@Generable
@Operation(
    verb: "trash", noun: "session",
    description: """
        Move a session to the Trash: stop all its work, also its background runs, and hide it from the lists. It \
        deletes nothing: the transcript and the inbox stay. `restore session` puts it back, and only `empty trash` \
        deletes it.
        """,
    facts: [.read, .change], exposure: .graphQL)
struct TrashSession {
    /// The session to move to the Trash: its id, its short id or its slug.
    @Guide(description: SessionsToolText.trashedSessionReference)
    var id: String
}

extension TrashSession {
    /// Moves the session `id` to the Trash, for the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The answer of ``SessionsToolContext/answerChange(of:opString:_:)``.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { caller in
            SessionChanges(trash: SessionChanges.Trash(trashed: true, actor: caller))
        }
    }
}

/// Restores a session from the Trash (`restore session`, D204 (c)).
@Generable
@Operation(
    verb: "restore", noun: "session",
    description: """
        Restore a session from the Trash: it shows in the lists again. The work that the trash stopped does not \
        start again, and the messages that wait in its inbox can start a turn. A session that is not live stays a \
        recorded session until a client or a fork opens it.
        """,
    facts: [.read, .change], exposure: .graphQL)
struct RestoreSession {
    /// The session to restore: its id, its short id or its slug.
    @Guide(description: SessionsToolText.restoredSessionReference)
    var id: String
}

extension RestoreSession {
    /// Restores the session `id` from the Trash, for the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The answer of ``SessionsToolContext/answerChange(of:opString:_:)``.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { caller in
            SessionChanges(trash: SessionChanges.Trash(trashed: false, actor: caller))
        }
    }
}

/// Deletes sessions in the Trash for good (`empty trash`): the one delete of
/// a session.
@Generable
@Operation(
    verb: "empty", noun: "trash",
    description: """
        Delete sessions in the Trash for good, with their subagent sessions. This is the one delete of a session. \
        With no ids, it deletes each session in the Trash.
        """,
    facts: [.read, .change, .delete], exposure: .graphQL)
struct EmptyTrash {
    /// The sessions in the Trash to delete, or `nil` for each one.
    @Guide(description: SessionsToolText.trashedSessionReferences)
    var ids: [String]?
}

extension EmptyTrash {
    /// Deletes the sessions `ids` in the Trash, or each session in the Trash,
    /// for the caller session. The person gets a notice for each deleted
    /// session (D78 (c)).
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The count and the ids of the deleted sessions, or a
    ///   corrective.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { callerID in
            var targets: [ULID]?
            if let ids {
                targets = try await context.sessions.sessionIDs(referencedBy: ids, callerID: callerID, scope: .inTrash)
            }
            return SessionsToolText.emptied(
                try await context.sessions.notingEachDelete {
                    try await context.emptyTrash(targets, by: .session(callerID))
                })
        }
    }
}

extension SessionsToolContext {
    /// Deletes the sessions `ids` in the Trash for good, or each session in
    /// the Trash, for `empty trash` and the `emptyTrash` mutation.
    ///
    /// - Parameters:
    ///   - ids: The sessions, or `nil` for each session in the Trash.
    ///   - mover: The session or the user that empties the Trash.
    /// - Returns: The ids of the deleted sessions, their subagent sessions
    ///   too, the oldest first.
    /// - Throws: ``SessionsRefusal`` for an empty list of `ids`, which names
    ///   no session and is not the absent list of each session; each error of
    ///   `SessionDirectory.emptyTrash(_:by:)`: an unknown id, an id of a
    ///   session that is not in the Trash, and a tree with a live session.
    ///   Then no session is deleted.
    func emptyTrash(_ ids: [ULID]?, by mover: SessionMessageSender) async throws -> [ULID] {
        guard ids?.isEmpty != true else {
            throw SessionsRefusal(.invalidSession, SessionsToolText.noTrashIDs)
        }
        return try await directory.emptyTrash(ids, by: mover)
    }
}
