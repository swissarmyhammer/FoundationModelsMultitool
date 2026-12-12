// The `read session` operation of the `sessions` tool: a read of a transcript
// counts messages as a read of a file counts lines.
//
// The host gives the messages through a ``SessionTranscriptMessageSource``.
// The operation, the `messages` field of a session in the `sessions` endpoint
// and the `offset` of `read external session` select their page with one
// rule, ``TranscriptPage``. The size of a page with no limit, and the cut of a
// message that does not fit, are in `SessionsToolPageText`. Each error is a
// corrective text, never a thrown model error.

import FoundationModels
import FoundationModelsExtras
import Operations
import ULID

/// The messages that one read of a transcript asks for.
struct TranscriptPageRequest: Sendable, Equatable {
    /// The number of the first message, when the call gives no start.
    static let defaultOffset = 1

    /// The number of the first message, or `nil` when the call gives none.
    let offset: Int?

    /// The entry id of the first message, or `nil` when the call gives none.
    /// It wins over ``offset``: the number of a message can change when the
    /// host writes the history again, and the number of a search hit can thus
    /// be old.
    let entry: String?

    /// The most messages, or `nil` for each message.
    let limit: Int?

    /// True to include the thoughts of the agent.
    let includesThoughts: Bool

    /// Reads the arguments of a call.
    ///
    /// - Parameters:
    ///   - offset: The number of the first message, or `nil` for
    ///     ``defaultOffset``.
    ///   - entry: The entry id of the first message. `nil` and a text with
    ///     only space are no entry.
    ///   - limit: The most messages, or `nil` for each message.
    ///   - thoughts: True to include the thoughts of the agent, or `nil` for
    ///     false.
    /// - Throws: ``SessionsRefusal`` with the code `INVALID_SESSION` for an
    ///   offset less than ``defaultOffset``, and with the code
    ///   `INVALID_PAGE_SIZE` for a limit under 1.
    init(offset: Int?, entry: String?, limit: Int?, thoughts: Bool?) throws(SessionsRefusal) {
        if let offset, offset < Self.defaultOffset {
            throw SessionsRefusal(.invalidSession, SessionsToolText.invalidOffset(offset))
        }
        self.offset = offset
        self.entry = Self.entry(entry)
        self.limit = try SessionsToolInput.pageSize(limit)
        includesThoughts = thoughts ?? false
    }

    /// The entry id of an argument.
    ///
    /// - Parameter text: The argument, or `nil`.
    /// - Returns: The entry id as written, or `nil` for a text with only space.
    static func entry(_ text: String?) -> String? {
        text.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
    }
}

/// A read of a transcript from an entry that the session does not have. The
/// tool answers its corrective; the endpoint gives the `NOT_FOUND` of the
/// toolkit.
struct SessionsUnknownEntry: Error {
    /// The entry id of the call.
    let entry: String

    /// The session, as the start of a sentence.
    let sessionName: SessionsToolLine
}

/// One page of the messages of a transcript.
struct TranscriptPage: Sendable, Equatable {
    /// What the read asked for.
    let request: TranscriptPageRequest

    /// The messages of the page, in the order of their numbers.
    private(set) var messages: [SessionTranscriptMessage]

    /// The first message of the next page, or `nil` when no message follows.
    private(set) var nextMessage: SessionTranscriptMessage?

    /// The offset of the next page, or `nil` when no message follows.
    var nextOffset: Int? {
        nextMessage?.number
    }

    /// The number of the last message of the transcript, or 0 when the
    /// transcript has no message.
    let lastNumber: Int

    /// The count of the messages of the whole transcript that the read
    /// gives, also before the start of the page (`Page.total`): each message,
    /// or each message that is not a thought when the read has no thoughts.
    /// The page has the whole transcript, so the count needs no extra read.
    let total: Int

    /// The number that the page starts at: the number of the entry of the
    /// request, else its offset.
    let start: Int

    /// True when the message at ``start`` is a thought that the read does not
    /// give, so that the page starts after the message that the call names.
    let hidesMessageAtStart: Bool

    /// The messages of the transcript that the cursor of a page can read, the
    /// thoughts too, in the order of their numbers: the message before
    /// ``start``, then each message from ``start`` to the first message of the
    /// next page. The cursor reads the message before its message.
    private let cursorMessages: [SessionTranscriptMessage]

