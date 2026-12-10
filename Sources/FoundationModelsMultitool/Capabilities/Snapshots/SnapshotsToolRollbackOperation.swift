// The `rollback snapshot` operation of the `snapshots` tool: a GraphQL-only
// operation (`exposure: .graphQL`). A model does not see it in the tool. It
// is the identity of the rollback mutations of the `snapshots` endpoint,
// `rollbackSnapshot` and `rollbackTimeline`, so that a check of the gate gets
// each rollback with the facts of one declaration, and not as a field with no
// operation.
//
// The operation does no work of its own. It calls `SnapshotsContext.rollback`
// (`RollbackSnapshot.swift`). A failure stays in band, as the `correction` of
// the result, and is never thrown.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// Makes the work tree equal to the tree after one snapshot of the session,
/// and records that as a new snapshot (`rollback snapshot`). Only GraphQL has
/// it.
///
/// A rollback changes the files of the work tree, and deletes each file that
/// did not exist at that point, thus the facts are `change` and `delete`.
@Generable
@Operation(
    verb: "rollback", noun: "snapshot",
    description: """
        Make the whole work tree equal to the point after one checkpoint: restore each changed file and delete \
        each file that did not exist at that point. The rollback is a new checkpoint at the end of the list, and \
        the later checkpoints stay. When the work tree already equals that point, no checkpoint is made and \
        isUnchanged is true. An index that is not valid gives a correction, not an error.
        """, facts: [.change, .delete], exposure: .graphQL)
struct RollbackSnapshotOperation {

    /// The guide of the index.
    static let indexGuide =
        "The index of the checkpoint to go back to, as the list of the snapshots gives it (from 1). 0 is the "
        + "baseline: the state when the session opened."

    /// The index of the snapshot to go back to. The index 0 is the baseline.
    @Guide(description: indexGuide)
    var index: Int
}

extension RollbackSnapshotOperation {

    /// Rolls the work tree back over `context`
    /// (`SnapshotsContext.rollback(to:)`).
    ///
    /// - Parameter context: The context of the snapshots capability.
    /// - Returns: The new rollback snapshot, "no change", or the correction.
    /// - Throws: `CancellationError` when the call is cancelled.
    func execute(in context: SnapshotsContext) async throws -> RollbackSnapshotResult {
        try await context.rollback(to: index)
    }
}
