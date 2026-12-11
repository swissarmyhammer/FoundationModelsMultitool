// The `read message` operation of the `sessions` tool: a GraphQL-only,
// read-only operation (`exposure: .graphQL`). A model does not see it in the
// tool. It is the identity of the text of a message to a session in the
// `sessions` endpoint (`Message.text`), so that a check of the gate gets a
// read of that text with the facts of one declaration. A read marks no
// message read, so the operation has no `change` fact, and it is not `read
// inbox`, which marks the messages read.
//
// The operation reads the message with `SessionDirectory.message(_:to:)`, as
// the `message` query of the endpoint does, and gives the text of the inbox
// of the tool for it (`SessionsToolText.inbox(of:senders:)`).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// Reads one message to a session, read or not read, and marks nothing read
/// (`read message`). Only GraphQL has it.
@Generable
@Operation(
    verb: "read", noun: "message",
    description: "Read one message to a session, read or not read. The read marks no message read.",
    isReadOnly: true, exposure: .graphQL)
struct ReadMessage {
    /// The id of the message.
    @Guide(description: "The id of the message.")
    var id: String

    /// The session that got the message.
    @Guide(description: "The id of the session that got the message.")
    var sessionId: String
}

extension ReadMessage {
    /// The arguments of a read of a transcript, in the names of `read
    /// message`: the `id` of `read message` is a message, so the session of the
    /// read is its `sessionId`, and there is no `id`.
    ///
    /// The check of a GraphQL field and the check of a call of the tool both
    /// give `read message` these arguments.
    ///
    /// - Parameter argumentsJSON: The arguments of the read, a JSON object
    ///   with the session as `id`, or as `session` for a search.
    /// - Returns: The arguments, with the session as `sessionId` when the
    ///   read names one.
    static func argumentsJSON(ofSessionRead argumentsJSON: String) -> String {
        var arguments = ArgumentsObject.object(of: argumentsJSON)
        // A search of one session names it `session`, where its rename did not make it `id`.
        let session = arguments.removeValue(forKey: "id") ?? arguments["session"]
        arguments["session"] = nil
        if let session {
            arguments[SessionsToolText.sessionIDParameter] = session
        }
        return ArgumentsObject.json(arguments)
    }

    /// Gives the message, or a corrective when no message to the session has
    /// the id.
    ///
    /// - Parameter context: The context of the tool.
    /// - Returns: The text of the message, or the corrective.
    func execute(in context: SessionsToolContext) async throws -> String {
        do {
            let session = try SessionsToolInput.requiredSessionID(
                sessionId, parameter: SessionsToolText.sessionIDParameter)
            guard let message = try await context.directory.message(try SessionsToolInput.messageID(id), to: session)
            else {
                return SessionsToolText.noMessage
            }
            let senders = try await ReadInbox.senderSummaries(of: [message], in: context.directory)
            return SessionsToolText.inbox(of: [message], senders: senders)
        } catch {
            return SessionsToolText.corrective(for: error)
        }
    }
}
