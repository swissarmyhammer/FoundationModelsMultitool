// The `read message` operation of the `sessions` tool: a GraphQL-only,
// read-only operation (`exposure: .graphQL`). A model does not see it in the
// tool. It is the identity of the text of a message to a session in the
// `sessions` endpoint (`Message.text`). A read marks no message read.
//
// The operation reads the message with `SessionDirectory.message(_:to:)`, as
// the `message` query of the endpoint does, and gives its text
// (`SessionsToolText.messages(of:senders:)`).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import ULID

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
            let senders = try await Self.senderSummaries(of: [message], in: context.directory)
            return SessionsToolText.messages(of: [message], senders: senders)
        } catch {
            return SessionsToolText.corrective(for: error)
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
