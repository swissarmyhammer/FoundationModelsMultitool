import Foundation
import FoundationModelsExtras
import Synchronization
import ULID

@testable import FoundationModelsMultitool

/// The error of a fake external session host.
struct ExternalSessionHostFailure: Error, CustomStringConvertible {
    /// The text of the failure.
    let description: String
}

/// A fake ``ExternalSessionHost``: a fixed index of external sessions and a
/// fixed history for each session.
///
/// The fake records each query, each count, each rebuild, each lookup, each
/// followed folder, each read session and each continue request, so a case
/// proves what the endpoint or the tool asked the host to do. It gives
/// signals as streams, so a case waits for an event of the host and never
/// for a time:
///
/// - ``queryStarts`` and ``queryCancellations`` for a query or a count that
///   waits for its cancellation (``blocksCalls``), and ``continueStarts`` and
///   ``continueCancellations`` for a continue that waits.
/// - ``updateTerminations`` gives `true` when a reader stops an update
///   stream (a cancellation) and `false` when the stream finishes.
///
/// ``add(_:indexState:)`` adds a row to the index and sends the change to
/// each follower.
final class FakeExternalSessionHost: ExternalSessionHost {
    /// The recorded calls and the open streams of the fake.
    private struct State {
        /// The sessions of the index now.
        var sessions: [ExternalSessionSummary]

        /// The progress of the index now.
        var indexState: ExternalSessionIndexState

        /// Each query, the oldest first.
        var queries: [ExternalSessionQuery] = []

        /// Each folder of `externalSessionChanges(folder:)`, the oldest first.
        var changeFolders: [URL?] = []

        /// Each session of `externalSessionUpdates(of:)`, the oldest first.
        var updateSessions: [ExternalSessionID] = []

        /// Each continue request, the oldest first.
        var continueRequests: [ExternalSessionContinueRequest] = []

        /// The scope of each count, the oldest first.
        var countScopes: [CountScope] = []

        /// The source of each rebuild, the oldest first.
        var rebuildSources: [String] = []

        /// The session of each lookup, the oldest first.
        var lookupSessions: [ExternalSessionID] = []

        /// The continuation of each followed change stream.
        var followers: [AsyncStream<ExternalSessionChange>.Continuation] = []

        /// The continuation of each stream that a waiting call reads. The
        /// fake holds them, so that the streams end only at a cancellation.
        var waits: [AsyncStream<Void>.Continuation] = []
    }

    /// The scope of one call of `externalSessionCounts(source:folder:)`.
    struct CountScope: Equatable {
        /// The source agent, or `nil` for each source.
        let source: String?

        /// The working folder, or `nil` for each folder.
        let folder: URL?
    }

    /// The sources that the fake knows. A rebuild of a different source
    /// gives ``ExternalSessionError/sourceUnreadable(source:)``.
    static let knownSources = [claudeCode, codex]

    /// The source agent of the sessions of the fake that are not automated.
    static let claudeCode = "claude-code"

    /// The source agent of the automated session of the fake.
    static let codex = "codex"

    /// The failure of an update stream after its last batch.
    static let brokenEnd = "the end of the session file is broken"

    /// The progress of a complete index.
    static let completeIndex = ExternalSessionIndexState(filesFound: 3, filesRead: 3, isComplete: true)

    /// The sessions of the index now.
    var sessions: [ExternalSessionSummary] {
        state.withLock { $0.sessions }
    }

    /// The progress of the index now, which each page gives.
    var indexState: ExternalSessionIndexState {
        state.withLock { $0.indexState }
    }

    /// The cursor of the next page that each page gives, or `nil` for the
    /// place of the next session in the list.
    let nextCursor: String?

    /// The most sessions that the host puts on one page.
    let hostPageSize: Int

    /// True when the fake pages as the host of ACPAgent does
    /// (`ExternalSessionIndexSupport.swift`: `pageDate` and `pageID`): the
    /// rows come newest first by their ``ExternalSessionSummary/displayDate``
    /// in milliseconds, then by their path, also descending, and the cursor
    /// of a page names its last row by that date and that path. The next page
    /// starts at the first row after that pair, so a row that goes away or
    /// comes between two calls moves no row of the next page, and the row of
    /// the cursor can be gone. False when the cursor is the place of the next
    /// session in the list.
    ///
    /// A test with it proves that the tool gives the cursor of the host
    /// unchanged, over a host whose cursor is stable (card ^ws6qak9).
    let cursorNamesLastRow: Bool

