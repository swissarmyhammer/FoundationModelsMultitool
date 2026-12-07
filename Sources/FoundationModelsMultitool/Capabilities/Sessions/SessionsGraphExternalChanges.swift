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
/// The filter keeps what the client has now for each file of the index. A new
/// row goes to the client when it is different, with only the sessions that the
/// client can see now, from these two rows:
///
/// - the last answer of the subscription for this file,
/// - the last row of the index for this file. Thus a hidden continue gives no
///   event also when the access of the client changed before it.
///
/// A change with no row and a removal go to the client at each time, because a
/// continue always has a row and removes nothing. The progress of a change whose
/// rows are all hidden goes with the next event.
///
/// The host tells a removed file only by the id of its session, and two files can
/// have one id. A client then removes each row of the id. Thus the event of a
/// removal also has the rows of that id that the index has now.
///
/// A read of the index can be newer than the rows that the stream still has. For
/// a file whose state came from such a read, the stream can thus give an old row,
/// and the row alone does not tell if it is old. The filter then reads the index,
/// and the row of the index decides. This ends when the stream gives the row that
/// the index has.
///
/// This does not hide each hidden continue (card 01M977DHX0FX332ZPD7CDS1QEX). In
/// the sequences that `docs/SECURITY.md` names, a client can get a row one more
/// time, and can guess that a hidden continue is probable. It never gets an id of
/// a hidden session, and the last row that it gets is correct.
///
/// A failed read of the directory or of the index does not end the subscription.
/// The rows that need the read wait, and the filter compares them again at the
/// next change.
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

    /// What the client has for one file.
    private struct LastRow {
        /// The row as the host gave it.
        var row: ExternalSessionSummary

        /// The continued sessions of the last answer of the subscription. The
        /// other fields of that answer are always those of ``row``, because a
        /// different field makes an event.
        let answered: [ExternalSessionContinuation]

        /// True when the stream can still give an older row of the file.
        var isAheadOfStream = false

        /// The last answer of the subscription.
        var answer: ExternalSessionSummary {
            var answer = row
            answer.continuedSessions = answered
            return answer
        }
    }

    /// The index of the host.
    private let index: SessionsGraphExternalIndex

    /// The sessions of the directory as the client sees them.
    private let sessions: SessionsVisibility

    /// What the client has for each file.
    private var lastRows: [File: LastRow] = [:]

    /// The files that a read of the index did not have, and whose removal the
    /// stream did not give yet. The stream can still give a row of them.
    private var goneFiles: [File: ExternalSessionID] = [:]

    /// The rows that wait for a read, the oldest first.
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
        let gone = before.sessions.filter { !files.contains(File($0)) }
        let removed = gone.map(\.id)
        let change = ExternalSessionChange(
            changed: [], removed: removed, indexState: after.indexState, folderIndexState: after.folderIndexState)
        let changed = await rowsOfRead(after.sessions, removed: Set(removed), access: access)
        for row in gone {
            goneFiles[File(row)] = row.id
        }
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
            let staying = await indexedRows(of: Set(change.removed))
            files = Set(staying.map(File.init))
            updateGoneFiles(removed: change.removed, staying: files)
            changed = await rowsOfRead(staying, removed: Set(change.removed), access: access)
        }
        // A row of a file that the read gave is equal to the row of the read, or
        // it is older.
        changed += await differentRows(of: change.changed.filter { !files.contains(File($0)) }, access: access)
        guard !changed.isEmpty || !change.removed.isEmpty || change.changed.isEmpty else {
            return nil
        }
        return SessionsGraphVisibleExternalChange(changed: changed, change: change)
    }

    /// Keeps the files whose removal the stream did not give yet.
    ///
    /// The host gives one id for each removed file. When more files of an id are
    /// gone than the change has ids, more removals come, and it is not known
    /// which file each one is for.
    ///
    /// - Parameters:
    ///   - removed: The removed ids of the change.
    ///   - staying: The files of these ids that the index has.
    private mutating func updateGoneFiles(removed: [ExternalSessionID], staying: Set<File>) {
        let removals = Dictionary(grouping: removed) { $0 }.mapValues(\.count)
        let known = goneFiles.merging(lastRows.mapValues(\.row.id)) { id, _ in id }
        let gone = Dictionary(grouping: known.filter { removals[$0.value] != nil && !staying.contains($0.key) }) {
            $0.value
        }
        goneFiles = goneFiles.filter { removals[$0.value] == nil }
        for (id, files) in gone where files.count > removals[id, default: 0] {
            for file in files {
                goneFiles[file.key] = id
            }
        }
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
        lastRows = lastRows.filter { !removed.contains($0.value.row.id) }
        heldRows.removeAll { removed.contains($0.id) }
        let different = await holdingOnFailure(rows.filter { lastRows[File($0)]?.row != $0 }) { filter, rows in
            try await filter.compare(rows, access: access)
        }
        for row in different {
            lastRows[File(row.summary)]?.isAheadOfStream = true
        }
        // A held row of the read is ahead of the stream too.
        for row in heldRows where rows.contains(row) {
            if lastRows[File(row)] == nil {
                goneFiles[File(row)] = row.id
            } else {
                lastRows[File(row)]?.isAheadOfStream = true
            }
        }
        return different
    }

    /// The rows of the stream where the client sees something different, the
    /// held rows included.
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
        let isUncertain = { [lastRows, goneFiles] (row: ExternalSessionSummary) in
            lastRows[File(row)]?.isAheadOfStream ?? (goneFiles[File(row)] != nil)
        }
        let certain = await holdingOnFailure(rows.filter { !isUncertain($0) }) { filter, rows in
            try await filter.compare(rows, access: access)
        }
        return certain + (await holdingOnFailure(rows.filter(isUncertain)) { filter, rows in
            try await filter.compareWithIndex(rows, access: access)
        })
    }

    /// Compares some rows. When a read fails, the rows that need a read wait for
    /// the next change.
    ///
    /// - Parameters:
    ///   - rows: The rows.
    ///   - compare: The compare, which keeps the state when it throws.
    /// - Returns: The rows that are different.
    private mutating func holdingOnFailure(
        _ rows: [ExternalSessionSummary],
        compare: (inout Self, [ExternalSessionSummary]) async throws -> [SessionsVisibleExternalSession]
    ) async -> [SessionsVisibleExternalSession] {
        guard !rows.isEmpty else {
            return []
        }
        do {
            return try await compare(&self, rows)
        } catch {
            Self.record(error)
        }
        let simple = rows.filter { !needsDirectory($0) }
        guard !simple.isEmpty, simple.count < rows.count, let different = try? await compare(&self, simple) else {
            heldRows += rows
            return []
        }
        heldRows += rows.filter(needsDirectory)
        return different
    }

    /// Tells if the compare of a row reads the directory.
    ///
    /// - Parameter row: The new row.
    /// - Returns: `true` when the row, or the last row of its file, has a
    ///   continued session.
    private func needsDirectory(_ row: ExternalSessionSummary) -> Bool {
        !row.continuedSessions.isEmpty || lastRows[File(row)]?.row.continuedSessions.isEmpty == false
    }

    /// Compares rows of the stream that can be old. Each one that is different
    /// from what the client has gives place to the row of the index.
    ///
    /// - Parameters:
    ///   - rows: The rows, one for each file.
    ///   - access: The sessions that the client can see now.
    /// - Returns: The rows that are different, as the client sees them.
    /// - Throws: The error of the directory or of the index. The state then
    ///   stays.
    private mutating func compareWithIndex(
        _ rows: [ExternalSessionSummary], access: SessionsVisibility
    ) async throws -> [SessionsVisibleExternalSession] {
        // The compare of a copy tells which rows are different.
        var copy = self
        let different = try await copy.compare(rows, access: access)
        guard !different.isEmpty else {
            self = copy
            return []
        }
        let files = Set(different.map { File($0.summary) })
        let indexed = try await index.page().sessions.filter { files.contains(File($0)) }
        let visible = try await access.hidingContinuations(of: indexed)
        let answers = try await compare(
            rows.filter { !files.contains(File($0)) } + indexed, access: access)
        // The stream can give no older row after the row that the index has. A
        // file that the index does not have keeps its state until its removal.
        let current = visible.map(\.summary)
        for row in different {
            lastRows[File(row.summary)]?.isAheadOfStream = !current.contains(row.summary)
        }
        return answers
    }

    /// Compares new rows with what the client has, and keeps them as what the
    /// client has.
    ///
    /// - Parameters:
    ///   - rows: The new rows, one for each file.
    ///   - access: The sessions that the client can see now.
    /// - Returns: The rows that are different, as the client sees them.
    /// - Throws: The error of the directory. The state then stays.
    private mutating func compare(
        _ rows: [ExternalSessionSummary], access: SessionsVisibility
    ) async throws -> [SessionsVisibleExternalSession] {
        let earlier = rows.compactMap { lastRows[File($0)]?.row }
        // One read of the directory for all the rows.
        let visible = try await access.hidingContinuations(of: rows + earlier)
        let visibleEarlier = Dictionary(
            visible.dropFirst(rows.count).map { (File($0.summary), $0.summary) }) { first, _ in first }
        var different: [SessionsVisibleExternalSession] = []
        for (row, answer) in zip(rows, visible) {
            let file = File(row)
            goneFiles[file] = nil
            if let last = lastRows[file], answer.summary == last.answer || answer.summary == visibleEarlier[file] {
                lastRows[file] = LastRow(row: row, answered: last.answered)
            } else {
                lastRows[file] = LastRow(row: row, answered: answer.summary.continuedSessions)
                different.append(answer)
            }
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
