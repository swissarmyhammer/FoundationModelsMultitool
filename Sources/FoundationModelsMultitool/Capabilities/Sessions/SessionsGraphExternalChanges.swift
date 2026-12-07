// The changes of the `externalSessionChanges` subscription of the `sessions`
// GraphQL endpoint, as the client of the subscription can see them.
//
// The host sends the row of an external session again after a continue,
// because the row has one more session in `continuedSessions`. An external
// client that cannot see the new session would get a row with no different
// field, and thus learn of the hidden session. The filter here sends such a
// client a row only when something that it can see is different.

import Foundation
import FoundationModelsExtras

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
        /// - Throws: An error of the directory.
        mutating func next() async throws -> ExternalSessionChange? {
            while let change = await base.next() {
                guard filter != nil else {
                    return change
                }
                if let visible = try await filter?.visiblePart(of: change) {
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

/// Removes from the changes of the index each row where an external client
/// sees nothing different.
///
/// The filter keeps the last row of each external session, from the index at
/// the start of the subscription and then from each change. It compares the
/// last row with the new row, both with only the continued sessions that the
/// client can see at that time.
struct SessionsGraphExternalChangeFilter: Sendable {
    /// The sessions of the directory as the client sees them.
    private let sessions: SessionsVisibility

    /// The last row of each external session.
    private var rows: [ExternalSessionID: ExternalSessionSummary] = [:]

    /// The last progress of the index.
    private var indexState: ExternalSessionIndexState

    /// The last progress of the index for the followed folder, or `nil`.
    private var folderIndexState: ExternalSessionIndexState?

    /// Reads the rows that the index has now. The caller starts the stream of
    /// the host after this read. A change before the stream starts is not in
    /// the stream, as for each subscription.
    ///
    /// - Parameters:
    ///   - host: The host of the index.
    ///   - folder: The followed folder, or `nil` for each folder.
    ///   - sessions: The sessions of the directory as the client sees them.
    /// - Throws: ``SessionsRefusal`` with the code `EXTERNAL_SESSION_FAILED`
    ///   when the host cannot read the index, or `CancellationError`.
    init(host: any ExternalSessionHost, folder: URL?, sessions: SessionsVisibility) async throws {
        self.sessions = sessions
        let page = try await SessionsToolContext.externalHostResult(failure: SessionsToolText.externalListFailed) {
            try await host.externalSessions(
                ExternalSessionQuery(folder: folder, automated: true, limit: SessionsVisibility.unboundedLimit))
        }
        indexState = page.indexState
        folderIndexState = page.folderIndexState
        for row in page.sessions {
            rows[row.id] = row
        }
    }

    /// The part of a change that the client gets.
    ///
    /// - Parameter change: The change of the host.
    /// - Returns: The change with the rows where the client sees something
    ///   different, or `nil` when the filter removed the rows of the change
    ///   and the change has no removed session and no progress.
    /// - Throws: An error of the directory.
    mutating func visiblePart(of change: ExternalSessionChange) async throws -> ExternalSessionChange? {
        for id in change.removed {
            rows[id] = nil
        }
        var visible = change
        visible.changed = try await differentRows(of: change.changed)
        let hasProgress = change.indexState != indexState || change.folderIndexState != folderIndexState
        indexState = change.indexState
        folderIndexState = change.folderIndexState
        let hasNews = !visible.changed.isEmpty || !change.removed.isEmpty || hasProgress
        return hasNews || change.changed.isEmpty ? visible : nil
    }

    /// The rows where the client sees something different. The filter then
    /// keeps each new row as the last row of its session.
    ///
    /// - Parameter newRows: The rows of a change.
    /// - Returns: The rows of a session with no last row, and the rows that
    ///   are different from the last row for the client.
    /// - Throws: An error of the directory.
    private mutating func differentRows(
        of newRows: [ExternalSessionSummary]
    ) async throws -> [ExternalSessionSummary] {
        let sessions = sessions.now
        let lastRows = newRows.compactMap { rows[$0.id] }
        for row in newRows {
            rows[row.id] = row
        }
        let visibleRows = try await sessions.hidingContinuations(of: newRows)
        let visibleLastRows = try await sessions.hidingContinuations(of: lastRows)
        let seen = Dictionary(visibleLastRows.map { ($0.id, $0) }) { first, _ in first }
        return visibleRows.filter { seen[$0.id] != $0 }
    }
}
