// The change feed of the `snapshots` GraphQL endpoint (MT-13, EXTRAS-9 rule
// 9): the `changes(after:sessionId:)` subscription, the root `cursor` query,
// and the one change log of each store, which the change stream of the store
// (HOOKS-1) feeds.
//
// Each change of the store is one new snapshot of one session key: a take,
// a pending or rollback snapshot of a rollback, or a change made while the
// key was closed. Sessions that share a working directory share one key, so
// the feed records one change for EACH host session of the owners of the key
// that the host knows, whoever made the snapshot, and each change names that
// maker (as a host session) as its `owner`. Each client gets each change of
// each session whose snapshots are available: there is one kind of connection,
// and a client with a valid token has full access. A caller whose snapshots are
// not available is refused; a person is not such a caller (`SnapshotsGraph`).
//
// The log is Extras `KeyedChangeLog`, keyed by checkpoint: the session and the
// index of the new snapshot (card ^442p8ys). The source is the feed contract:
// a change means "read the snapshot again", so only the newest change of a
// checkpoint carries information. A snapshot never changes, so each checkpoint
// has one change, and the log keeps each of them, with no count. A client far
// behind gets each snapshot after its cursor, and no `RESYNC_REQUIRED`.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import Graphiti
import GraphQL
import Synchronization

// MARK: - The change log

/// One change of the change log of the `snapshots` endpoint: one new
/// snapshot of one session.
struct SnapshotsGraphChangeEvent: Sendable {
    /// The session whose timeline holds the new snapshot.
    let sessionId: String

    /// The index of the new snapshot.
    let index: Int

    /// The session that made the snapshot: ``sessionId`` itself, or another
    /// session of the same key.
    let owner: String

    /// The checkpoint of the change: its key in the change log.
    var checkpoint: SnapshotsGraphCheckpoint {
        SnapshotsGraphCheckpoint(sessionId: sessionId, index: index)
    }
}

/// One checkpoint of the timeline of a session: the key of a change in the
/// change log of the `snapshots` endpoint.
struct SnapshotsGraphCheckpoint: Hashable, Sendable {
    /// The session whose timeline holds the snapshot.
    let sessionId: String

    /// The index of the snapshot.
    let index: Int
}

/// The change log of the `snapshots` endpoint: Extras `KeyedChangeLog`, keyed
/// by checkpoint.
typealias SnapshotsGraphChangeLog = KeyedChangeLog<SnapshotsGraphChangeEvent, SnapshotsGraphCheckpoint>

/// The change log of one ``SnapshotStore``, and the task that feeds it with
/// the change stream of the store.
///
/// The stream of the store carries only the snapshots that the store adds
/// after the feed subscribes, and the subscription is a call on the actor of
/// the store, so it ends after the feed is made. ``readyLog`` waits for the
/// subscription, so each snapshot after a cursor that ``readyLog`` gives is
/// in the log. The log has a random epoch, so a cursor of another feed, for
/// example of an earlier run, gives `RESYNC_REQUIRED`.
///
/// One store has one feed (EXTRAS-9 rule 1): ``feed(of:sessionKey:hostSession:)``
/// gives the same instance for each endpoint over the same store. Each
/// endpoint and the context of each call hold the feed, so a running
/// subscription keeps its feed. The task holds the log
/// and the stream and never the feed, so the last release of the feed cancels
/// the task, and the cancel ends the stream of the store.
final class SnapshotsGraphChangeFeed: Sendable {
    /// The change log: the cursor and the changes of the store.
    private let log: SnapshotsGraphChangeLog

    /// The subscription to the change stream of the store, which ends when
    /// the store has the subscriber.
    private let subscription: Task<AsyncStream<SnapshotChange>, Never>

    /// The task that reads the change stream of the store into ``log``.
    private let task: Task<Void, Never>

    /// Makes the feed of a store, subscribes to the change stream of the
    /// store, and starts to read it. A caller outside this type gets the feed
    /// with ``feed(of:sessionKey:hostSession:)``, which makes one for each store.
    ///
    /// - Parameters:
    ///   - store: The store.
    ///   - sessionKey: Gives the session key of a session ID, or `nil` for a
    ///     session that the host does not know.
    ///   - hostSession: Gives the host session of an owner of the store, or
    ///     `nil` to keep the owner.
    private init(
        store: SnapshotStore, sessionKey: @escaping @Sendable (String) async -> String?,
        hostSession: @escaping @Sendable (String) async -> String?
    ) {
        let log = SnapshotsGraphChangeLog()
        let subscription = Task { await store.changes() }
        self.log = log
        self.subscription = subscription
        task = Task {
            await Self.record(await subscription.value, into: log, knowing: sessionKey, hosting: hostSession)
        }
    }

