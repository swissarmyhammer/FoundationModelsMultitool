// The `list external sessions`, `count external sessions`,
// `read external session`, `continue external session` and
// `rebuild external session index` operations of the `sessions` tool (D212, design section 5.8; D100: the
// agent can do what the UI can do).
//
// An external session is a session file of another agent, such as Claude
// Code or Codex. The host gives the index of these files through an
// ``ExternalSessionHost`` of FoundationModelsExtras. `list external sessions`
// reads the index, `read external session` reads the text of a range of
// turns or of messages of one session with no copy, and `continue external session` copies
// one session into a new session of this server. Each continue makes a new
// session (Q85). `count external sessions` counts the typed and the
// automated sessions of the index with no pages, and
// `rebuild external session index` makes the index of one source again. With no host, each operation gives the corrective of the
// code `EXTERNAL_SESSIONS_UNAVAILABLE`. With no access to a source, each
// operation gives the corrective of the code `NO_SOURCE_ACCESS`, which tells
// the agent to ask the user to run Allow Access: an agent cannot give access
// to a folder.
//
// Each error is a corrective text, never a thrown model error. The steps
// are functions of ``SessionsToolContext``, so the query, the subscriptions
// and the mutation of the `sessions` endpoint use the same steps and the
// same correctives.
//
// Each call of the host runs in the task of the call, so the cancellation of
// the call arrives at the host.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

// MARK: - The arguments

/// What one `list external sessions` asks for, before the step reads the
/// folder.
struct ExternalSessionListArguments: Sendable {
    /// The source agent as written, or `nil` for each source.
    var source: String? = nil

    /// The `folder` argument as written, or `nil` for each folder. `.` is
    /// the folder of the caller.
    var folder: String? = nil

    /// True to include the automated sessions, or `nil` for the default:
    /// false.
    var automated: Bool? = nil

    /// The most sessions of the page, or `nil` for each session.
    var limit: Int? = nil

    /// The folder of the caller session, or `nil` when the call has none.
    var callerFolder: URL? = nil

    /// The cursor of the page, or `nil` for the first page.
    var cursor: String? = nil
}

/// What one `count external sessions` asks for, before the step reads the
/// folder.
struct ExternalSessionCountArguments: Sendable {
    /// The source agent as written, or `nil` for each source.
    var source: String? = nil

    /// The `folder` argument as written, or `nil` for each folder. `.` is
    /// the folder of the caller.
    var folder: String? = nil

    /// The folder of the caller session, or `nil` when the call has none.
    var callerFolder: URL? = nil
}

/// The counts of one `count external sessions`, and their scope.
struct ExternalSessionCountOutcome: Sendable {
    /// The source agent that the host got, or `nil` for each source.
    let source: String?

    /// The folder that the host got, or `nil` for each folder.
    let folder: URL?

    /// The counts of the host.
    let counts: ExternalSessionCounts
}

/// What one `read external session` asks for.
struct ExternalSessionReadArguments: Sendable {
    /// The source agent, as written.
    let source: String

    /// The id of the session in the store of the source agent, as written.
    let id: String

    /// The first turn to give, from 1, or `nil` for the first turn.
    var fromTurn: Int? = nil

    /// The most turns to give, or `nil` for each turn.
    var turns: Int? = nil
}

/// What one `continue external session` asks for, before the step reads the
/// folder.
struct ExternalSessionContinueArguments: Sendable {
    /// The source agent, as written.
    let source: String

    /// The id of the session in the store of the source agent, as written.
    let id: String

    /// The `folder` argument as written, or `nil` for the working folder of
    /// the external session. `.` is the folder of the caller.
    var folder: String? = nil

    /// The name of the new session, or `nil` for the default name.
    var name: String? = nil

    /// The folder of the caller session, or `nil` when the call has none.
    var callerFolder: URL? = nil
}

/// The new session of one continue.
struct ExternalSessionContinueOutcome: Sendable {
    /// The request that the host got.
    let request: ExternalSessionContinueRequest

    /// The new session, as the host gives it.
    let summary: SessionSummary
}

/// The text of a range of turns of one external session.
struct ExternalSessionReading: Sendable {
    /// One turn of the session.
    struct Turn: Sendable, Equatable {
        /// The number of the turn, from 1.
        let number: Int

        /// One line for each entry of the turn that the text shows.
        var lines: [String]
    }

    /// The session.
    let session: ExternalSessionID

    /// The entry of the session in the index, or `nil` when the index has no
    /// such session.
    let summary: ExternalSessionSummary?

    /// The first turn that the call asked for.
    private(set) var fromTurn: Int

    /// The turns of the range, in order, each in full.
    private(set) var turns: [Turn]

    /// The number of the last turn of the session, when the read got to the
    /// end of the session. `nil` when more turns follow the range.
    let lastTurnOfSession: Int?

