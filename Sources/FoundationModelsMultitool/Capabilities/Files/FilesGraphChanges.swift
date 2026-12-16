// The change feed of the `files` GraphQL endpoint (MT-11, EXTRAS-9 rule 9):
// the `changes(after:)` subscription, the root `cursor` query, and the one
// change log of the session folder.
//
// The watch of the disk is a watch of the `FolderWatcher` (package
// FolderWatch) that the host gives (`FilesFolderWatch`). The feed reads no
// path and no flag of its batches: at each batch, it reads the tree again and
// compares it with the tree that it read before. One change holds the paths that the read added, changed and
// removed. The log keeps the newest change of each path, and no count
// (`IDChangeLog`). A read that finds no difference, for example after a change in an
// ignored folder, records no change. The reads run one after the other, so
// each read compares with the read before it. A batch that comes while a
// read of a batch waits for its turn starts no read of its own: the read that
// waits starts after it, so it finds its change. Thus a long copy or checkout
// gives at most one read that waits.
//
// The reads of the batches run in a task with no task-local value of a
// caller, and log with their own logger. Thus no later read logs to the call
// that started the feed.
//
// The stream of the session folder is "not proved" until the marker of the
// folder proves it. Then the batch `.live` comes, and its read finds each
// change that the stream lost before the proof. A batch `.eventsLost` also
// gives a full read. The feed does not wait for the proof: `cursor`, `changes`
// and the mutations start at once, and the feed gives no error before the
// proof. When the system refuses the marker, no proof can come: the folder is
// "not watched", this goes to the log one time, and the events still come.
// Only a watch that cannot start ends the feed: each `changes` subscription
// then ends with `WATCH_NOT_STARTED`.
//
// A mutation of the endpoint runs in the same line as the reads: its write,
// then its read, with no other write or read between them. Thus the change of
// a mutation is one change, and not a part of the change of another mutation.
//
// The feed starts at the first `cursor` or `changes` call: it starts the
// watch, then reads the first tree. A change during that first read starts
// one more read, so no change after the cursor is lost.
//
// The watch ends at the close of the feed, and at the latest at the release
// of the feed. The host closes the registry at the end of its session
// (`MultiTool.Registry.close()`), so the watch does not wait for the release
// of each copy of the endpoint. The close also ends each running `changes`
// subscription, and a later one ends at once with `ENDPOINT_CLOSED`.

import FolderWatch
import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL
import Logging

// MARK: - The change feed

/// The change log of one session folder, and the reads of the tree that feed
/// it.
///
/// Each endpoint and the context of each call hold the feed, so a running
/// subscription keeps its feed. ``close()`` stops the watch at the end of the
/// session. The feed holds the tree state, and the reader of the batches of
/// the watch holds the tree state only weakly, so the last release of a feed
/// that nothing closed also stops the watch.
final class FilesGraphChangeFeed: Sendable {
    /// The change log: the cursor and the changes of the tree. Its key is the
    /// path of an item (``IDChangeLog``).
    private let log = IDChangeLog()

    /// The tree that the last read gave, and the reads.
    private let tree: FilesGraphTreeState

    /// Makes the feed of a session folder. It starts nothing: the first
    /// ``readyLog`` starts the watch and reads the first tree.
    ///
    /// - Parameters:
    ///   - context: The file context of the files capability.
    ///   - folderWatch: How the feed watches the session folder: with the
    ///     folder watcher of the host, or with no watch of the disk.
    ///   - batchLogger: The logger of the reads that the batches of the watch
    ///     start, or `nil` for the logger of the library.
    init(context: FileContext, folderWatch: FilesFolderWatch, batchLogger: Logger?) {
        tree = FilesGraphTreeState(
            root: context.root, excludePatterns: context.excludePatterns, log: log,
            folderWatch: folderWatch, batchLogger: batchLogger)
    }

    /// The change log, once the watch runs and the first tree is read.
    var readyLog: IDChangeLog {
        get async {
            await tree.start()
            return log
        }
    }

    /// The changes after a cursor, once the watch runs and the first tree is
    /// read.
    ///
    /// - Parameter cursor: The cursor to resume after, or `nil` for the
    ///   changes from now on.
    /// - Returns: The stream of the entries. When the watch could not start,
    ///   the stream ends at once with ``FilesGraphError/watchNotStarted``.
    ///   After ``close()``, it ends at once with
    ///   ``ComposedGraphQLEndpointClosed``.
    func changes(after cursor: String?) async -> IDChangeLog.Changes {
        let log = await readyLog
        if let failure = await tree.watchFailure {
            return AsyncThrowingStream { continuation in continuation.finish(throwing: failure) }
        }
        return await log.changes(after: cursor)
    }

