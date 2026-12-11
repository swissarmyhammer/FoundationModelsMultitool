// The text of the message operations of the `sessions` tool: the answers of
// `send message` and `reply message`, and their correctives (session.md
// sections 8.2, 9 and 10), and the correctives of the `updateMessage`
// mutation of the endpoint.
//
// The answer gives one line for each receipt of the directory. When no target
// took the message, the answer is a corrective: it says so first, and each
// line names the reason of its refusal, as session.md section 10.3 says.

import Foundation
import FoundationModelsExtras
import ULID

extension SessionsToolText {
    /// The note that the directory gives to a `sent` receipt to a target in
    /// its Trash (D204). The directory does not refuse such a target: the
    /// message waits in its inbox. The tool and the endpoint give the note as
    /// the directory gives it.
    static let trashedReason = "trashed"

    /// The sentence of a `sent` receipt with the note ``trashedReason``: the
    /// message waits in the inbox of the session in the Trash (D204).
    static let trashedNoteSentence =
        "The session is in the Trash. The message waits in its inbox until the user restores and opens it."

    /// The first sentence of an answer in which no target took the message.
    static let notSentSentence = "The message was not sent."

    /// The answer of a send that gave no receipt.
    static let noTargetSentence = "No session took the message."

    /// The answer of `read message` when no message to the session has the
    /// id.
    static let noMessage = "No message to the session has the id."

    /// The name of the target of a receipt with no target session.
    private static let unnamedTarget = "the target"

    /// The reason of a refusal whose receipt gives none.
    private static let noReason = "the directory gave no reason."

    /// The forms of a message address, for the corrective of a text in no
    /// form.
    static let addressForms = """
        one session as @<id>, <id>, @<short id>, <short id> or @<slug> (an agent name that no session has \
        starts a new session of that agent), or #tag for each live session with the tag
        """

    /// The code-mode verb of `read inbox`, which each corrective about a
    /// message id names.
    static var readInboxVerb: String {
        codeModeVerb(of: ReadInbox.self)
    }

    /// The code-mode verb of `send message`, which the corrective of an
    /// unknown message names.
    static var sendMessageVerb: String {
        codeModeVerb(of: SendMessage.self)
    }

    /// The sentence that tells how to find the id of a message.
    private static var findMessageSentence: String {
        "Call \(readInboxVerb) (op `\(ReadInbox.opString)`) to get the id of a message."
    }

    /// The answer of `send message` and `reply message`: one line for each
    /// receipt. When no receipt took the message, ``notSentSentence`` comes
    /// first. A target in the Trash does not refuse a message (D204), so a
    /// refusal gets no advice after its line.
    ///
    /// - Parameter receipts: The receipts of the send.
    /// - Returns: The answer.
    static func receipts(_ receipts: [SessionSendReceipt]) -> String {
        guard !receipts.isEmpty else {
            return noTargetSentence
        }
        let lines = receipts.map(line(for:))
        guard receipts.allSatisfy({ $0.outcome == .refused }) else {
            return lines.joined(separator: "\n")
        }
        return ([notSentSentence] + lines).joined(separator: "\n")
    }

    /// The corrective of a reference that names more than one session (D199
    /// (d), D200 (e)): the call did nothing, and it gives the number of the
    /// matches and the id of each one. A match in `shown` shows with its name
    /// and its folder too.
    ///
    /// - Parameters:
    ///   - reference: The reference, as written.
    ///   - matches: The sessions that match.
    ///   - shown: The ids of the matches whose name and folder the caller
    ///     can read.
    ///   - outcome: The sentence that tells what the call did not do:
    ///     ``notSentSentence`` for a message, ``notChangedSentence`` for a
    ///     session operation.
    /// - Returns: The corrective.
    static func ambiguousReference(
        _ reference: String, matches: [SessionSummary], showing shown: Set<ULID>, outcome: String
    ) -> String {
        let lines = matches.map { match in
            shown.contains(match.id)
                ? singleLine("- \(match.id): folder \(word: match.workingDirectory.path), name \(name(of: match))")
                : singleLine("- \(match.id)")
        }
        let count = CountedNoun.text(matches.count, singular: "session", plural: "sessions")
        let heading = singleLine(
            """
            \(reference) names more than one session: \(own: count). \(own: outcome) \
            Give the id or the short id of one of these sessions:
            """)
        return ([heading] + lines).joined(separator: "\n")
    }

