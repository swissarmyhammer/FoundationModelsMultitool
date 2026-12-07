// The text of the `read session` operation of the `sessions` tool, and of
// `read external session` with an `offset`: the messages of a page, and the
// correctives of a read.
//
// The text of each message stands in a fence that is longer than each run of
// backticks in the text, and the facts of a message are on one line. Thus no
// part of a message can look like the next message.

import Foundation
import FoundationModelsExtras
import ULID

extension SessionsToolText {
    /// The `limit` guide of a read of messages: the limit of the list of
    /// sessions.
    static let messageLimit = """
        Optional. The most messages to give: 1 to \(SessionsToolInput.maximumListLimit). The default is \
        \(SessionQuery.defaultLimit).
        """

    /// The `entry` guide of a read of messages.
    static let entryGuide = """
        Optional. The entry id of the first message to give, as a search hit gives it. The number of a message can \
        change later, so it wins over offset. When the session has no such entry, the read gives no message.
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
        singleLine("The transcript of session \(id.ulidString) could not be read: \(error). Try the call again.")
    }

    /// The corrective of an `offset` or an `entry` for an external session
    /// whose messages the host cannot count.
    ///
    /// - Parameter session: The external session.
    /// - Returns: The corrective, which names `fromTurn` and `turns`.
    static func noExternalMessages(_ session: ExternalSessionID) -> String {
        singleLine(
            """
            This server cannot count the messages of a session of \(session.source), so the parameters offset and \
            entry have no meaning for the session \(session.sourceID). Give fromTurn and turns.
            """)
    }

    /// The corrective of an `entry` that the session does not have, with the
    /// code `NOT_FOUND`.
    ///
    /// - Parameter unknown: The entry and the session.
    /// - Returns: The corrective.
    static func unknownEntry(_ unknown: SessionsUnknownEntry) -> String {
        notFound(
            singleLine(
                """
                \(unknown.sessionName) has no entry \(unknown.entry), so this read gives no message. The history can \
                have new entry ids. Use \(SearchSessions.opString) to find the message again, or give only an offset.
                """))
    }

    /// A session of this server, as the start of a sentence.
    ///
    /// - Parameter id: The session.
    /// - Returns: The start of the sentence.
    static func sessionName(_ id: ULID) -> String {
        "The session \(id.ulidString)"
    }

    /// A session of another agent, as the start of a sentence.
    ///
    /// - Parameter session: The session.
    /// - Returns: The start of the sentence.
    static func sessionName(_ session: ExternalSessionID) -> String {
        singleLine("The session \(session.sourceID) of \(session.source)")
    }

    /// The answer of `read session`.
    ///
    /// - Parameters:
    ///   - page: The page of the transcript.
    ///   - summary: The session.
    /// - Returns: The answer.
    static func transcript(_ page: TranscriptPage, of summary: SessionSummary) -> String {
        let thoughts = page.request.includesThoughts ? " and thoughts true" : ""
        return transcript(
            page, named: sessionName(summary.id),
            nextCall: "\(ReadSession.opString) with id \(summary.id.ulidString)\(thoughts)",
            thoughtsAdvice: " Give thoughts true to read them.")
    }

    /// The answer of `read external session` with an `offset` or an `entry`.
    ///
    /// - Parameter reading: The page and the facts of the index.
    /// - Returns: The answer, with the facts of the index after the first line.
    static func transcript(_ reading: ExternalTranscriptReading) -> String {
        let session = reading.session
        return transcript(
            reading.page, named: sessionName(session),
            facts: externalSessionFactLines(reading.summary),
            nextCall: "\(ReadExternalSession.opString) with source \(session.source) and id \(session.sourceID)",
            thoughtsAdvice: "")
    }

    /// The text of one page of a transcript: the first line, the facts, each
    /// message, and the offset of the next message or the end. The first line
    /// also tells when the message at the start is a thought that the read
    /// does not give, and when the entry of the call has another number than
    /// the offset of the call.
    ///
    /// - Parameters:
    ///   - page: The page.
    ///   - name: The session, as the start of a sentence.
    ///   - facts: The lines after the first line. The default is none.
    ///   - nextCall: The call that reads more, with no offset.
    ///   - thoughtsAdvice: The sentence that tells how to read the thoughts,
    ///     or an empty text.
    /// - Returns: The text.
    private static func transcript(
        _ page: TranscriptPage, named name: String, facts: [String] = [], nextCall: String, thoughtsAdvice: String
    ) -> String {
        let factTexts = facts.isEmpty ? [] : [facts.joined(separator: "\n")]
        guard let first = page.messages.first, let last = page.messages.last else {
            let reason = emptyPageReason(page, thoughtsAdvice: thoughtsAdvice)
            return ([singleLine("\(name) \(reason)\(movedEntrySentence(page))")] + factTexts)
                .joined(separator: "\n\n")
        }
        let hidden =
            page.hidesMessageAtStart
            ? " Message \(page.start) is a thought of the agent, and this read gives no thoughts.\(thoughtsAdvice)"
            : ""
        let range = "messages \(first.number) to \(last.number) of \(page.lastNumber)"
        let header = singleLine("\(name): \(range).\(hidden)\(movedEntrySentence(page))")
        let tail =
            page.nextOffset.map { singleLine("More messages follow. To read more, use \(nextCall), offset \($0).") }
            ?? "This is the end of the transcript."
        return ([header] + factTexts + page.messages.map(block) + [tail]).joined(separator: "\n\n")
    }

    /// The sentence that tells the number of the entry of a call, when the
    /// call also has the offset of another message.
    ///
    /// - Parameter page: The page.
    /// - Returns: The sentence with a space before it, or an empty text.
    private static func movedEntrySentence(_ page: TranscriptPage) -> String {
        guard let entry = page.request.entry, let offset = page.request.offset, offset != page.start else {
            return ""
        }
        return " The entry \(entry) is message \(page.start) now, not message \(offset)."
    }

    /// Why a page has no message.
    ///
    /// - Parameters:
    ///   - page: The page.
    ///   - thoughtsAdvice: The sentence that tells how to read the thoughts,
    ///     or an empty text.
    /// - Returns: The end of the sentence that starts with the session.
    private static func emptyPageReason(_ page: TranscriptPage, thoughtsAdvice: String) -> String {
        if page.lastNumber == 0 {
            return "has no messages."
        }
        if page.start > page.lastNumber {
            return "has \(page.lastNumber) messages. Give an offset from 1 to \(page.lastNumber)."
        }
        return "has only thoughts of the agent from message \(page.start) to its end.\(thoughtsAdvice)"
    }

    /// The block of one message: `Message <number>: <kind>`, the author, the
    /// date and the title when the message has them, all on one line, then its
    /// full text in a fence. The text of a message from another session has the
    /// label of untrusted input.
    ///
    /// - Parameter message: The message.
    /// - Returns: The block.
    private static func block(for message: SessionTranscriptMessage) -> String {
        let facts = [
            message.kind.rawValue, message.author.flatMap(oneLine), message.date?.formatted(.iso8601),
            message.title.flatMap(oneLine).map { "\"\($0)\"" },
        ].compactMap { $0 }
        let label = message.kind == .message ? untrustedLabel : ""
        return "Message \(message.number): \(facts.joined(separator: ", "))\n\(fenced(message.text, label: label))"
    }
}
