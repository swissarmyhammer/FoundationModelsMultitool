// The change feed of the `git` GraphQL endpoint (card `^dc0cpe0`, EXTRAS-9
// rule 9): the `changes(after:)` subscription, the root `cursor` query, and the
// one change log of the repository.
//
// The watch is a watch of the `FolderWatcher` (package FolderWatch) that the
// host gives (`FilesFolderWatch`, the same value as for the files capability).
// The feed watches the work folder of the repository, which holds the `.git`
// folder of a normal repository, and for a linked work tree or a submodule it
// also watches the folder of the shared repository data. It reads no path and
// no flag of its batches: at each batch it reads the state of the repository
// again (`GitRepositoryState`), and it compares it with the state that it read
// before. The ids of the difference say WHAT changed (`head`, `branch:<name>`,
// `status:<path>`), and the client reads those objects again. The log keeps
// the newest change of each id, and no count (`IDChangeLog`). A read that finds
// no difference records no change.
//
// The reads run one after the other, off the actor (a big status does not block
// it): one read runs and at most one waits. A batch that comes while a read that
// a batch started waits for its turn starts no read of its own: the read that
// waits starts after it, so it finds its change. Thus a checkout of a large
// tree gives at most one read that waits.
//
// One git operation can span several batches (a commit writes the index and
// then the ref), so it can give more than one change. A client reads the state
// again after ANY change, and does not count on one change for one operation.
// A read that fails (git is in the middle of a write) keeps the last state. The
// first read can fail too: then the feed has no baseline, and the next
// successful read is recorded against an EMPTY state, because a client can
// already hold a cursor from before it: each id of the repository is then
// `added`, and the client reads them again.
//
// The feed is owned by the endpoint (`GitCapability.graph`). The watch runs
// until the close of the feed, and at the latest until the endpoint is freed; a
// running subscription also keeps a feed that nothing closed alive. The host
// closes the registry at the end of its session (`MultiTool.Registry.close()`),
// so the watch does not wait for the release of each copy of the endpoint: the
// close stops the watch, ends each running subscription, and makes the feed
// refuse with `ENDPOINT_CLOSED`. If the stream of a watched folder ends with no
// close (the host stopped its watcher), the feed goes to the log and refuses
// with `WATCH_ENDED`, and it does not look live.
//
// With no folder watcher (`FilesFolderWatch.none`) the repository has no watch,
// and no change could come: the feed refuses with `NO_CHANGE_FEED`. A host
// that wants the feed gives its one folder watcher. A watch that cannot start
// ends the feed with `WATCH_NOT_STARTED`, and a watch that ended with
// `WATCH_ENDED`.

import Foundation
import FolderWatch
import FoundationModelsExtras
import Graphiti
import GraphQL

// MARK: - The change feed

