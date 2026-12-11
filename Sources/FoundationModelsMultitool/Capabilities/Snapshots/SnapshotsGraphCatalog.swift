// The root fields of the `snapshots` endpoint in the standard form of a noun
// keyed by a path or a key path (Extras `docs/SHARED-SURFACES.md`, "The
// unified namespace", part 4; step 3, the first half): `snapshots` and
// `snapshot` for the standard `list` and `show` of the group, and
// `takeSnapshot` and `rollbackSnapshot` for the fields of the noun that are
// not standard.
//
// The id of a snapshot is the id of its snapshot, `<sessionId>:<index>`. A
// caller treats it as opaque: it reads the session and the index from the
// fields `sessionId` and `index`. The list gives the baseline of the
// timeline (index 0) as its last item, of kind `BASELINE`, so a caller rolls
// back to the baseline with its id. Each other item is of kind `CHECKPOINT`.

import FoundationModelsExtras
import FoundationModelsHooks
import FoundationModelsMetadataRegistry
import Graphiti

// MARK: - The id

extension SnapshotsGraphSnapshot {
    /// The session and the index that a snapshot id holds.
    ///
    /// - Parameter id: The id, `<sessionId>:<index>`.
    /// - Returns: The session and the index, or `nil` for a text with no
    ///   separator, no session, or an index that is not a number from 0.
    static func parts(of id: String) -> (sessionId: String, index: Int)? {
        guard let separator = id.range(of: idSeparator, options: .backwards),
            let index = Int(id[separator.upperBound...]), index >= 0, separator.lowerBound > id.startIndex
        else {
            return nil
        }
        return (String(id[..<separator.lowerBound]), index)
    }

    /// The session whose timeline holds the snapshot, as the field
    /// `sessionId` gives it.
    var session: ToolkitID {
        ToolkitID(sessionId)
    }
}

// MARK: - Types

/// The `SnapshotPage` object: one page of the snapshots of a session. The
/// group check names the page of `list` after its item type, `Snapshot`.
struct SnapshotsGraphPage: Codable, Sendable {
    /// The snapshots of the page, newest first.
    let items: [SnapshotsGraphSnapshot]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The keys of the filter that no snapshot has. A page that is not empty
    /// has none.
    let unknownKeys: [String]

    /// The number of the snapshots of the whole list after the filter.
    let total: Int?
}

/// The arguments of `Query.snapshots`.
struct SnapshotsGraphListArguments: Codable, Sendable {
    /// The session whose snapshots to give, or `nil` for the session of the
    /// call.
    let sessionId: ToolkitID?

    /// The query that each snapshot must match, or `nil` for each snapshot.
    let filter: String?

    /// The most snapshots of the page, or `nil` for the size of `ListPaging`.
    let first: Int?

    /// The cursor of the page before, or `nil` for the first page.
    let after: String?
}

/// The arguments of `Query.snapshot`.
struct SnapshotsGraphShowArguments: Codable, Sendable {
    /// The id of the snapshot.
    let id: ToolkitID
}

/// The `TakeSnapshotInput` input object of `Mutation.takeSnapshot`.
struct SnapshotsGraphTakeInput: Codable, Sendable {
    /// The session whose work tree the mutation records.
    let sessionId: ToolkitID

    /// The label of the snapshot, or `nil` for none.
    let label: String?
}

/// The arguments of `Mutation.takeSnapshot`.
struct SnapshotsGraphTakeArguments: Codable, Sendable {
    /// The input object of the mutation.
    let input: SnapshotsGraphTakeInput
}

/// The `RollbackSnapshotInput` input object of `Mutation.rollbackSnapshot`.
struct SnapshotsGraphRollbackSnapshotInput: Codable, Sendable {
    /// The id of the snapshot to restore.
    let id: ToolkitID
}

/// The arguments of `Mutation.rollbackSnapshot`.
struct SnapshotsGraphRollbackSnapshotArguments: Codable, Sendable {
    /// The input object of the mutation.
    let input: SnapshotsGraphRollbackSnapshotInput
}

