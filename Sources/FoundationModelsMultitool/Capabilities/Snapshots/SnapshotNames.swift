// `SnapshotNames` — the one alias table of the noun of `tools.snapshots` and
// of the `snapshots` GraphQL endpoint (TestudoApp D250).

import FoundationModelsExtras

/// The names and the aliases of the noun `snapshot`.
///
/// The package writes each alias one time. These read the table:
///
/// - ``VerbSynonyms`` takes the other names of the verbs of
///   `tools.snapshots`.
/// - ``SnapshotsGraph`` takes the aliases of its root fields.
enum SnapshotNames {
    /// The group of the verbs in `tools`.
    static let group = SnapshotsCapability.nounName

    /// The verb that goes back to a snapshot.
    static let rollbackVerb = "rollback"

    /// The mutation of the endpoint that does the work of a rollback.
    static let rollbackField = "rollbackTimeline"

    /// The noun of ``rollbackField``.
    private static let timelineNoun = "timeline"

    /// The table of the noun `snapshot`. The user named `reset` and `rewind`
    /// as the other names of a rollback (task `^f4d43vr`).
    ///
    /// In the endpoint, each verb of a rollback is an alias of
    /// `rollbackTimeline`, alone and with the noun `timeline`, for example
    /// `rewind` and `rewindTimeline`. `snapshotChanges` is an alias of the
    /// subscription `changes`.
    static let snapshot: NounAliasTable = {
        var table = NounAliasTable(
            singular: "snapshot", plural: "snapshots", verbs: [rollbackVerb: ["reset", "rewind"]])
        let verbs = [rollbackVerb] + (table.verbs[rollbackVerb] ?? [])
        table.rootFields = [
            "Mutation": [
                rollbackField: verbs
                    + table.fieldAliases(of: rollbackField, verb: rollbackVerb, nouns: [timelineNoun])
            ],
            "Subscription": ["changes": ["snapshotChanges"]],
        ]
        return table
    }()

    /// The rows of ``VerbSynonyms`` for the verbs of `tools.snapshots`.
    ///
    /// The preamble does not bind them: a guess must never run a rollback
    /// unasked, because a rollback undoes other work of the session. The
    /// unknown-tool hint and the search of the catalog read them.
    static let verbSynonyms = VerbSynonyms.rows(
        group: group, table: snapshot, toolVerbs: [(rollbackVerb, rollbackVerb)], binds: false)
}