    /// The date of each entry of each update stream. The host of ACPAgent
    /// gives each entry the date of the whole session, which changes at each
    /// new record of the session.
    let sessionDate: Date

    /// The sources whose sessions the fake cannot read.
    let unreadableSources: [String]

    /// The batches of the history of each session, in order.
    let batches: [ExternalSessionUpdateBatch]

    /// True when an update stream finishes after its last batch. False when
    /// it stays open until its reader stops.
    let finishesUpdates: Bool

    /// True when an update stream fails after its last batch, as a session
    /// file with a broken end does. Only a read that reads each batch gets
    /// the failure.
    let failsAfterUpdates: Bool

    /// True when a query and a continue wait until their task is cancelled.
    let blocksCalls: Bool

    /// The folders in which the fake cannot make a session.
    let unavailableFolders: [URL]

    /// The progress of the folder of a query with a folder. A query with no
    /// folder gets none.
    let folderIndexState: ExternalSessionIndexState?

    /// The cursor that the fake refuses with
    /// ``ExternalSessionError/invalidCursor(_:)``, or `nil`.
    let invalidCursor: String?

    /// The number of queries that the fake answers before it refuses each
    /// later query with ``ExternalSessionError/sourceUnreadable(source:)``, or
    /// `nil` for no refusal.
    let answeredQueries: Int?

    /// The calls and the streams of the fake.
    private let state: Mutex<State>

    /// A signal for each start of a query.
    let queryStarts: AsyncStream<Void>

    /// A signal for each query that saw its cancellation.
    let queryCancellations: AsyncStream<Void>

    /// A signal for each start of a continue.
    let continueStarts: AsyncStream<Void>

    /// A signal for each continue that saw its cancellation.
    let continueCancellations: AsyncStream<Void>

    /// For each update stream that ended: `true` when its reader stopped it,
    /// `false` when it finished.
    let updateTerminations: AsyncStream<Bool>

    /// The continuation of ``queryStarts``.
    private let queryStart: AsyncStream<Void>.Continuation

    /// The continuation of ``queryCancellations``.
    private let queryCancellation: AsyncStream<Void>.Continuation

    /// The continuation of ``continueStarts``.
    private let continueStart: AsyncStream<Void>.Continuation

    /// The continuation of ``continueCancellations``.
    private let continueCancellation: AsyncStream<Void>.Continuation

    /// The continuation of ``updateTerminations``.
    private let updateTermination: AsyncStream<Bool>.Continuation