    /// The turn before the first turn of the range, or `nil` when the range
    /// starts at turn 1 or the read did not keep it. The cursor of a page
    /// reads it.
    private(set) var turnBefore: Turn? = nil

    /// The first turn that a next call reads, or `nil` when no turn follows.
    var nextTurn: Int? {
        guard let last = turns.last else {
            return nil
        }
        if let lastTurnOfSession, last.number >= lastTurnOfSession {
            return nil
        }
        return last.number + 1
    }

    /// The reading with no first turn: the turn before the page that the
    /// read of a cursor of a turn checks.
    ///
    /// - Returns: The reading, from the next turn.
    func droppingFirstTurn() -> ExternalSessionReading {
        var reading = self
        reading.turnBefore = turns.first
        reading.turns = Array(turns.dropFirst())
        reading.fromTurn += 1
        return reading
    }

    /// The turn before a turn of the reading.
    ///
    /// - Parameter turn: A turn of the reading.
    /// - Returns: The turn before it, or `nil` when the reading does not have
    ///   it.
    func turn(before turn: Turn) -> Turn? {
        guard let place = turns.firstIndex(of: turn) else {
            return nil
        }
        return place > turns.startIndex ? turns[place - 1] : turnBefore
    }

    /// Tells if the turns of a reading do not fit in the answer, so the read
    /// can stop.
    typealias FullCheck = @Sendable (ExternalSessionReading) async throws -> Bool

    /// The reading with only its first turns.
    ///
    /// - Parameter count: The number of turns.
    /// - Returns: The reading. Its next turn is the first turn that it does not
    ///   have.
    func prefix(_ count: Int) -> ExternalSessionReading {
        var reading = self
        reading.turns = Array(turns.prefix(count))
        return reading
    }
}

// MARK: - The operations

/// Lists the external sessions of the index (`list external sessions`).
@Generable
@Operation(
    verb: "list", noun: "external sessions",
    description: """
        List the sessions of other agents, such as Claude Code or Codex, from the index of this server, the newest \
        first. Gives for each session its source, its id, its date, its folder and its text. It never reads a \
        session file. To read a session, use read external session. To continue one, use continue external session.
        """,
    isReadOnly: true, exposure: .graphQL)
struct ListExternalSessions {
    /// The source agent.
    @Guide(description: SessionsToolText.optionalSource)
    var source: String?

    /// The working folder of the sessions.
    @Guide(description: SessionsToolText.foundFolder)
    var folder: String?

    /// Whether the automated sessions also show.
    @Guide(
        description: """
            Optional. True to also give the sessions that a program started. The default is false: only the \
            sessions that a person typed.
            """)
    var automated: Bool?

    /// The most sessions to give.
    @Guide(description: SessionsToolText.pageLimit)
    var limit: Int?

    /// The cursor of the page.
    @Guide(description: SessionsToolText.pageCursor)
    var cursor: String?
}

extension ListExternalSessions {
    /// Lists the external sessions of the index.
    ///
    /// Only the host can read and make its cursor. Thus a page with fewer
    /// sessions than the page of the host is a page that the host makes again
    /// with that number as its limit, and the cursor of the answer is the
    /// cursor of that page.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: One line for each session, the next call when more sessions
    ///   match, one line for each source with no access, one line of the index
    ///   state when the index is not complete, and the advice. A corrective for
    ///   a server with no host, a relative folder, a cursor that the host does
    ///   not know, and a host that fails.
    func execute(in context: SessionsToolContext) async throws -> String {
        do {
            let arguments = ExternalSessionListArguments(
                source: source, folder: folder, automated: automated, limit: limit ?? SessionsToolInput.defaultPageSize,
                callerFolder: try await context.callerFolder(), cursor: SessionsToolInput.nonBlank(cursor))
            let whole = try await SessionsToolContext.externalSessions(arguments, with: context.externalSessionHost)
            return try await SessionsToolPageText.fitted(
                count: whole.sessions.count, whole: SessionsToolText.externalSessionList(whole)
            ) { count in
                var part = arguments
                part.limit = count
                return SessionsToolText.externalSessionList(
                    try await SessionsToolContext.externalSessions(part, with: context.externalSessionHost))
            }
        } catch {
            return SessionsToolText.corrective(for: error)
        }
    }
}

/// Counts the external sessions of the index (`count external sessions`).
@Generable
@Operation(
    verb: "count", noun: "external sessions",
    description: """
        Count the sessions of other agents, such as Claude Code or Codex, in the index of this server: the sessions \
        that a person typed and the sessions that a program started. It gives no list. When the index is not \
        complete, it tells the progress, and a later call can give larger counts.
        """,
    isReadOnly: true, exposure: .graphQL)
struct CountExternalSessions {
    /// The source agent.
    @Guide(description: SessionsToolText.optionalSource)
    var source: String?

    /// The working folder of the sessions.
    @Guide(description: SessionsToolText.foundFolder)
    var folder: String?
}

