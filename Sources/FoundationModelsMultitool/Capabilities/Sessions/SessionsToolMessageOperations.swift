// The message operations of the `sessions` tool: `send message` and
// `reply message` (session.md sections 8.2, 9 and 10).
//
// Each operation acts for the caller session: a call with no caller gives a
// corrective, as section 8.2 says. The directory applies the address rules,
// the delivery rules and the loop guards; the tool reads the address, sends
// through `SessionDirectory.send(_:)`, and gives one line for each receipt.
// An agent address is no send of the directory: it starts the agent through
// the one start path in `SessionStartArguments.swift`.
// A send that no target took is a corrective that names each reason, and an
// error of the directory is a corrective, never a thrown model error:
// ``SessionsToolContext/answer(asCallerOf:_:)`` catches each error and gives
// ``SessionsToolText/corrective(for:)``.
//
// The work of each send and of each mark is in the extension of
// ``SessionsToolContext`` at the end of this file, which the `sendMessage`,
// `replyMessage` and `updateMessage` mutations of the `sessions` endpoint call
// too (MT-10).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import ULID

/// Sends a message to one session, to an agent, or to a tag
/// (`send message`, D199).
@Generable
@Operation(
    verb: "send", noun: "message",
    description: """
        Send a message that cannot be taken back, which can start a turn of each target, or a new session of an \
        agent. Name one session with @<id>, @<short id> or @<slug>; the slug is made from the name of the session. \
        An agent is a session: @<agent name> reaches the session with that slug, and starts a new session of the \
        agent when no session has it. #tag reaches each live session with the tag. Gives what happened at each \
        target.
        """, exposure: .both)
struct SendMessage {
    /// The address of the message.
    @Guide(
        description: """
            The address. One session: @<id>, <id>, @<short id>, <short id> or @<slug> (a short id or a slug \
            looks in the folder of your session first). @<agent name> with no session of that slug starts that \
            agent. #tag: each live session with the tag, but not yours.
            """)
    var to: String

    /// The text of the message.
    @Guide(description: SessionsToolText.messageText)
    var message: String
}

extension SendMessage {
    /// Sends the message from the caller to each session that `to` names.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: One line for each receipt. A corrective for a call with no
    ///   caller, a blank message, an address in no form, a send that no
    ///   target took, or an error of the directory.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { callerID in
            let sender = SessionMessageSender.session(callerID)
            let address = try await context.sessions.messageAddress(to, from: sender)
            return SessionsToolText.receipts(try await context.send(text: message, to: address, from: sender))
        }
    }
}

/// Answers a message that the caller got (`reply message`).
@Generable
@Operation(
    verb: "reply", noun: "message",
    description: """
        Reply to the session that sent you a message, with a message that cannot be taken back and can start a turn \
        there. Gives what happened at the target.
        """, exposure: .both)
struct ReplyMessage {
    /// The id of the message to answer.
    @Guide(description: "The id of a message that you got, from the field `messages` of the group `sessions` of the `graphql` tool.")
    var inReplyTo: String

    /// The text of the reply.
    @Guide(description: SessionsToolText.messageText)
    var message: String
}

extension ReplyMessage {
    /// Sends the reply to the session that sent the message `inReplyTo`,
    /// with `inReplyTo` in its record.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: One line for each receipt. A corrective for a call with no
    ///   caller, a text that is not a message id, an id that no message to
    ///   the caller has, a message from the user, a blank message, a send
    ///   that no target took, or an error of the directory.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { callerID in
            let original = try await context.replyTarget(of: inReplyTo, to: callerID)
            let receipts = try await context.send(
                text: message, to: .session(original.sender), inReplyTo: original.id, from: .session(callerID))
            return SessionsToolText.receipts(receipts)
        }
    }
}

extension SessionsToolContext {
    /// The mark of the `updateMessage` mutation.
    ///
    /// - Parameters:
    ///   - text: The text of the id of the message.
    ///   - read: The `read` of the call. Only `true` makes a mark.
    ///   - upTo: True to mark each unread message before the message too, or
    ///     `nil` for false.
    /// - Returns: The mark.
    /// - Throws: ``SessionsRefusal`` for `read` false and for a text that is
    ///   not a message id.
    static func readMark(of text: String, read: Bool, upTo: Bool?) throws(SessionsRefusal) -> SessionMessageMark {
        guard read else {
            throw SessionsRefusal(.invalidSession, SessionsToolText.unreadMark)
        }
        let id = try SessionsToolInput.messageID(text)
        return upTo == true ? .throughMessage(id) : .message(id)
    }

    /// Checks that the agent marks only the messages to its own session.
    ///
    /// - Parameters:
    ///   - recipient: The session that got the messages to mark.
    ///   - callerID: The caller session.
    /// - Throws: ``SessionsRefusal`` when `recipient` is not the caller
    ///   session.
    static func requireCaller(_ recipient: ULID, callerID: ULID) throws(SessionsRefusal) {
        guard recipient == callerID else {
            throw SessionsRefusal(.invalidSession, SessionsToolText.notCallerMessages(recipient, callerID: callerID))
        }
    }

