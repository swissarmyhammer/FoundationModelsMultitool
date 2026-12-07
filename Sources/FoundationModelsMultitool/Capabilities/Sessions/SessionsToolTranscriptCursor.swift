// `TranscriptCursor` — the cursor of a page of `read session` and of
// `read external session` (^p0ja6sb).
//
// The number of a message or of a turn is a place, and a place can change: a
// resume can write the history again (the contract of
// `SessionTranscriptMessageSource`), and the host of an external session can
// write its file again. Thus a cursor also holds a check: a hash of the read,
// of its session, and of the item that the cursor depends on. A read with the
// cursor makes the check again, and refuses the cursor with `INVALID_CURSOR`
// when the item is not there any more. A transcript that only grows keeps each
// cursor.
//
// A cursor of a message depends on the next message: its entry id, else its
// kind, its date, its author, its title and its text, together with the
// message before it in the transcript. Thus an equal message at another place
// does not pass the check, unless the message before it is equal too. A cursor
// of a turn depends on the last turn that the page gives: its full text and the
// time of each of its entries. The next turn is not complete when the read
// stops.

import Foundation
import FoundationModelsExtras

/// The cursor of a page of a read of a transcript. The model sees it as one
/// opaque text.
struct TranscriptCursor: Sendable, Equatable {
    /// What the cursor counts.
    enum Kind: Character, Sendable {
        /// The messages of `read session`, or of `read external session` with
        /// an offset or an entry.
        case message = "m"

        /// The turns of `read external session`.
        case turn = "t"
    }

    /// What the cursor counts.
    let kind: Kind

    /// The number of the next message or of the next turn, from 1.
    let number: Int

    /// The check of the read, of its session and of the item that the cursor
    /// depends on.
    let check: String

    /// The character between the number and the check in the text.
    private static let separator: Character = "."

    /// The number of the parts of the text after its mark: the number and
    /// the check.
    private static let partCount = 2

    /// The FNV-1a offset basis of 64 bits.
    private static let hashBasis: UInt64 = 0xcbf2_9ce4_8422_2325

    /// The FNV-1a prime of 64 bits.
    private static let hashPrime: UInt64 = 0x0000_0100_0000_01b3

    /// The radix of the text of the check.
    private static let checkRadix = 16

    /// What the check of a message with no entry id reads in place of the
    /// message before it, for the first message.
    private static let noMessageBefore = "start"

    /// Makes the cursor of the page before `next`.
    ///
    /// - Parameters:
    ///   - next: The first message of the next page.
    ///   - page: A page of the transcript, which gives the message before
    ///     `next`.
    ///   - scope: The read and its session (``scope(ofSession:)``).
    /// - Returns: The cursor.
    static func before(_ next: SessionTranscriptMessage, in page: TranscriptPage, scope: String) -> TranscriptCursor {
        let anchor = anchor(of: next, after: page.message(before: next))
        return TranscriptCursor(kind: .message, number: next.number, check: check(scope, .message, anchor))
    }

    /// Makes the cursor of the page after `last`.
    ///
    /// - Parameters:
    ///   - last: The last turn of the page.
    ///   - scope: The read and its session (``scope(ofExternal:)``).
    /// - Returns: The cursor.
    static func after(_ last: ExternalSessionReading.Turn, in scope: String) -> TranscriptCursor {
        TranscriptCursor(kind: .turn, number: last.number + 1, check: check(scope, .turn, anchor(of: last)))
    }

    /// The scope of a read of a session of this server.
    ///
    /// - Parameter session: The session.
    /// - Returns: The scope.
    static func scope(ofSession session: String) -> String {
        "read session \(session)"
    }

    /// The scope of a read of an external session.
    ///
    /// - Parameter session: The session.
    /// - Returns: The scope.
    static func scope(ofExternal session: ExternalSessionID) -> String {
        "read external session \(session.source) \(session.sourceID)"
    }

    /// Reads the cursor of a call.
    ///
    /// - Parameter text: The `cursor` argument, or `nil`. A text with only
    ///   space is no cursor.
    /// - Returns: The cursor, or `nil` for no cursor.
    /// - Throws: ``SessionsRefusal`` with the code `INVALID_CURSOR` when the
    ///   text does not have the form of a cursor of a read.
    static func read(_ text: String?) throws(SessionsRefusal) -> TranscriptCursor? {
        guard let text = SessionsToolInput.nonBlank(text) else {
            return nil
        }
        let parts = text.dropFirst().split(separator: separator, omittingEmptySubsequences: false)
        guard let mark = text.first, let kind = Kind(rawValue: mark), parts.count == partCount,
            let number = Int(parts[0]), number >= 1, !parts[1].isEmpty
        else {
            throw refusal(text)
        }
        return TranscriptCursor(kind: kind, number: number, check: String(parts[1]))
    }