extension CountExternalSessions {
    /// Counts the external sessions of the index.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The line of the counts, and one line of the index state
    ///   when the index is not complete. A corrective for a server with no
    ///   host, a relative folder, and a host that fails.
    func execute(in context: SessionsToolContext) async throws -> String {
        do {
            let arguments = ExternalSessionCountArguments(
                source: source, folder: folder, callerFolder: try await context.callerFolder())
            return SessionsToolText.externalSessionCounts(
                try await SessionsToolContext.externalSessionCounts(arguments, with: context.externalSessionHost))
        } catch {
            return SessionsToolText.corrective(for: error)
        }
    }
}

/// Reads the text of a range of turns of an external session
/// (`read external session`).
@Generable
@Operation(
    verb: "read", noun: "external session",
    description: """
        Read the text of a range of turns of a session of another agent, such as Claude Code or Codex, with no copy. \
        Gives the prompts, the answers and the tool calls of each turn in full. With an offset or an entry, it \
        counts messages in place of turns, as read session does. It does not give the thoughts. It does not change \
        the session.
        """,
    isReadOnly: true, exposure: .both)
struct ReadExternalSession {
    /// The source agent.
    @Guide(description: SessionsToolText.requiredSource)
    var source: String

    /// The id of the session.
    @Guide(description: SessionsToolText.externalSessionReference)
    var id: String

    /// The first turn to give.
    @Guide(description: "Optional. The first turn to give, from 1. The default is 1.")
    var fromTurn: Int?

    /// The most turns to give.
    @Guide(
        description: """
            Optional. The most turns to give. \(SessionsToolText.sizeBelowOne) The default is \(SessionsToolInput.defaultPageSize). \
            When the turns do not all fit in your context, the read gives the first ones that fit, and the next call \
            starts at the first turn that it does not give.
            """)
    var turns: Int?

    /// The number of the first message to give, in place of turns.
    @Guide(
        description: """
            Optional. The number of the first message to give, from 1. It gives messages in place of turns. Do not \
            give it with fromTurn or turns.
            """)
    var offset: Int?

    /// The entry id of the first message to give, in place of turns.
    @Guide(description: SessionsToolText.entryGuide)
    var entry: String?

    /// The most messages to give with an `offset` or an `entry`, else the most
    /// turns.
    @Guide(description: SessionsToolText.externalReadLimit)
    var limit: Int?

    /// The cursor of the page.
    @Guide(description: SessionsToolText.readCursor)
    var cursor: String?
}

extension ReadExternalSession {
    /// Reads the text of the turns, or of the messages for a call with an
    /// `offset` or an `entry`. With none of the two, `limit` is another name
    /// of `turns`.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The text of each turn or message of the range, and the
    ///   cursor of the next page. A corrective for a server with no host, a
    ///   blank source or id, an `offset` that is not valid, an `entry` that the
    ///   session does not have, one of the two with turns, a source with no access, an unknown session, and a host that
    ///   fails or cannot count the messages.
    func execute(in context: SessionsToolContext) async throws -> String {
        do {
            let start = try TranscriptCursor.read(cursor)
            let offset = start.map(\.message) ?? self.offset
            let entry = start == nil ? self.entry : nil
            guard offset != nil || TranscriptPageRequest.entry(entry) != nil else {
                return try await turnText(from: start, in: context)
            }
            let arguments = ExternalSessionReadArguments(
                source: source, id: id, fromTurn: start == nil ? fromTurn : nil, turns: turns)
            let reading = try await SessionsToolContext.readExternalMessages(
                arguments, for: try TranscriptPageRequest(
                    offset: offset, entry: entry, limit: limit ?? SessionsToolInput.defaultPageSize, thoughts: false),
                with: context.externalSessionHost, from: context.messageSource)
            try start?.verify(reading.page, in: TranscriptCursor.scope(ofExternal: reading.session))
            return try await SessionsToolPageText.fitted(
                count: reading.page.messages.count,
                restOfItem: SessionsToolText.restOfExternalMessage(file: reading.summary?.fileURL),
                whole: SessionsToolText.transcript(reading)
            ) { SessionsToolText.transcript(reading.prefix($0)) }
        } catch {
            return SessionsToolText.corrective(for: error)
        }
    }

