// `SnapshotsGraph` as the group `snapshots` of the unified GraphQL namespace
// (Extras `docs/SHARED-SURFACES.md`, "The unified namespace", parts 3 to 5;
// step 3, the first half).
//
// Each field of the group delegates to a root field of this endpoint: `list`
// to `snapshots`, `show` to `snapshot`, `cursor` to `cursor`, and the fields
// of the noun that are not standard, `takeSnapshot` and `rollbackSnapshot`,
// to the root fields of the same name. The feed is `snapshotsChanged`. The
// root fields of before (`checkpoints`, `checkpoint` and `rollbackTimeline`)
// stay beside them until step 5 of the move.

import FoundationModelsExtras

extension SnapshotsGraph {
    /// The columns of the catalog noun `snapshot`: none. A snapshot has no
    /// layer, no switch, no findings, no tags, no search and no Trash.
    static let catalogColumns: Set<GraphQLCatalogColumn> = []

    /// The root field of the endpoint, and the field of the group, that takes
    /// a snapshot.
    static let takeField = "takeSnapshot"

    /// The root field of the endpoint, and the field of the group, that rolls
    /// the work tree back to a snapshot.
    static let rollbackSnapshotField = "rollbackSnapshot"

    /// The standard fields of the noun that the group does not have, each with
    /// its reason, by the standard name.
    static let standardFieldExceptions: [String: String] = [
        GraphQLCatalogGroup.Standard.add:
            "A caller does not add a snapshot: takeSnapshot records the work tree of a session as a new snapshot.",
        GraphQLCatalogGroup.Standard.update: "A snapshot never changes.",
        GraphQLCatalogGroup.Standard.remove:
            "A snapshot never leaves the timeline: a rollback is a new snapshot, and the later snapshots stay.",
    ]

    /// The group of this endpoint.
    ///
    /// The standard fields come from the noun table: `list`, `show` and
    /// `cursor`. The standard mutations are the exceptions of
    /// ``standardFieldExceptions``. The group is a catalog with changes. For
    /// the id of a session, the group gives this endpoint with that session
    /// as the session of the call (``serving(session:)``), so a `list` with
    /// no `sessionId` reads the timeline of that session.
    public var catalogGroup: GraphQLCatalogGroup {
        let standard = GraphQLCatalogGroup.standardFields(of: SnapshotNames.snapshot, columns: Self.catalogColumns)
        return GraphQLCatalogGroup(
            name: Self.endpointName,
            owner: GraphQLCatalogGroup.multitoolOwner,
            noun: SnapshotNames.snapshot,
            scope: scope,
            sdl: schema,
            standardFields: GraphQLCatalogGroup.Fields(
                query: standard.query,
                mutation: standard.mutation.filter { name, _ in Self.standardFieldExceptions[name] == nil }),
            extraFields: GraphQLCatalogGroup.Fields(
                mutation: [Self.takeField: Self.takeField, Self.rollbackSnapshotField: Self.rollbackSnapshotField]),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: Self.endpointName),
            fieldMarks: .none,
            endpoint: { [self] sessionId in serving(session: sessionId) })
    }
}
