// The change feed of the `sessions` GraphQL endpoint (MT-10, EXTRAS-9 rule
// 9): the `changes(after:)` subscription, the root `cursor` query, and the one
// change log of each endpoint, which the events of the directory feed.
//
// Each event of the directory names one session. The feed records it as one
// change of that session: `added` for a start, `removed` for a delete of an
// empty of the Trash, and `changed` for each other event, a trash and a
// restore included. Each subscription gets each
// change: there is one kind of connection, and a client with a valid token
// has full access.
//
// The log is Extras `KeyedChangeLog`, keyed by session: it keeps the newest
// change of each session, and no count (card ^442p8ys). The source is the feed
// contract: a change means "read the session again", so only the newest change
// of a session carries information. A client far behind gets the newest change
// of each session, and no `RESYNC_REQUIRED`. A delete is the newest change of
// its session, so a client that is behind still gets it; each client sees each
// session, so the feed never drops the change of a session. Thus the log keeps
// one change for each session that it saw, until the endpoint goes away.
//
// A message changes the inbox of its target two times. When the target
// cannot take the message at the send, the message waits in the queue of a
// working target or in the inbox of a recorded target, and the feed records a
// change of the target at the send. Thus `Session.unreadCount` of the target
// is current at once. When the target takes the message, the feed records a
// second change of the target.

import Foundation
import FoundationModelsExtras
import GraphQL
import Graphiti
import Synchronization
import ULID

// MARK: - The change log

/// One change of the change log of the `sessions` endpoint: one session, and
/// how it changed.
struct SessionsGraphChangeEvent: Sendable {
    /// How a change touched its session.
    enum Kind: Sendable {
        /// The session is new to the server: it started, a message restored
        /// it, or a user forked it. A new root session is one of these
        /// (session.md section 11.5).
        case added

        /// The facts, the work state or the inbox of the session changed, the
        /// session went to the Trash or out of it, or an item of its
        /// elicitation list opened, changed its state, or closed. A session in
        /// the Trash stays in the directory, so a trash is a change and not a
        /// removal, and a restore is a change and not an addition.
        case changed

        /// The session left the server: an empty of the Trash deleted it.
        case removed
    }

    /// The session that changed.
    let sessionID: ULID

    /// How the change touched the session.
    let kind: Kind
}

extension SessionDirectoryEvent {
    /// The session that the event names, and how the event changed it in the
    /// change feed of the `sessions` endpoint.
    ///
    /// A message changes its target: its inbox. A message that waits in the
    /// queue or in the inbox of its target changes the target at the send,
    /// and the target changes again when it takes the message. A trash
    /// (`trashed`) and a restore (`putBack`) each change their session. A
    /// delete (`deleted`, an empty of the Trash) removes the session: it left
    /// the server, and a read of the session then gives `NOT_FOUND`. An
    /// elicitation event (an item of the elicitation list opened, changed its
    /// state, or closed) changes the session of the item, which the event
    /// names, so that a client reads the session again.
    var sessionChange: (sessionID: ULID, kind: SessionsGraphChangeEvent.Kind) {
        switch self {
        case .started(let summary, _): (summary.id, .added)
        case .factsChanged(let summary): (summary.id, .changed)
        case .stateChanged(let id, _, _): (id, .changed)
        case .messageQueued(let message): (message.to, .changed)
        case .messageDelivered(let message): (message.to, .changed)
        case .trashed(let id): (id, .changed)
        case .putBack(let id): (id, .changed)
        case .deleted(let id): (id, .removed)
        case .elicitationOpened(let item): (item.sessionId, .changed)
        case .elicitationStateChanged(_, let sessionID, _): (sessionID, .changed)
        case .elicitationClosed(_, let sessionID, _, _): (sessionID, .changed)
        }
    }
}

