// The changes of the `externalSessionChanges` subscription of the `sessions`
// GraphQL endpoint, as the client of the subscription can see them.
//
// The host sends the row of an external session again after a continue,
// because the row has one more session in `continuedSessions`. An external
// client that cannot see the new session would get a row with no different
// field, and thus learn of the hidden session. The filter here has one rule: an
// external client gets a row only when the row that it can see is different.

import Foundation
import FoundationModelsExtras

/// One change of the index of the host, with only the continued sessions that
/// one client can see.
struct SessionsGraphVisibleExternalChange: Sendable {
    /// The rows that the index added or changed.
    let changed: [SessionsVisibleExternalSession]

    /// The change of the host, which gives the removed sessions and the
    /// progress. The client gets ``changed`` in place of its rows.
    let change: ExternalSessionChange
}

/// The changes of the index of the host, for the client of one subscription.
///
/// The sequence reads the stream of the host in the task of its reader, with
/// no task of its own. Thus, when the reader stops, the stream of the host
/// stops too.
struct SessionsGraphExternalChanges: AsyncSequence, Sendable {
    /// One change of the index, as the client can see it.
    typealias Element = SessionsGraphVisibleExternalChange

    /// The sessions of the directory as the client sees them.
    private let sessions: SessionsVisibility

    /// The stream of the host.
    private let base: AsyncStream<ExternalSessionChange>

    /// The change of the index during the start, or `nil`.
    private let first: SessionsGraphVisibleExternalChange?

    /// The filter of an external client, or `nil` for the agent and a device
    /// of the user, which get each change.
    private let filter: SessionsGraphExternalChangeFilter?

    /// Starts the stream of the host.
    ///
    /// For an external client, the index is read before and after the start of
    /// the stream. The difference between the two reads is the first event, so
    /// the client gets each row that the index adds during the start, and a
    /// hidden continue makes no difference.
    ///
    /// - Parameters:
    ///   - host: The host of the index.
    ///   - folder: The followed folder, or `nil` for each folder.
    ///   - sessions: The sessions of the directory as the client sees them.
    /// - Throws: ``SessionsRefusal`` with the code `EXTERNAL_SESSION_FAILED`
    ///   when the host cannot read the index, or `CancellationError`.
    init(host: any ExternalSessionHost, folder: URL?, sessions: SessionsVisibility) async throws {
        self.sessions = sessions
        // One access for the complete start.
        let access = sessions.now
        guard access.externalViewer != nil else {
            (base, first, filter) = (host.externalSessionChanges(folder: folder), nil, nil)
            return
        }
        let index = SessionsGraphExternalIndex(host: host, folder: folder)
        let before = try await index.page()
        base = host.externalSessionChanges(folder: folder)
        let after = try await index.page()
        var filter = await SessionsGraphExternalChangeFilter(
            index: index, sessions: sessions, rows: before.sessions, access: access)
        first = await filter.difference(from: before, to: after, access: access)
        self.filter = filter
    }

    /// The iterator of the changes.
    struct AsyncIterator: AsyncIteratorProtocol {
        /// The sessions of the directory as the client sees them.
        fileprivate let sessions: SessionsVisibility

        /// The iterator of the stream of the host.
        fileprivate var base: AsyncStream<ExternalSessionChange>.AsyncIterator

        /// The change of the index during the start, until the client got it.
        fileprivate var first: SessionsGraphVisibleExternalChange?

        /// The filter of an external client, or `nil`.
        fileprivate var filter: SessionsGraphExternalChangeFilter?