    /// Marks the messages of `mark` to `recipient` read, for the
    /// `updateMessage` mutation. A marked message never starts a turn.
    ///
    /// - Parameters:
    ///   - mark: The messages to mark.
    ///   - recipient: The session that got the messages.
    /// - Returns: The messages that the call made read, the oldest first,
    ///   each with its read flag set.
    /// - Throws: `SessionDirectoryError.unknownMessage` when no message to
    ///   `recipient` has the id of the mark, and each other error of
    ///   `SessionDirectory.markRead(_:of:)`.
    func markRead(_ mark: SessionMessageMark, of recipient: ULID) async throws -> [SessionMessage] {
        try await directory.markRead(mark, of: recipient).map { message in
            var marked = message
            marked.isRead = true
            return marked
        }
    }

    /// Sends `text` from `sender` to `address`, for `send message`,
    /// `reply message` and the `sendMessage` and `replyMessage` mutations.
    ///
    /// The address of an agent comes from `@<name>` that names no session
    /// (D199 (e)). It starts a session of the agent through the one start
    /// path, ``start(with:by:)``, with `text` as its first message, and
    /// `sourceSession` and `inReplyTo` as the source and the reply of that
    /// message. It gives one `started` receipt for the new session, with the
    /// id of the first mail of a root start. The launcher of the
    /// directory is the agent catalog: when no agent folder has the name, the
    /// send refuses with the corrective that no session and no agent has the
    /// name.
    ///
    /// - Parameters:
    ///   - text: The text of the message.
    ///   - address: The target of the message.
    ///   - inReplyTo: The id of the message that this one answers, or `nil`.
    ///   - sender: The session or the user that sends the message.
    ///   - sourceSession: The session in which the user wrote the message
    ///     (D199 (f)), or `nil`. Only a user sender uses it. The default is
    ///     `nil`.
    /// - Returns: One receipt for each target.
    /// - Throws: ``SessionsRefusal`` for a blank text, for an agent name that
    ///   no agent has and for a tag outside the tag rule, and each other error
    ///   of `SessionDirectory.send(_:)` and of ``start(with:by:)``.
    func send(
        text: String, to address: SessionAddress, inReplyTo: MailID? = nil, from sender: SessionMessageSender,
        sourceSession: ULID? = nil
    ) async throws -> [SessionSendReceipt] {
        let body = try SessionsToolInput.requiredText(text, parameter: SessionsToolText.messageParameter)
        do {
            switch address {
            case .agent(let agentID, let folder):
                let arguments = SessionStartArguments(
                    agent: .agent(agentID), folder: StartFolder(folder), message: body, tags: [], title: .untitled,
                    source: SessionStartSource(sourceSession), reply: SessionStartReply(inReplyTo))
                return [try await startedReceipt(of: arguments, by: sender)]
            case .session, .tag:
                return try await directory.send(
                    OutgoingSessionMessage(
                        from: sender, to: address, text: body, inReplyTo: inReplyTo, sourceSession: sourceSession))
            }
        } catch SessionDirectoryError.unknownAgent(let name, let nearNames) {
            throw SessionsRefusal(.unknownAgent, SessionsToolText.noSessionOrAgent(name, nearNames: nearNames))
        } catch SessionDirectoryError.invalidTag(let tag) {
            throw SessionsRefusal(
                .invalidSession, SessionsToolText.invalidTag(tag, parameter: SessionsToolText.toParameter))
        }
    }

    /// Starts a session of an agent for a send to its address, through the
    /// one start path, and gives the receipt of the start.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the start: the agent and the folder of
    ///     the address, the text of the message as the first message, and the
    ///     source session and the reply of the message.
    ///   - sender: The session or the user that sends the message.
    /// - Returns: The `started` receipt, with the new session as its target,
    ///   and the id of the first mail when the first message is mail (a root
    ///   start). The first message of a sub-agent is the prompt of the host,
    ///   which has no id.
    /// - Throws: Each error of ``start(with:by:)``.
    private func startedReceipt(
        of arguments: SessionStartArguments, by sender: SessionMessageSender
    ) async throws -> SessionSendReceipt {
        let started = try await start(with: arguments, by: sender)
        switch started.firstMessage {
        case .mail(let id):
            return SessionSendReceipt(messageID: id, target: started.summary.id, outcome: .started)
        case .hostPrompt:
            return SessionSendReceipt(target: started.summary.id, outcome: .started)
        }
    }

    /// The message that a reply answers, and the session that sent it, for
    /// `reply message` and the `replyMessage` mutation.
    ///
    /// - Parameters:
    ///   - text: The text of the id of the message.
    ///   - recipient: The session that got the message.
    /// - Returns: The id of the message, and the session that sent it, which
    ///   the reply goes to.
    /// - Throws: ``SessionsRefusal`` for a text that is not a message id or
    ///   a message from the user, ``SessionsUnknownMessage`` for an id that
    ///   no message to `recipient` has, and each error of `message(_:to:)`.
    func replyTarget(of text: String, to recipient: ULID) async throws -> (id: MailID, sender: ULID) {
        let originalID = try SessionsToolInput.messageID(text)
        guard let original = try await directory.message(originalID, to: recipient) else {
            throw SessionsUnknownMessage(id: originalID)
        }
        guard case .session(let sender) = original.from else {
            throw SessionsRefusal(.userMessage, SessionsToolText.replyToUser(originalID))
        }
        return (originalID, sender)
    }
}