    /// Makes the fake.
    ///
    /// - Parameters:
    ///   - sessions: The sessions of the index. The default is
    ///     ``typedSession`` and ``automatedSession``.
    ///   - indexState: The progress of the index. The default is complete.
    ///   - nextCursor: The cursor of each page. The default is the place of
    ///     the next session, and none on the last page.
    ///   - hostPageSize: The most sessions that the host puts on one page.
    ///     The default is each session.
    ///   - cursorNamesLastRow: True when the fake pages by the date and the
    ///     path of the last row, as the host of ACPAgent does. The default is
    ///     false: the place of the next session.
    ///   - unreadableSources: The sources that the fake cannot read. The
    ///     default is none.
    ///   - batches: The batches of the history of each session. The default
    ///     is none.
    ///   - finishesUpdates: True when an update stream finishes after its
    ///     last batch. The default is true.
    ///   - failsAfterUpdates: True when an update stream fails after its last
    ///     batch. It wins over `finishesUpdates`. The default is false.
    ///   - sessionDate: The date of each entry of each update stream. The
    ///     default is ``SessionsToolFixtures/fixedDate``.
    ///   - blocksCalls: True when a query and a continue wait until their
    ///     task is cancelled. The default is false.
    ///   - unavailableFolders: The folders in which the fake cannot make a
    ///     session. The default is none.
    ///   - folderIndexState: The progress of the folder of a query with a
    ///     folder. The default is none.
    ///   - invalidCursor: The cursor that the fake refuses. The default is
    ///     none.
    ///   - answeredQueries: The number of queries that the fake answers before
    ///     it refuses each later query. The default is no refusal.
    init(
        sessions: [ExternalSessionSummary] = [typedSession, automatedSession],
        indexState: ExternalSessionIndexState = completeIndex, nextCursor: String? = nil,
        hostPageSize: Int = .max, cursorNamesLastRow: Bool = false, unreadableSources: [String] = [],
        batches: [ExternalSessionUpdateBatch] = [], finishesUpdates: Bool = true, failsAfterUpdates: Bool = false,
        sessionDate: Date = SessionsToolFixtures.fixedDate,
        blocksCalls: Bool = false, unavailableFolders: [URL] = [],
        folderIndexState: ExternalSessionIndexState? = nil, invalidCursor: String? = nil,
        answeredQueries: Int? = nil
    ) {
        state = Mutex(State(sessions: sessions, indexState: indexState))
        self.nextCursor = nextCursor
        self.hostPageSize = hostPageSize
        self.cursorNamesLastRow = cursorNamesLastRow
        self.unreadableSources = unreadableSources
        self.batches = batches
        self.finishesUpdates = finishesUpdates
        self.failsAfterUpdates = failsAfterUpdates
        self.sessionDate = sessionDate
        self.blocksCalls = blocksCalls
        self.unavailableFolders = unavailableFolders
        self.folderIndexState = folderIndexState
        self.invalidCursor = invalidCursor
        self.answeredQueries = answeredQueries
        (queryStarts, queryStart) = AsyncStream.makeStream()
        (queryCancellations, queryCancellation) = AsyncStream.makeStream()
        (continueStarts, continueStart) = AsyncStream.makeStream()
        (continueCancellations, continueCancellation) = AsyncStream.makeStream()
        (updateTerminations, updateTermination) = AsyncStream.makeStream()
    }

    // MARK: - The fixed sessions

    /// A typed session of Claude Code in ``SessionsToolFixtures/workingFolder``.
    static let typedSession = ExternalSessionSummary(
        source: claudeCode, sourceID: "a1b2c3", path: "-work-project/a1b2c3.jsonl", projectKey: "-work-project",
        size: 4096, modified: SessionsToolFixtures.fixedDate, cwd: SessionsToolFixtures.workingFolder,
        gitBranch: "main", title: "Fix the parser", firstPrompt: "The parser fails", lastPrompt: "Run the tests",
        firstDate: SessionsToolFixtures.fixedDate, lastDate: SessionsToolFixtures.fixedDate, state: .read)

    /// The first session that a continue made from ``continuedSession``.
    static let firstContinuation = ExternalSessionContinuation(
        sessionID: ULID(), createdAt: SessionsToolFixtures.fixedDate)

    /// The second session that a continue made from ``continuedSession``,
    /// one hour after the first.
    static let secondContinuation = ExternalSessionContinuation(
        sessionID: ULID(), createdAt: SessionsToolFixtures.fixedDate.addingTimeInterval(3600))

    /// ``typedSession`` with the two sessions that a continue made from it.
    static let continuedSession: ExternalSessionSummary = {
        var session = typedSession
        session.continuedSessions = [firstContinuation, secondContinuation]
        return session
    }()

    /// The absolute file of ``filedSession``.
    static let sessionFile = URL(fileURLWithPath: "/Users/user/.claude/projects/-work-project/a1b2c3.jsonl")

    /// ``typedSession`` with the absolute URL of its file.
    static let filedSession: ExternalSessionSummary = {
        var session = typedSession
        session.fileURL = sessionFile
        return session
    }()

    /// An automated session of Codex with no text and no folder.
    static let automatedSession = ExternalSessionSummary(
        source: codex, sourceID: "rollout-42", path: "2027/01/15/rollout-42.jsonl", size: 8_000_000_000,
        modified: SessionsToolFixtures.fixedDate, isAutomated: true, state: .found)