    /// The text of the turns of the range.
    ///
    /// With no count, the read gives ``SessionsToolInput/defaultPageSize``
    /// turns. The read stops the stream of the host when the turns that it
    /// has do not fit in the room of the call, so a large count does not read
    /// the rest of a long session file.
    ///
    /// A cursor of a turn reads the turn before its page too, and checks it.
    /// The check of the room does not count that turn.
    ///
    /// - Parameters:
    ///   - cursor: The cursor of the call, or `nil`. A cursor of a turn gives
    ///     the first turn, else `fromTurn` does.
    ///   - context: The shared context of the tool.
    /// - Returns: The text.
    /// - Throws: What ``SessionsToolContext/readExternalSession(_:with:isFull:)`` throws, and
    ///   ``SessionsRefusal`` with the code `INVALID_CURSOR` for a cursor whose turn changed.
    private func turnText(from cursor: TranscriptCursor?, in context: SessionsToolContext) async throws -> String {
        // Both are validated: a `turns` that wins must not hide a `limit` below 1.
        let validTurns = try SessionsToolInput.pageSize(turns)
        let validLimit = try SessionsToolInput.pageSize(limit)
        let count = validTurns ?? validLimit ?? SessionsToolInput.defaultPageSize
        let previous = cursor.map { $0.number - 1 }
        let arguments = ExternalSessionReadArguments(
            source: source, id: id, fromTurn: previous ?? fromTurn,
            turns: previous == nil ? count : Self.withTurnBefore(count))
        let isFull = ToolContext.current?.modelTextBudget.map { budget in
            Self.fullCheck(in: budget, readsTurnBefore: cursor != nil)
        }
        var reading = try await SessionsToolContext.readExternalSession(
            arguments, with: context.externalSessionHost, isFull: isFull)
        if let cursor {
            try cursor.verify(reading, in: TranscriptCursor.scope(ofExternal: reading.session))
            reading = reading.droppingFirstTurn()
        }
        return try await SessionsToolPageText.fitted(
            count: reading.turns.count,
            restOfItem: SessionsToolText.restOfExternalTurn(file: reading.summary?.fileURL),
            whole: SessionsToolText.externalSessionText(reading)
        ) { SessionsToolText.externalSessionText(reading.prefix($0)) }
    }
}

extension ReadExternalSession {
    /// The count of turns of a read that also reads the turn before its
    /// page: one more than the count of the page. A count of `Int.max`
    /// stays, because it reads each turn already and one more overflows.
    ///
    /// - Parameter count: The count of the page, at least 1.
    /// - Returns: The count of the read.
    private static func withTurnBefore(_ count: Int) -> Int {
        count < .max ? count + 1 : count
    }

    /// Tells if the turns of a reading do not fit in a budget.
    ///
    /// When the token counter of the host fails, the turns fit, so the read
    /// continues.
    ///
    /// - Parameters:
    ///   - budget: The budget of the call.
    ///   - readsTurnBefore: True when the first turn of a reading is the turn
    ///     before the page, which the answer does not give and the check does
    ///     not count.
    /// - Returns: The check.
    private static func fullCheck(
        in budget: ModelTextBudget, readsTurnBefore: Bool
    ) -> ExternalSessionReading.FullCheck {
        { reading in
            let page = readsTurnBefore ? reading.droppingFirstTurn() : reading
            let text = SessionsToolText.externalSessionText(page).text
            return try await ModelTextRoom.fit(false, in: budget) { room in try await !room.holds(text) }
        }
    }
}

/// Copies an external session into a new session of this server
/// (`continue external session`).
@Generable
@Operation(
    verb: "continue", noun: "external session",
    description: """
        Make a new session of this server from a copy of a session of another agent, which does not change. The \
        other agent is for example Claude Code or Codex. The new session gets the full history. Each call makes a \
        new session, also when the session was continued before.
        """, facts: [.read, .change, .delegate], exposure: .graphQL)
struct ContinueExternalSession {
    /// The source agent.
    @Guide(description: SessionsToolText.requiredSource)
    var source: String

    /// The id of the session.
    @Guide(description: SessionsToolText.externalSessionReference)
    var id: String

    /// The working folder of the new session.
    @Guide(
        description: """
            Optional. The absolute path of the folder of the new session, or . for the folder of your session. ~ \
            expands. The default is the working folder of the source session.
            """)
    var folder: String?

    /// The name of the new session.
    @Guide(
        description: """
            Optional. The name of the new session. The default is the name that the host gives. When a session of \
            the folder has the name, the new session gets the next free number.
            """)
    var name: String?
}

extension ContinueExternalSession {
    /// Copies the external session into a new session. The person gets a
    /// notice that the agent added the session (D78 (c)).
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The short id, the name, the id and the folder of the new
    ///   session. A corrective for a call with no caller, a server with no
    ///   host, a blank source or id, a relative folder, a source with no
    ///   access, an unknown session, a folder that is not available, and a
    ///   host that fails.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { _ in
            let arguments = ExternalSessionContinueArguments(
                source: source, id: id, folder: folder, name: name, callerFolder: try await context.callerFolder())
            let outcome = try await SessionsToolContext.continueExternalSession(
                arguments, with: context.externalSessionHost)
            context.sessions.noteChange(of: outcome.summary, as: .added)
            return SessionsToolText.continuedExternalSession(outcome)
        }
    }
}

