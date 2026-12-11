// The work of `take snapshot`, the operation of ``SnapshotsTool`` that renders
// as `tools.snapshots.take`, and its result.
//
// The work records the state of the work tree of the session key of the bound
// session, with an optional label. When no file changed after the last
// snapshot, the store makes no snapshot, and the result says "no change".

import Foundation
import FoundationModels
import FoundationModelsHooks

/// The result of `take snapshot`: the new snapshot, "no change", or
/// the correction that says why no snapshot was taken.
///
/// The result is `Encodable`, thus the `take snapshot` operation of
/// ``SnapshotsTool`` gives it as JSON text.
@Generable(
    description: "the new checkpoint, or isUnchanged when no file changed after the last snapshot, or the "
        + "correction that says why no snapshot was taken.")
struct TakeSnapshotResult: SnapshotRecordResult, Encodable {

    /// The new snapshot, or `nil` when no snapshot was made.
    @Guide(description: "The new checkpoint; null when no checkpoint was made.")
    var checkpoint: SnapshotRecord?

    /// Whether no file changed after the last snapshot.
    @Guide(description: "True when no file changed after the last snapshot, thus no checkpoint was made.")
    var isUnchanged = false

    /// Why no snapshot was taken, or `nil` when the snapshot was taken.
    @Guide(description: "Why no snapshot was taken; null when the snapshot was taken.")
    var correction: String?
}

extension SnapshotsContext {

    /// Records the state of the work tree of the session key of the bound
    /// session, for that session as the owner: the work of the `take
    /// snapshot` operation of ``SnapshotsTool``.
    ///
    /// - Parameter label: The label of the snapshot, or `nil` for no label.
    /// - Returns: The new snapshot, "no change", or the correction.
    /// - Throws: `CancellationError` when the call is cancelled.
    func take(label: String?) async throws -> TakeSnapshotResult {
        let trigger = SnapshotTrigger.manual(label: label)
        try await requireReads()
        return try await perform { [self] store, sessionKey, owner in
            await modelCheckpoint(try await store.take(sessionKey: sessionKey, owner: owner, trigger: trigger))
        }.resolve(corrective: TakeSnapshotResult.corrective, then: TakeSnapshotResult.result(of:))
    }
}
