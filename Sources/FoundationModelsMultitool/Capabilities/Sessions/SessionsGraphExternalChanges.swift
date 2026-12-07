// The changes of the `externalSessionChanges` subscription of the `sessions`
// GraphQL endpoint, as the client of the subscription can see them.
//
// The host sends the row of an external session again after a continue,
// because the row has one more session in `continuedSessions`. An external
// client that cannot see the new session would get a row with no different
// field, and thus learn of the hidden session. The filter here has one rule: an
// external client gets an event only when the answer that it can see is
// different.

import Foundation
import FoundationModelsExtras
import ULID

/// The changes of the index of the host, for the client of one subscription.
///
/// The sequence reads the stream of the host in the task of its reader, with
/// no task of its own. Thus, when the reader stops, the stream of the host
/// stops too.
struct SessionsGraphExternalChanges: AsyncSequence, Sendable {
    /// One change of the index.
    typealias Element = ExternalSessionChange

    /// The stream of the host.
    let base: AsyncStream<ExternalSessionChange>

    /// The filter of an external client, or `nil` for the agent and a device
    /// of the user, which get each change.
    let filter: SessionsGraphExternalChangeFilter?

    /// The iterator of the changes.
    struct AsyncIterator: AsyncIteratorProtocol {
        /// The iterator of the stream of the host.
        var base: AsyncStream<ExternalSessionChange>.AsyncIterator

        /// The filter of an external client, or `nil`.
        var filter: SessionsGraphExternalChangeFilter?

        /// The next change that the client gets.
        ///
        /// - Returns: The change, or `nil` after the last change.
        mutating func next() async -> ExternalSessionChange? {
            while let change = await base.next() {
                guard filter != nil else {
                    return change
                }
                if let visible = await filter?.visiblePart(of: change) {
                    return visible
                }
            }
            return nil
        }
    }

    /// Makes the iterator.
    ///
    /// - Returns: The iterator.
    func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(base: base.makeAsyncIterator(), filter: filter)
    }
}

/// Gives an external client only the changes of the index where it sees
/// something different.
///
/// The filter keeps the last row of each file of the index: first the rows of
/// the start of the subscription, and then the rows of each change. A new row
/// goes to the client when it is different, with only the sessions that the
/// client can see now, from the two:
///
/// - the last answer of the subscription for this file, and
/// - the last row of the index for this file. Thus a hidden continue gives no
///   event also when the access of the client changed before it.
///
/// A removed session goes to the client at each time. The progress of the
/// index goes with the next event that the client gets. A change that has only
/// progress is an event when the progress is different from the last one that
/// the client got.
///
/// A failed read of the directory does not end the subscription. The rows that
/// need the read wait, and the filter compares them again at the next change.
struct SessionsGraphExternalChangeFilter: Sendable {
    /// The last row of one file of the index.
    private struct LastRow {
        /// The row as the host gave it.
        let row: ExternalSessionSummary

        /// The continued sessions of the last answer of the subscription. The
        /// other fields of that answer are always those of ``row``, because a
        /// different field makes an event.
        let answeredContinuations: [ExternalSessionContinuation]
    }

    /// The progress of one change.
    private struct Progress: Equatable {
        /// The progress of the index.
        let index: ExternalSessionIndexState

        /// The progress of the followed folder, or `nil`.
        let folder: ExternalSessionIndexState?
    }

    /// The host of the index.
    private let host: any ExternalSessionHost

    /// The followed folder, or `nil` for each folder.
    private let folder: URL?

    /// The sessions of the directory as the client sees them.
    private let sessions: SessionsVisibility

    /// The last row of each file, by the id of its session and by its path.
    /// The index keeps one row for each file, and two files can have one id:
    /// the id of a Claude Code session is the name of its file.
    private var lastRows: [ExternalSessionID: [String: LastRow]] = [:]

    /// The rows that wait for a read of the directory, the oldest first.
    private var heldRows: [ExternalSessionSummary] = []

