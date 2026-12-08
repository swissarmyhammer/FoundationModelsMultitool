// The text of the `read session` operation of the `sessions` tool, and of
// `read external session` with an `offset`: the messages of a page, and the
// correctives of a read.
//
// The text of each message stands in a fence that the text cannot close, and
// the author and the title are JSON strings. Thus no part of a message can look
// like the next message or like a fact (`SessionsToolText+Lines.swift`).

import Foundation
import FoundationModelsExtras
import ULID

extension SessionsToolText {
    /// What the mark of a cut tells for a message of `read session` that does
    /// not fit alone.
    static let restOfMessage = """
        \(SessionsToolPageText.restOfItem) To read it, use \(ExportSession.opString), and read the file in parts.
        """

    /// The `entry` guide of a read of messages.
    static let entryGuide = """
        Optional. The entry id of the first message to give, as a search hit gives it. The number of a message can \
        change later, so it wins over offset. When the session has no such entry, the read gives no message. Do \
        not give it with fromTurn or turns.
        """

    /// The corrective of a read of a transcript on a server whose host gives
    /// no message source.
    static let noMessageSource = """
        This server cannot read the messages of a session: its host gives no message source. Use \
        \(ExportSession.opString) to write the transcript to a file, and read the file.
        """

    /// The corrective of a read that counts messages and turns.
    static let mixedMessagesAndTurns = """
        The parameters offset and entry name a message, and the parameters fromTurn and turns count turns, so a \
        call cannot have the two. Give offset or entry, and limit, or give fromTurn and turns.
        """

    /// The corrective of an offset that is not the number of a message.
    ///
    /// - Parameter offset: The offset of the call.
    /// - Returns: The corrective, which names the parameter and its rule.
    static func invalidOffset(_ offset: Int) -> String {
        """
        The parameter offset is \(offset). It must be \(TranscriptPageRequest.defaultOffset) or more: it is the \
        number of the first message to give.
        """
    }

    /// The corrective of a message source that could not give the messages.
    ///
    /// - Parameters:
    ///   - id: The session.
    ///   - error: The error of the source.
    /// - Returns: The corrective.
    static func readFailed(_ id: ULID, error: any Error) -> String {
        singleLine("The transcript of session \(id) could not be read: \(error: error). Try the call again.")
    }

    /// The corrective of an `offset` or an `entry` for an external session
    /// whose messages the host cannot count.
    ///
    /// - Parameter session: The external session.
    /// - Returns: The corrective, which names `fromTurn` and `turns`.
    static func noExternalMessages(_ session: ExternalSessionID) -> String {
        singleLine(
            """
            This server cannot count the messages of a session of \(word: session.source), so the parameters offset \
            and entry have no meaning for the session \(word: session.sourceID). Give fromTurn and turns.
            """)
    }

    /// The corrective of an `entry` that the session does not have.
    ///
    /// - Parameter unknown: The entry and the session.
    /// - Returns: The corrective.
    static func unknownEntry(_ unknown: SessionsUnknownEntry) -> String {
        singleLine(
            """
            \(unknown.sessionName) has no entry \(word: unknown.entry), so this read gives no message. The history \
            can have new entry ids. Use \(own: SearchSessions.opString) to find the message again, or give only an \
            offset.
            """)
    }

    /// A session of this server, as the start of a sentence.
    ///
    /// - Parameter id: The session.
    /// - Returns: The start of the sentence.
    static func sessionName(_ id: ULID) -> SessionsToolLine {
        "The session \(id)"
    }

    /// A session of another agent, as the start of a sentence.
    ///
    /// - Parameter session: The session.
    /// - Returns: The start of the sentence.
    static func sessionName(_ session: ExternalSessionID) -> SessionsToolLine {
        "The session \(word: session.sourceID) of \(word: session.source)"
    }

    /// The answer of `read session`.
    ///
    /// - Parameters:
    ///   - page: The page of the transcript.
    ///   - summary: The session.
    /// - Returns: The answer.
    static func transcript(_ page: TranscriptPage, of summary: SessionSummary) -> SessionsToolPageText {
        let thoughts: SessionsToolLine = page.request.includesThoughts ? " and thoughts true" : ""
        return transcript(
            page, named: sessionName(summary.id), scope: TranscriptCursor.scope(ofSession: summary.id.ulidString),
            nextCall: "\(own: ReadSession.opString) with id \(summary.id)\(thoughts)",
            thoughtsAdvice: " Give thoughts true to read them.")
    }

    /// The answer of `read external session` with an `offset` or an `entry`.
    ///
    /// - Parameter reading: The page and the facts of the index.
    /// - Returns: The answer, with the facts of the index after the first line.
    static func transcript(_ reading: ExternalTranscriptReading) -> SessionsToolPageText {
        let session = reading.session
        return transcript(
            reading.page, named: sessionName(session), scope: TranscriptCursor.scope(ofExternal: session),
            facts: externalSessionFactLines(reading.summary),
            nextCall: """
                \(own: ReadExternalSession.opString) with source \(word: session.source) and id \
                \(word: session.sourceID)
                """,
            thoughtsAdvice: "")
    }

