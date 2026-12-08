// The Trash of the `sessions` GraphQL endpoint (Extras SHARED-SURFACES, the
// Trash, Form 3): the mutations `trashSession`, `restoreSession` and
// `emptyTrash`, their input objects and the payload of `emptyTrash`.
//
// Each mutation calls the work of its tool op (`trash session`,
// `restore session` and `empty trash`) in ``SessionsToolContext``: the op and
// the mutation change the directory the same way, and refuse a call with the
// same corrective. `trashSession` and `restoreSession` give the session.
// `emptyTrash` gives the count and the ids of the deleted sessions; with no
// `ids` it deletes each session in the Trash. The codes are
// `TRASHED_SESSION`, `NOT_IN_TRASH` and the `NOT_FOUND` of the toolkit.

import Foundation
import FoundationModelsExtras
import Graphiti
import ULID

// MARK: - The input and the payload

/// The `TrashSessionInput` input object of `Mutation.trashSession`.
struct SessionsGraphTrashInput: Codable, Sendable {
    /// The session to move to the Trash, in any letter case.
    let id: ToolkitID
}

/// The `RestoreSessionInput` input object of `Mutation.restoreSession`.
struct SessionsGraphRestoreInput: Codable, Sendable {
    /// The session in the Trash to restore, in any letter case.
    let id: ToolkitID
}

/// The `EmptyTrashInput` input object of `Mutation.emptyTrash`.
struct SessionsGraphEmptyTrashInput: Codable, Sendable {
    /// The sessions in the Trash to delete, or `nil` for each one.
    let ids: [ToolkitID]?
}

/// The `EmptyTrashPayload` object of `Mutation.emptyTrash`: the count and the
/// ids of the deleted sessions.
struct SessionsGraphEmptyTrashPayload: Sendable {
    /// The number of the deleted sessions, their subagent sessions too.
    let count: Int

    /// The ids of the deleted sessions, the oldest first.
    let ids: [ToolkitID]

    /// Makes the payload of the ids that the directory deleted.
    ///
    /// - Parameter deleted: The deleted sessions, the oldest first.
    init(_ deleted: [ULID]) {
        count = deleted.count
        ids = deleted.map { ToolkitID($0.ulidString) }
    }
}

// MARK: - The resolvers

extension SessionsGraphResolver {
    /// Resolves `Mutation.trashSession`: any session (D72) moves to the
    /// Trash. It deletes nothing.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The session in the Trash.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    func trashSession(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphTrashInput>
    ) async throws -> SessionsGraphSession {
        try await Self.changedSession(arguments.input.id, in: context) {
            SessionChanges(trash: SessionChanges.Trash(trashed: true, actor: try context.actor(of: .trash)))
        }
    }

    /// Resolves `Mutation.restoreSession`: a session in the Trash shows in the
    /// lists again. A short id and a slug look only at the sessions in the
    /// Trash (D204 (c)).
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The session after the restore.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    func restoreSession(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphRestoreInput>
    ) async throws -> SessionsGraphSession {
        try await Self.changedSession(arguments.input.id, in: context) {
            SessionChanges(trash: SessionChanges.Trash(trashed: false, actor: try context.actor(of: .restore)))
        }
    }

    /// Resolves `Mutation.emptyTrash`: deletes for good the sessions `ids` in
    /// the Trash, or each session in the Trash for an input with no `ids`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The count and the ids of the deleted sessions.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory. A refusal deletes no session.
    func emptyTrash(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphEmptyTrashInput>
    ) async throws -> SessionsGraphEmptyTrashPayload {
        try await Self.coding {
            let mover = try context.actor(of: .emptyTrash)
            var targets: [ULID]?
            if let ids = arguments.input.ids {
                targets = try await context.trashedSessions(ids)
            }
            return SessionsGraphEmptyTrashPayload(try await context.actions.emptyTrash(targets, by: mover))
        }
    }
}