/// Records one change of one session into the change log of the `sessions`
/// endpoint.
///
/// This is the one code path of each entry of the log: the events of the
/// directory, the share changes from outside that the sharer of the host
/// sends, and each share change that a share operation or a share mutation
/// makes.
struct SessionsGraphChangeRecorder: Sendable {
    /// The change log: the cursor and the changes of the endpoint. Its key is
    /// the session of a change.
    let log: KeyedChangeLog<SessionsGraphChangeEvent, ULID>

    /// Records one change of a session as one entry of the log.
    ///
    /// - Parameters:
    ///   - kind: How the change touched the session.
    ///   - sessionID: The session that changed.
    func record(_ kind: SessionsGraphChangeEvent.Kind, of sessionID: ULID) async {
        await log.append(SessionsGraphChangeEvent(sessionID: sessionID, kind: kind), key: sessionID)
    }

    /// Records each id of a stream as one `changed` entry, until the stream
    /// ends or the task is cancelled.
    ///
    /// - Parameter ids: The ids of the changed sessions.
    func recordChanges(of ids: AsyncStream<ULID>) async {
        for await id in ids {
            await record(.changed, of: id)
        }
    }
}

/// The change log of one `sessions` endpoint, the task that feeds it with
/// the events of the directory, and the task that feeds it with the share
/// changes from outside.
///
/// The feed reads each event that the directory sends after the feed is
/// made: it asks the directory for its events before it returns. Each event
/// is one change in the log, in the order of the events, and the log keeps
/// the newest change of each session. The log has a random epoch, so a cursor
/// of another feed, for example of an earlier run, gives `RESYNC_REQUIRED`.
///
/// The endpoint holds its feed, and the context of each call holds it too, so
/// a running subscription keeps its feed. Each task holds the recorder, which
/// holds the log and never the feed, so the last release of
/// the feed cancels the tasks, and the tasks then stop reading.
final class SessionsGraphChangeFeed: Sendable {
    /// The one recorder of each entry of ``log``.
    let recorder: SessionsGraphChangeRecorder

    /// The task that reads the events of the directory into ``log``.
    private let task: Task<Void, Never>

    /// The task that reads the share changes from outside into ``log``, or
    /// `nil` before ``followShareChanges(of:)`` starts it.
    private let shareChangesTask = Mutex<Task<Void, Never>?>(nil)

    /// Makes the feed of a directory, and starts to read its events.
    ///
    /// - Parameter directory: The session directory.
    init(directory: any SessionDirectory) {
        let recorder = SessionsGraphChangeRecorder(log: KeyedChangeLog<SessionsGraphChangeEvent, ULID>())
        let events = directory.events()
        self.recorder = recorder
        task = Task { await Self.record(events, with: recorder) }
    }

    /// Cancels the tasks, which then stop reading.
    deinit {
        task.cancel()
        shareChangesTask.withLock { $0?.cancel() }
    }

    /// The change log: the cursor and the changes of the endpoint.
    var log: KeyedChangeLog<SessionsGraphChangeEvent, ULID> {
        recorder.log
    }

    /// Starts to read the share changes from outside of `sharer`, one
    /// `changed` entry for each id. The feed reads the changes of one sharer
    /// only: a later call, with the same sharer or a different one, starts
    /// no second read.
    ///
    /// - Parameter sharer: The sharer of the host.
    func followShareChanges(of sharer: any SessionSharer) {
        shareChangesTask.withLock { task in
            guard task == nil else {
                return
            }
            let changes = sharer.shareChanges()
            task = Task { [recorder] in await recorder.recordChanges(of: changes) }
        }
    }

    /// Records each event as one change, until the events end or the task is
    /// cancelled.
    ///
    /// - Parameters:
    ///   - events: The events of the directory.
    ///   - recorder: The recorder of the log.
    private static func record(
        _ events: AsyncStream<SessionDirectoryEvent>, with recorder: SessionsGraphChangeRecorder
    ) async {
        for await event in events {
            let (sessionID, kind) = event.sessionChange
            await recorder.record(kind, of: sessionID)
        }
    }
}

// MARK: - The change and the arguments