/// The metadata of one snapshot for the filter of `Query.snapshots`.
struct SnapshotMetadata: SearchableMetadata {
    /// The key of the files that the snapshot changed.
    static let filesKey = "files"

    /// The key of the kind of the snapshot.
    static let kindKey = "kind"

    /// The id of the snapshot.
    let id: String

    /// The metadata of the snapshot: its trigger as its name, its files and
    /// its kind. The baseline has no trigger and no files.
    let searchMetadata: SearchMetadata

    /// The snapshot.
    let snapshot: SnapshotsGraphSnapshot

    /// Makes the metadata of a snapshot.
    ///
    /// - Parameter snapshot: The snapshot.
    init(_ snapshot: SnapshotsGraphSnapshot) {
        self.snapshot = snapshot
        id = snapshot.id.text
        var values: [String: MetadataValue] = [Self.kindKey: .text(snapshot.kind.filterValue)]
        values[SearchMetadata.Key.name] = snapshot.trigger.map(MetadataValue.text)
        values[Self.filesKey] = snapshot.files.map { files in .list(files.map(MetadataValue.text)) }
        searchMetadata = SearchMetadata(values)
    }

    /// The text of the snapshot for the index: its kind, its trigger and its
    /// files.
    ///
    /// - Returns: The text.
    func renderBlock() -> String {
        ([snapshot.kind.filterValue] + [snapshot.trigger].compactMap(\.self) + (snapshot.files ?? []))
            .joined(separator: "\n")
    }
}

// MARK: - Resolvers

extension SnapshotsGraphResolver {
    /// The name of the list of the snapshots in the identity of its cursors:
    /// the root field.
    static let listField = "snapshots"

    /// The kind of the id of a `NOT_FOUND` error for a snapshot id.
    static let snapshotKind = "snapshot"

    /// Resolves `Query.snapshots`: one page of the snapshots of a session,
    /// newest first. The baseline is the oldest, so it is the last item of
    /// the last page.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the session of the
    ///     call and the callers.
    ///   - arguments: The session, the filter and the page.
    /// - Returns: The page. With no `sessionId`, the snapshots of the session
    ///   of the call, and an empty page when the call has no session.
    /// - Throws: `INVALID_CURSOR` or `INVALID_PAGE_SIZE` for a page that is not
    ///   valid, `INVALID_QUERY` for a filter that does not parse, and a
    ///   ``SnapshotsGraphError`` for each other store error.
    func snapshots(
        context: SnapshotsGraphContext, arguments: SnapshotsGraphListArguments
    ) async throws -> SnapshotsGraphPage {
        let sessionId = arguments.sessionId?.text ?? context.callSession
        let request = try PageRequest(size: arguments.first, cursor: arguments.after)
        let snapshots = try await context.readingForCaller { try await newestFirst(of: sessionId) }
        // A filter can select the snapshots by the files that they changed.
        if CatalogListFilter.text(of: arguments.filter) != nil {
            for key in Set(snapshots.map(\.sessionKey)) {
                await context.resolver.store.noteReadsOfTimeline(sessionKey: key)
            }
        }
        let page = try FoundationModelsMetadataRegistry.SearchQuery.listPage(
            of: snapshots.map(SnapshotMetadata.init),
            filter: arguments.filter, order: nil, request: request, list: Self.listField,
            parts: sessionId.map { [$0] } ?? [])
        return SnapshotsGraphPage(
            items: page.items.map(\.snapshot), nextCursor: page.nextCursor, unknownKeys: page.unknownKeys,
            total: page.total)
    }