extension SessionsGraphContext {
    /// The sessions that the `ids` of `emptyTrash` name. A short id and a slug
    /// look only at the sessions in the Trash; a full id names its session at
    /// once.
    ///
    /// - Parameter ids: The `ids` argument, in order.
    /// - Returns: The session ids, in the order of `ids`.
    /// - Throws: ``SessionsRefusal`` for a reference that names no session in
    ///   the Trash or more than one, and each error of the directory.
    func trashedSessions(_ ids: [ToolkitID]) async throws -> [ULID] {
        var sessions: [ULID] = []
        for id in ids {
            sessions.append(try await referencedSession(id, scope: .inTrash))
        }
        return sessions
    }
}

// MARK: - The schema

extension SessionsGraphAPI {
    /// The text of the effects of a restore.
    private static let restoreDescription =
        "It shows in the lists again, and the messages that wait in its inbox can start a turn. The work that the "
        + "trash stopped does not start again. A session that is not live stays a recorded session until a client "
        + "or a fork opens it, and then the messages that wait can start a turn."

    /// The `TrashSessionInput` input object.
    ///
    /// - Returns: The input object.
    static func trashInput() -> SchemaType {
        Input(SessionsGraphTrashInput.self, as: SessionsGraphMutation.trash.inputName) {
            InputField("id", at: \.id).description(idDescription)
        }
        .description("The session to move to the Trash.")
    }

    /// The `RestoreSessionInput` input object.
    ///
    /// - Returns: The input object.
    static func restoreInput() -> SchemaType {
        Input(SessionsGraphRestoreInput.self, as: SessionsGraphMutation.restore.inputName) {
            InputField("id", at: \.id)
                .description("\(idDescription) A short id or a slug names only a session in the Trash.")
        }
        .description("The session in the Trash to restore.")
    }

    /// The `EmptyTrashInput` input object.
    ///
    /// - Returns: The input object.
    static func emptyTrashInput() -> SchemaType {
        Input(SessionsGraphEmptyTrashInput.self, as: SessionsGraphMutation.emptyTrash.inputName) {
            InputField("ids", at: \.ids)
                .description(
                    "The sessions in the Trash to delete. A short id or a slug names only a session in the Trash. "
                        + "Absent or null: each session in the Trash.")
        }
        .description("The sessions in the Trash to delete for good. An empty input deletes each one.")
    }

    /// The `EmptyTrashPayload` type.
    ///
    /// - Returns: The type.
    static func emptyTrashPayloadType() -> SchemaType {
        Type(SessionsGraphEmptyTrashPayload.self, as: "EmptyTrashPayload") {
            Field("count", at: \.count).description("The number of the deleted sessions, the subagent sessions too.")
            Field("ids", at: \.ids).description("The ids of the deleted sessions, the oldest first.")
        }
        .description("The result of emptyTrash.")
    }

    /// The fields of the Trash in the `Mutation` type, in the order of
    /// ``SessionsGraphMutation/all``.
    ///
    /// - Returns: The fields.
    static func trashMutationFields() -> [SchemaField] {
        [
            mutationField(
                .trash, at: SessionsGraphResolver.trashSession, input: "The session.",
                description: "Moves a session to the Trash: stops all its work, also its background runs, and hides "
                    + "it from the lists. It is not deleted: its transcript and its inbox stay, a message to it waits "
                    + "in its inbox, restoreSession puts it back, and only emptyTrash deletes it. A session in the "
                    + "Trash already gives TRASHED_SESSION. Gives the session."),
            mutationField(
                .restore, at: SessionsGraphResolver.restoreSession, input: "The session in the Trash.",
                description: "Restores a session from the Trash. \(restoreDescription) A session that is not in the "
                    + "Trash gives NOT_IN_TRASH. Gives the session."),
            mutationField(
                .emptyTrash, at: SessionsGraphResolver.emptyTrash, input: "The sessions to delete, or none for each.",
                description: "Deletes sessions in the Trash for good, with their subagent sessions: the one delete of "
                    + "a session. An id of a session that is not in the Trash gives NOT_IN_TRASH, and a tree with a "
                    + "live session gives INVALID_SESSION; then no session is deleted. Gives the count and the ids."),
        ]
    }
}