extension IDChange {
    /// Makes the change of one entry of the change log of the sessions. One
    /// change names one session, in `added`, in `changed` or in `removed`. A
    /// session in the Trash stays, and its trash is a change; only an empty
    /// of the Trash removes a session.
    ///
    /// - Parameter entry: The entry, which gives the cursor, the time and the
    ///   session.
    init(_ entry: KeyedChangeLogEntry<SessionsGraphChangeEvent, ULID>) {
        let session = [entry.event.sessionID.ulidString]
        let ids =
            switch entry.event.kind {
            case .added: ChangedIDs(added: session)
            case .changed: ChangedIDs(changed: session)
            case .removed: ChangedIDs(removed: session)
            }
        self.init(cursor: entry.cursor, at: entry.at, ids: ids)
    }
}

/// The arguments of `Subscription.changes`.
struct SessionsGraphChangesArguments: Codable, Sendable {
    /// The cursor to resume after, or `nil` for the changes from now on.
    let after: String?
}

// MARK: - The resolvers

extension SessionsGraphResolver {
    /// Resolves `Query.cursor`: the cursor of the newest change.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which holds the change feed.
    ///   - arguments: No argument.
    /// - Returns: The cursor.
    /// - Throws: The error of the cursor of the log.
    func cursor(context: SessionsGraphContext, arguments _: NoArguments) async throws -> String {
        try await context.changes.log.cursor(for: .trusted)
    }

    /// Resolves the source stream of `Subscription.changes`: the changes
    /// after the cursor.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which holds the change feed.
    ///   - arguments: The cursor to resume after.
    /// - Returns: The stream of the entries. It ends with `RESYNC_REQUIRED`
    ///   when the log cannot resume after the cursor.
    func changes(
        context: SessionsGraphContext, arguments: SessionsGraphChangesArguments
    ) async -> KeyedChangeLog<SessionsGraphChangeEvent, ULID>.Changes {
        await context.changes.log.changes(after: arguments.after, for: .trusted)
    }
}

// MARK: - The schema

extension SessionsGraphAPI {
    /// The `SessionChange` type.
    ///
    /// - Returns: The type.
    static func changeType() -> SchemaType {
        Type(IDChange.self, as: "SessionChange") {
            Field("cursor", at: \.cursor).description("The cursor that resumes the subscription after this change.")
            Field("at", at: \.at).description("The time of the change.")
            Field("added", at: \.added).description("The session that started: new, restored or forked.")
            Field("changed", at: \.changed)
                .description(
                    "The session whose facts, state or inbox changed, or that went to the Trash or out of it.")
            Field("removed", at: \.removed)
                .description("The session that emptyTrash deleted: it left the server.")
        }
        .description("One change of one session.")
    }

    /// The `Query.cursor` field.
    ///
    /// - Returns: The field.
    static func cursorField() -> SchemaField {
        Field("cursor", at: SessionsGraphResolver.cursor)
            .description(GraphQLChangeFeedText.cursor)
    }

    /// The `Subscription.changes` field.
    ///
    /// - Returns: The field.
    static func changesField() -> SchemaField {
        SubscriptionField(
            "changes",
            at: { (entry: KeyedChangeLogEntry<SessionsGraphChangeEvent, ULID>) in
                { (_: SessionsGraphContext, _: SessionsGraphChangesArguments) async throws -> IDChange in
                    IDChange(entry)
                }
            },
            atSub: SessionsGraphResolver.changes
        ) {
            Argument("after", at: \.after)
                .description(
                    "The cursor to resume after, from the cursor query or a change. None: the changes from now.")
        }
        .description(
            "The changes of the sessions, after a cursor. You can get a change that your state "
                + "already has: read the session of each change again. After a long time you get only the newest "
                + "change of each session. RESYNC_REQUIRED ends it when the endpoint cannot resume after the cursor, "
                + "for example a cursor of an earlier run: forget your cursor and your state. "
                + "\(GraphQLChangeFeedText.order)")
    }
}
