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
import FoundationModelsHooks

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

    /// The operations of the fields of the group whose set is not the set of
    /// the catalog contract, by the name of the field in the group:
    /// `takeSnapshot` runs `take snapshot` of the `snapshots` tool. That tool
    /// has no rollback operation (the verb `rollback` of the capability is not
    /// an operation of the tool), so the rollbacks get no mark, and a check
    /// gets them as fields with no operation.
    static let markOperations = [takeField: [TakeSnapshotOperation.opString]]

    /// The fields of the endpoint that give the content of a file, each as
    /// `Type.field`: the diffs of a snapshot. Each one runs `read file` of the
    /// `files` tool (``FileContentMarks``): a diff is the content of the files
    /// of the work tree, and the `snapshots` tool has no operation that reads
    /// it.
    static let contentFields = ["Snapshot.changes"]

    /// The marks of the endpoint and of its group: the marks that the group
    /// derives from the operations of the `snapshots` tool, and the mark
    /// `read file` of each field of ``contentFields``.
    ///
    /// - Parameters:
    ///   - group: The group of the endpoint with no marks.
    ///   - store: The store of the endpoint, which the tool describes.
    /// - Returns: The marks.
    static func marks(of group: GraphQLCatalogGroup, store: SnapshotStore) -> GraphQLFieldMarks {
        let tool: SnapshotsTool
        do {
            tool = try SnapshotsTool(store: store)
        } catch {
            // The operations of the tool are a static list, and the tests of the
            // tool build it: a schema that does not fuse is an error of the code.
            preconditionFailure("The operations of the snapshots tool do not fuse into one schema: \(error)")
        }
        let derived = group.derivedFieldMarks(tool: tool, operations: markOperations)
        let content = FileContentMarks.marks(of: contentFields, tool: FileContentMarks.describingTool())
        return GraphQLFieldMarks(derived.merging(content) { root, _ in root })
    }

    /// The group of this endpoint, with the marks of the endpoint
    /// (``fieldMarks``).
    public var catalogGroup: GraphQLCatalogGroup {
        group(marks: fieldMarks)
    }

    /// The group of this endpoint, with some marks.
    ///
    /// The standard fields come from the noun table: `list`, `show` and
    /// `cursor`. The standard mutations are the exceptions of
    /// ``standardFieldExceptions``. The group is a catalog with changes. For
    /// the id of a session, the group gives this endpoint with that session
    /// as the session of the call (``serving(session:)``), so a `list` with
    /// no `sessionId` reads the timeline of that session.
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The group.
    func group(marks: GraphQLFieldMarks) -> GraphQLCatalogGroup {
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
            fieldMarks: marks,
            endpoint: { [self] sessionId in serving(session: sessionId) })
    }
}
