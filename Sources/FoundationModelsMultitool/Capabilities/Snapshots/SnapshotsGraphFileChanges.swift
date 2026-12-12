// The file changes of the `snapshots` GraphQL endpoint (MT-13, HOOKS-2): the
// `Snapshot.changes` field, which gives the unified diff of each file that a
// snapshot changed.
//
// The field is resolved lazily: a query that does not select `changes` reads
// no diff, so a `snapshots` list stays as cheap as the timeline read. The
// diff comes from the diff provider of the endpoint, which the context of the
// call carries, and which is `SnapshotStore.diff(sessionKey:index:path:)`
// unless a test injects another one.

import FoundationModelsExtras
import FoundationModelsHooks
import Graphiti

/// Reads the unified diff of one file of one snapshot: the session key, the
/// index of the snapshot (from 1) and the path of the file, relative to the
/// work tree. It throws a ``SnapshotError`` for an error of the store.
typealias SnapshotsGraphDiffProvider =
    @Sendable (_ sessionKey: String, _ index: Int, _ path: String) async throws -> String

/// The `SnapshotFileChange` object: one file that a snapshot changed, with its diff.
struct SnapshotsGraphFileChange: Codable, Sendable {
    /// The path of the file, relative to the work tree.
    let path: String

    /// The unified diff of the file, from the tree before the snapshot to
    /// the tree after it, or ``hiddenDiff``.
    let diff: String

    /// The text in the place of the diff of a file that the caller cannot
    /// read.
    static let hiddenDiff = "The diff is not shown: you cannot read this file."
}

extension SnapshotsGraphFileChange {

    /// The changes of a snapshot with no diff when the running call cannot read: a diff holds the content of its
    /// file, so it meets `read file` (``FileReadAccess``), also in the answer of a take or a rollback.
    ///
    /// - Parameter changes: The changes, with the paths relative to the work tree.
    /// - Returns: The changes, in the same order, each with the diff or with ``hiddenDiff``.
    static func hidingUnreadableDiffs(of changes: [SnapshotsGraphFileChange]) async -> [SnapshotsGraphFileChange] {
        var shown: [SnapshotsGraphFileChange] = []
        for change in changes {
            if await FileReadAccess.canRead(change.path) {
                shown.append(change)
            } else {
                shown.append(SnapshotsGraphFileChange(path: change.path, diff: hiddenDiff))
            }
        }
        return shown
    }
}

extension SnapshotsGraphSnapshot {
    /// One change of ``changes(context:arguments:)``, with the offset of its
    /// file in ``files``.
    private typealias PlacedChange = (offset: Int, change: SnapshotsGraphFileChange)

    /// Resolves `Snapshot.changes`: the diff of each file of ``files``, in
    /// the same order. It reads the diffs only when a query selects the field.
    ///
    /// The diffs are independent reads, so one child task reads each of them
    /// at once. Each child carries the offset of its file, and the changes
    /// are sorted by that offset, because the children finish in any order.
    ///
    /// A read of a diff needs no owner, so the owner check runs after the
    /// reads, for the session key that the diffs came from, and for the host
    /// session of a session ID that is an owner of the store: when the
    /// snapshots of the session are not available then, the field gives no
    /// diff. The check of the caller runs after the reads too.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the diff provider
    ///     and the resolver with the owner check.
    ///   - arguments: No argument.
    /// - Returns: One change for each file that the snapshot changed, or
    ///   `nil` for the baseline, which is no change. The diff of a file that
    ///   the caller cannot read is ``SnapshotsGraphFileChange/hiddenDiff``.
    /// - Throws: `SNAPSHOTS_NOT_AVAILABLE` for such a caller, or for a
    ///   session whose snapshots are not available, a
    ///   ``SnapshotsGraphError`` for each store error, and
    ///   the `INTERNAL` of the toolkit for each other error, for example a
    ///   libgit2 failure.
    func changes(context: SnapshotsGraphContext, arguments _: NoArguments) async throws
        -> [SnapshotsGraphFileChange]?
    {
        let changes = try await readChanges(context: context)
        try await context.requireCaller()
        try await context.resolver.requireAvailable(sessionId, key: sessionKey)
        try await context.resolver.requireAvailable(sessionId)
        guard let changes else {
            return nil
        }
        return await SnapshotsGraphFileChange.hidingUnreadableDiffs(of: changes)
    }

    /// Resolves `Snapshot.files`: the files that the snapshot changed.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which holds the store.
    ///   - arguments: No argument.
    /// - Returns: The files, relative to the work tree, or `nil` for the
    ///   baseline, which is no change.
    func changedFiles(context _: SnapshotsGraphContext, arguments _: NoArguments) -> [String]? {
        files
    }

    /// Reads the diff of each file of ``files``, in the same order, with no
    /// owner check: ``changes(context:arguments:)`` runs it.
    ///
    /// - Parameter context: The context of the call, which gives the diff
    ///   provider.
    /// - Returns: One change for each file that the snapshot changed, or
    ///   `nil` for the baseline, which is no change.
    /// - Throws: A coded error for each error of a read.
    private func readChanges(context: SnapshotsGraphContext) async throws -> [SnapshotsGraphFileChange]? {
        guard let files else {
            return nil
        }
        do {
            return try await withThrowingTaskGroup(of: PlacedChange.self) { group in
                for (offset, path) in files.enumerated() {
                    group.addTask { [sessionKey, index] in
                        let diff = try await context.diff(sessionKey, index, path)
                        return (offset, SnapshotsGraphFileChange(path: path, diff: diff))
                    }
                }
                let placed = try await group.reduce(into: [PlacedChange]()) { $0.append($1) }
                return placed.sorted { $0.offset < $1.offset }.map(\.change)
            }
        } catch {
            throw SnapshotsGraphError.codedFailure(error, sessionId: sessionId)
        }
    }
}

extension SnapshotsGraphAPI {
    /// The `SnapshotFileChange` type. Its name is not `FileChange`, the name of
    /// a change of the `files` endpoint, so the two endpoints compose into one
    /// schema.
    ///
    /// - Returns: The type.
    static func fileChangeType() -> SchemaType {
        Type(SnapshotsGraphFileChange.self, as: "SnapshotFileChange") {
            Field("path", at: \.path).description("The path of the file, relative to the working folder.")
            Field("diff", at: \.diff)
                .description(
                    "The unified diff of the file, as git diff gives it. An added file diffs from /dev/null, a "
                        + "deleted file to /dev/null, and a binary file gives a 'Binary files ... differ' line. A file "
                        + "that you cannot read gives a line that says so, with no content.")
        }
        .description("One file that a snapshot changed, with its diff.")
    }
}
