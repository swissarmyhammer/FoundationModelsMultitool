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
/// - ``VerbSynonyms``, for the other names of the verbs of `tools.snapshots`.
enum SnapshotNames {
    /// The group of the verbs in `tools`.
    static let group = SnapshotsCapability.nounName

    /// The verb that goes back to a snapshot.
    static let rollbackVerb = "rollback"

    /// The mutation of the endpoint that does the work of a rollback.
    static let rollbackField = "rollbackTimeline"

    /// The table of the noun `snapshot`. The user named `reset` and `rewind`
    /// as the other names of a rollback (task `^f4d43vr`).
    static let snapshot = NounAliasTable(
        singular: "snapshot", plural: "snapshots", verbs: [rollbackVerb: ["reset", "rewind"]])

    /// The rows of ``VerbSynonyms`` for the verbs of `tools.snapshots`.
    ///
    /// The preamble does not bind them: a guess must never run a rollback
    /// unasked, because a rollback undoes other work of the session. The
    /// unknown-tool hint and the search of the catalog read them.
    static let verbSynonyms = VerbSynonyms.rows(
        group: group, table: snapshot, toolVerbs: [(rollbackVerb, rollbackVerb)], binds: false)
}