    /// Resolves `Query.snapshot`.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the callers.
    ///   - arguments: The id of the snapshot.
    /// - Returns: The snapshot, the baseline too, or `nil` for an id that
    ///   names no snapshot.
    /// - Throws: `SNAPSHOTS_NOT_AVAILABLE` for such a caller, or for a
    ///   session whose snapshots are not available, and a
    ///   ``SnapshotsGraphError`` for each other store error.
    func snapshot(
        context: SnapshotsGraphContext, arguments: SnapshotsGraphShowArguments
    ) async throws -> SnapshotsGraphSnapshot? {
        try await context.readingForCaller {
            guard let parts = SnapshotsGraphSnapshot.parts(of: arguments.id.text) else {
                return nil
            }
            return try await timelineWithBaseline(of: parts.sessionId)?.first { $0.index == parts.index }
        }
    }

    /// Resolves `Mutation.takeSnapshot`: the work tree of the session becomes
    /// a new snapshot with the label.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the callers.
    ///   - arguments: The session and the label.
    /// - Returns: The new snapshot, or `nil` when no file changed after the
    ///   last snapshot: then the store adds no snapshot.
    /// - Throws: The errors of ``changeTimeline(of:for:change:)``.
    func takeSnapshot(
        context: SnapshotsGraphContext, arguments: SnapshotsGraphTakeArguments
    ) async throws -> SnapshotsGraphSnapshot? {
        try await context.requireCaller()
        let trigger = SnapshotTrigger.manual(label: arguments.input.label)
        return try await changeTimeline(of: arguments.input.sessionId.text, for: context) { key, owner in
            try await store.take(sessionKey: key, owner: owner, trigger: trigger)
        }
    }

    /// Resolves `Mutation.rollbackSnapshot`: rolls the work tree back to the
    /// snapshot of the id, the baseline too (``rollback(_:to:for:)``).
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the callers.
    ///   - arguments: The id of the snapshot.
    /// - Returns: The new rollback snapshot, or `nil` when the work tree
    ///   already equals the snapshot.
    /// - Throws: `NOT_FOUND` of the toolkit for an id that holds no session
    ///   and no index, and the errors of ``rollback(_:to:for:)``.
    func rollbackSnapshot(
        context: SnapshotsGraphContext, arguments: SnapshotsGraphRollbackSnapshotArguments
    ) async throws -> SnapshotsGraphSnapshot? {
        try await context.requireCaller()
        let id = arguments.input.id.text
        guard let parts = SnapshotsGraphSnapshot.parts(of: id) else {
            throw GraphQLToolkitError.notFound(kind: Self.snapshotKind, id: id)
        }
        return try await rollback(parts.sessionId, to: parts.index, for: context)
    }

    /// The snapshots of a session, newest first, with the baseline last.
    ///
    /// - Parameter sessionId: The session, or `nil` for none.
    /// - Returns: The snapshots, or none for no session and for each
    ///   session that ``timelineWithBaseline(of:)`` gives no timeline.
    /// - Throws: A ``SnapshotsGraphError`` for each other store error.
    private func newestFirst(of sessionId: String?) async throws
        -> [SnapshotsGraphSnapshot]
    {
        guard let sessionId else {
            return []
        }
        return (try await timelineWithBaseline(of: sessionId) ?? []).reversed()
    }
}

// MARK: - The schema

extension SnapshotsGraphAPI {
    /// The text of the argument `filter` of `Query.snapshots`. It names the
    /// keys of ``SnapshotMetadata``.
    static let filterText =
        "Optional. Only the snapshots that match this query; none gives each snapshot. `name` is the trigger of "
        + "the snapshot, `files` is each file that it changed, and `kind` is "
        + SnapshotsGraphKind.allCases.map(\.filterValue).joined(separator: " or ") + ". "
        + CatalogListFilter.refusalText
        + FoundationModelsMetadataRegistry.SearchQuery.syntaxText(keys: [
            SearchMetadata.Key.name, SnapshotMetadata.filesKey, SnapshotMetadata.kindKey,
        ])