/// Makes the index of one source again (`rebuild external session index`).
@Generable
@Operation(
    verb: "rebuild", noun: "external session index",
    description: """
        Delete the index of the sessions of one other agent and build it again, so that lists and searches miss \
        sessions until it is complete. No session file changes. The call returns when the new find starts, not when \
        the read ends. Use it when the user asks, or when the index gives sessions that are wrong or old.
        """, facts: [.change, .delete], exposure: .graphQL)
struct RebuildExternalSessionIndex {
    /// The source agent.
    @Guide(description: SessionsToolText.requiredSource)
    var source: String
}

extension RebuildExternalSessionIndex {
    /// Starts the rebuild of the index of the source.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The line that tells that the rebuild started. A corrective
    ///   for a server with no host, a blank source, a source that the host
    ///   does not know or cannot read, and a host that fails.
    func execute(in context: SessionsToolContext) async throws -> String {
        do {
            return SessionsToolText.startedExternalIndexRebuild(
                try await SessionsToolContext.rebuildExternalSessionIndex(
                    source: source, with: context.externalSessionHost))
        } catch {
            return SessionsToolText.corrective(for: error)
        }
    }
}

// MARK: - The shared steps

extension SessionsToolContext {
    /// The read of turns asks if it is full each time that its number of
    /// complete turns is multiplied by this number.
    private static let checkGrowth = 2

    /// The kind of an entry that holds a part of a user prompt (D209 (c)).
    static let userMessageKind = "user_message_chunk"

    /// The kind of an entry that holds a part of a thought of the agent. The
    /// text of a read does not show it.
    static let thoughtKind = "agent_thought_chunk"

    /// The external session host, for a call that reads or continues an
    /// external session.
    ///
    /// The external session operations and the external session fields of
    /// the `sessions` endpoint refuse a call with no host with this one
    /// refusal.
    ///
    /// - Parameter host: The host, or `nil`.
    /// - Returns: The host.
    /// - Throws: ``SessionsRefusal`` with the code
    ///   `EXTERNAL_SESSIONS_UNAVAILABLE` when `host` is `nil`.
    static func requiredExternalSessionHost(
        _ host: (any ExternalSessionHost)?
    ) throws(SessionsRefusal) -> any ExternalSessionHost {
        guard let host else {
            throw SessionsRefusal(.externalSessionsUnavailable, SessionsToolText.noExternalSessionHost)
        }
        return host
    }

    /// Lists the external sessions of the index: the one list step of
    /// `list external sessions` and of the `externalSessions` query.
    ///
    /// - Parameters:
    ///   - arguments: What the list asks for.
    ///   - host: The external session host, or `nil` when the host gave none.
    /// - Returns: The page of the host.
    /// - Throws: ``SessionsRefusal`` for a server with no host, a relative
    ///   folder, a source with no access, and a host that fails;
    ///   `CancellationError` when the task of the call is cancelled.
    static func externalSessions(
        _ arguments: ExternalSessionListArguments, with host: (any ExternalSessionHost)?
    ) async throws -> ExternalSessionPage {
        let host = try requiredExternalSessionHost(host)
        let query = try externalSessionQuery(for: arguments)
        return try await externalHostResult(failure: SessionsToolText.externalListFailed) {
            try await host.externalSessions(query)
        }
    }

    /// Counts the external sessions of the index: the one count step of
    /// `count external sessions` and of the `externalSessionCounts` query.
    ///
    /// - Parameters:
    ///   - arguments: What the count asks for.
    ///   - host: The external session host, or `nil` when the host gave none.
    /// - Returns: The counts of the host, and the source and the folder that
    ///   the host got.
    /// - Throws: ``SessionsRefusal`` for a server with no host, a relative
    ///   folder, `.` in a call with no caller folder, and a host that fails;
    ///   `CancellationError` when the task of the call is cancelled.
    static func externalSessionCounts(
        _ arguments: ExternalSessionCountArguments, with host: (any ExternalSessionHost)?
    ) async throws -> ExternalSessionCountOutcome {
        let host = try requiredExternalSessionHost(host)
        let source = SessionsToolInput.nonBlank(arguments.source)
        let folder = try externalFolder(
            arguments.folder, callerFolder: arguments.callerFolder, outcome: SessionsToolText.externalNotCountedSentence)
        let counts = try await externalHostResult(failure: SessionsToolText.externalCountFailed) {
            try await host.externalSessionCounts(source: source, folder: folder)
        }
        return ExternalSessionCountOutcome(source: source, folder: folder, counts: counts)
    }

    /// The updates of one external session, with each error of the host as
    /// a refusal: the one step of `read external session` and of the
    /// `externalSessionUpdates` subscription.
    ///
    /// - Parameters:
    ///   - source: The source agent, as written.
    ///   - id: The id of the session, as written.
    ///   - host: The external session host, or `nil` when the host gave none.
    /// - Returns: The batches of the session. The stream stops the stream of
    ///   the host when its reader stops.
    /// - Throws: ``SessionsRefusal`` for a server with no host and a blank
    ///   source or id.
    static func externalSessionUpdates(
        source: String, id: String, with host: (any ExternalSessionHost)?
    ) throws(SessionsRefusal) -> ExternalSessionUpdateSequence {
        let host = try requiredExternalSessionHost(host)
        let session = try externalSessionID(source: source, id: id)
        return ExternalSessionUpdateSequence(session: session, base: host.externalSessionUpdates(of: session))
    }