    /// A session that the index adds after the first page.
    static let addedSession = ExternalSessionSummary(
        source: claudeCode, sourceID: "d4e5f6", path: "-work-project/d4e5f6.jsonl", projectKey: "-work-project",
        size: 2048, modified: SessionsToolFixtures.fixedDate, cwd: SessionsToolFixtures.workingFolder,
        title: "Add the cache", state: .read)

    /// One entry of a history.
    ///
    /// - Parameters:
    ///   - kind: The kind of the entry.
    ///   - text: The text of the entry, at `content.text`, or `nil`.
    ///   - title: The title of the entry, or `nil`.
    ///   - status: The status of the entry, or `nil`.
    /// - Returns: The entry, at the fixed date.
    static func entry(
        _ kind: String, text: String? = nil, title: String? = nil, status: String? = nil
    ) -> SessionTranscriptEntry {
        var fields: [String: OperationValue] = [:]
        fields["content"] = text.map { .object(["type": .string("text"), "text": .string($0)]) }
        fields["title"] = title.map(OperationValue.string)
        fields["status"] = status.map(OperationValue.string)
        return SessionTranscriptEntry(kind: kind, timestamp: SessionsToolFixtures.fixedDate, payload: .object(fields))
    }

    /// The batches of a history of `count` turns, one batch for each turn:
    /// a user prompt, a thought, an answer, a tool call and its result.
    ///
    /// - Parameters:
    ///   - count: The number of turns.
    ///   - answerText: The text of the answer of each turn, or `nil` for
    ///     `answer` and the number of the turn.
    /// - Returns: The batches.
    static func turns(_ count: Int, answerText: String? = nil) -> [ExternalSessionUpdateBatch] {
        (1...count).map { number in
            ExternalSessionUpdateBatch(entries: [
                entry("user_message_chunk", text: "prompt \(number)"),
                entry("agent_thought_chunk", text: "thought \(number)"),
                entry("agent_message_chunk", text: answerText ?? "answer \(number)"),
                entry("tool_call", title: "Read file\(number).swift"),
                entry("tool_call_update", text: "contents \(number)", status: "completed"),
            ])
        }
    }

    // MARK: - The recorded calls

    /// Each query, the oldest first.
    var queries: [ExternalSessionQuery] {
        state.withLock { $0.queries }
    }

    /// Each folder of `externalSessionChanges(folder:)`, the oldest first.
    var changeFolders: [URL?] {
        state.withLock { $0.changeFolders }
    }

    /// Each session of `externalSessionUpdates(of:)`, the oldest first.
    var updateSessions: [ExternalSessionID] {
        state.withLock { $0.updateSessions }
    }

    /// Each continue request, the oldest first.
    var continueRequests: [ExternalSessionContinueRequest] {
        state.withLock { $0.continueRequests }
    }

    /// The scope of each count, the oldest first.
    var countScopes: [CountScope] {
        state.withLock { $0.countScopes }
    }

    /// The source of each rebuild, the oldest first.
    var rebuildSources: [String] {
        state.withLock { $0.rebuildSources }
    }

    /// The session of each lookup, the oldest first.
    var lookupSessions: [ExternalSessionID] {
        state.withLock { $0.lookupSessions }
    }

    /// Adds a session to the index, and sends the change to each follower.
    ///
    /// - Parameters:
    ///   - session: The session that the index adds.
    ///   - indexState: The progress of the index after the change.
    func add(
        _ session: ExternalSessionSummary, indexState: ExternalSessionIndexState,
        folderIndexState: ExternalSessionIndexState? = nil
    ) {
        send(ExternalSessionChange(changed: [session], indexState: indexState, folderIndexState: folderIndexState))
    }

    /// Puts a change into the index, and sends it to each follower, as the
    /// index of the real host does: the page has the new state when a follower
    /// gets the change.
    ///
    /// - Parameter change: The change.
    func send(_ change: ExternalSessionChange) {
        state.withLock { state in
            state.sessions.removeAll { change.removed.contains($0.id) }
            for row in change.changed {
                if let place = state.sessions.firstIndex(where: row.isFile) {
                    state.sessions[place] = row
                } else {
                    state.sessions.append(row)
                }
            }
            state.indexState = change.indexState
            for follower in state.followers {
                follower.yield(change)
            }
        }
    }

