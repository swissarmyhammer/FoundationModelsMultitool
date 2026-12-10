// The `take snapshot` operation of the `snapshots` tool: the one operation of
// the snapshots noun that a model sees (the unified namespace, 2026-12-08).
// The list of the snapshots stays in the `snapshots` GraphQL endpoint only,
// and the rollback is the GraphQL-only operation `rollback snapshot`
// (`SnapshotsToolRollbackOperation.swift`).
//
// The operation does no work of its own. It calls `SnapshotsContext.take`
// (`TakeSnapshot.swift`), which the `tools.snapshots.take` verb also calls,
// thus the two surfaces record the same snapshot and give the same result.
// A failure stays in band, as the `correction` of the result, and is never
// thrown.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// Records the state of the work tree as a new snapshot (`take snapshot`).
@Generable
@Operation(
    verb: "take", noun: "snapshot",
    description: """
        Record the state of the work tree as a new checkpoint, with an optional label. Each tool call that changes \
        files already takes a snapshot, thus take a snapshot only to mark a point, for example before a risky \
        change. When no file changed after the last snapshot, no checkpoint is made and isUnchanged is true. A \
        session with no snapshots gives a correction, not an error: read it and act on it.
        """, facts: [.read, .change], exposure: .both)
struct TakeSnapshotOperation {

    /// The label of the snapshot, or `nil` for no label.
    @Guide(description: TakeSnapshotArguments.labelGuide)
    var label: String?
}

extension TakeSnapshotOperation {

    /// Takes the snapshot with the work of the `take` verb over `context`.
    ///
    /// - Parameter context: The context of the snapshots capability.
    /// - Returns: The new snapshot, "no change", or the correction.
    /// - Throws: `CancellationError` when the call is cancelled.
    func execute(in context: SnapshotsContext) async throws -> TakeSnapshotResult {
        try await context.take(label: label)
    }
}
