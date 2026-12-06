import Foundation
import FoundationModelsExtras
import ULID

@testable import FoundationModelsMultitool

/// The error of ``FakeTranscriptMessageSource``.
struct TranscriptReadFailure: Error, CustomStringConvertible {
    /// The text of the failure.
    let description: String
}

/// A fake ``SessionTranscriptMessageSource``: it gives the same messages for
/// each session, and it records each call, so a case can prove that a refused
/// call reads no transcript.
actor FakeTranscriptMessageSource: SessionTranscriptMessageSource {
    /// The messages of each session of this server.
    private let messages: [SessionTranscriptMessage]

    /// The messages of each external session, or `nil` when the fake cannot
    /// count them.
    private let externalMessages: [SessionTranscriptMessage]?

    /// The error of each call, or `nil` for none.
    private let failure: (any Error)?

    /// Each session of this server that a call read, the oldest first.
    private(set) var sessions: [ULID] = []

    /// Each external session that a call read, the oldest first.
    private(set) var externalSessions: [ExternalSessionID] = []

    /// Makes the fake.
    ///
    /// - Parameters:
    ///   - messages: The messages of each session of this server. The default
    ///     is ``transcript``.
    ///   - externalMessages: The messages of each external session. The
    ///     default is `nil`: the fake cannot count them.
    ///   - failure: The error of each call. The default is none.
    init(
        messages: [SessionTranscriptMessage] = transcript, externalMessages: [SessionTranscriptMessage]? = nil,
        failure: (any Error)? = nil
    ) {
        self.messages = messages
        self.externalMessages = externalMessages
        self.failure = failure
    }

    /// Records the session, and gives the messages.
    ///
    /// - Parameter session: The session.
    /// - Returns: The messages.
    /// - Throws: The failure of the fake.
    func messages(of session: ULID) async throws -> [SessionTranscriptMessage] {
        sessions.append(session)
        if let failure {
            throw failure
        }
        return messages
    }

    /// Records the session, and gives the external messages.
    ///
    /// - Parameter session: The external session.
    /// - Returns: The messages, or `nil`.
    /// - Throws: The failure of the fake.
    func messages(ofExternal session: ExternalSessionID) async throws -> [SessionTranscriptMessage]? {
        externalSessions.append(session)
        if let failure {
            throw failure
        }
        return externalMessages
    }

    // MARK: - The fixed messages

    /// One message with the fixed date.
    ///
    /// - Parameters:
    ///   - number: The number.
    ///   - kind: The kind.
    ///   - text: The text.
    ///   - author: The author, or `nil`.
    ///   - title: The title, or `nil`.
    /// - Returns: The message.
    static func message(
        _ number: Int, _ kind: SessionTranscriptMessage.Kind, _ text: String, author: String? = nil,
        title: String? = nil
    ) -> SessionTranscriptMessage {
        SessionTranscriptMessage(
            number: number, entryID: "entry-\(number)", kind: kind, author: author,
            date: SessionsToolFixtures.fixedDate, title: title, text: text)
    }

    /// A transcript with a thought, and with two responses that a tool call
    /// makes two messages.
    static let transcript = [
        message(1, .user, "Fix the parser.", author: "user"),
        message(2, .thought, "The parser fails at a comma.", author: "Coder"),
        message(3, .agent, "I run the tests.", author: "Coder"),
        message(4, .tool, "2 tests failed", title: "swift test"),
        message(5, .agent, "The parser is correct now.", author: "Coder"),
    ]
}