    /// The corrective of `@<name>` when no session and no agent has the name
    /// (D199 (e), (h)).
    ///
    /// - Parameters:
    ///   - name: The name after the `@`.
    ///   - nearNames: The agents with a near name.
    /// - Returns: The corrective, which names `list`.
    static func noSessionOrAgent(_ name: String, nearNames: [String]) -> String {
        let near = nearSentence(nearNames, label: "Agents with a near name")
        return singleLine(
            """
            No session and no agent has the name \(name). \(own: notSentSentence)\(near) \(own: findSessionSentence)
            """)
    }

    /// The corrective of a text that names no message address.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - reason: Why the text is not an address, or `nil` for no reason.
    /// - Returns: The corrective, which names each form.
    static func notAnAddress(_ text: String, because reason: String? = nil) -> String {
        let why = reason.map { ": \($0)" } ?? ""
        return singleLine(
            "\(text) is not a message address\(own: why). Give \(own: addressForms). \(own: findSessionSentence)")
    }

    /// The corrective of a message address with no `@` that is the short id of
    /// no session: for example a folder, or the short id of a session in the
    /// Trash.
    ///
    /// - Parameter text: The address.
    /// - Returns: The corrective, which names each form of an address.
    static func notAShortID(_ text: String) -> String {
        notAnAddress(
            text, because: "it has no @, and it is the short id of no session that you can see and that is not in the Trash")
    }

    /// The corrective of a text that is not a message id.
    ///
    /// - Parameter text: The text.
    /// - Returns: The corrective, which names `readInbox`.
    static func notAMessageID(_ text: String) -> String {
        singleLine("\(text) is not a message id. A message id is a ULID of 26 characters. \(own: findMessageSentence)")
    }

    /// The corrective of a reply to an id that no message to the caller has.
    ///
    /// - Parameter id: The id.
    /// - Returns: The corrective, which names `readInbox` and `sendMessage`.
    static func unknownMessage(_ id: MailID) -> String {
        """
        You got no message with the id \(id). \(findMessageSentence) \
        To write to a session with no message to answer, call \(sendMessageVerb).
        """
    }

    /// The corrective of a mark with `read` false: no call makes a message
    /// unread.
    static let unreadMark = """
        read false is not permitted: a read message cannot become unread. Give read true to mark a message read.
        """

    /// The corrective of a mark by the agent of the messages to a session
    /// that is not its caller session.
    ///
    /// - Parameters:
    ///   - recipient: The session that `sessionId` names.
    ///   - callerID: The caller session.
    /// - Returns: The corrective, which names the caller session.
    static func notCallerMessages(_ recipient: ULID, callerID: ULID) -> String {
        """
        sessionId is \(recipient.ulidString), but you can mark only the messages to your own session \
        \(callerID.ulidString). Remove sessionId, or give the id of your own session.
        """
    }

    /// The corrective of a reply to a message from the user.
    ///
    /// - Parameter id: The id of the message.
    /// - Returns: The corrective.
    static func replyToUser(_ id: MailID) -> String {
        """
        Message \(id) is from the user, not from a session. Answer the user in your own reply in this session; \
        reply message answers only a message from another session.
        """
    }

    /// The line of one receipt: what happened at the target, and the id of
    /// the message when the directory made one.
    ///
    /// - Parameter receipt: The receipt.
    /// - Returns: The line.
    private static func line(for receipt: SessionSendReceipt) -> String {
        let target = receipt.target.map { "session \($0.ulidString)" }
        let session = target ?? unnamedTarget
        let messageID = receipt.messageID.map { " Message id \($0)." } ?? ""
        switch receipt.outcome {
        case .delivered:
            return "- Delivered to \(session): it was idle, and the message starts a turn.\(messageID)"
        case .queued:
            return "- Queued for \(session): it works, and the message waits for the end of its turn.\(messageID)"
        case .started:
            return "- Started \(session) with the message as its first message. \(startSentence)\(messageID)"
        case .refused:
            let refuser: SessionsToolLine = receipt.target.map { " by session \($0)" } ?? ""
            let reason: SessionsToolLine = receipt.reason.map { "\($0)" } ?? "\(own: noReason)"
            return singleLine("- Refused\(refuser): \(reason)")
        case .sent:
            let written =
                "- Sent to \(session): the message is written to the inbox of the session and not yet delivered."
            return written + note(of: receipt) + messageID
        }
    }

    /// The note of a `sent` receipt, after the outcome of its line: the
    /// sentence of the note ``trashedReason``, or nothing.
    ///
    /// - Parameter receipt: The `sent` receipt.
    /// - Returns: The note with a space before it, or an empty text.
    private static func note(of receipt: SessionSendReceipt) -> String {
        receipt.reason == trashedReason ? " \(trashedNoteSentence)" : ""
    }
}