/// The change log of one repository, and the reads of its state that feed it.
///
/// The endpoint holds the feed (`GitCapability.graph` owns the endpoint), and a
/// running subscription also holds it through its context. The tasks that read
/// the batches of the watch hold the feed only weakly, so the watch runs until
/// ``close()``, or until the last holder lets a feed that nothing closed go:
/// its release stops the watch.
actor GitChangeFeed {
    /// The change log. Its key is the id of a change (``GitRepositoryState``).
    private let log = IDChangeLog()

    /// The state of the watch of the repository.
    private enum WatchState {
        /// The feed gives no change: the error is what each `cursor` and each
        /// `changes` subscription gets.
        case refused(GitGraphError)

        /// The watch did not start yet. The first ``start()`` starts it with
        /// this folder watcher.
        case notStarted(FolderWatcher)

        /// The watch runs. The state holds the watched folders to keep the
        /// watch alive: their release stops it and ends their batches. Each
        /// reader is the task that reads the batches of one folder, and the
        /// release of the feed cancels it.
        case watching([WatchedFolder], readers: [Task<Void, Never>])

        /// The session ended (``close()``). The feed watches nothing and
        /// starts no watch, and each `cursor` and each `changes` subscription
        /// gets ``ComposedGraphQLEndpointClosed``.
        case closed
    }

    /// The state of the watch.
    private var watch: WatchState

    /// The place of the session folder in its repository, or `nil` when the
    /// session folder is in no repository (the watch is then ``WatchState/refused``).
    private let location: GitRepositoryLocation?

    /// Reads the state of the repository. Tests give a reader that fails.
    typealias StateReader = @Sendable (GitRepositoryLocation) throws -> GitRepositoryState

    /// Reads the state of the repository.
    private let readState: StateReader

    /// The state that the last read gave, or `nil` before the first read and
    /// after a first read that failed.
    private var state: GitRepositoryState?

    /// `true` after the first read was tried, also when it failed. A read with
    /// no state before it then compares with an empty state.
    private var hasTriedFirstRead = false

    /// The start: the watch and the first read. Each later call of
    /// ``start()`` waits for the same task.
    private var starting: Task<Void, Never>?

    /// The last read that a caller asked for. The next read waits for it.
    private var lastRead: Task<Void, Never>?

    /// `true` while a read that a batch started waits for its turn. A batch in
    /// that time starts no read of its own.
    private var isBatchReadWaiting = false

    /// Makes the feed of a repository. It starts nothing: the first
    /// ``readyLog()`` starts the watch and reads the first state.
    ///
    /// - Parameters:
    ///   - context: The git context of the session folder.
    ///   - folderWatch: How the feed watches the repository: with the folder
    ///     watcher of the host, or with no watch.
    ///   - readState: Reads the state of the repository. The default reads it
    ///     with libgit2.
    init(
        context: GitContext, folderWatch: FilesFolderWatch,
        readState: @escaping StateReader = { location in try GitRepositoryState.read(location: location) }
    ) {
        self.readState = readState
        switch (context.repository, folderWatch) {
        case (.failure(let rejection), _):
            location = nil
            watch = .refused(.gitFailed(reason: rejection.correctiveMessage))
        case (.success(let found), .none):
            location = found
            watch = .refused(.noChangeFeed)
        case (.success(let found), .watcher(let watcher)):
            location = found
            watch = .notStarted(watcher)
        }
    }

    deinit {
        if case .watching(_, let readers) = watch {
            readers.forEach { reader in reader.cancel() }
        }
    }

    /// `true` while the watch of the disk runs. A test reads it to know that a
    /// feed with no watcher starts no stream.
    var isWatchingTheDisk: Bool {
        guard case .watching = watch else {
            return false
        }
        return true
    }

    /// The change log, once the watch runs and the first state is read.
    ///
    /// - Returns: The log.
    /// - Throws: The error that the feed refuses with: ``GitGraphError/gitFailed(reason:)``,
    ///   ``GitGraphError/noChangeFeed`` or ``GitGraphError/watchNotStarted``, and
    ///   ``ComposedGraphQLEndpointClosed`` after ``close()``.
    func readyLog() async throws -> IDChangeLog {
        await start()
        switch watch {
        case .refused(let refusal): throw refusal
        case .closed: throw ComposedGraphQLEndpointClosed()
        case .notStarted, .watching: return log
        }
    }

    /// Closes the feed at the end of its session: it stops the watch of each
    /// folder of the repository, and it ends each running `changes`
    /// subscription. When the call returns, the folder watcher of the host
    /// watches no folder for this feed, and the feed starts no watch again. A
    /// second call does nothing.
    ///
    /// When the call returns, each reader of the batches ended, and so did
    /// each read that a batch put in the line before the close.
    ///
    /// A start that runs during the close finds the closed feed when its
    /// streams started, and stops its own watch (``watchAndReadFirstState()``).
    /// The end of the streams is not the end of ``endWatch()``: the feed is
    /// closed before they end, so nothing goes to the log.
    func close() async {
        let ended = watch
        watch = .closed
        if case .watching(let folders, let readers) = ended {
            await Self.stop(folders, readBy: readers)
        }
        await lastRead?.value
        await log.finishAll()
    }

    /// Stops the watch of some folders, and waits for the end of the tasks
    /// that read their batches. The feed is closed before the call, so a batch
    /// that a reader still holds starts no read (``takeBatch()``).
    ///
    /// - Parameters:
    ///   - folders: The watched folders.
    ///   - readers: The tasks that read the batches of the folders.
    private static func stop(_ folders: [WatchedFolder], readBy readers: [Task<Void, Never>]) async {
        for folder in folders {
            await folder.stop()
        }
        for reader in readers {
            reader.cancel()
            await reader.value
        }
    }

    /// The changes after a cursor, once the watch runs and the first state is
    /// read.
    ///
    /// - Parameter cursor: The cursor to resume after, or `nil` for the changes
    ///   from now on.
    /// - Returns: The stream of the entries. When the feed refuses, the stream
    ///   ends at once with the error of ``readyLog()``.
    func changes(after cursor: String?) async -> IDChangeLog.Changes {
        do {
            return try await readyLog().changes(after: cursor)
        } catch {
            return IDChangeLog.Changes { continuation in continuation.finish(throwing: error) }
        }
    }

    /// Reads the state again, and records the difference as one change. A test
    /// calls this to know when each change is in the log. The batches of the
    /// watch take their own turn.
    func rescan() async {
        await start()
        await takeTurn().value
    }

    /// Starts the watch and reads the first state, one time. Each caller waits
    /// for the end of the first read.
    ///
    /// The start runs in a task of its own, which nothing cancels: a cancel of
    /// the task of a caller does not stop it. Thus `FolderWatcher.watch(_:)`
    /// does not throw `FolderWatchError.cancelled` here.
    private func start() async {
        let task = starting ?? Task { await self.watchAndReadFirstState() }
        starting = task
        await task.value
    }

    /// Starts the watch, then reads the first state. The watch starts first,
    /// so a change during the read starts one more read.
    ///
    /// The feed is an actor, so ``close()`` can run while the streams start.
    /// The watch of a closed feed stops at once: a session that ended during
    /// its first `cursor` call leaves no watch.
    private func watchAndReadFirstState() async {
        guard case .notStarted(let watcher) = watch, let location else {
            return
        }
        let started = await startWatch(of: location, with: watcher)
        switch (watch, started) {
        case (.closed, .watching(let folders, let readers)):
            await Self.stop(folders, readBy: readers)
            return
        case (.closed, _):
            return
        default:
            watch = started
        }
        if state == nil {
            state = await read(location)
        }
        hasTriedFirstRead = true
    }

    /// Starts the watch of the folders of the repository, and a task that reads
    /// the batches of each one. The task holds the feed only weakly.
    ///
    /// - Parameters:
    ///   - location: The place of the session folder in its repository.
    ///   - watcher: The folder watcher.
    /// - Returns: The state of the watch: it runs, or it could not start.
    private func startWatch(of location: GitRepositoryLocation, with watcher: FolderWatcher) async -> WatchState {
        var folders: [WatchedFolder] = []
        for url in Self.foldersToWatch(of: location) {
            do {
                folders.append(try await watcher.watch(url))
            } catch {
                MultitoolTelemetry.logger.log(
                    .gitWatchNotStarted, level: .error, metadata: MultitoolTelemetry.errorMetadata(of: error))
                return .refused(.watchNotStarted)
            }
        }
        let readers = folders.map { folder in
            Task.detached { [weak self, batches = folder.changes] in
                for await _ in batches {
                    guard let self else {
                        return
                    }
                    await self.takeBatch()
                }
                await self?.endWatch()
            }
        }
        return .watching(folders, readers: readers)
    }

    /// The folders that hold the files of the repository: the work folder, and
    /// the folder of the shared repository data when it is not in the work
    /// folder (a linked work tree or a submodule).
    ///
    /// - Parameter location: The place of the session folder in its repository.
    /// - Returns: The folders, the work folder first.
    private static func foldersToWatch(of location: GitRepositoryLocation) -> [URL] {
        let common = (try? LibGit2Repository(discoveringFrom: location.workDirectory))?.commonDirectory
        guard let common,
            !PathContainment.path(resolvedPath(common.path), isContainedBy: resolvedPath(location.workDirectory.path))
        else {
            return [location.workDirectory]
        }
        return [location.workDirectory, common]
    }

    /// The stream of a watched folder ended while the feed lives: the host
    /// stopped its watcher. The feed goes to the log, refuses from now on with
    /// ``GitGraphError/watchEnded``, and ends each running subscription (a
    /// client that subscribes again gets the error). The release of the state
    /// stops the other folders.
    private func endWatch() async {
        guard case .watching(_, let readers) = watch else {
            return
        }
        MultitoolTelemetry.logger.log(.gitWatchEnded, level: .error)
        readers.forEach { reader in reader.cancel() }
        watch = .refused(.watchEnded)
        await log.finishAll()
    }

    /// Takes one batch of the watch: it puts a read in the line, and the read
    /// records the difference as one change. The feed reads no path of the
    /// batch. When a read of a batch waits for its turn already, the batch puts
    /// no read in the line: that read starts after the batch. A batch after the
    /// close does nothing: the session ended.
    private func takeBatch() {
        guard case .watching = watch, !isBatchReadWaiting else {
            return
        }
        isBatchReadWaiting = true
        _ = takeTurn()
    }

    /// Puts one read at the end of the line.
    ///
    /// - Returns: The task of the read.
    private func takeTurn() -> Task<Void, Never> {
        let previous = lastRead
        let turn = Task {
            await previous?.value
            await self.readAndRecord()
        }
        lastRead = turn
        return turn
    }

    /// Reads the state, and appends the difference from the last read to the
    /// log when there is one. A read that fails keeps the last state: the next
    /// read finds the difference.
    private func readAndRecord() async {
        isBatchReadWaiting = false
        guard let location, let next = await read(location) else {
            return
        }
        let previous = state ?? (hasTriedFirstRead ? GitRepositoryState.empty : nil)
        state = next
        guard let previous else {
            return
        }
        await log.append(next.change(since: previous))
    }

    /// Reads the state off the actor, so a big status does not block it.
    ///
    /// - Parameter location: The place of the session folder in its repository.
    /// - Returns: The state, or `nil` when the read failed.
    private func read(_ location: GitRepositoryLocation) async -> GitRepositoryState? {
        let readState = readState
        return await Task.detached { try? readState(location) }.value
    }
}