    // MARK: - ExternalSessionHost

    /// Records the query, and gives the sessions of its source, its folder
    /// and its automated filter.
    ///
    /// - Parameter query: The query.
    /// - Returns: The page.
    /// - Throws: `CancellationError` after the cancellation of a waiting
    ///   call.
    func externalSessions(_ query: ExternalSessionQuery) async throws -> ExternalSessionPage {
        let number = state.withLock { state in
            state.queries.append(query)
            return state.queries.count
        }
        if blocksCalls {
            try await waitForCancellation(started: queryStart, cancelled: queryCancellation)
        }
        if let answeredQueries, number > answeredQueries {
            throw ExternalSessionError.sourceUnreadable(source: query.source ?? Self.claudeCode)
        }
        if let cursor = query.cursor, cursor == invalidCursor {
            throw ExternalSessionError.invalidCursor(cursor)
        }
        let matching = sessions.filter { session in
            (query.source ?? session.source) == session.source
                && (query.folder.map { $0.path == session.cwd?.path } ?? true)
                && (query.automated || !session.isAutomated)
        }
        let size = min(query.limit ?? .max, hostPageSize)
        let ordered = cursorNamesLastRow ? matching.sorted { Self.key(of: $0) > Self.key(of: $1) } : matching
        let page = ordered.dropFirst(try start(of: query.cursor, in: ordered)).prefix(size)
        return ExternalSessionPage(
            sessions: Array(page), indexState: indexState,
            nextCursor: nextCursor ?? (page.endIndex < ordered.endIndex ? cursor(after: page) : nil),
            unreadableSources: unreadableSources, folderIndexState: query.folder == nil ? nil : folderIndexState)
    }

    /// Records the scope, and counts the typed and the automated sessions of
    /// its source and its folder.
    ///
    /// - Parameters:
    ///   - source: The source agent, or `nil` for each source.
    ///   - folder: The working folder, or `nil` for each folder.
    /// - Returns: The counts, with ``folderIndexState`` for a scope with a
    ///   folder when the fake has one, else with ``indexState``.
    /// - Throws: `CancellationError` after the cancellation of a waiting
    ///   call.
    func externalSessionCounts(source: String?, folder: URL?) async throws -> ExternalSessionCounts {
        state.withLock { $0.countScopes.append(CountScope(source: source, folder: folder)) }
        if blocksCalls {
            try await waitForCancellation(started: queryStart, cancelled: queryCancellation)
        }
        let matching = sessions.filter { session in
            (source ?? session.source) == session.source && (folder.map { $0.path == session.cwd?.path } ?? true)
        }
        let automatedCount = matching.filter(\.isAutomated).count
        return ExternalSessionCounts(
            typedCount: matching.count - automatedCount, automatedCount: automatedCount,
            indexState: folder == nil ? indexState : folderIndexState ?? indexState)
    }

    /// Records the session, and gives its entry in the index of the fake.
    ///
    /// - Parameter session: The external session.
    /// - Returns: The entry, or `nil` when the fake has no such session.
    /// - Throws: ``ExternalSessionError/sourceUnreadable(source:)`` for a
    ///   source that the fake cannot read.
    func externalSession(_ session: ExternalSessionID) async throws -> ExternalSessionSummary? {
        state.withLock { $0.lookupSessions.append(session) }
        if unreadableSources.contains(session.source) {
            throw ExternalSessionError.sourceUnreadable(source: session.source)
        }
        return sessions.first { $0.id == session }
    }

    /// Records the source of the rebuild.
    ///
    /// - Parameter source: The source agent.
    /// - Throws: ``ExternalSessionError/sourceUnreadable(source:)`` for a
    ///   source that the fake does not know or cannot read.
    func rebuildExternalSessionIndex(source: String) async throws {
        state.withLock { $0.rebuildSources.append(source) }
        guard Self.knownSources.contains(source), !unreadableSources.contains(source) else {
            throw ExternalSessionError.sourceUnreadable(source: source)
        }
    }

