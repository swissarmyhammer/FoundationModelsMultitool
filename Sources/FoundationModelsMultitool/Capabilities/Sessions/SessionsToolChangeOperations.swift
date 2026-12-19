// The change operations of the `sessions` tool: `add session`,
// `tag session` and `untag session` (session.md section 8, D68, D72, D90,
// TestudoApp D250). The title and the pin are fields of `edit session`, and
// the Trash is in `SessionsToolTrashOperations.swift`.
//
// Each operation acts for the caller session: a call with no caller gives a
// corrective, as section 8.2 says. Each answer is plain text, and each error
// is a corrective text, never a thrown model error:
// ``SessionsToolContext/answer(asCallerOf:_:)`` catches each error and gives
// ``SessionsToolText/corrective(for:)``. A `noLauncher` error of the directory
// is such a corrective.
//
// The work of the start is the one start path in
// `SessionStartArguments.swift`, which a send to `@<agent>` takes too, and the
// work of each other change is in `SessionsToolEditOperation.swift`. The mutations of the `sessions` endpoint
// call the same work (MT-10): the tool op and its mutation change the
// directory the same way, and refuse a call with the same corrective.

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
        Start a new session of an agent, which does the work of your first message in the background and can change \
        files. Its reply comes to you as a message. The user sees it in the Sessions window; no tab opens.
        """, exposure: .graphQL)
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
            Optional. The absolute path of the existing folder of the new session. ~ expands, and . is refused. The \
            default is your folder.
            """)
    var folder: String?

    /// The first message of the new session.
    @Guide(description: SessionsToolText.messageText)
    @OperationParam(aliases: ["firstMessage", "prompt", "text"])
    var message: String

    /// The tags of the new session.
    @Guide(description: "Optional. The tags of the new session. \(SessionsToolText.tagRule)")
    var tags: [String]?

    /// The title of the new session.
    @Guide(description: SessionsToolText.optionalTitle)
    var title: String?
}

extension AddSession {
    /// Starts the session, started by the caller, with the origin `tool`. A
    /// start by a model opens no tab (D90). The person gets a notice that the
    /// agent added the session (D78 (c)).
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The new session, its agent and its folder. A corrective for
    ///   a call with no caller, a relative `folder`, a blank `message`, a server
    ///   with no launcher, an unknown agent, or another error of the
    ///   directory.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { callerID in
            let arguments = try SessionStartArguments(
                agent: agent, folder: folder, message: message, tags: tags, title: title)
            let started = try await context.start(with: arguments, by: .session(callerID))
            context.sessions.noteChange(of: started, as: .added)
            return SessionsToolText.started(started)
        }
    }
}

/// Adds tags to a session (`tag session`).
@Generable
@Operation(
    verb: "tag", noun: "session",
    description: """
        Add tags to a session, so that a message to one of these tags can reach it. Gives the tags that the \
        session has after the call.
        """, exposure: .graphQL)
struct TagSession {
    /// The session to tag: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?

    /// The tags to add.
    @Guide(description: "The tags to add. \(SessionsToolText.tagRule)")
    var tags: [String]
}

extension TagSession {
    /// Adds the tags to the session `id`, or to the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The tags of the session after the call, or a corrective.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { _ in SessionChanges(tags: SessionChanges.Tags(add: tags, remove: nil)) }
    }
}

/// Removes tags from a session (`untag session`).
@Generable
@Operation(
    verb: "untag", noun: "session",
    description: """
        Remove tags from a session, so that a message to one of these tags does not reach it. Gives the tags that \
        the session has after the call.
        """, exposure: .graphQL)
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
        await context.answerChange(of: id, opString: Self.opString) { _ in SessionChanges(tags: SessionChanges.Tags(add: nil, remove: tags)) }
    }
}