    /// The text of the cursor.
    var text: String {
        "\(kind.rawValue)\(number)\(Self.separator)\(check)"
    }

    /// The number of the next message, or `nil` for a cursor of a turn.
    var message: Int? {
        kind == .message ? number : nil
    }

    /// The number of the next turn, or `nil` for a cursor of a message.
    var turn: Int? {
        kind == .turn ? number : nil
    }

    /// Makes the check again with the first message of the page.
    ///
    /// - Parameters:
    ///   - page: The page that the read gives.
    ///   - scope: The read and its session.
    /// - Throws: ``SessionsRefusal`` with the code `INVALID_CURSOR` when the
    ///   first message of the page is not the message of the cursor.
    func verify(_ page: TranscriptPage, in scope: String) throws(SessionsRefusal) {
        guard let first = page.messages.first, first.number == number,
            Self.before(first, in: page, scope: scope) == self
        else {
            throw Self.refusal(text)
        }
    }

    /// Makes the check again with the turn before the page.
    ///
    /// - Parameters:
    ///   - previous: The turn before the first turn of the page, or `nil`.
    ///   - scope: The read and its session.
    /// - Throws: ``SessionsRefusal`` with the code `INVALID_CURSOR` when the
    ///   turn is not the turn of the cursor.
    func verify(previous: ExternalSessionReading.Turn?, in scope: String) throws(SessionsRefusal) {
        guard let previous, previous.number + 1 == number, Self.after(previous, in: scope) == self else {
            throw Self.refusal(text)
        }
    }

    /// The refusal of a cursor.
    ///
    /// - Parameter text: The cursor of the call.
    /// - Returns: The refusal.
    private static func refusal(_ text: String) -> SessionsRefusal {
        SessionsRefusal(.invalidCursor, SessionsToolText.transcriptInvalidCursor(text))
    }

    /// The text that a cursor of a message depends on.
    ///
    /// An entry id is stable and unique in its session, so it is enough. A
    /// message with no entry id also needs the message before it.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - previous: The message before it in the transcript, or `nil` for
    ///     the first message.
    /// - Returns: The text.
    private static func anchor(
        of message: SessionTranscriptMessage, after previous: SessionTranscriptMessage?
    ) -> String {
        guard message.entryID == nil else {
            return facts(of: message)
        }
        return [facts(of: message), previous.map(facts(of:)) ?? noMessageBefore].joined(separator: "\n")
    }

    /// The facts of a message that a check reads.
    ///
    /// - Parameter message: The message.
    /// - Returns: Its entry id, else its kind, its date, its author, its title
    ///   and its text.
    private static func facts(of message: SessionTranscriptMessage) -> String {
        if let entryID = message.entryID {
            return "entry \(entryID)"
        }
        let date = message.date.map { "\($0.timeIntervalSinceReferenceDate)" }
        return [message.kind.rawValue, date ?? "", message.author ?? "", message.title ?? "", message.text]
            .joined(separator: "\n")
    }

    /// The text that a cursor of a turn depends on.
    ///
    /// - Parameter turn: The turn.
    /// - Returns: Its full text and the time of each of its entries.
    private static func anchor(of turn: ExternalSessionReading.Turn) -> String {
        (turn.lines + turn.dates.map { "\($0.timeIntervalSinceReferenceDate)" }).joined(separator: "\n")
    }

    /// The check of a cursor: the FNV-1a hash of 64 bits of its parts, which
    /// is the same in each process.
    ///
    /// - Parameters:
    ///   - scope: The read and its session.
    ///   - kind: What the cursor counts.
    ///   - anchor: The text of the item that the cursor depends on.
    /// - Returns: The check.
    private static func check(_ scope: String, _ kind: Kind, _ anchor: String) -> String {
        let hash = "\(scope)\n\(kind.rawValue)\n\(anchor)".utf8.reduce(hashBasis) { ($0 ^ UInt64($1)) &* hashPrime }
        return String(hash, radix: checkRadix)
    }
}
