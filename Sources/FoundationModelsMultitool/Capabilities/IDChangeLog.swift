// The change log of an endpoint whose change names the ids to read again:
// Extras `KeyedChangeLog`, keyed by id (card ^442p8ys).
//
// The source of "keep the newest change of each id, and no count" is the
// feed contract (`GraphQLChangeFeedText`): a change means "read the object of
// each id again", so only the newest change of an id carries information. A
// client far behind gets the newest change of each id, and no
// `RESYNC_REQUIRED` for a lost older change. Each client of these endpoints
// has full access, so it is a `.trusted` audience, and it sees each id.
//
// The memory: the log keeps one change for each id that it saw, until the
// endpoint goes away. No client stops seeing an id, so the endpoints never
// call `dropHistory(of:)`: a delete is the newest change of its id, and a
// client that is behind must still get it. For `files`, each path that the
// session folder held, also a temporary or deleted one, keeps one change for
// the life of the endpoint.

import Foundation
import FoundationModelsExtras

/// The change log of the `files` and the `mcpServers` endpoints: Extras
/// `KeyedChangeLog`, whose key is one id of a change.
typealias IDChangeLog = KeyedChangeLog<ChangedIDs, String>

extension KeyedChangeLog where Event == ChangedIDs, Key == String {
    /// Stores one change as the newest change of each of its ids.
    ///
    /// The ids are the keys of the change. The change stays while it is the
    /// newest change of one of them. A change with no id stores nothing.
    ///
    /// - Parameter ids: The ids that the change added, changed and removed.
    func append(_ ids: ChangedIDs) {
        let keys = ids.added + ids.changed + ids.removed
        guard let first = keys.first else {
            return
        }
        append(ids, key: first, relatedKeys: Array(keys.dropFirst()))
    }
}

extension IDChange {
    /// Makes the change of one entry of an ``IDChangeLog``.
    ///
    /// - Parameter entry: The entry, which gives the cursor, the time and the
    ///   ids.
    init(_ entry: KeyedChangeLogEntry<ChangedIDs, String>) {
        self.init(cursor: entry.cursor, at: entry.at, ids: entry.event)
    }
}