    /// The `SnapshotPage` type.
    ///
    /// - Returns: The type.
    static func pageType() -> SchemaType {
        Type(SnapshotsGraphPage.self, as: "SnapshotPage") {
            Field("items", at: \.items)
                .description("The snapshots of the page, newest first. The baseline is the last item of the last page.")
            Field("nextCursor", at: \.nextCursor).description("The cursor of the next page, or null on the last page.")
            Field(GraphQLPage.unknownKeysField, at: \.unknownKeys)
                .description("The keys of the filter that no snapshot has. Show them when the page is empty.")
            Field(GraphQLPage.totalField, at: \.total).description(PageTotal.text)
        }
        .description("One page of the snapshots of a session.")
    }

    /// The `TakeSnapshotInput` input object.
    ///
    /// - Returns: The type.
    static func takeInput() -> SchemaType {
        Input(SnapshotsGraphTakeInput.self, as: "TakeSnapshotInput") {
            InputField("sessionId", at: \.sessionId).description(sessionIdDescription)
            InputField("label", at: \.label).description("The label of the snapshot, or null for none.")
        }
        .description("The session whose work tree to record as a new snapshot, and its label.")
    }

    /// The `RollbackSnapshotInput` input object.
    ///
    /// - Returns: The type.
    static func rollbackSnapshotInput() -> SchemaType {
        Input(SnapshotsGraphRollbackSnapshotInput.self, as: "RollbackSnapshotInput") {
            InputField("id", at: \.id).description("The id of the snapshot to restore.")
        }
        .description("The snapshot to roll the work tree of its session back to.")
    }

    /// The `Query.snapshots` field.
    ///
    /// - Returns: The field.
    static func listField() -> SchemaField {
        Field(SnapshotsGraphResolver.listField, at: SnapshotsGraphResolver.snapshots) {
            Argument("sessionId", at: \.sessionId)
                .description("The id of the session. None: the session of the call.")
            Argument("first", at: \.first).defaultValue(ListPaging.defaultSize)
                .description("The most snapshots of the page. The default is \(ListPaging.defaultSize).")
            Argument("after", at: \.after).description("The nextCursor of the page before. None: the first page.")
            Argument(PageList.filterArgument, at: \.filter).description(filterText)
        }
        .description(
            "One page of the snapshots of a session, newest first. The last item of the last page is the baseline, "
                + "the state when the session opened: roll back to it with its id. With no sessionId and no session "
                + "of the call, an empty page. An unknown session gives none.")
    }

    /// The `Query.snapshot` field.
    ///
    /// - Returns: The field.
    static func showField() -> SchemaField {
        Field("snapshot", at: SnapshotsGraphResolver.snapshot) {
            Argument("id", at: \.id).description("The id of the snapshot, from a page or a change.")
        }
        .description("One snapshot, or null when no snapshot that you can read has the id.")
    }

    /// The `Mutation.takeSnapshot` field.
    ///
    /// - Returns: The field.
    static func takeField() -> SchemaField {
        Field(SnapshotsGraph.takeField, at: SnapshotsGraphResolver.takeSnapshot) {
            Argument("input", at: \.input).description("The session and the label.")
        }
        .description(
            "Records the work tree of a session as a new snapshot at the end of its timeline, which this gives. "
                + "Null when no file changed after the last snapshot. An unknown session gives NOT_FOUND.")
    }

    /// The `Mutation.rollbackSnapshot` field.
    ///
    /// - Returns: The field.
    static func rollbackSnapshotField() -> SchemaField {
        Field(SnapshotsGraph.rollbackSnapshotField, at: SnapshotsGraphResolver.rollbackSnapshot) {
            Argument("input", at: \.input).description("The snapshot to restore.")
        }
        .description(
            "Makes the work tree of the session of a snapshot equal to the tree after it. The id of the baseline "
                + "gives the state when the session opened. The rollback is a new snapshot at the end of the "
                + "timeline, which this gives, and the later snapshots stay. Null when the work tree already equals "
                + "that snapshot. An id of an unknown session gives NOT_FOUND. An id of an unknown index gives "
                + "INVALID_CHECKPOINT.")
    }
}