    /// Cancels the task, which then stops reading the change stream.
    deinit {
        task.cancel()
    }

    /// The change log, once the feed reads the change stream of the store.
    var readyLog: SnapshotsGraphChangeLog {
        get async {
            _ = await subscription.value
            return log
        }
    }

    /// Records each new snapshot as one change for each distinct host
    /// session of the owners of its key that the host knows, in the order of
    /// the session IDs, until the stream ends or the task is cancelled.
    ///
    /// Each owner of the store maps to its host session, so two Router
    /// sessions of one host session (one before a switch of the model, one
    /// after) give one change. The maker of the snapshot maps the same way.
    /// A session that the host does not know gives no change, as
    /// `checkpoints` gives no snapshot of a session that the host does not
    /// know.
    ///
    /// - Parameters:
    ///   - changes: The change stream of the store.
    ///   - log: The change log.
    ///   - sessionKey: Gives the session key of a session ID, or `nil`.
    ///   - hostSession: Gives the host session of an owner of the store, or
    ///     `nil` to keep the owner.
    private static func record(
        _ changes: AsyncStream<SnapshotChange>,
        into log: SnapshotsGraphChangeLog,
        knowing sessionKey: @Sendable (String) async -> String?,
        hosting hostSession: @Sendable (String) async -> String?
    ) async {
        for await change in changes {
            var sessions: Set<String> = []
            for owner in change.owners {
                sessions.insert(await hostSession(owner) ?? owner)
            }
            let maker = await hostSession(change.owner) ?? change.owner
            for session in sessions.sorted() where await sessionKey(session) != nil {
                let event = SnapshotsGraphChangeEvent(sessionId: session, index: change.checkpoint.index, owner: maker)
                await log.append(event, key: event.checkpoint)
            }
        }
    }

    // MARK: The one feed of each store

    /// Gives the one feed of `store` (EXTRAS-9 rule 1).
    ///
    /// The first call for a store makes the feed with `sessionKey` and
    /// `hostSession`, and each later call gives the
    /// same instance while a caller holds it; the values of the later call are
    /// not read. A host gives each endpoint
    /// over one store the same resolvers. This call does no I/O.
    ///
    /// - Parameters:
    ///   - store: The store.
    ///   - sessionKey: Gives the session key of a session ID, or `nil` for a
    ///     session that the host does not know.
    ///   - hostSession: Gives the host session of an owner of the store, or
    ///     `nil` to keep the owner.
    /// - Returns: The feed.
    static func feed(
        of store: SnapshotStore, sessionKey: @escaping @Sendable (String) async -> String?,
        hostSession: @escaping @Sendable (String) async -> String? = { _ in nil }
    ) -> SnapshotsGraphChangeFeed {
        let key = ObjectIdentifier(store)
        return feeds.withLock { feeds in
            feeds = feeds.filter { $0.value.isLive }
            if let entry = feeds[key], entry.store === store, let feed = entry.feed {
                return feed
            }
            let feed = SnapshotsGraphChangeFeed(store: store, sessionKey: sessionKey, hostSession: hostSession)
            feeds[key] = WeakFeed(feed: feed, store: store)
            return feed
        }
    }

    /// One feed and its store, which ``feeds`` holds weakly: the table never
    /// keeps a feed or a store alive. The weak store tells a store that is
    /// gone from a later store that took its object identifier.
    private struct WeakFeed {
        /// The feed, or `nil` after the last caller released it.
        weak var feed: SnapshotsGraphChangeFeed?

        /// The store of ``feed``, or `nil` after the store went away.
        weak var store: SnapshotStore?

        /// Tells if the feed and its store both still exist.
        var isLive: Bool {
            feed != nil && store != nil
        }
    }

    /// The feed of each store that a caller holds now, by the object
    /// identifier of the store.
    private static let feeds = Mutex<[ObjectIdentifier: WeakFeed]>([:])
}

// MARK: - The change type and the arguments

