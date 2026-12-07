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

    /// The entry id of the message with a number.
    ///
    /// - Parameter number: The number.
    /// - Returns: The entry id.
    static func entryID(_ number: Int) -> String {
        "entry-\(number)"
    }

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
            number: number, entryID: entryID(number), kind: kind, author: author,
            date: SessionsToolFixtures.fixedDate, title: title, text: text)
    }

    /// ``transcript`` with no entry id at some messages.
    ///
    /// - Parameter numbers: The numbers of the messages with no entry id.
    /// - Returns: The messages.
    static func transcript(withNoEntryAt numbers: Set<Int>) -> [SessionTranscriptMessage] {
        transcript.map { message in
            var message = message
            message.entryID = numbers.contains(message.number) ? nil : message.entryID
            return message
        }
    }

    /// The number of the prompt in ``transcript``.
    static let promptNumber = 1

    /// The number of the thought in ``transcript``.
    static let thoughtNumber = 2

    /// The number of the response before the tool call in ``transcript``.
    static let firstResponseNumber = 3

    /// The number of the tool call in ``transcript``.
    static let toolNumber = 4

    /// The number of the response after the tool call in ``transcript``.
    static let lastResponseNumber = 5

    /// The texts that a reader can take for the end of a line.
    static let lineBreaks = [
        "\n", "\r", "\r\n", "\u{0B}", "\u{0C}", "\u{1C}", "\u{1D}", "\u{1E}", "\u{85}", "\u{2028}", "\u{2029}",
    ]

    /// A transcript with a thought, and with two responses that a tool call
    /// makes two messages.
    static let transcript = [
        message(promptNumber, .user, "Fix the parser.", author: "user"),
        message(thoughtNumber, .thought, "The parser fails at a comma.", author: "Coder"),
        message(firstResponseNumber, .agent, "I run the tests.", author: "Coder"),
        message(toolNumber, .tool, "2 tests failed", title: "swift test"),
        message(lastResponseNumber, .agent, "The parser is correct now.", author: "Coder"),
    ]
}
