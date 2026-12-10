// `SnapshotNames` — the one alias table of the noun of `tools.snapshots`
// (TestudoApp D250). The `snapshots` GraphQL endpoint reads no alias: GraphQL
// is strict (Extras SHARED-SURFACES, "GraphQL is strict").

import FoundationModelsExtras

/// The names and the aliases of the noun `snapshot`.
///
/// The package writes each alias one time. These read the table:
///
/// - The resolver of ``SnapshotsTool``.
/// - The group `snapshots`, for its noun and its standard fields.
enum SnapshotNames {
    /// The verb that goes back to a snapshot.
    static let rollbackVerb = "rollback"

    /// The mutation of the endpoint that does the work of a rollback.
    static let rollbackField = "rollbackTimeline"

    /// The table of the noun `snapshot`. The user named `reset` and `rewind`
    /// as the other names of a rollback (task `^f4d43vr`).
    static let snapshot = NounAliasTable(
        singular: "snapshot", plural: "snapshots", verbs: [rollbackVerb: ["reset", "rewind"]])
}