/// The `SnapshotChange` type: one change of the snapshots, in the shape of
/// EXTRAS-9 rule 9.
///
/// One change adds one snapshot, whose id is the `id` of the `Snapshot`
/// that `checkpoint(sessionId:index:)` gives. The client queries
/// `checkpoint` for the rest of the snapshot.
struct SnapshotsGraphChange: Sendable {
    /// The cursor that resumes the subscription after this change.
    let cursor: String

    /// The time of the change.
    let at: DateTime

    /// The session whose timeline changed.
    let sessionId: ToolkitID

    /// The session that made the snapshot: ``sessionId`` itself, or another
    /// session of the same working directory.
    let owner: ToolkitID

    /// The snapshot that the change added.
    let added: [ToolkitID]

    /// The snapshots that the change changed: none, because a snapshot
    /// never changes.
    var changed: [ToolkitID] {
        []
    }

    /// The snapshots that the change removed: none, because the timeline is
    /// append only; a rollback is a new snapshot.
    var removed: [ToolkitID] {
        []
    }

    /// Makes the change of one entry of the change log.
    ///
    /// - Parameters:
    ///   - entry: The entry, which gives the cursor, the time and the
    ///     snapshot.
    init(_ entry: KeyedChangeLogEntry<SnapshotsGraphChangeEvent, SnapshotsGraphCheckpoint>) {
        cursor = entry.cursor
        at = DateTime(entry.at)
        sessionId = ToolkitID(entry.event.sessionId)
        owner = ToolkitID(entry.event.owner)
        added = [SnapshotsGraphSnapshot.id(sessionId: entry.event.sessionId, index: entry.event.index)]
    }
}

/// The arguments of `Subscription.changes`.
struct SnapshotsGraphChangesArguments: Codable, Sendable {
    /// The cursor to resume after, or `nil` for the changes from now on.
    let after: String?

    /// The session whose changes to give, or `nil` for each session.
    let sessionId: ToolkitID?
}

// MARK: - The subscriber

extension SnapshotsGraphContext {
    /// The session of a subscription: the session that `sessionId` names, or
    /// else the session of the call when it is a caller. For a person
    /// (``isOfAPerson``), only the named session.
    ///
    /// - Parameter arguments: The arguments of the subscription.
    /// - Returns: The session, or `nil` for none.
    func subscribedSession(of arguments: SnapshotsGraphChangesArguments) -> String? {
        arguments.sessionId?.text ?? (isOfAPerson ? nil : callSession)
    }

    /// Refuses a subscription whose caller has snapshots that are not
    /// available (``requireCaller()``), or whose session has them
    /// (``subscribedSession(of:)``); a subscription with no session has no
    /// session to refuse.
    ///
    /// The start of a subscription runs it, and each change again: the state
    /// of the session can change while the subscription runs.
    ///
    /// - Parameter arguments: The arguments of the subscription.
    /// - Throws: `SNAPSHOTS_NOT_AVAILABLE` when the snapshots of a caller or
    ///   of the session are not available.
    func requireSubscriber(of arguments: SnapshotsGraphChangesArguments) async throws {
        try await requireCaller()
        if let session = subscribedSession(of: arguments) {
            try await resolver.requireAvailable(session)
        }
    }
}

// MARK: - The resolvers

extension SnapshotsGraphResolver {
    /// Resolves `Query.cursor`: the cursor of the newest change.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which holds the change feed and
    ///     the callers.
    ///   - arguments: No argument.
    /// - Returns: The cursor.
    /// - Throws: `SNAPSHOTS_NOT_AVAILABLE` when the snapshots of a caller are
    ///   not available (``SnapshotsGraphContext/requireCaller()``), and the
    ///   error of the cursor of the log.
    func cursor(context: SnapshotsGraphContext, arguments _: NoArguments) async throws -> String {
        try await context.requireCaller()
        return try await context.changes.readyLog.cursor(for: .trusted)
    }