    /// Records the folder, and gives a stream that ``send(_:)`` feeds. Its
    /// first element has no row and the progress of the index now, as the stream
    /// of the real host.
    ///
    /// - Parameter folder: The folder to follow.
    /// - Returns: The stream.
    func externalSessionChanges(folder: URL?) -> AsyncStream<ExternalSessionChange> {
        let (stream, continuation) = AsyncStream.makeStream(of: ExternalSessionChange.self)
        state.withLock { state in
            state.changeFolders.append(folder)
            continuation.yield(
                ExternalSessionChange(
                    changed: [], indexState: state.indexState,
                    folderIndexState: folder == nil ? nil : folderIndexState))
            state.followers.append(continuation)
        }
        return stream
    }

    /// Records the session, and gives ``batches``.
    ///
    /// - Parameter session: The session.
    /// - Returns: The stream. It finishes with
    ///   ``ExternalSessionError/sourceUnreadable(source:)`` for a source that
    ///   the fake cannot read, and with
    ///   ``ExternalSessionError/unknownSession(_:)`` for a session that the
    ///   index does not have.
    func externalSessionUpdates(of session: ExternalSessionID) -> AsyncThrowingStream<
        ExternalSessionUpdateBatch, any Error
    > {
        state.withLock { $0.updateSessions.append(session) }
        let termination = updateTermination
        let error = updateError(of: session)
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { reason in
                if case .cancelled = reason {
                    termination.yield(true)
                } else {
                    termination.yield(false)
                }
            }
            if let error {
                continuation.finish(throwing: error)
                return
            }
            for batch in batches {
                continuation.yield(dated(batch))
            }
            if failsAfterUpdates {
                continuation.finish(throwing: ExternalSessionHostFailure(description: Self.brokenEnd))
            } else if finishesUpdates {
                continuation.finish()
            }
        }
    }

    /// Records the request, and gives a new session in the folder of the
    /// request, else in the working folder of the session.
    ///
    /// - Parameter request: The request.
    /// - Returns: The summary of the new session, with the name of the
    ///   request, else `claude-code`.
    /// - Throws: ``ExternalSessionError`` for a source that the fake cannot
    ///   read, a session that the index does not have, and a folder in which
    ///   it cannot make a session; `CancellationError` after the
    ///   cancellation of a waiting call.
    func continueExternalSession(_ request: ExternalSessionContinueRequest) async throws -> SessionSummary {
        state.withLock { $0.continueRequests.append(request) }
        if blocksCalls {
            try await waitForCancellation(started: continueStart, cancelled: continueCancellation)
        }
        if let error = updateError(of: request.session) {
            throw error
        }
        let source = sessions.first { $0.id == request.session }
        let folder = request.folder ?? source?.cwd ?? SessionsToolFixtures.workingFolder
        if unavailableFolders.contains(where: { $0.path == folder.path }) {
            throw ExternalSessionError.folderUnavailable(folder)
        }
        return SessionsToolFixtures.summary(title: request.name ?? Self.claudeCode, folder: folder)
    }

    // MARK: - Helpers

    /// A batch with ``sessionDate`` as the date of each entry, as the host of
    /// ACPAgent gives it.
    ///
    /// - Parameter batch: The batch.
    /// - Returns: The batch with the date.
    private func dated(_ batch: ExternalSessionUpdateBatch) -> ExternalSessionUpdateBatch {
        var dated = batch
        dated.entries = batch.entries.map { entry in
            var entry = entry
            entry.timestamp = sessionDate
            return entry
        }
        return dated
    }

    /// The order key of a row in a fake that pages by the last row: the
    /// date in milliseconds, then the path.
    private struct RowKey: Comparable {
        /// The ``ExternalSessionSummary/displayDate`` in milliseconds.
        let milliseconds: Int64

        /// The path of the file, relative to the root of its source.
        let path: String

        /// The text of the key in a cursor: a word of letters and digits, as the
        /// cursor of a real host is, so the answer of the tool shows it with no
        /// quotation marks. The date, then the hexadecimal bytes of the path.
        var text: String {
            "\(milliseconds)\(Self.separator)" + path.utf8.map { String($0, radix: Self.hexRadix) }.joined(separator: Self.byteSeparator)
        }

        /// The text between the date and the path of a cursor.
        private static let separator = "x"

        /// The text between two bytes of the path in a cursor.
        private static let byteSeparator = "z"

        /// The radix of a byte in a cursor.
        private static let hexRadix = 16

        /// Reads the key of a cursor.
        ///
        /// - Parameter text: The cursor, as ``text`` writes it.
        /// - Returns: The key, or `nil` for a text that is not a key.
        init?(parsing text: String) {
            let parts = text.split(separator: Character(Self.separator), maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let milliseconds = Int64(parts[0]) else {
                return nil
            }
            let bytes = parts[1].split(separator: Character(Self.byteSeparator)).compactMap { UInt8($0, radix: Self.hexRadix) }
            self.init(milliseconds: milliseconds, path: String(decoding: bytes, as: UTF8.self))
        }

        /// Makes a key.
        ///
        /// - Parameters:
        ///   - milliseconds: The date in milliseconds.
        ///   - path: The path of the file.
        init(milliseconds: Int64, path: String) {
            self.milliseconds = milliseconds
            self.path = path
        }

        /// Orders by the date, then by the path.
        static func < (first: RowKey, second: RowKey) -> Bool {
            (first.milliseconds, first.path) < (second.milliseconds, second.path)
        }
    }

    /// The key of a row.
    ///
    /// - Parameter session: The row.
    /// - Returns: The key.
    private static func key(of session: ExternalSessionSummary) -> RowKey {
        RowKey(milliseconds: Int64((session.displayDate.timeIntervalSince1970 * 1000).rounded()), path: session.path)
    }

    /// The place of the first session of a page.
    ///
    /// - Parameters:
    ///   - cursor: The cursor of the query, or `nil` for the first page.
    ///   - matching: The sessions that match the query, in the order of the
    ///     fake.
    /// - Returns: The place, from 0.
    /// - Throws: ``ExternalSessionError/invalidCursor(_:)`` for a cursor that
    ///   is not a key of a row, in a fake that pages by the last row.
    private func start(of cursor: String?, in matching: [ExternalSessionSummary]) throws -> Int {
        guard let cursor else {
            return 0
        }
        guard cursorNamesLastRow else {
            return Int(cursor) ?? 0
        }
        guard let after = RowKey(parsing: cursor) else {
            throw ExternalSessionError.invalidCursor(cursor)
        }
        return matching.firstIndex { Self.key(of: $0) < after } ?? matching.count
    }

    /// The cursor of the page after a page.
    ///
    /// - Parameter page: The sessions of the page.
    /// - Returns: The cursor, as ``cursorNamesLastRow`` tells.
    private func cursor(after page: ArraySlice<ExternalSessionSummary>) -> String? {
        guard cursorNamesLastRow else {
            return String(page.endIndex)
        }
        return page.last.map { Self.key(of: $0).text }
    }

    /// The error of a read or a continue of a session.
    ///
    /// - Parameter session: The session.
    /// - Returns: The error, or `nil` when the fake can read the session.
    private func updateError(of session: ExternalSessionID) -> ExternalSessionError? {
        if unreadableSources.contains(session.source) {
            return .sourceUnreadable(source: session.source)
        }
        guard sessions.contains(where: { $0.id == session }) else {
            return .unknownSession(session)
        }
        return nil
    }

    /// Signals the start, waits until the task is cancelled, signals the
    /// cancellation, and throws `CancellationError`.
    ///
    /// - Parameters:
    ///   - started: The signal of the start.
    ///   - cancelled: The signal of the cancellation.
    /// - Throws: `CancellationError`.
    private func waitForCancellation(
        started: AsyncStream<Void>.Continuation, cancelled: AsyncStream<Void>.Continuation
    ) async throws {
        let (wait, keep) = AsyncStream.makeStream(of: Void.self)
        state.withLock { $0.waits.append(keep) }
        started.yield()
        for await _ in wait {}
        cancelled.yield()
        throw CancellationError()
    }
}

extension ExternalSessionSummary {
    /// Tells if this row is of the same file as another row.
    ///
    /// - Parameter other: The other row.
    /// - Returns: `true` for the same source and the same path.
    func isFile(of other: ExternalSessionSummary) -> Bool {
        source == other.source && path == other.path
    }
}
