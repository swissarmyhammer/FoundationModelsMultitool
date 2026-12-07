// The change operations of the `sessions` tool: `add session`,
// `tag session`, `untag session`, `rename session`, `pin session`,
// `unpin session`, `remove session`, `archive session` and
// `unarchive session` (session.md section 8, D68, D72, D90, D100, D118, D204).
//
// Each operation acts for the caller session: a call with no caller gives a
// corrective, as section 8.2 says. Each answer is plain text, and each error
// is a corrective text, never a thrown model error:
// ``SessionsToolContext/answer(asCallerOf:_:)`` catches each error and gives
// ``SessionsToolText/corrective(for:)``. A `noLauncher` error of the directory
// is such a corrective, and so are the archive of a session that is archived
// already and the unarchive of a session that is not archived.
//
// The work of the start is in the extension of ``SessionsToolContext`` at the
// end of this file, and the work of each other change is in
// `SessionsToolEditOperation.swift`. The mutations of the `sessions` endpoint
// call the same work (MT-10): the tool op and its mutation change the
// directory the same way, and refuse a call with the same corrective.
//
// TODO(MT-7): declare the risk facts of session.md section 8.3 on each
// operation (`tag session` and `untag session` change local facts,
// `add session` delegates work, `archive session` stops the turn of a
// session and hides it), when MT-1 and MT-7 land.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import ULID

/// Starts a new root session of an agent (`add session`).
@Generable
@Operation(
    verb: "add", noun: "session",
    description: """
        Start a new root session of an agent with a first message. It works in the background, and its reply \
        comes to you as a message. The user sees it in the Sessions window; no tab opens.
        """)
struct AddSession {
    /// The agent id of the new session.
    @Guide(
        description: """
            Optional. The agent id. Use findAgents of the agents tool to get one. With no agent, the session uses \
            the AGENT.md of the folder, else the default agent.
            """)
    var agent: String?

    /// The working folder of the new session.
    @Guide(
        description: """
            Optional. The absolute path of a folder. ~ expands. `add session`: the existing folder of the new \
            session; the default is your folder. `continue external session`: the folder of the new session; the \
            default is the folder of the source session. Each other operation: the folder of the sessions to find; \
            the default is each folder. Only `add session` does not take . for your folder.
            """)
    var folder: String?

    /// The first message of the new session.
    @Guide(description: "The first message. The new agent sees only this text.")
    @OperationParam(aliases: ["firstMessage", "prompt", "text"])
    var message: String

    /// The tags of the new session.
    @Guide(
        description: """
            The tags. `add session`: the tags of the new session. `tag session`: the tags to add. `untag session`: \
            the tags to remove. `edit session`: the full list of the tags, and an empty list removes each tag. Only \
            `tag session` and `untag session` need it.
            """)
    var tags: [String]?

    /// The title of the new session.
    @Guide(
        description: """
            The title. `add session`: the title of the new session. `edit session` and `rename session`: the new \
            title. Only `rename session` needs it.
            """)
    var title: String?
}

extension AddSession {
    /// Starts the session, started by the caller, with the origin `tool`. A
    /// start by a model opens no tab (D90).
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The new session, its agent and its folder. A corrective for
    ///   a call with no caller, a relative `folder`, a blank `message`, a server
    ///   with no launcher, an unknown agent, or another error of the
    ///   directory.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { callerID in
            let arguments = SessionStartArguments(
                agent: agent, folder: folder, message: message, tags: tags, title: title)
            return SessionsToolText.started(try await context.start(with: arguments, by: .session(callerID)))
        }
    }
}

/// The text arguments of a start: the arguments of `add session`, and the
/// `AddSessionInput` of the `addSession` mutation.
struct SessionStartArguments: Codable, Sendable {
    /// The agent id, as it is written, or `nil` for the default agent.
    let agent: String?

    /// The working folder, or `nil` for the folder of the session that
    /// starts it.
    let folder: String?