    /// Resolves the source stream of `Subscription.changes`: the changes
    /// after the cursor, of the named session or of each session.
    ///
    /// When the snapshots of the session of the subscription are not
    /// available (``SnapshotsGraphContext/requireSubscriber(of:)``), the
    /// subscription gives no change. A change of another session whose
    /// snapshots are not available is left out, so a subscription with no
    /// session gives no change of such a session.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which holds the change feed and
    ///     the session of the call.
    ///   - arguments: The cursor to resume after, and the session.
    /// - Returns: The stream of the entries. It ends with `RESYNC_REQUIRED`
    ///   when the log cannot resume after the cursor.
    /// - Throws: `SNAPSHOTS_NOT_AVAILABLE` when the snapshots of the session
    ///   are not available.
    func changes(
        context: SnapshotsGraphContext, arguments: SnapshotsGraphChangesArguments
    ) async throws -> AsyncFilterSequence<SnapshotsGraphChangeLog.Changes> {
        try await context.requireSubscriber(of: arguments)
        let limit = arguments.sessionId.map { named in
            { @Sendable (checkpoint: SnapshotsGraphCheckpoint) in checkpoint.sessionId == named.text }
        }
        let subscriber = context.subscribedSession(of: arguments)
        let changes = await context.changes.readyLog.changes(after: arguments.after, for: .trusted, limitedTo: limit)
        // A change of the session of the subscription stays: the check at each
        // change refuses it with its cause.
        return changes.filter { entry in
            if entry.event.sessionId == subscriber {
                return true
            }
            return await isAvailable(entry.event.sessionId)
        }
    }

    /// Tells if the snapshots of a session are available
    /// (``requireAvailable(_:)``). A check that fails gives `false`.
    ///
    /// - Parameter sessionId: The session.
    /// - Returns: `true` when the check passes.
    private func isAvailable(_ sessionId: String) async -> Bool {
        do {
            try await requireAvailable(sessionId)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - The schema

extension SnapshotsGraphAPI {
    /// One type of the schema: an object type or an input object.
    typealias SchemaType = TypeComponent<SnapshotsGraphResolver, SnapshotsGraphContext>

    /// One root field of the schema: a query, a mutation or a subscription.
    typealias SchemaField = FieldComponent<SnapshotsGraphResolver, SnapshotsGraphContext>

    /// The `SnapshotChange` type.
    ///
    /// - Returns: The type.
    static func changeType() -> SchemaType {
        Type(SnapshotsGraphChange.self, as: "SnapshotChange") {
            Field("cursor", at: \.cursor).description("The cursor that resumes the subscription after this change.")
            Field("at", at: \.at).description("The time of the change.")
            Field("sessionId", at: \.sessionId).description("The session whose snapshots changed.")
            Field("owner", at: \.owner)
                .description(
                    "The session that made the snapshot: sessionId itself, or another session of the same working "
                        + "directory.")
            Field("added", at: \.added)
                .description("The new snapshot: query snapshot(id:) for its files and trigger.")
            Field("changed", at: \.changed)
                .description("The snapshots that changed: none, a snapshot never changes.")
            Field("removed", at: \.removed)
                .description("The snapshots that left the timeline: none, a rollback is a new snapshot.")
        }
        .description(
            "One new snapshot of one session. Sessions of one working directory share their "
                + "snapshots, so each of them gets a change for each new snapshot.")
    }

    /// The `Query.cursor` field.
    ///
    /// - Returns: The field.
    static func cursorField() -> SchemaField {
        Field("cursor", at: SnapshotsGraphResolver.cursor)
            .description(GraphQLChangeFeedText.cursor)
    }

    /// The `Subscription.changes` field.
    ///
    /// - Returns: The field.
    static func changesField() -> SchemaField {
        SubscriptionField(
            "changes",
            at: { (entry: KeyedChangeLogEntry<SnapshotsGraphChangeEvent, SnapshotsGraphCheckpoint>) in
                { (context: SnapshotsGraphContext, arguments: SnapshotsGraphChangesArguments) async throws
                    -> SnapshotsGraphChange in
                    try await context.requireSubscriber(of: arguments)
                    return SnapshotsGraphChange(entry)
                }
            },
            atSub: SnapshotsGraphResolver.changes
        ) {
            Argument("after", at: \.after)
                .description(
                    "The cursor to resume after, from the cursor query or a change. None: the changes from now.")
            Argument("sessionId", at: \.sessionId)
                .description("The session whose changes to give. None: each session.")
        }
        .description(
            "The new snapshots of the sessions, after a cursor. You can get a change "
                + "that your state already has: read the snapshot of each change again. "
                + "RESYNC_REQUIRED ends it when the endpoint cannot resume after the cursor, for example a cursor "
                + "of an earlier run: forget your cursor and your state. \(GraphQLChangeFeedText.order)")
    }
}