    /// Closes the feed at the end of its session: it stops the watch of the
    /// disk, and it ends each running `changes` subscription. When the call
    /// returns, the folder watcher of the host does not watch the session
    /// folder for this feed, and the feed starts no watch again. A second call
    /// does nothing.
    ///
    /// The `cursor` query and the mutations still run after the close, as
    /// with no watch of the disk. A `changes` subscription after the close
    /// ends at once with ``ComposedGraphQLEndpointClosed``.
    func close() async {
        await tree.close()
    }

    /// The number of the reads that the batches of the watch started. A test
    /// reads it to know that many batches gave one read.
    var batchReadCount: Int {
        get async {
            await tree.batchReadCount
        }
    }

    /// `true` while the watch of the disk runs: the feed watches the session
    /// folder with the folder watcher of the host. A test reads it to know
    /// that a feed with no watch starts no stream.
    var isWatchingTheDisk: Bool {
        get async {
            await tree.isWatchingTheDisk
        }
    }

    /// Reads the tree again, and records the difference as one change. A
    /// test calls this to know when each change is in the log. The batches of
    /// the watch go to the tree state directly.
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
    private let log: IDChangeLog

    /// The state of the watch of the disk.
    private enum WatchState {
        /// No watch of the disk: the feed changes only at a mutation or a
        /// ``rescan()``.
        case noWatcher

        /// The watch did not start yet. The first ``start()`` starts it with
        /// this folder watcher.
        case notStarted(FolderWatcher)

        /// The watch runs. The state holds the watch to keep it alive: its
        /// release stops it and ends its batches. The reader is the task that
        /// reads the batches. The release of the state cancels it.
        case watching(WatchedFolder, reader: Task<Void, Never>)

        /// The watch could not start. The feed gives no change of the disk,
        /// and each `changes` subscription ends with the error.
        case failed(FilesGraphError)

        /// The session ended (``close()``). The feed watches nothing and
        /// starts no watch, and each `changes` subscription ends with
        /// ``ComposedGraphQLEndpointClosed``.
        case closed
    }

    /// The state of the watch of the disk.
    private var watch: WatchState

    /// `true` while the watch of the disk runs.
    var isWatchingTheDisk: Bool {
        guard case .watching = watch else {
            return false
        }
        return true
    }

    /// The error that ends each `changes` subscription at once, or `nil`: the
    /// error of a watch that could not start, or the error of a closed feed.
    var watchFailure: (any Error)? {
        switch watch {
        case .failed(let failure): failure
        case .closed: ComposedGraphQLEndpointClosed()
        case .noWatcher, .notStarted, .watching: nil
        }
    }

    /// The logger of the reads that the batches of the watch start, or `nil`
    /// for the logger of the library.
    private let batchLogger: Logger?

    /// `true` while a read that a batch started waits for its turn. A batch
    /// in that time starts no read of its own.
    private var isBatchReadWaiting = false

    /// The number of the reads that the batches of the watch started. A test
    /// reads it to know that many batches gave one read.
    private(set) var batchReadCount = 0

    /// `true` after the log got the record that the session folder is not
    /// watched. The record goes to the log one time for each feed, also when
    /// a new stream of the watcher refuses the marker again.
    private var hasLoggedNotWatched = false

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
    ///   - folderWatch: How the state watches the session folder: with the
    ///     folder watcher of the host, or with no watch of the disk.
    ///   - batchLogger: The logger of the reads that the batches of the watch
    ///     start, or `nil` for the logger of the library.
    init(
        root: URL, excludePatterns: ExcludePatterns, log: IDChangeLog,
        folderWatch: FilesFolderWatch, batchLogger: Logger?
    ) {
        self.root = root
        self.excludePatterns = excludePatterns
        self.log = log
        self.batchLogger = batchLogger
        switch folderWatch {
        case .watcher(let watcher):
            watch = .notStarted(watcher)
        case .none:
            watch = .noWatcher
        }
    }

    deinit {
        if case .watching(_, let reader) = watch {
            reader.cancel()
        }
    }

    /// Closes the state at the end of its session: it stops the watch of the
    /// disk and the reader of its batches, and it ends each subscription of
    /// the log. When the call returns, the folder watcher does not watch the
    /// session folder for this state, the reader ended, and each read that a
    /// batch or a caller put in the line before the close ended. A second
    /// call does nothing.
    ///
    /// A start that runs during the close finds the closed state when its
    /// stream started, and stops its own watch (``watchAndReadFirstTree()``).
    func close() async {
        let ended = watch
        watch = .closed
        if case .watching(let watched, let reader) = ended {
            await Self.stop(watched, readBy: reader)
        }
        await lastTurn?.value
        await log.finishAll()
    }

    /// Stops a watch, and waits for the end of the task that reads its
    /// batches. The state is closed before the call, so a batch that the
    /// reader still holds starts no read (``take(_:)``).
    ///
    /// - Parameters:
    ///   - watched: The watch.
    ///   - reader: The task that reads the batches of the watch.
    private static func stop(_ watched: WatchedFolder, readBy reader: Task<Void, Never>) async {
        await watched.stop()
        reader.cancel()
        await reader.value
    }