    /// The first message.
    let message: String

    /// The tags, or `nil` for none.
    let tags: [String]?

    /// The title, or `nil` for none.
    let title: String?

    /// The start request of these arguments, for the session or the user
    /// that starts the session.
    ///
    /// A session starts a session of the origin `tool`, which no client
    /// opens in a tab. A user starts a session of the origin `client` on its
    /// client, which only that client opens in a tab (session.md section
    /// 11.5, D90).
    ///
    /// - Parameter starter: The session or the user that starts the session.
    /// - Returns: The request.
    /// - Throws: ``SessionsRefusal`` for an argument that the tool cannot
    ///   read.
    func request(by starter: SessionMessageSender) throws(SessionsRefusal) -> SessionStartRequest {
        var request = SessionStartRequest(
            agentID: SessionsToolInput.agentID(agent),
            workingDirectory: try SessionsToolInput.folder(folder, parameter: SessionsToolText.folderParameter),
            firstMessage: try SessionsToolInput.requiredText(message, parameter: SessionsToolText.messageParameter),
            tags: SessionsToolInput.tagSet(tags),
            title: SessionsToolInput.nonBlank(title),
            origin: .tool)
        switch starter {
        case .session(let sessionID):
            request.startedBy = sessionID
        case .user(let clientID):
            request.requestedByClient = clientID
            request.origin = .client
        }
        return request
    }
}

/// Adds tags to a session (`tag session`).
@Generable
@Operation(
    verb: "tag", noun: "session",
    description: "Add tags to a session. Gives the tags that the session has after the call.")
struct TagSession {
    /// The session to tag: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?

    /// The tags to add.
    @Guide(description: "The tags to add. Each tag has 1 to 64 characters: letters, digits, -, _, : and .")
    var tags: [String]
}

extension TagSession {
    /// Adds the tags to the session `id`, or to the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The tags of the session after the call, or a corrective.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { _ in SessionChanges(tags: .add(tags)) }
    }
}

/// Removes tags from a session (`untag session`).
@Generable
@Operation(
    verb: "untag", noun: "session",
    description: "Remove tags from a session. Gives the tags that the session has after the call.")
struct UntagSession {
    /// The session to untag: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?

    /// The tags to remove.
    @Guide(description: "The tags to remove.")
    var tags: [String]
}

extension UntagSession {
    /// Removes the tags from the session `id`, or from the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The tags of the session after the call, or a corrective.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { _ in SessionChanges(tags: .remove(tags)) }
    }
}

/// Sets the title of a session (`rename session`, D100: the agent can do
/// what the UI can).
@Generable
@Operation(verb: "rename", noun: "session", description: "Set the title of a session.")
struct RenameSession {
    /// The session to rename: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?

    /// The new title.
    @Guide(description: "The new title.")
    var title: String
}

extension RenameSession {
    /// Sets the title of the session `id`, or of the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The new title of the session. A corrective for a call with
    ///   no caller, a blank title, an id that names no session or more than
    ///   one session, or another error of the directory.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { _ in SessionChanges(title: title) }
    }
}

/// Pins a session to the Pinned list of this server (`pin session`, D118,
/// D100 (a): the agent can pin too).
@Generable
@Operation(
    verb: "pin", noun: "session",
    description: """
        Pin a session: it shows in the Pinned list of the user on this Mac. A second pin keeps its place.
        """)
struct PinSession {
    /// The session to pin: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?
}

extension PinSession {
    /// Pins the session `id`, or the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The pin state of the session after the call, or a
    ///   corrective.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { _ in SessionChanges(pinned: true) }
    }
}

/// Removes a session from the Pinned list of this server (`unpin session`,
/// D118, D100 (a)).
@Generable
@Operation(
    verb: "unpin", noun: "session",
    description: "Unpin a session: it goes out of the Pinned list of the user on this Mac.")
struct UnpinSession {
    /// The session to unpin: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?
}