    /// The changes of the index for one folder, or for each folder: the one
    /// step of the `externalSessionChanges` subscription.
    ///
    /// - Parameters:
    ///   - folder: The `folder` argument as written, or `nil` for each
    ///     folder. `.` is the folder of the caller.
    ///   - callerFolder: The folder of the caller session, or `nil`.
    ///   - host: The external session host, or `nil` when the host gave none.
    /// - Returns: The stream of the host.
    /// - Throws: ``SessionsRefusal`` for a server with no host, a relative
    ///   folder, and `.` in a call with no caller folder.
    static func externalSessionChanges(
        folder: String?, callerFolder: URL?, with host: (any ExternalSessionHost)?
    ) throws(SessionsRefusal) -> AsyncStream<ExternalSessionChange> {
        let host = try requiredExternalSessionHost(host)
        let folder = try externalFolder(
            folder, callerFolder: callerFolder, outcome: SessionsToolText.externalNotFollowedSentence)
        return host.externalSessionChanges(folder: folder)
    }

    /// Reads the text of a range of turns of one external session through
    /// its updates. The read stops the stream of the host when it has the
    /// turn after the range.
    ///
    /// A turn starts at the first entry, and at each user prompt that comes
    /// after an entry that is not a part of a user prompt. After the read,
    /// the step finds the entry of the session in the index, for the facts
    /// of the index that the answer gives.
    ///
    /// The read also stops when `isFull` tells that the complete turns that
    /// it has are more than the answer can hold. It asks only when their
    /// number reaches the next power of two, so the text is counted few times.
    ///
    /// - Parameters:
    ///   - arguments: What the read asks for.
    ///   - host: The external session host, or `nil` when the host gave none.
    ///   - isFull: Tells if the turns of a reading do not fit in the answer, or
    ///     `nil` to read the whole range.
    /// - Returns: The turns of the range.
    /// - Throws: ``SessionsRefusal`` for a server with no host, a blank
    ///   source or id, a source with no access, an unknown session, and a
    ///   host that fails; what `isFull` throws; `CancellationError` when the
    ///   task of the call is cancelled.
    static func readExternalSession(
        _ arguments: ExternalSessionReadArguments, with host: (any ExternalSessionHost)?,
        isFull: ExternalSessionReading.FullCheck? = nil
    ) async throws -> ExternalSessionReading {
        let updates = try externalSessionUpdates(source: arguments.source, id: arguments.id, with: host)
        let fromTurn = max(arguments.fromTurn ?? 1, 1)
        let turnLimit = try SessionsToolInput.pageSize(arguments.turns) ?? .max
        var turns: [ExternalSessionReading.Turn] = []
        var turnBefore = ExternalSessionReading.Turn(number: fromTurn - 1, lines: [])
        var turnNumber = 0
        var previousKind: String?
        var readsToTheEnd = true
        var nextCheck = 1
        reading: for try await batch in updates {
            for entry in batch.entries {
                if previousKind == nil || (entry.kind == userMessageKind && previousKind != userMessageKind) {
                    turnNumber += 1
                    // Each turn before this one is complete.
                    if let isFull, turns.count == nextCheck {
                        nextCheck *= checkGrowth
                        let partial = ExternalSessionReading(
                            session: updates.session, summary: nil, fromTurn: fromTurn, turns: turns,
                            lastTurnOfSession: nil)
                        if try await isFull(partial) {
                            readsToTheEnd = false
                            break reading
                        }
                    }
                }
                previousKind = entry.kind
                guard turnNumber - fromTurn < turnLimit else {
                    readsToTheEnd = false
                    break reading
                }
                guard turnNumber >= fromTurn else {
                    // The cursor of the page reads the text of the turn before the range.
                    if turnNumber == turnBefore.number, let line = SessionsToolText.externalEntryLine(entry) {
                        turnBefore.lines.append(line)
                    }
                    continue
                }
                // A turn of the range is in the answer also when the text
                // shows none of its entries, for example only thoughts.
                if turns.last?.number != turnNumber {
                    turns.append(ExternalSessionReading.Turn(number: turnNumber, lines: []))
                }
                if let line = SessionsToolText.externalEntryLine(entry) {
                    turns[turns.count - 1].lines.append(line)
                }
            }
        }
        let summary = try await externalSessionSummary(of: updates.session, with: try requiredExternalSessionHost(host))
        return ExternalSessionReading(
            session: updates.session, summary: summary, fromTurn: fromTurn, turns: turns,
            lastTurnOfSession: readsToTheEnd ? turnNumber : nil, turnBefore: fromTurn > 1 ? turnBefore : nil)
    }