    /// The last progress that the client got or started with.
    private var answeredProgress: Progress

    /// Reads the rows that the index has now.
    ///
    /// The caller starts the stream of the host before this read, thus no
    /// change is between the two. A change that is in the stream and in this
    /// read gives no event, so a client that wants each row starts the
    /// subscription first and reads the sessions after that.
    ///
    /// - Parameters:
    ///   - host: The host of the index.
    ///   - folder: The followed folder, or `nil` for each folder.
    ///   - sessions: The sessions of the directory as the client sees them.
    /// - Throws: ``SessionsRefusal`` with the code `EXTERNAL_SESSION_FAILED`
    ///   when the host cannot read the index, or `CancellationError`.
    init(host: any ExternalSessionHost, folder: URL?, sessions: SessionsVisibility) async throws {
        self.host = host
        self.folder = folder
        self.sessions = sessions
        let page = try await SessionsToolContext.externalHostResult(failure: SessionsToolText.externalListFailed) {
            try await Self.indexPage(of: host, source: nil, folder: folder)
        }
        answeredProgress = Progress(index: page.indexState, folder: page.folderIndexState)
        // With no read of the directory, no continued session is an answer yet.
        let visible = await Self.visibleSessions(for: page.sessions, of: sessions) ?? []
        for row in page.sessions {
            lastRows[row.id, default: [:]][row.path] = LastRow(
                row: row, answeredContinuations: row.showingContinuations(in: visible).continuedSessions)
        }
    }

    /// The part of a change that the client gets.
    ///
    /// - Parameter change: The change of the host.
    /// - Returns: The change with the rows where the client sees something
    ///   different, or `nil` when the client gets no event.
    mutating func visiblePart(of change: ExternalSessionChange) async -> ExternalSessionChange? {
        await forget(change.removed)
        var visible = change
        visible.changed = await differentRows(of: change.changed)
        let progress = Progress(index: change.indexState, folder: change.folderIndexState)
        // A hidden continue can be the first change with a new progress. Thus
        // a change whose rows are all hidden is no event of the progress.
        let isProgressEvent = change.changed.isEmpty && progress != answeredProgress
        guard !visible.changed.isEmpty || !change.removed.isEmpty || isProgressEvent else {
            return nil
        }
        answeredProgress = progress
        return visible
    }

    /// The rows where the client sees something different, the held rows
    /// included. Each row that the filter compared is then the last row of its
    /// file.
    ///
    /// - Parameter newRows: The rows of a change.
    /// - Returns: The rows, with only the continued sessions that the client
    ///   can see now.
    private mutating func differentRows(of newRows: [ExternalSessionSummary]) async -> [ExternalSessionSummary] {
        let stillHeld = heldRows.filter { held in
            !newRows.contains { $0.id == held.id && $0.path == held.path }
        }
        let rows = stillHeld + newRows
        heldRows = []
        let compared = rows + rows.compactMap { lastRows[$0.id]?[$0.path]?.row }
        let visible = await Self.visibleSessions(for: compared, of: sessions.now)
        var different: [ExternalSessionSummary] = []
        for row in rows {
            let last = lastRows[row.id]?[row.path]
            let hasContinuations = [row, last?.row].contains { $0?.continuedSessions.isEmpty == false }
            if visible == nil, hasContinuations {
                heldRows.append(row)
                continue
            }
            let answer = row.showingContinuations(in: visible ?? [])
            let isDifferent = last.map { Self.isDifferent(answer, from: $0, visible: visible ?? []) } ?? true
            lastRows[row.id, default: [:]][row.path] = LastRow(
                row: row,
                answeredContinuations: isDifferent
                    ? answer.continuedSessions : last?.answeredContinuations ?? [])
            if isDifferent {
                different.append(answer)
            }
        }
        return different
    }