// MARK: - The arguments and the resolvers

/// The arguments of `Subscription.changes`.
struct GitGraphFeedArguments: Codable, Sendable {
    /// The cursor to resume after, or `nil` for the changes from now on.
    let after: String?
}

extension GitGraphResolver {
    /// Resolves `Query.cursor`: the cursor of the newest change.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which holds the change feed.
    ///   - arguments: No argument.
    /// - Returns: The cursor.
    /// - Throws: The error that the feed refuses with.
    func feedCursor(context: GitGraphContext, arguments _: NoArguments) async throws -> String {
        try await context.changes.readyLog().cursor
    }

    /// Resolves the source stream of `Subscription.changes`: the changes after
    /// the cursor.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which holds the change feed.
    ///   - arguments: The cursor to resume after.
    /// - Returns: The stream of the entries. It ends with `RESYNC_REQUIRED`
    ///   when the log cannot resume after the cursor, with `NO_CHANGE_FEED`
    ///   when the host gave no folder watcher, and with `WATCH_NOT_STARTED`
    ///   when the watch could not start.
    func feedChanges(
        context: GitGraphContext, arguments: GitGraphFeedArguments
    ) async -> IDChangeLog.Changes {
        await context.changes.changes(after: arguments.after)
    }
}

// MARK: - The schema

