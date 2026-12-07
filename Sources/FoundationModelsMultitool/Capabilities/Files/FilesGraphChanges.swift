// The change feed of the `files` GraphQL endpoint (MT-11, EXTRAS-9 rule 9):
// the `changes(after:)` subscription, the root `cursor` query, and the one
// change log of the session folder.
//
// The watch of the disk (`FolderTreeWatch`) tells only that something under
// the session folder changed. The feed then reads the tree again and
// compares it with the tree that it read before: one change holds the paths
// that the read added, changed and removed. A read that finds no difference,
// for example after a change in an ignored folder, records no change. The
// reads run one after the other, so each read compares with the read before
// it.
//
// A mutation of the endpoint runs in the same line as the reads: its write,
// then its read, with no other write or read between them. Thus the change of
// a mutation is one change, and not a part of the change of another mutation.
//
// The feed starts at the first `cursor` or `changes` call: it starts the
// watch, then reads the first tree. A change during that first read starts
// one more read, so no change after the cursor is lost.

import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL

// MARK: - The change feed

/// The change log of one session folder, and the reads of the tree that feed
/// it.
///
/// Each endpoint and the context of each call hold the feed, so a running
/// subscription keeps its feed. The feed holds the tree state, and the watch
/// of the disk holds the tree state only weakly, so the last release of the
/// feed stops the watch.
final class FilesGraphChangeFeed: Sendable {
    /// The change log: the cursor and the changes of the tree.
    private let log: ChangeLog<ChangedIDs>

    /// The tree that the last read gave, and the reads.
    private let tree: FilesGraphTreeState

    /// Makes the feed of a session folder. It starts nothing: the first
    /// ``readyLog`` starts the watch and reads the first tree.
    ///
    /// - Parameters:
    ///   - context: The file context of the files capability.
    ///   - watch: Starts the watch of the session folder.
    ///   - capacity: The number of the newest changes that the log keeps.
    init(context: FileContext, watch: @escaping FolderTreeWatch.Starter, capacity: Int) {
        log = ChangeLog<ChangedIDs>(capacity: capacity)
        tree = FilesGraphTreeState(
            root: context.root, excludePatterns: context.excludePatterns, log: log, watch: watch)
    }

    /// The change log, once the watch runs and the first tree is read.
    var readyLog: ChangeLog<ChangedIDs> {
        get async {
            await tree.start()
            return log
        }
    }

    /// Reads the tree again, and records the difference as one change. The
    /// watch calls this after each change on the disk.
    func rescan() async {
        await tree.rescan()
    }

    /// Runs one write, then reads the tree again, and records the difference
    /// as one change. No other write or read of the feed runs between the
    /// two.
    ///
    /// - Parameter write: The write. It must not call the feed.
    /// - Returns: The result of the write.
    /// - Throws: The error of the write. The feed reads the tree also then,
    ///   because a write can change a part of the tree before it fails.
    func record<Output: Sendable>(_ write: @escaping @Sendable () async throws -> Output) async throws -> Output {
        try await tree.record(write)
    }
}