    /// Tells if an answer is different from the last answer of its file and
    /// from the last row of its file.
    ///
    /// - Parameters:
    ///   - answer: The new row as the client sees it now.
    ///   - last: The last row of the file.
    ///   - visible: The sessions that the client can see now.
    /// - Returns: `true` when the two are different from `answer`.
    private static func isDifferent(
        _ answer: ExternalSessionSummary, from last: LastRow, visible: Set<ULID>
    ) -> Bool {
        var lastAnswer = last.row
        lastAnswer.continuedSessions = last.answeredContinuations
        return answer != lastAnswer && answer != last.row.showingContinuations(in: visible)
    }

    /// Removes the last rows and the held rows of removed files.
    ///
    /// The host tells only the id of a removed file. When the id has more
    /// files than the change removes, the index tells which files stay.
    ///
    /// - Parameter removed: The id of each removed file.
    private mutating func forget(_ removed: [ExternalSessionID]) async {
        for (id, files) in Dictionary(grouping: removed, by: \.self) {
            let paths = Set((lastRows[id] ?? [:]).keys).union(heldRows.filter { $0.id == id }.map(\.path))
            let staying = paths.count > files.count ? await indexedPaths(of: id) ?? paths : []
            lastRows[id] = lastRows[id]?.filter { staying.contains($0.key) }
            heldRows.removeAll { $0.id == id && !staying.contains($0.path) }
        }
    }

    /// The paths of the files that have an id in the index now.
    ///
    /// - Parameter id: The id of the session.
    /// - Returns: The paths, or `nil` when the host cannot read the index. The
    ///   error goes to the log.
    private func indexedPaths(of id: ExternalSessionID) async -> Set<String>? {
        do {
            let page = try await Self.indexPage(of: host, source: id.source, folder: folder)
            return Set(page.sessions.filter { $0.id == id }.map(\.path))
        } catch {
            Self.record(error)
            return nil
        }
    }

    /// Each row of the index of the host.
    ///
    /// - Parameters:
    ///   - host: The host of the index.
    ///   - source: The source agent, or `nil` for each source.
    ///   - folder: The folder, or `nil` for each folder.
    /// - Returns: The page with each row.
    /// - Throws: The error of the host.
    private static func indexPage(
        of host: any ExternalSessionHost, source: String?, folder: URL?
    ) async throws -> ExternalSessionPage {
        try await host.externalSessions(
            ExternalSessionQuery(
                source: source, folder: folder, automated: true, limit: SessionsVisibility.unboundedLimit))
    }

    /// The sessions that the client can see, for the continued sessions of
    /// some rows.
    ///
    /// - Parameters:
    ///   - rows: The rows. With no continued session in them, the directory is
    ///     not read.
    ///   - sessions: The sessions of the directory as the client sees them.
    /// - Returns: The ids, or `nil` when the directory cannot be read. The
    ///   error goes to the log.
    private static func visibleSessions(
        for rows: [ExternalSessionSummary], of sessions: SessionsVisibility
    ) async -> Set<ULID>? {
        guard rows.contains(where: { !$0.continuedSessions.isEmpty }) else {
            return []
        }
        do {
            return Set(try await sessions.eachSession().map(\.id))
        } catch {
            record(error)
            return nil
        }
    }

    /// Writes a failed read to the log. The read of a subscription that its
    /// client stopped is no failure.
    ///
    /// - Parameter error: The error of the read.
    private static func record(_ error: any Error) {
        guard !Task.isCancelled else {
            return
        }
        MultitoolTelemetry.logger.log(
            .externalChangeReadFailed, level: .error, metadata: MultitoolTelemetry.errorMetadata(of: error))
    }
}

extension ExternalSessionSummary {
    /// This row with only some of its continued sessions.
    ///
    /// - Parameter visible: The sessions that stay.
    /// - Returns: The row.
    func showingContinuations(in visible: Set<ULID>) -> ExternalSessionSummary {
        var row = self
        row.continuedSessions.removeAll { !visible.contains($0.sessionID) }
        return row
    }
}