    /// The entry of one external session in the index: one lookup of the
    /// host, which reads no page and no file.
    ///
    /// - Parameters:
    ///   - session: The external session.
    ///   - host: The external session host.
    /// - Returns: The entry, or `nil` when the index has no such session.
    /// - Throws: ``SessionsRefusal`` with the code `NO_SOURCE_ACCESS` for a
    ///   source with no access, and `EXTERNAL_SESSION_FAILED` for a host that
    ///   fails; `CancellationError` when the task of the call is cancelled.
    static func externalSessionSummary(
        of session: ExternalSessionID, with host: any ExternalSessionHost
    ) async throws -> ExternalSessionSummary? {
        try await externalHostResult(failure: { SessionsToolText.externalReadFailed(session, $0) }) {
            try await host.externalSession(session)
        }
    }

    /// Copies an external session into a new session: the one continue step
    /// of `continue external session` and of the `continueExternalSession`
    /// mutation. Each call makes a new session.
    ///
    /// - Parameters:
    ///   - arguments: What the continue asks for.
    ///   - host: The external session host, or `nil` when the host gave none.
    /// - Returns: The new session, as the host gives it.
    /// - Throws: ``SessionsRefusal`` for a server with no host, a blank
    ///   source or id, a relative folder, a source with no access, an
    ///   unknown session, a folder that is not available, and a host that
    ///   fails; `CancellationError` when the task of the call is cancelled.
    static func continueExternalSession(
        _ arguments: ExternalSessionContinueArguments, with host: (any ExternalSessionHost)?
    ) async throws -> ExternalSessionContinueOutcome {
        let host = try requiredExternalSessionHost(host)
        let request = ExternalSessionContinueRequest(
            session: try externalSessionID(source: arguments.source, id: arguments.id),
            folder: try externalFolder(
                arguments.folder, callerFolder: arguments.callerFolder,
                outcome: SessionsToolText.externalNotContinuedSentence),
            name: SessionsToolInput.nonBlank(arguments.name))
        let summary = try await externalHostResult(failure: { SessionsToolText.externalContinueFailed(request, $0) }) {
            try await host.continueExternalSession(request)
        }
        return ExternalSessionContinueOutcome(request: request, summary: summary)
    }

    /// Makes the index of one source again: the one rebuild step of
    /// `rebuild external session index` and of the
    /// `rebuildExternalSessionIndex` mutation. The call returns when the
    /// host starts the new find.
    ///
    /// - Parameters:
    ///   - source: The source agent, as written.
    ///   - host: The external session host, or `nil` when the host gave none.
    /// - Returns: The source, with no space at the ends.
    /// - Throws: ``SessionsRefusal`` for a server with no host, a blank
    ///   source, a source that the host does not know or cannot read
    ///   (`NO_SOURCE_ACCESS`), and a host that fails; `CancellationError`
    ///   when the task of the call is cancelled.
    static func rebuildExternalSessionIndex(
        source: String, with host: (any ExternalSessionHost)?
    ) async throws -> String {
        let host = try requiredExternalSessionHost(host)
        let source = try SessionsToolInput.requiredText(source, parameter: SessionsToolText.externalSourceParameter)
        try await externalHostResult(failure: { SessionsToolText.externalRebuildFailed(source, $0) }) {
            try await host.rebuildExternalSessionIndex(source: source)
        }
        return source
    }

    /// The query of one `list external sessions`.
    ///
    /// - Parameter arguments: What the list asks for.
    /// - Returns: The query for the host.
    /// - Throws: ``SessionsRefusal`` for a relative folder, and for `.` in a
    ///   call with no caller folder.
    static func externalSessionQuery(
        for arguments: ExternalSessionListArguments
    ) throws(SessionsRefusal) -> ExternalSessionQuery {
        ExternalSessionQuery(
            source: SessionsToolInput.nonBlank(arguments.source),
            folder: try externalFolder(
                arguments.folder, callerFolder: arguments.callerFolder,
                outcome: SessionsToolText.externalNotListedSentence),
            automated: arguments.automated ?? false,
            limit: try SessionsToolInput.pageSize(arguments.limit),
            cursor: arguments.cursor)
    }

    /// The id of an external session from the arguments of a call.
    ///
    /// - Parameters:
    ///   - source: The source agent, as written.
    ///   - id: The id of the session, as written.
    /// - Returns: The id, with no space at the ends.
    /// - Throws: ``SessionsRefusal`` for a blank source or id.
    static func externalSessionID(source: String, id: String) throws(SessionsRefusal) -> ExternalSessionID {
        ExternalSessionID(
            source: try SessionsToolInput.requiredText(source, parameter: SessionsToolText.externalSourceParameter),
            sourceID: try SessionsToolInput.requiredText(id, parameter: SessionsToolText.externalIDParameter))
    }