    /// Selects a page of a transcript.
    ///
    /// A message with no entry id is never the entry of the request.
    ///
    /// The thoughts option does not change the numbers. When more than one
    /// message has the entry id of the request, the page starts at the first
    /// one. The next page starts at a number, also after a start at an entry.
    ///
    /// - Parameters:
    ///   - transcript: Each message of the transcript, in the order of their
    ///     numbers.
    ///   - request: What the read asks for.
    ///   - sessionName: The session, as the start of a sentence.
    /// - Throws: ``SessionsUnknownEntry`` when no message has the entry id of
    ///   the request, also when the request has an offset.
    init(
        of transcript: [SessionTranscriptMessage], for request: TranscriptPageRequest, sessionName: SessionsToolLine
    ) throws(SessionsUnknownEntry) {
        var start = request.offset ?? TranscriptPageRequest.defaultOffset
        if let entry = request.entry {
            guard let message = transcript.first(where: { $0.entryID == entry }) else {
                throw SessionsUnknownEntry(entry: entry, sessionName: sessionName)
            }
            start = message.number
        }
        let shown = transcript.filter { message in
            message.number >= start && (request.includesThoughts || message.kind != .thought)
        }
        self.start = start
        self.request = request
        let limit = request.limit ?? shown.count
        messages = Array(shown.prefix(limit))
        nextMessage = shown.dropFirst(limit).first
        lastNumber = transcript.last?.number ?? 0
        total = transcript.count(where: { message in request.includesThoughts || message.kind != .thought })
        hidesMessageAtStart =
            !request.includesThoughts && transcript.contains { $0.number == start && $0.kind == .thought }
        let end = nextMessage?.number ?? messages.last?.number ?? start
        let before = transcript.last { $0.number < start }
        cursorMessages = (before.map { [$0] } ?? []) + transcript.filter { $0.number >= start && $0.number <= end }
    }

    /// The message before a message in the transcript, also when it is a
    /// thought that the page does not give.
    ///
    /// - Parameter message: A message of the page, or the first message of
    ///   the next page.
    /// - Returns: The message, or `nil` for the first message of the
    ///   transcript.
    func message(before message: SessionTranscriptMessage) -> SessionTranscriptMessage? {
        cursorMessages.last { $0.number < message.number }
    }

    /// The page with only its first messages.
    ///
    /// - Parameter count: The number of messages.
    /// - Returns: The page. Its next page starts at the first message that it
    ///   does not have.
    func prefix(_ count: Int) -> TranscriptPage {
        var page = self
        page.messages = Array(messages.prefix(count))
        page.nextMessage = messages.dropFirst(count).first ?? nextMessage
        return page
    }
}

/// One page of the messages of an external session.
struct ExternalTranscriptReading: Sendable {
    /// The session.
    let session: ExternalSessionID

    /// The entry of the session in the index, or `nil` when the index has no
    /// such session.
    let summary: ExternalSessionSummary?

    /// The page.
    private(set) var page: TranscriptPage

    /// The reading with only its first messages.
    ///
    /// - Parameter count: The number of messages.
    /// - Returns: The reading.
    func prefix(_ count: Int) -> ExternalTranscriptReading {
        var reading = self
        reading.page = page.prefix(count)
        return reading
    }
}

/// Reads a range of the messages of the transcript of a session
/// (`read session`).
@Generable
@Operation(
    verb: "read", noun: "session",
    description: """
        Read the transcript of a session of this server, message by message, as you read a file line by line. Gives \
        each message in full with its number, its kind, its author and its date, then the cursor of the next \
        page. Each user message, agent response, thought, message from another session, tool call and plan is \
        one message.
        """,
    isReadOnly: true, exposure: .tool)
struct ReadSession {
    /// The session to read: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?

    /// The number of the first message.
    @Guide(
        description: """
            Optional. The number of the first message to give, from 1. The default is 1. The numbers are the same with \
            and without the thoughts.
            """)
    var offset: Int?

    /// The entry id of the first message.
    @Guide(description: SessionsToolText.entryGuide)
    var entry: String?

    /// The most messages to give.
    @Guide(description: SessionsToolText.itemLimit)
    var limit: Int?

    /// True to include the thoughts of the agent.
    @Guide(description: SessionsToolText.includedThoughts)
    var thoughts: Bool?

    /// The cursor of the page.
    @Guide(description: SessionsToolText.readCursor)
    var cursor: String?
}

extension ReadSession {
    /// Reads the messages of the session `id`, or of the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The messages of the page, and the cursor of the next
    ///   page. A corrective for an offset that is not valid, an entry that
    ///   the session does not have, a server with no message source, a call with no `id` and no caller, an id that
    ///   names no session that the caller can see, and a source that fails.
    func execute(in context: SessionsToolContext) async throws -> String {
        do {
            let start = try TranscriptCursor.read(cursor)
            if let start, start.kind != .message {
                throw SessionsRefusal(.invalidCursor, SessionsToolText.transcriptInvalidCursor(start.text))
            }
            let request = try TranscriptPageRequest(
                offset: start?.message ?? offset, entry: start == nil ? entry : nil,
                limit: limit ?? SessionsToolInput.defaultPageSize, thoughts: thoughts)
            let source = try SessionsToolContext.requiredMessageSource(context.messageSource)
            let summary = try await context.existingSummary(of: try await target(in: context))
            let page = try await SessionsToolContext.transcriptPage(of: summary.id, from: source, for: request)
            try start?.verify(page, in: TranscriptCursor.scope(ofSession: summary.id.ulidString))
            return try await SessionsToolPageText.fitted(
                count: page.messages.count, restOfItem: SessionsToolText.restOfMessage,
                whole: SessionsToolText.transcript(page, of: summary)
            ) { SessionsToolText.transcript(page.prefix($0), of: summary) }
        } catch {
            return SessionsToolText.corrective(for: error)
        }
    }