    /// The text of one page of a transcript: the first line, the facts, each
    /// message, and the cursor of the next page or the end. The first line
    /// also tells when the message at the start is a thought that the read
    /// does not give, and when the entry of the call has another number than
    /// the offset of the call.
    ///
    /// - Parameters:
    ///   - page: The page.
    ///   - name: The session, as the start of a sentence.
    ///   - scope: The read and its session, for the cursor of the next page.
    ///   - facts: The lines after the first line. The default is none.
    ///   - nextCall: The call that reads more, with no cursor.
    ///   - thoughtsAdvice: The sentence that tells how to read the thoughts,
    ///     or an empty text.
    /// - Returns: The text.
    private static func transcript(
        _ page: TranscriptPage, named name: SessionsToolLine, scope: String, facts: [String] = [],
        nextCall: SessionsToolLine,
        thoughtsAdvice: SessionsToolLine
    ) -> SessionsToolPageText {
        let factTexts = facts.isEmpty ? [] : [facts.joined(separator: "\n")]
        guard let first = page.messages.first, let last = page.messages.last else {
            let reason = emptyPageReason(page, thoughtsAdvice: thoughtsAdvice)
            let header = singleLine("\(name) \(reason)\(movedEntrySentence(page))")
            return SessionsToolPageText(text: ([header] + factTexts).joined(separator: "\n\n"), next: nil)
        }
        let hidden: SessionsToolLine =
            page.hidesMessageAtStart
            ? " Message \(page.start) is a thought of the agent, and this read gives no thoughts.\(thoughtsAdvice)"
            : ""
        let range: SessionsToolLine = "messages \(first.number) to \(last.number) of \(page.lastNumber)"
        let header = singleLine("\(name): \(range).\(hidden)\(movedEntrySentence(page))")
        let next = page.nextMessage.map { (message: SessionTranscriptMessage) -> String in
            let cursor = TranscriptCursor.before(message, in: page, scope: scope).text
            return singleLine("More messages follow. To read more, use \(nextCall), cursor \(word: cursor).")
        }
        let tail = next ?? "This is the end of the transcript."
        let notes = [unstableNumberSentence(page.messages)].compactMap(\.self)
        let texts = [header] + factTexts + page.messages.map(block) + notes + [tail]
        return SessionsToolPageText(text: texts.joined(separator: "\n\n"), next: next)
    }

    /// The sentence about the messages that have only a number.
    ///
    /// - Parameter messages: The messages of the page.
    /// - Returns: The sentence, or `nil` when each message has an entry id.
    private static func unstableNumberSentence(_ messages: [SessionTranscriptMessage]) -> String? {
        let numbers = messages.filter { $0.entryID == nil }.map { String($0.number) }
        guard !numbers.isEmpty else {
            return nil
        }
        return "No entry id: message \(numbers.joined(separator: ", ")). After a resume that changes the order, such a "
            + "number can name another message."
    }

    /// The sentence that tells the number of the entry of a call, when the
    /// call also has the offset of another message.
    ///
    /// - Parameter page: The page.
    /// - Returns: The sentence with a space before it, or an empty text.
    private static func movedEntrySentence(_ page: TranscriptPage) -> SessionsToolLine {
        guard let entry = page.request.entry, let offset = page.request.offset, offset != page.start else {
            return ""
        }
        return " The entry \(word: entry) is message \(page.start) now, not message \(offset)."
    }

    /// Why a page has no message.
    ///
    /// - Parameters:
    ///   - page: The page.
    ///   - thoughtsAdvice: The sentence that tells how to read the thoughts,
    ///     or an empty text.
    /// - Returns: The end of the sentence that starts with the session.
    private static func emptyPageReason(
        _ page: TranscriptPage, thoughtsAdvice: SessionsToolLine
    ) -> SessionsToolLine {
        if page.lastNumber == 0 {
            return "has no messages."
        }
        if page.start > page.lastNumber {
            return "has \(page.lastNumber) messages. Give an offset from 1 to \(page.lastNumber)."
        }
        return "has only thoughts of the agent from message \(page.start) to its end.\(thoughtsAdvice)"
    }

    /// The block of one message: `Message <number>: <kind>`, the date, the
    /// author and the title when the message has them, all on one line, then its
    /// full text in a fence. The text of a message from another session has the
    /// label of untrusted input.
    ///
    /// - Parameter message: The message.
    /// - Returns: The block.
    private static func block(for message: SessionTranscriptMessage) -> String {
        let facts: [SessionsToolLine?] = [
            "\(word: message.kind.rawValue)",
            message.date.map { "\($0)" },
            visible(message.author).map { "author \($0)" },
            visible(message.title).map { "title \($0)" },
        ]
        let heading = singleLine("Message \(message.number): \(facts.compactMap(\.self).joined(separator: ", "))")
        let label = message.kind == .message ? untrustedLabel : ""
        return "\(heading)\n\(fenced(message.text, label: label))"
    }
}
