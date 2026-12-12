// The work of `rollback snapshot`, the GraphQL-only operation of
// ``SnapshotsTool``, and its result.
//
// The work makes the full work tree of the session key of the bound session
// equal to the tree after one snapshot, or to the baseline for index 0. A
// rollback is a revert, as in git: the history is append only. The rollback
// itself becomes a new snapshot at the end of the list, and the snapshots
// after the restored one stay. Thus a second rollback can roll forward, and a
// rollback can itself be rolled back.
//
// A rollback inside a `runCode` snippet does not make a second snapshot.
// The store sets its `last` tree to the restored tree. A change in the
// snippet before the rollback goes into a `pending` snapshot. The
// `PostToolUse` snapshot of the `runCode` call finds only the changes after
// the rollback, and makes no snapshot when there is none.

import Foundation
import FoundationModels
import FoundationModelsHooks

/// The result of `rollback snapshot`: the new rollback snapshot,
/// "no change", or the correction that says why no rollback was made.
@Generable(
    description: "the new rollback checkpoint with the files it changed, or isUnchanged when the work tree is "
        + "already equal to that point, or the correction that says why no rollback was made.")
struct RollbackSnapshotResult: SnapshotRecordResult, Encodable {

    /// The new rollback snapshot, or `nil` when no snapshot was made.
    @Guide(
        description:
            "The new rollback checkpoint. Its files are the files that the rollback restored or deleted. null "
            + "when no checkpoint was made.")
    var checkpoint: SnapshotRecord?

    /// Whether the work tree was already equal to the selected point.
    @Guide(
        description: "True when the work tree is already equal to that point, thus no checkpoint was made.")
    var isUnchanged = false

    /// Why no rollback was made, or `nil` when the rollback ran.
    @Guide(description: "Why no rollback was made; null when the rollback ran.")
    var correction: String?
}

extension SnapshotsContext {

    /// Makes the work tree of the session key of the bound session equal to
    /// the tree after snapshot `index`, for that session as the owner: the
    /// work of the `rollback snapshot` operation of ``SnapshotsTool``.
    ///
    /// - Parameter index: The index of the snapshot. The index 0 is the
    ///   baseline.
    /// - Returns: The new rollback snapshot, "no change", or the correction.
    /// - Throws: `CancellationError` when the call is cancelled.
    func rollback(to index: Int) async throws -> RollbackSnapshotResult {
        try await requireReads()
        return try await perform { [self] store, sessionKey, owner in
            await modelCheckpoint(try await store.rollback(sessionKey: sessionKey, owner: owner, to: index))
        }.resolve(corrective: RollbackSnapshotResult.corrective, then: RollbackSnapshotResult.result(of:))
    }
}