extension UnpinSession {
    /// Unpins the session `id`, or the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The pin state of the session after the call, or a
    ///   corrective.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { _ in SessionChanges(pinned: false) }
    }
}

/// Archives a session (`remove session`, TestudoApp D250). It is
/// ``ArchiveSession`` with the name of the catalog contract, and it deletes
/// nothing.
@Generable
@Operation(
    verb: "remove", noun: "session",
    description: """
        Archive a session, as `archive session` does: stop its turn and hide it from the lists. The session is \
        archived and not deleted: its transcript and its inbox stay, and `unarchive session` brings it back.
        """)
struct RemoveSession {
    /// The session to archive: its id, its short id or its slug.
    @Guide(description: SessionsToolText.archivedSessionReference)
    var id: String
}

extension RemoveSession {
    /// Archives the session `id`, for the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The answer of ``SessionsToolContext/answerArchive(of:opString:)``.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerArchive(of: id, opString: Self.opString)
    }
}

/// Hides a session from the lists (`archive session`, D68, D72, D204).
@Generable
@Operation(
    verb: "archive", noun: "session",
    description: """
        Archive a session: stop its turn and hide it from the lists. It is not deleted: its transcript and its \
        inbox stay, and `unarchive session` brings it back.
        """)
struct ArchiveSession {
    /// The session to archive: its id, its short id or its slug.
    @Guide(description: SessionsToolText.archivedSessionReference)
    var id: String
}

extension ArchiveSession {
    /// Archives the session `id`, for the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The session, its agent, its folder and the archive
    ///   sentence. A corrective for a call with no caller, a session that is
    ///   archived already, an id that names no session or more than one
    ///   session, or another error of the directory.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerArchive(of: id, opString: Self.opString)
    }
}

/// Shows an archived session in the lists again (`unarchive session`,
/// D204 (c)).
@Generable
@Operation(
    verb: "unarchive", noun: "session",
    description: """
        Unarchive a session: show it again in the lists. It stays a recorded session until a client opens it. \
        Its transcript and its inbox are as they were.
        """)
struct UnarchiveSession {
    /// The archived session: its id, or its short id or its slug, which
    /// name only an archived session.
    @Guide(description: SessionsToolText.unarchivedSessionReference)
    var id: String
}

extension UnarchiveSession {
    /// Unarchives the session `id`, for the caller session. A short id and
    /// a slug of the `id` match only the archived sessions, first in the
    /// folder of the caller, then in all the sessions.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The session, its agent, its folder and the unarchive
    ///   sentence. A corrective for a call with no caller, a session that is
    ///   not archived, an id that names no archived session or more than one
    ///   archived session, or another error of the directory.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { caller in
            SessionChanges(archive: SessionChanges.Archive(archived: false, actor: caller))
        }
    }
}

extension SessionsToolContext {
    /// Archives the session `id` for the caller session, for `archive session`
    /// and `remove session`.
    ///
    /// - Parameters:
    ///   - id: The session reference.
    ///   - opString: The op string of the operation.
    /// - Returns: What ``answerChange(of:opString:_:)`` gives.
    func answerArchive(of id: String, opString: String) async -> String {
        await answerChange(of: id, opString: opString) { caller in
            SessionChanges(archive: SessionChanges.Archive(archived: true, actor: caller))
        }
    }

    /// Starts a new root session, for `add session` and the `addSession` and
    /// `startSession` mutations.
    ///
    /// - Parameters:
    ///   - arguments: The text arguments of the start.
    ///   - starter: The session or the user that starts the session.
    /// - Returns: The new session.
    /// - Throws: ``SessionsRefusal`` for an argument that the tool cannot
    ///   read, and each error of `SessionDirectory.start(_:)`.
    func start(with arguments: SessionStartArguments, by starter: SessionMessageSender) async throws -> SessionSummary {
        try await directory.start(try arguments.request(by: starter))
    }
}