        /// The next change that the client gets.
        ///
        /// - Returns: The change, or `nil` after the last change.
        /// - Throws: Nothing for an external client. For the agent and a device
        ///   of the user, the step that hides sessions reads no directory.
        mutating func next() async throws -> SessionsGraphVisibleExternalChange? {
            if let first = first.take() {
                return first
            }
            while let change = await base.next() {
                guard filter != nil else {
                    return SessionsGraphVisibleExternalChange(
                        changed: try await sessions.hidingContinuations(of: change.changed), change: change)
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
        AsyncIterator(sessions: sessions, base: base.makeAsyncIterator(), first: first, filter: filter)
    }
}

/// The rows of the index of the host for one subscription.
struct SessionsGraphExternalIndex: Sendable {
    /// The host of the index.
    let host: any ExternalSessionHost

    /// The followed folder, or `nil` for each folder.
    let folder: URL?

    /// Reads each row that the index has now.
    ///
    /// - Returns: The page with each row.
    /// - Throws: ``SessionsRefusal`` with the code `EXTERNAL_SESSION_FAILED`
    ///   when the host cannot read the index, or `CancellationError`.
    func page() async throws -> ExternalSessionPage {
        try await SessionsToolContext.externalHostResult(failure: SessionsToolText.externalListFailed) {
            try await host.externalSessions(
                ExternalSessionQuery(folder: folder, automated: true, limit: SessionsVisibility.unboundedLimit))
        }
    }
}

/// Gives an external client only the rows of the index where it sees something
/// different.
///
/// The filter keeps the last row of each file of the index. A new row goes to
/// the client when it is different, with only the sessions that the client can
/// see now, from these rows:
///
/// - the last answer of the subscription for this file,
/// - the last row of the index for this file. Thus a hidden continue gives no
///   event also when the access of the client changed before it.
/// - the row before a read of the index, while the stream of the host can still
///   give it.
///
/// A change with no row and a removal go to the client at each time, because a
/// continue always has a row and removes nothing. The progress of a change whose
/// rows are all hidden goes with the next event.
///
/// The host tells a removed file only by the id of its session, and two files can
/// have one id. A client then removes each row of the id. Thus the event of a
/// removal also has the rows of that id that the index has now.
///
/// A failed read of the directory does not end the subscription. The rows that
/// need the read wait, and the filter compares them again at the next change.
struct SessionsGraphExternalChangeFilter: Sendable {
    /// One file of the index. The index keeps one row for each file. The id of a
    /// session is not a key: the id of a Claude Code session is the name of its
    /// file, and two folders can have a file with the same name.
    private struct File: Hashable {
        /// The source agent, whose root has the file.
        let source: String

        /// The path of the file in the root.
        let path: String

        /// The file of a row.
        ///
        /// - Parameter row: The row.
        init(_ row: ExternalSessionSummary) {
            (source, path) = (row.source, row.path)
        }
    }

    /// The last row of one file.
    private struct LastRow {
        /// The row as the host gave it.
        var row: ExternalSessionSummary

        /// The continued sessions of the last answer of the subscription. The
        /// other fields of that answer are always those of ``row``, because a
        /// different field makes an event.
        let answered: [ExternalSessionContinuation]

        /// The row before the read of the index that gave ``row``, or `nil` when
        /// ``row`` is from the stream. The stream can give this older row after
        /// the read.
        var older: ExternalSessionSummary?

        /// The rows of the index that a new row is compared with.
        var rows: [ExternalSessionSummary] {
            [row] + [older].compactMap { $0 }
        }
    }

    /// The index of the host.
    private let index: SessionsGraphExternalIndex

    /// The sessions of the directory as the client sees them.
    private let sessions: SessionsVisibility

    /// The last row of each file.
    private var lastRows: [File: LastRow] = [:]

    /// The rows that wait for a read of the directory, the oldest first.
    private var heldRows: [ExternalSessionSummary] = []

    /// Makes the filter with the rows that the client starts with.
    ///
    /// - Parameters:
    ///   - index: The index of the host.
    ///   - sessions: The sessions of the directory as the client sees them.
    ///   - rows: The rows of the index before the start of the stream.
    ///   - access: The sessions that the client can see at the start.
    fileprivate init(
        index: SessionsGraphExternalIndex, sessions: SessionsVisibility, rows: [ExternalSessionSummary],
        access: SessionsVisibility
    ) async {
        self.index = index
        self.sessions = sessions
        var visible: [SessionsVisibleExternalSession] = []
        do {
            visible = try await access.hidingContinuations(of: rows)
        } catch {
            // No continued session is then an answer yet.
            Self.record(error)
        }
        for (position, row) in rows.enumerated() {
            let answered = visible.isEmpty ? [] : visible[position].summary.continuedSessions
            lastRows[File(row)] = LastRow(row: row, answered: answered)
        }
    }

    /// The change that the client gets for the time between two reads of the
    /// index.
    ///
    /// - Parameters:
    ///   - before: The first read, whose rows the filter has.
    ///   - after: The second read.
    ///   - access: The sessions that the client can see.
    /// - Returns: The change, or `nil` when the client sees no difference.
    fileprivate mutating func difference(
        from before: ExternalSessionPage, to after: ExternalSessionPage, access: SessionsVisibility
    ) async -> SessionsGraphVisibleExternalChange? {
        let files = Set(after.sessions.map(File.init))
        let removed = before.sessions.filter { !files.contains(File($0)) }.map(\.id)
        let change = ExternalSessionChange(
            changed: [], removed: removed, indexState: after.indexState, folderIndexState: after.folderIndexState)
        let changed = await rowsOfRead(after.sessions, removed: Set(removed), access: access)
        return changed.isEmpty && removed.isEmpty
            ? nil : SessionsGraphVisibleExternalChange(changed: changed, change: change)
    }

    /// The part of a change of the stream that the client gets.
    ///
    /// - Parameter change: The change of the host.
    /// - Returns: The change with the rows where the client sees something
    ///   different, or `nil` when all its rows are hidden.
    fileprivate mutating func visiblePart(
        of change: ExternalSessionChange
    ) async -> SessionsGraphVisibleExternalChange? {
        let access = sessions.now
        var changed: [SessionsVisibleExternalSession] = []
        var files: Set<File> = []
        if !change.removed.isEmpty {
            let removed = Set(change.removed)
            let staying = await indexedRows(of: removed)
            files = Set(staying.map(File.init))
            changed = await rowsOfRead(staying, removed: removed, access: access)
        }
        // A row of a file that the read gave is equal to the row of the read, or
        // it is older.
        changed += await differentRows(of: change.changed.filter { !files.contains(File($0)) }, access: access)
        guard !changed.isEmpty || !change.removed.isEmpty || change.changed.isEmpty else {
            return nil
        }
        return SessionsGraphVisibleExternalChange(changed: changed, change: change)
    }

    /// Takes the rows of a read of the index.
    ///
    /// - Parameters:
    ///   - rows: The rows of the read.
    ///   - removed: The ids of the files that went away. The client has no row
    ///     of them, so each row of `rows` with such an id is new for the client.
    ///   - access: The sessions that the client can see now.
    /// - Returns: The rows that the client gets.
    private mutating func rowsOfRead(
        _ rows: [ExternalSessionSummary], removed: Set<ExternalSessionID>, access: SessionsVisibility
    ) async -> [SessionsVisibleExternalSession] {
        let older = lastRows
        lastRows = lastRows.filter { !removed.contains($0.value.row.id) }
        heldRows.removeAll { removed.contains($0.id) }
        let different = await differentRows(of: rows.filter { lastRows[File($0)]?.row != $0 }, access: access)
        for file in different.map({ File($0.summary) }) {
            lastRows[file]?.older = older[file]?.row
        }
        return different
    }

    /// The rows where the client sees something different, the held rows
    /// included.
    ///
    /// - Parameters:
    ///   - newRows: The new rows, one for each file.
    ///   - access: The sessions that the client can see now.
    /// - Returns: The rows as the client sees them.
    private mutating func differentRows(
        of newRows: [ExternalSessionSummary], access: SessionsVisibility
    ) async -> [SessionsVisibleExternalSession] {
        let files = Set(newRows.map(File.init))
        let rows = heldRows.filter { !files.contains(File($0)) } + newRows
        heldRows = []
        do {
            return try await compare(rows, access: access)
        } catch {
            Self.record(error)
            heldRows = rows.filter(needsDirectory)
            // These rows have no continued session, so this compare reads no
            // directory and throws nothing.
            return (try? await compare(rows.filter { !needsDirectory($0) }, access: access)) ?? []
        }
    }

    /// Tells if the compare of a row reads the directory.
    ///
    /// - Parameter row: The new row.
    /// - Returns: `true` when the row, or a row that it is compared with, has a
    ///   continued session.
    private func needsDirectory(_ row: ExternalSessionSummary) -> Bool {
        ([row] + (lastRows[File(row)]?.rows ?? [])).contains { !$0.continuedSessions.isEmpty }
    }

    /// Compares new rows with the last rows of their files, and keeps them as
    /// the last rows.
    ///
    /// - Parameters:
    ///   - rows: The new rows, one for each file.
    ///   - access: The sessions that the client can see now.
    /// - Returns: The rows that are different, as the client sees them.
    /// - Throws: The error of the directory. The last rows then stay.
    private mutating func compare(
        _ rows: [ExternalSessionSummary], access: SessionsVisibility
    ) async throws -> [SessionsVisibleExternalSession] {
        let earlier = rows.flatMap { lastRows[File($0)]?.rows ?? [] }
        // One read of the directory for all the rows.
        let visible = try await access.hidingContinuations(of: rows + earlier)
        let visibleEarlier = Dictionary(grouping: visible.dropFirst(rows.count).map(\.summary), by: File.init)
        var different: [SessionsVisibleExternalSession] = []
        for (row, answer) in zip(rows, visible) {
            let file = File(row)
            if let last = lastRows[file], let known = visibleEarlier[file] {
                var lastAnswer = last.row
                lastAnswer.continuedSessions = last.answered
                if answer.summary == lastAnswer || answer.summary == known[0] {
                    lastRows[file] = LastRow(row: row, answered: last.answered)
                    continue
                }
                // The stream gives a row that is older than the last read.
                if known.dropFirst().contains(answer.summary) {
                    continue
                }
            }
            lastRows[file] = LastRow(row: row, answered: answer.summary.continuedSessions)
            different.append(answer)
        }
        return different
    }

    /// The rows of some ids that the index has now.
    ///
    /// - Parameter ids: The ids.
    /// - Returns: The rows, or none when the host cannot read the index. The
    ///   error goes to the log.
    private func indexedRows(of ids: Set<ExternalSessionID>) async -> [ExternalSessionSummary] {
        do {
            return try await index.page().sessions.filter { ids.contains($0.id) }
        } catch {
            Self.record(error)
            return []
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
