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

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks

extension SnapshotsGraph: SchemaOnlyGroupSource {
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

    /// The operations of the fields of the group whose set is not the set of
    /// the catalog contract, by the name of the field in the group:
    /// `takeSnapshot` runs `take snapshot` of the `snapshots` tool, and
    /// `rollbackSnapshot` runs its GraphQL-only operation `rollback snapshot`.
    static let markOperations = [
        takeField: [TakeSnapshotOperation.opString],
        rollbackSnapshotField: [RollbackSnapshotOperation.opString],
    ]

    /// The operations of the root fields of the endpoint that are not fields
    /// of the group, by their coordinates: the old root field
    /// `rollbackTimeline`, which is not a field of the group, runs `rollback
    /// snapshot` as `rollbackSnapshot` does.
    static let rootFieldOperations = [
        "Mutation.\(SnapshotNames.rollbackField)": [RollbackSnapshotOperation.opString]
    ]

    /// The fields that give snapshots, each with the verb of a snippet that
    /// reads them, by the coordinate of the field: the `snapshots` tool has no
    /// list and no show, so each one reads as `tools.snapshots.list` does
    /// (``GraphQLToolFieldMarks/verbReadMarks(_:noun:)``).
    static let readVerbs = [
        "Query.checkpoints": listVerb, "Query.checkpoint": listVerb, "Query.snapshots": listVerb,
        "Query.snapshot": listVerb, "Subscription.changes": listVerb,
    ]

    /// The name of the verb that lists the snapshots.
    private static let listVerb = "list"

    /// The root fields of the endpoint that give no data, each as
    /// `Type.field`: the cursor. Each one gets a mark with no operation.
    static let readFields = ["Query.cursor"]

    /// The fields of the endpoint that give the content of a file, each as
    /// `Type.field`: the diffs of a snapshot. Each one runs `read file` of the
    /// `files` tool (``FileContentMarks``): a diff is the content of the files
    /// of the work tree, and the `snapshots` tool has no operation that reads
    /// it.
    static let contentFields = ["Snapshot.changes"]

    /// The marks of the endpoint and of its group: the marks that the group
    /// derives from the operations of the `snapshots` tool, the marks of
    /// ``rootFieldOperations``, ``readVerbs`` and ``readFields``, and the mark
    /// `read file` of each field of ``contentFields``.
    ///
    /// - Parameter group: The group of the endpoint with no marks.
    /// - Returns: The marks.
    static func marks(of group: GraphQLCatalogGroup) -> GraphQLFieldMarks {
        let tool = GraphQLToolFieldMarks.describingTool { try SnapshotsTool(store: describingStore()) }
        let derived = GraphQLToolFieldMarks.derivedMarks(of: group, tool: tool, operations: markOperations)
        let roots = GraphQLToolFieldMarks.marks(rootFieldOperations, tool: tool)
            .merging(GraphQLToolFieldMarks.readMarks(of: readFields)) { operation, _ in operation }
        let reads = GraphQLToolFieldMarks.verbReadMarks(readVerbs, noun: SnapshotsCapability.nounName)
        let content = FileContentMarks.marks(of: contentFields, tool: FileContentMarks.describingTool())
        return GraphQLFieldMarks(
            derived.merging(roots) { group, _ in group }
                .merging(reads) { _, read in read }
                .merging(content) { root, _ in root })
    }

    /// The store that the `snapshots` tool of the marks describes. The tool
    /// only gives the declarations of its operations, and runs none, so the
    /// store is never opened: its init reads no file.
    ///
    /// - Returns: The store.
    private static func describingStore() -> SnapshotStore {
        SnapshotStore(directory: FileManager.default.temporaryDirectory)
    }

    /// The marks of the group (``marks(of:)``). They read only static values.
    ///
    /// - Returns: The marks.
    static func describedMarks() -> GraphQLFieldMarks {
        marks(of: describedGroup(marks: .none))
    }

    /// The group of this endpoint, with the marks of the endpoint
    /// (``fieldMarks``) and the name hints of ``groupNameHints``.
    public var catalogGroup: GraphQLCatalogGroup {
        groupNameHints.applied(to: group(marks: fieldMarks))
    }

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

    /// The group of this endpoint, with some marks. For the id of a session,
    /// the group gives this endpoint with that session as the session of the
    /// call (``serving(session:)``), so a `list` with no `sessionId` reads the
    /// timeline of that session.
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The group.
    func group(marks: GraphQLFieldMarks) -> GraphQLCatalogGroup {
        Self.group(marks: marks, endpoint: { [self] sessionId in serving(session: sessionId) })
    }

    /// The group `snapshots`, with some marks, over an endpoint resolver.
    ///
    /// The standard fields come from the noun table: `list`, `show` and
    /// `cursor`. The standard mutations are the exceptions of
    /// ``standardFieldExceptions``. The group is a catalog with changes.
    ///
    /// - Parameters:
    ///   - marks: The marks of the group.
    ///   - endpoint: Gives the endpoint of the group for the id of a session,
    ///     or for `nil`.
    /// - Returns: The group.
    static func group(
        marks: GraphQLFieldMarks, endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint
    ) -> GraphQLCatalogGroup {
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
            extraFields: GraphQLCatalogGroup.Fields(
                mutation: [takeField: takeField, rollbackSnapshotField: rollbackSnapshotField]),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: endpointName),
            fieldMarks: marks,
            endpoint: endpoint)
    }
}