extension GitGraphAPI {
    /// The name of the type of one change of the feed. It is not `GitChanges`,
    /// which is the files that changed on a branch.
    static let repositoryChangeTypeName = "GitRepositoryChange"

    /// The `GitRepositoryChange` type.
    ///
    /// - Returns: The type.
    static func repositoryChangeType() -> SchemaType {
        Type(IDChange.self, as: repositoryChangeTypeName) {
            Field("cursor", at: \.cursor).description("The cursor that resumes the subscription after this change.")
            Field("at", at: \.at).description("The time of the change.")
            Field("added", at: \.added)
                .description(
                    "The ids that are new: branch:<name> for a new local branch, and status:<path> for a file that "
                        + "now differs from HEAD.")
            Field("changed", at: \.changed)
                .description(
                    "The ids that changed: head when HEAD names another branch or commit, branch:<name> when a "
                        + "branch has another commit, and status:<path> when a file that differs from HEAD changed.")
            Field("removed", at: \.removed)
                .description(
                    "The ids that went away: branch:<name> for a deleted branch, and status:<path> for a file that "
                        + "no longer differs from HEAD.")
        }
        .description(
            "One change of the repository. Each id says what to read again: head and branch:<name> with branches or "
                + "commits, status:<path> with status. A path is relative to the session folder.")
    }

    /// The `Query.cursor` field.
    ///
    /// - Returns: The field.
    static func cursorField() -> SchemaField {
        Field("cursor", at: GitGraphResolver.feedCursor)
            .description(
                GraphQLChangeFeedText.cursor
                    + " It gives NO_CHANGE_FEED when the host gave no folder watcher to the git capability: "
                    + "then the group has no change feed, so query status, branches and commits again.")
    }

    /// The `Subscription.changes` field.
    ///
    /// - Returns: The field.
    static func feedChangesField() -> SchemaField {
        SubscriptionField(
            "changes",
            at: { (entry: KeyedChangeLogEntry<ChangedIDs, String>) in
                { (_: GitGraphContext, _: GitGraphFeedArguments) async throws -> IDChange in
                    IDChange(entry)
                }
            },
            atSub: GitGraphResolver.feedChanges
        ) {
            Argument("after", at: \.after)
                .description("The cursor to resume after, from the cursor query or a change. None: from now.")
        }
        .description(
            "The changes of the repository after a cursor: HEAD, the local branches, and the files that differ "
                + "from HEAD. You can get a change that your state already has: read each id again. After a long "
                + "time you get only the newest change of each id. RESYNC_REQUIRED ends it when the endpoint "
                + "cannot resume after the cursor, for example a cursor of an earlier run: forget your cursor and "
                + "your state. NO_CHANGE_FEED ends it when the host gave no folder watcher to the git capability, "
                + "WATCH_NOT_STARTED ends it when the watch cannot start, and WATCH_ENDED ends it when the watch "
                + "ended after it started: query status, branches and commits to see the changes. \(GraphQLChangeFeedText.order)")
    }
}