    /// The folder of a `folder` argument of an external session call, or
    /// `nil` for no folder.
    ///
    /// - Parameters:
    ///   - path: The `folder` argument as written, or `nil`.
    ///   - callerFolder: The folder of the caller, or `nil`.
    ///   - outcome: The sentence of the corrective that tells what the call
    ///     did not do.
    /// - Returns: The folder, or `nil`.
    /// - Throws: ``SessionsRefusal`` for a relative folder, and for `.` in a
    ///   call with no caller folder.
    private static func externalFolder(
        _ path: String?, callerFolder: URL?, outcome: String
    ) throws(SessionsRefusal) -> URL? {
        guard let path = SessionsToolInput.nonBlank(path) else {
            return nil
        }
        return try SessionsVisibility.requestFolder(path, callerFolder: callerFolder, outcome: outcome)
    }

    /// The result of one call of the host. An ``ExternalSessionError``
    /// becomes the refusal of its case, a ``SessionsRefusal`` and a
    /// `CancellationError` stay as they are, and each other error becomes
    /// the refusal of a failed call.
    ///
    /// - Parameters:
    ///   - failure: The corrective of a different error of the host.
    ///   - call: The call of the host.
    /// - Returns: What `call` gave.
    /// - Throws: ``SessionsRefusal`` with the code `NO_SOURCE_ACCESS`,
    ///   `UNKNOWN_EXTERNAL_SESSION`, `FOLDER_UNAVAILABLE` or
    ///   `EXTERNAL_SESSION_FAILED`, or `CancellationError`.
    static func externalHostResult<Value: Sendable>(
        failure: (any Error) -> String, _ call: () async throws -> Value
    ) async throws -> Value {
        do {
            return try await call()
        } catch {
            throw externalRefusal(of: error, failure: failure)
        }
    }

    /// The error that a call gives for an error of the host.
    ///
    /// - Parameters:
    ///   - error: The error of the host.
    ///   - failure: The corrective of an error that is not an
    ///     ``ExternalSessionError``.
    /// - Returns: The refusal of an ``ExternalSessionError`` or of a
    ///   different error, or the error itself for a ``SessionsRefusal`` and
    ///   a `CancellationError`.
    static func externalRefusal(of error: any Error, failure: (any Error) -> String) -> any Error {
        switch error {
        case let error as ExternalSessionError:
            refusal(for: error)
        case is SessionsRefusal, is CancellationError:
            error
        default:
            SessionsRefusal(.externalSessionFailed, failure(error))
        }
    }

    /// The refusal of an error of the host.
    ///
    /// - Parameter error: The error.
    /// - Returns: The refusal with the code and the corrective of the case.
    static func refusal(for error: ExternalSessionError) -> SessionsRefusal {
        switch error {
        case .sourceUnreadable(let source):
            SessionsRefusal(.noSourceAccess, SessionsToolText.unreadableExternalSource(source))
        case .unknownSession(let session):
            SessionsRefusal(.unknownExternalSession, SessionsToolText.unknownExternalSession(session))
        case .folderUnavailable(let folder):
            SessionsRefusal(.folderUnavailable, SessionsToolText.externalFolderUnavailable(folder))
        case .invalidCursor(let cursor):
            SessionsRefusal(.invalidCursor, SessionsToolText.externalInvalidCursor(cursor))
        }
    }
}

// MARK: - The update stream

/// The batches of one external session from the host, with each error of
/// the host as the refusal of the `sessions` tool.
///
/// The sequence reads the stream of the host in the task of its reader, with
/// no task of its own. Thus, when the reader stops, the stream of the host
/// stops too.
struct ExternalSessionUpdateSequence: AsyncSequence, Sendable {
    /// One batch of the history.
    typealias Element = ExternalSessionUpdateBatch

    /// The external session.
    let session: ExternalSessionID

    /// The stream of the host.
    let base: AsyncThrowingStream<ExternalSessionUpdateBatch, any Error>

    /// The iterator of the batches.
    struct AsyncIterator: AsyncIteratorProtocol {
        /// The external session.
        let session: ExternalSessionID

        /// The iterator of the stream of the host.
        var base: AsyncThrowingStream<ExternalSessionUpdateBatch, any Error>.AsyncIterator

        /// The next batch.
        ///
        /// - Returns: The batch, or `nil` after the last batch.
        /// - Throws: The refusal of an error of the host, or
        ///   `CancellationError`.
        mutating func next() async throws -> ExternalSessionUpdateBatch? {
            do {
                return try await base.next()
            } catch {
                let session = session
                throw SessionsToolContext.externalRefusal(of: error) {
                    SessionsToolText.externalReadFailed(session, $0)
                }
            }
        }
    }

    /// Makes the iterator.
    ///
    /// - Returns: The iterator.
    func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(session: session, base: base.makeAsyncIterator())
    }
}