    /// Starts the watch and reads the first tree, one time. Each caller waits
    /// for the end of the first read.
    ///
    /// The start runs in a task of its own, which nothing cancels: a cancel of
    /// the task of a caller does not stop it. Thus `FolderWatcher.watch(_:)`
    /// does not throw `FolderWatchError.cancelled` here, and a cancelled first
    /// call does not leave the feed with no watch for the session.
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
    ///
    /// The start waits only for the start of the stream, and not for the
    /// proof of the stream. The batch `.live` of the proof comes later, and
    /// its read finds each change that the stream lost before the proof.
    ///
    /// The state is an actor, so ``close()`` can run while the stream starts.
    /// The watch of a closed state stops at once: a session that ended during
    /// its first `cursor` call leaves no watch.
    private func watchAndReadFirstTree() async {
        if case .notStarted(let watcher) = watch {
            let started = await startWatch(with: watcher)
            switch (watch, started) {
            case (.closed, .watching(let watched, let reader)):
                await Self.stop(watched, readBy: reader)
            case (.closed, _):
                break
            default:
                watch = started
            }
        }
        items = await read()
    }

    /// Starts the watch of the session folder, and a task that reads its
    /// batches. The task holds the state only weakly. The release of the
    /// state cancels the task and releases the watch, which ends its batches.
    ///
    /// The task is detached, so it has no task-local value of the call that
    /// started the feed: that call ends, and the task continues for the
    /// session. The task binds ``batchLogger`` as its logger.
    ///
    /// - Parameter watcher: The folder watcher.
    /// - Returns: The state of the watch: it runs, or it could not start.
    private func startWatch(with watcher: FolderWatcher) async -> WatchState {
        let started: WatchedFolder
        do {
            started = try await watcher.watch(root)
        } catch {
            MultitoolTelemetry.logger.log(
                .filesWatchNotStarted, level: .error, metadata: MultitoolTelemetry.errorMetadata(of: error))
            return .failed(.watchNotStarted)
        }
        let reader = Task.detached { [weak self, batches = started.changes, batchLogger] in
            await MultitoolTelemetry.$boundLogger.withValue(batchLogger) {
                for await batch in batches {
                    guard let self else {
                        return
                    }
                    await self.take(batch)
                }
            }
        }
        return .watching(started, reader: reader)
    }

    /// Takes one batch of the watch: it puts a read of the tree in the line,
    /// and the read records the difference as one change. The feed reads no
    /// path of the batch, so each reason of a compare gives the same full
    /// read. When a read of a batch waits for its turn already, the batch
    /// puts no read in the line: that read starts after the batch.
    ///
    /// The call does not wait for the read, so the next batch can come while
    /// the read waits.
    ///
    /// A refused marker goes to the log one time: no proof can come, so the
    /// session folder is "not watched". Its events still come.
    ///
    /// A batch after the close does nothing: the session ended.
    ///
    /// - Parameter batch: The batch.
    private func take(_ batch: FolderChanges) async {
        guard case .watching = watch else {
            return
        }
        if case .markerRefused(let failure) = batch.compareReason, !hasLoggedNotWatched {
            hasLoggedNotWatched = true
            MultitoolTelemetry.logger.log(
                .filesFolderNotWatched, level: .warning,
                metadata: [MultitoolTelemetry.LogMetadataKey.posixCode.rawValue: "\(failure.code)"])
        }
        guard !isBatchReadWaiting else {
            return
        }
        isBatchReadWaiting = true
        _ = await takeTurn { await self.startBatchRead() }
    }

    /// Records that the read of a batch starts: a later batch puts a new read
    /// in the line.
    private func startBatchRead() {
        isBatchReadWaiting = false
        batchReadCount += 1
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
        await log.append(change)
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
    ///   when the log cannot resume after the cursor, and with
    ///   `WATCH_NOT_STARTED` when the watch of the session folder could not
    ///   start.
    func changes(
        context: FilesGraphContext, arguments: FilesGraphChangesArguments
    ) async -> IDChangeLog.Changes {
        await context.changes.changes(after: arguments.after)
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
            .description(GraphQLChangeFeedText.cursor)
    }

    /// The `Subscription.changes` field.
    ///
    /// - Returns: The field.
    static func changesField() -> SchemaField {
        SubscriptionField(
            "changes",
            at: { (entry: KeyedChangeLogEntry<ChangedIDs, String>) in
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
            "The changes of the file tree after a cursor. You can get a change that your state "
                + "already has: read the file of each change again. After a long time you get only the newest "
                + "change of each path. RESYNC_REQUIRED ends it when the endpoint cannot resume after the cursor, "
                + "for example a cursor of an earlier run: forget your cursor and your state. WATCH_NOT_STARTED ends "
                + "it when the watch of the session folder cannot start: query the files to see the changes. "
                + "\(GraphQLChangeFeedText.order)")
    }
}