/// The tree of the last read of a session folder, and the reads that update
/// it, one after the other.
actor FilesGraphTreeState {
    /// The session folder.
    private let root: URL

    /// The host exclude patterns of the files capability.
    private let excludePatterns: ExcludePatterns

    /// The change log that each read appends to.
    private let log: ChangeLog<ChangedIDs>

    /// Starts the watch of the session folder.
    private let startWatch: FolderTreeWatch.Starter

    /// The running watch, or `nil` before the start or when the watch could
    /// not start.
    ///
    /// The state holds the watch only to keep it alive: the release of the
    /// watch stops its FSEvents stream. Thus no code reads the property, and
    /// periphery sees no caller.
    // periphery:ignore
    private var watch: FolderTreeWatch?

    /// The items of the last read, by path.
    private var items: [String: FilesGraphItem] = [:]

    /// The start: the watch and the first read. Each later call of
    /// ``start()`` waits for the same task.
    private var starting: Task<Void, Never>?

    /// The last turn that a caller asked for: a read, or a write and its
    /// read. The next turn waits for it.
    private var lastTurn: Task<Void, Never>?

    /// Makes the state of a session folder.
    ///
    /// - Parameters:
    ///   - root: The session folder.
    ///   - excludePatterns: The host exclude patterns.
    ///   - log: The change log.
    ///   - watch: Starts the watch of the session folder.
    init(
        root: URL, excludePatterns: ExcludePatterns, log: ChangeLog<ChangedIDs>,
        watch: @escaping FolderTreeWatch.Starter
    ) {
        self.root = root
        self.excludePatterns = excludePatterns
        self.log = log
        startWatch = watch
    }

    /// Starts the watch and reads the first tree, one time. Each caller waits
    /// for the end of the first read.
    func start() async {
        let task = starting ?? Task { await self.watchAndReadFirstTree() }
        starting = task
        await task.value
    }

    /// Reads the tree again after the start, and records the difference as
    /// one change. The reads run one after the other.
    func rescan() async {
        await takeTurn {}.value
    }

    /// Runs one write after the start, then reads the tree again, and records
    /// the difference as one change.
    ///
    /// The write runs in a task of its own turn, so a caller that is cancelled
    /// does not stop a write or its read part of the way.
    ///
    /// - Parameter write: The write. It must not ask for a turn.
    /// - Returns: The result of the write.
    /// - Throws: The error of the write, after the read.
    func record<Output: Sendable>(_ write: @escaping @Sendable () async throws -> Output) async throws -> Output {
        let outcome = await takeTurn { () async -> Result<Output, any Error> in
            do {
                return .success(try await write())
            } catch {
                return .failure(error)
            }
        }.value
        return try outcome.get()
    }

    /// Puts one turn at the end of the line: some work, then a read of the
    /// tree that records the difference as one change.
    ///
    /// - Parameter work: The work before the read.
    /// - Returns: The task of the turn, which ends after the read.
    private func takeTurn<Output: Sendable>(
        _ work: @escaping @Sendable () async -> Output
    ) async -> Task<Output, Never> {
        await start()
        let previous = lastTurn
        let turn = Task {
            await previous?.value
            let output = await work()
            await self.readAndRecord()
            return output
        }
        lastTurn = Task { _ = await turn.value }
        return turn
    }

    /// Starts the watch, then reads the first tree. The watch starts first,
    /// so a change during the read starts one more read.
    private func watchAndReadFirstTree() async {
        watch = startWatch(root) { [weak self] in
            Task { await self?.rescan() }
        }
        items = await read()
    }

    /// Reads the tree, and appends the difference from the last read to the
    /// log when there is one.
    private func readAndRecord() async {
        let next = await read()
        let change = Self.change(from: items, to: next)
        items = next
        guard !(change.added.isEmpty && change.changed.isEmpty && change.removed.isEmpty) else {
            return
        }
        _ = await log.append(change)
    }

    /// Reads the items of the tree.
    ///
    /// - Returns: The items, by path.
    private func read() async -> [String: FilesGraphItem] {
        let read = await FilesGraphTree.items(
            under: FilesGraphTreeRoot(root, sessionFolder: root, excluding: excludePatterns))
        // The paths come from the disk, so a path that is there two times must
        // not stop the process.
        return Dictionary(read.map { item in (item.path, item) }, uniquingKeysWith: { _, later in later })
    }

    /// The difference between two reads of the tree.
    ///
    /// - Parameters:
    ///   - old: The items of the earlier read.
    ///   - new: The items of the later read.
    /// - Returns: The paths that the later read added, changed and removed,
    ///   each list in path order.
    static func change(from old: [String: FilesGraphItem], to new: [String: FilesGraphItem]) -> ChangedIDs {
        ChangedIDs(
            added: new.keys.filter { old[$0] == nil }.sorted(),
            changed: new.filter { path, item in old[path].map { $0 != item } ?? false }.keys.sorted(),
            removed: old.keys.filter { new[$0] == nil }.sorted())
    }
}

// MARK: - The arguments and the resolvers

/// The arguments of `Subscription.changes`.
struct FilesGraphChangesArguments: Codable, Sendable {
    /// The cursor to resume after, or `nil` for the changes from now on.
    let after: String?
}

extension FilesGraphResolver {
    /// Resolves `Query.cursor`: the cursor of the newest change.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which holds the change feed.
    ///   - arguments: No argument.
    /// - Returns: The cursor.
    func cursor(context: FilesGraphContext, arguments _: NoArguments) async -> String {
        await context.changes.readyLog.cursor
    }

    /// Resolves the source stream of `Subscription.changes`: the changes
    /// after the cursor.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which holds the change feed.
    ///   - arguments: The cursor to resume after.
    /// - Returns: The stream of the entries. It ends with `RESYNC_REQUIRED`
    ///   when the log cannot give each change after the cursor.
    func changes(
        context: FilesGraphContext, arguments: FilesGraphChangesArguments
    ) async -> ChangeLog<ChangedIDs>.Changes {
        await context.changes.readyLog.changes(after: arguments.after)
    }
}

// MARK: - The schema

extension FilesGraphAPI {
    /// The `FileChange` type.
    ///
    /// - Returns: The type.
    static func changeType() -> SchemaType {
        Type(IDChange.self, as: "FileChange") {
            Field("cursor", at: \.cursor).description("The cursor that resumes the subscription after this change.")
            Field("at", at: \.at).description("The time of the change.")
            Field("added", at: \.added).description("The paths of the new files, folders and packages.")
            Field("changed", at: \.changed)
                .description("The paths of the files and packages whose content changed: read them again.")
            Field("removed", at: \.removed).description("The paths of the files, folders and packages that went away.")
        }
        .description(
            "One change of the file tree of the session folder. Each id is a path, relative to the session folder.")
    }

    /// The `Query.cursor` field.
    ///
    /// - Returns: The field.
    static func cursorField() -> SchemaField {
        Field("cursor", at: FilesGraphResolver.cursor)
            .description(
                "The cursor of the newest change. First query cursor, then query the files in a second "
                    + "request, then subscribe to changes(after:) with that cursor. One request with both is "
                    + "not safe, because the fields of one query are resolved at the same time.")
    }

    /// The `Subscription.changes` field.
    ///
    /// - Returns: The field.
    static func changesField() -> SchemaField {
        SubscriptionField(
            "changes",
            at: { (entry: ChangeLogEntry<ChangedIDs>) in
                { (_: FilesGraphContext, _: FilesGraphChangesArguments) async throws -> IDChange in
                    IDChange(entry)
                }
            },
            atSub: FilesGraphResolver.changes
        ) {
            Argument("after", at: \.after)
                .description("The cursor to resume after, from the cursor query or a change. None: from now.")
        }
        .description(
            "The changes of the file tree after a cursor. A change can come that your state already has: "
                + "read the file of each change again. RESYNC_REQUIRED ends it when a change after the cursor "
                + "is lost: do the three steps of cursor again.")
    }
}
