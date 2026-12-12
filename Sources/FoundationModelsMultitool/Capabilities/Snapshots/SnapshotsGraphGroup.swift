// `SnapshotsGraph` as the group `snapshots` of the unified GraphQL namespace
// (Extras `docs/SHARED-SURFACES.md`, "The unified namespace", parts 3 to 5;
// step 3, the first half).
//
// Each field of the group delegates to a root field of this endpoint: `list`
// to `snapshots`, `show` to `snapshot`, `cursor` to `cursor`, and the fields
// of the noun that are not standard, `take` and `rollback`, to the root fields
// `takeSnapshot` and `rollbackSnapshot` of the endpoint. The feed is
// `snapshotsChanged`. `rollback` is the one path of a rollback, to the baseline too: the
// list gives the baseline with its id.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks

extension SnapshotsGraph: SchemaOnlyGroupSource {
    /// The columns of the catalog noun `snapshot`: none. A snapshot has no
    /// layer, no switch, no findings, no tags, no search and no Trash.
    static let catalogColumns: Set<GraphQLCatalogColumn> = []

    /// The root field of the endpoint that takes a snapshot; its field in the
    /// group is `take`.
    static let takeField = "takeSnapshot"

    /// The root field of the endpoint that rolls the work tree back to a
    /// snapshot; its field in the group is `rollback`.
    static let rollbackSnapshotField = "rollbackSnapshot"

    /// The standard fields of the noun that the group does not have, each with
    /// its reason, by the standard name.
    static let standardFieldExceptions: [String: String] = [
        GraphQLCatalogGroup.Standard.add:
            "A caller does not add a snapshot: `take` records the work tree of a session as a new snapshot.",
        GraphQLCatalogGroup.Standard.update: "A snapshot never changes.",
        GraphQLCatalogGroup.Standard.remove:
            "A snapshot never leaves the timeline: a rollback is a new snapshot, and the later snapshots stay.",
    ]

    /// The group of this endpoint, with the name hints of ``groupNameHints``.
    public var catalogGroup: GraphQLCatalogGroup {
        groupNameHints.applied(to: group())
    }

    /// The name hints of the group and of each endpoint, from the static SDL and tables of the `snapshots` tool
    /// (``GroupNameHints``). They are the same for each endpoint, and the process makes them one time: the build of
    /// the schema of the hints is never freed.
    static let endpointNameHints = describedNameHints()

    /// The schema-only form of the group `snapshots`: the same group as
    /// ``catalogGroup``, with an endpoint that refuses each call with
    /// `STORE_NOT_BOUND`. It opens no snapshot store and starts no change
    /// feed. The host binds the endpoint over its store at the call with
    /// `with(endpoint:)`.
    ///
    /// - Returns: The group.
    /// - Throws: The error of the build of the schema.
    public static func schemaOnlyGroup() throws -> GraphQLCatalogGroup {
        try makeSchemaOnlyGroup()
    }

    /// The group of this endpoint. For the id of a session, the group gives
    /// this endpoint with that session as the session of the call
    /// (``serving(session:)``), so a `list` with no `sessionId` reads the
    /// timeline of that session.
    ///
    /// - Returns: The group.
    func group() -> GraphQLCatalogGroup {
        Self.group(endpoint: { [self] sessionId in serving(session: sessionId) })
    }

    /// The group `snapshots` over an endpoint resolver.
    ///
    /// The standard fields come from the noun table: `list`, `show` and
    /// `cursor`. The standard mutations are the exceptions of
    /// ``standardFieldExceptions``. The group is a catalog with changes.
    ///
    /// - Parameter endpoint: Gives the endpoint of the group for the id of a
    ///   session, or for `nil`.
    /// - Returns: The group.
    static func group(endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint) -> GraphQLCatalogGroup {
        let standard = GraphQLCatalogGroup.standardFields(of: SnapshotNames.snapshot, columns: catalogColumns)
        return GraphQLCatalogGroup(
            name: endpointName,
            owner: GraphQLCatalogGroup.multitoolOwner,
            noun: SnapshotNames.snapshot,
            scope: endpointScope,
            sdl: schemaText,
            standardFields: GraphQLCatalogGroup.Fields(
                query: standard.query,
                mutation: standard.mutation.filter { name, _ in standardFieldExceptions[name] == nil }),
            declaredExtraFields: [
                GraphQLCatalogGroup.ExtraField(
                    root: .mutation, packageField: takeField, verb: TakeSnapshotOperation.verb, noun: TakeSnapshotOperation.noun),
                GraphQLCatalogGroup.ExtraField(
                    root: .mutation, packageField: rollbackSnapshotField, verb: RollbackSnapshotOperation.verb,
                    noun: RollbackSnapshotOperation.noun),
            ],
            feeds: GraphQLCatalogGroup.feeds(ofGroup: endpointName),
            endpoint: endpoint)
    }
}