    /// The session that the call names, or the caller session for a call with
    /// no `id`.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The session id.
    /// - Throws: ``SessionsRefusal`` for a call with no `id` and no caller, and
    ///   what ``SessionsVisibility/sessionID(referencedBy:callerID:scope:)``
    ///   throws.
    private func target(in context: SessionsToolContext) async throws -> ULID {
        guard let id else {
            return try context.callerID(for: Self.opString)
        }
        return try await context.sessions.sessionID(referencedBy: id, callerID: context.callerID)
    }
}

extension SessionsToolContext {
    /// The message source of the host, for a read of a transcript.
    ///
    /// The `read session` operation and the `messages` field of the
    /// `sessions` endpoint refuse a read with no source with this one refusal.
    ///
    /// - Parameter source: The message source of the host, or `nil`.
    /// - Returns: The message source.
    /// - Throws: ``SessionsRefusal`` with the code `MISSING_MESSAGE_SOURCE`
    ///   when `source` is `nil`.
    static func requiredMessageSource(
        _ source: (any SessionTranscriptMessageSource)?
    ) throws(SessionsRefusal) -> any SessionTranscriptMessageSource {
        guard let source else {
            throw SessionsRefusal(.missingMessageSource, SessionsToolText.noMessageSource)
        }
        return source
    }

    /// One page of the transcript of a session that the viewer can see: the
    /// one read step of `read session` and of the `messages` field.
    ///
    /// - Parameters:
    ///   - target: The session. The caller of this step checks that the viewer
    ///     can see it.
    ///   - source: The message source of the host.
    ///   - request: What the read asks for.
    /// - Returns: The page.
    /// - Throws: ``SessionsRefusal`` with the code `READ_FAILED` when the
    ///   source fails; ``SessionsUnknownEntry`` when the session does not have
    ///   the entry of the request; `CancellationError` when the task of the
    ///   call is cancelled.
    static func transcriptPage(
        of target: ULID, from source: any SessionTranscriptMessageSource, for request: TranscriptPageRequest
    ) async throws -> TranscriptPage {
        let transcript: [SessionTranscriptMessage]
        do {
            transcript = try await source.messages(of: target)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw SessionsRefusal(.readFailed, SessionsToolText.readFailed(target, error: error))
        }
        return try TranscriptPage(of: transcript, for: request, sessionName: SessionsToolText.sessionName(target))
    }

    /// One page of the messages of an external session: the step of
    /// `read external session` with an `offset` or an `entry`. After the read, the step
    /// finds the entry of the session in the index, as the read of turns does.
    ///
    /// - Parameters:
    ///   - arguments: What the read asks for.
    ///   - request: The page. An external read gives no thoughts.
    ///   - host: The external session host, or `nil` when the host gave none.
    ///   - source: The message source, or `nil` when the host gave none.
    /// - Returns: The page, and the facts of the index.
    /// - Throws: ``SessionsRefusal`` for a server with no host, a blank source
    ///   or id, a call that also counts turns, a server that cannot count the
    ///   messages of the session, a source with no access, an unknown session,
    ///   and a host that fails; ``SessionsUnknownEntry`` when the session does
    ///   not have the entry of the request; `CancellationError` when the task
    ///   of the call is cancelled.
    static func readExternalMessages(
        _ arguments: ExternalSessionReadArguments, for request: TranscriptPageRequest,
        with host: (any ExternalSessionHost)?, from source: (any SessionTranscriptMessageSource)?
    ) async throws -> ExternalTranscriptReading {
        let host = try requiredExternalSessionHost(host)
        let session = try externalSessionID(source: arguments.source, id: arguments.id)
        guard arguments.fromTurn == nil, arguments.turns == nil else {
            throw SessionsRefusal(.invalidSession, SessionsToolText.mixedMessagesAndTurns)
        }
        let messages = try await externalHostResult(failure: { SessionsToolText.externalReadFailed(session, $0) }) {
            try await source?.messages(ofExternal: session)
        }
        guard let messages else {
            throw SessionsRefusal(.missingMessageSource, SessionsToolText.noExternalMessages(session))
        }
        let page = try TranscriptPage(of: messages, for: request, sessionName: SessionsToolText.sessionName(session))
        return ExternalTranscriptReading(
            session: session, summary: try await externalSessionSummary(of: session, with: host), page: page)
    }
}
