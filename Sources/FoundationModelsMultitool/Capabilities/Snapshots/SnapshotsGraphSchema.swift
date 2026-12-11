// The GraphQL schema of the `snapshots` endpoint (MT-13): the object type,
// the arguments, the context, the resolver and the Graphiti API over one
// `SnapshotStore`.
//
// The resolver maps a session ID to its session key with the resolver that
// the host gives. The queries read the timeline of the key from disk with no
// owner, so they also read a closed key. The rollback passes the session ID as
// the owner, the same two values that `SnapshotsContext` reads from
// `HookSession.current` for the verbs.
//
// Before each read of a session, the resolver runs the owner check of the
// store (`SnapshotStore.checkpoints(sessionKey:owner:)`). After a failed open of the session (for example a working-directory
// mismatch) or a timeline conflict of its key, the check gives
// `SNAPSHOTS_NOT_AVAILABLE` with its cause, and the read does not run: the
// timeline of the key on disk can be the timeline of another work tree or of
// another writer (card ^bybmrt0). The check and the read are two calls of the
// store, so the check runs again after the read of a timeline or of a diff,
// and at each change of a subscription: a state that changed in between gives
// the same refusal, and not what the read gave.
//
// The same check runs on the CALLER of a call, for each session that the call
// names: a caller that the store does not trust acts on nothing (card
// ^rvcqyr5). The caller is the session of the call, the session of the tool
// context and the session of the hooks. A call with none of them has no caller
// to check. A person (a viewer with the trust `.userDevice`) is not a caller,
// so their call is refused only for a session that a field reads or changes
// (card ^8h11hhm). This rests on the trust `.userDevice`, which is an open
// question of the user: a stdio connection with no header gets it.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import Graphiti
import GraphQL

// MARK: - Object type

/// The kind of a snapshot: the baseline of a timeline, or a checkpoint.
enum SnapshotsGraphKind: String, Codable, CaseIterable, Sendable {
    /// The baseline: the state of the work tree when the session opened, the
    /// index 0. The store records it when it makes the timeline.
    case baseline = "BASELINE"

    /// A checkpoint: a recorded change of the work tree, from the index 1.
    case checkpoint = "CHECKPOINT"

    /// The value of the kind for the key `kind` of the list filter: the raw
    /// value in lower case, for example `baseline`.
    var filterValue: String {
        rawValue.lowercased()
    }
}

/// The `Snapshot` object: one snapshot of the timeline of a session.
struct SnapshotsGraphSnapshot: Codable, Sendable {
    /// The separator between the session ID and the index in ``id``.
    static let idSeparator = ":"

    /// The index of the baseline of each timeline.
    static let baselineIndex = 0

    /// The id of the snapshot: `<sessionId>:<index>` (EXTRAS-9 rule 6).
    let id: ToolkitID

    /// The position of the snapshot: 0 for the baseline, and from 1 for the
    /// oldest change.
    let index: Int

    /// The kind of the snapshot.
    let kind: SnapshotsGraphKind

    /// The event that took the snapshot, as text, or `nil` for the baseline:
    /// the store records no trigger for it.
    let trigger: String?

    /// The tool call that took the snapshot, or `nil` for each trigger that
    /// is not a tool call, and for the baseline.
    let toolCallId: String?

    /// The files that the snapshot changed, relative to the work tree, or
    /// `nil` for the baseline: it is no change.
    let files: [String]?

    /// The time of the snapshot, or `nil` for the baseline: the store gives
    /// no time for it.
    let at: DateTime?

    /// The session that made the snapshot: ``sessionId`` itself, or another
    /// session of the same working directory, whose sessions share one key.
    /// `nil` for the baseline: the store records no owner for it.
    let owner: ToolkitID?

    /// The session whose timeline holds the snapshot. Not a field: the
    /// `changes` resolver codes its errors for this session.
    let sessionId: String

    /// The session key of ``sessionId``. Not a field: the `changes` resolver
    /// reads the diffs of this key.
    let sessionKey: String

    /// Makes the object of a snapshot of the store.
    ///
    /// - Parameters:
    ///   - checkpoint: The snapshot of the store.
    ///   - sessionId: The session whose timeline holds the snapshot.
    ///   - sessionKey: The session key of `sessionId`.
    ///   - owner: The host session of the owner of `checkpoint`.
    init(_ checkpoint: Checkpoint, sessionId: String, sessionKey: String, owner: ToolkitID) {
        self.sessionId = sessionId
        self.sessionKey = sessionKey
        id = Self.id(sessionId: sessionId, index: checkpoint.index)
        index = checkpoint.index
        kind = .checkpoint
        trigger = SnapshotRecord.text(of: checkpoint.trigger)
        toolCallId = Self.toolCallId(of: checkpoint.trigger)
        files = checkpoint.files
        at = DateTime(checkpoint.date)
        self.owner = owner
    }

    /// Makes the object of the baseline of a timeline. The store records no
    /// trigger, no files, no time and no owner for the baseline, so these
    /// fields are `nil`.
    ///
    /// - Parameters:
    ///   - sessionId: The session whose timeline holds the baseline.
    ///   - sessionKey: The session key of `sessionId`.
    init(baselineOf sessionId: String, sessionKey: String) {
        self.sessionId = sessionId
        self.sessionKey = sessionKey
        id = Self.id(sessionId: sessionId, index: Self.baselineIndex)
        index = Self.baselineIndex
        kind = .baseline
        trigger = nil
        toolCallId = nil
        files = nil
        at = nil
        owner = nil
    }

    /// The id of a snapshot: `<sessionId>:<index>`.
    ///
    /// - Parameters:
    ///   - sessionId: The session whose timeline holds the snapshot.
    ///   - index: The index of the snapshot.
    /// - Returns: The id.
    static func id(sessionId: String, index: Int) -> ToolkitID {
        ToolkitID([sessionId, String(index)].joined(separator: idSeparator))
    }

    /// The tool call of a trigger.
    ///
    /// - Parameter trigger: The event that took the snapshot.
    /// - Returns: The tool call ID of a tool trigger, or `nil`.
    private static func toolCallId(of trigger: SnapshotTrigger) -> String? {
        switch trigger {
        case .toolUse(let toolCallID, _):
            toolCallID
        case .manual, .pending, .rollback, .changedWhileClosed:
            nil
        }
    }
}

// MARK: - Arguments

// MARK: - Resolver and context

/// The context of one call of the `snapshots` endpoint.
struct SnapshotsGraphContext: GraphQLRunContext {
    /// The warnings of the call.
    let warnings = ResponseWarnings()

    /// The change feed of the store, for the `cursor` query and the
    /// `changes` subscription. A subscription holds it through its context.
    let changes: SnapshotsGraphChangeFeed

    /// Reads the diff of one file of one snapshot, for `Snapshot.changes`.
    let diff: SnapshotsGraphDiffProvider

    /// The session of the call, or `nil` for none: `Query.snapshots` with no
    /// `sessionId` reads its timeline.
    let callSession: String?

    /// Each session of the call: ``callSession``, the session of the tool
    /// context and the session of the hooks. Empty for a call with no session.
    /// They make the call, unless a person does (``isOfAPerson``).
    let callers: Set<String>

    /// True when a person makes the call (`isPerson` of the viewer). The
    /// sessions of such a call are not its callers: a person is refused only
    /// for a session whose snapshots a field reads or changes. This rests on
    /// the trust `.userDevice`, which is an open question of the user: a stdio
    /// connection with no header gets it.
    let isOfAPerson: Bool

    /// The session of the hooks of the call, or `nil` for none. Its own key
    /// and id are the values that the verbs of the capability give the store,
    /// so the check reads them also when the host maps its id to another key,
    /// or to none.
    let hookSession: HookSession?

    /// The resolver of the endpoint, whose owner check a field of a type
    /// runs: such a field has no resolver of its own.
    let resolver: SnapshotsGraphResolver

    /// Refuses a call whose caller has snapshots that are not available. Each
    /// field runs it, whatever session the field names. A call of a person
    /// (``isOfAPerson``) has no caller, so it is not refused here.
    ///
    /// - Throws: `SNAPSHOTS_NOT_AVAILABLE` with its cause, or the coded error
    ///   of each other error of the check.
    func requireCaller() async throws {
        guard !isOfAPerson else {
            return
        }
        if let hookSession {
            try await resolver.requireAvailable(
                owner: hookSession.sessionID, key: hookSession.sessionKey, sessionId: hookSession.sessionID)
        }
        for caller in callers {
            try await resolver.requireAvailableCaller(caller)
        }
    }

    /// Runs a read for the caller, with the check of the caller before and
    /// after it (``requireCaller()``): a caller that is not available after
    /// the read does not get what the read gave.
    ///
    /// - Parameter read: The read.
    /// - Returns: What the read gives.
    /// - Throws: The errors of ``requireCaller()`` and of the read.
    func readingForCaller<Value>(_ read: () async throws -> Value) async throws -> Value {
        try await requireCaller()
        let value = try await read()
        try await requireCaller()
        return value
    }
}

/// The root resolver of the `snapshots` endpoint over the store.
struct SnapshotsGraphResolver: Sendable {
    /// The kind of the id of a `NOT_FOUND` error: the session ID.
    static let sessionKind = "session"

    /// The store that the capability and `SnapshotHook` share.
    let store: SnapshotStore

    /// Gives the session key of a session ID, or `nil` for a session that the
    /// host does not know.
    let sessionKey: @Sendable (String) async -> String?

    /// Gives the host session of an owner of the store, or `nil` to keep the
    /// owner.
    let hostSession: @Sendable (String) async -> String?

    /// Gives the live owner of the store of a host session, or `nil` to use
    /// the host session as the owner.
    let storeOwner: @Sendable (String) async -> String?

    /// The `owner` of a snapshot: its owner in the store, mapped to the host
    /// session. The sessions of one working directory share their snapshots,
    /// so a session can have a snapshot of another session.
    ///
    /// - Parameter storeOwner: The owner of the snapshot in the store.
    /// - Returns: The host session.
    private func hostOwner(of storeOwner: String) async -> ToolkitID {
        ToolkitID(await hostSession(storeOwner) ?? storeOwner)
    }

    /// Rolls the work tree of a session back to a snapshot (D95): the work
    /// of `rollbackSnapshot`. The work tree becomes the tree after the
    /// snapshot, and the rollback is a new snapshot at the end of the
    /// timeline.
    ///
    /// - Parameters:
    ///   - sessionId: The session.
    ///   - index: The index of the snapshot to restore. 0 is the baseline.
    ///   - context: The context of the call, which gives the callers.
    /// - Returns: The new rollback snapshot, or `nil` when the work tree
    ///   already equals the snapshot: then the store adds no snapshot.
    /// - Throws: The errors of ``changeTimeline(of:for:change:)``.
    func rollback(
        _ sessionId: String, to index: Int, for context: SnapshotsGraphContext
    ) async throws -> SnapshotsGraphSnapshot? {
        try await changeTimeline(of: sessionId, for: context) { key, owner in
            try await store.rollback(sessionKey: key, owner: owner, to: index)
        }
    }

    /// Makes one change of the timeline of a session: a rollback or a take.
    /// The named session gets the check of a read before the change
    /// (``requireAvailable(_:)``): the store checks only the owner of the
    /// change, so it does not see a Router session whose host session is not
    /// available.
    ///
    /// - Parameters:
    ///   - sessionId: The session.
    ///   - context: The context of the call, which gives the callers. They
    ///     are checked again just before the change: their state can change
    ///     while the call asks the host and the read checks.
    ///   - change: The change, over the session key and the owner of the
    ///     store. It gives the new snapshot, or `nil` when the store adds
    ///     none.
    /// - Returns: The new snapshot, or `nil` when the store adds none.
    /// - Throws: `SNAPSHOTS_NOT_AVAILABLE` for such a caller, or for a
    ///   session whose snapshots are not available; `NOT_FOUND` of the toolkit
    ///   for a session that the host does not know, or that has its session
    ///   key not open; a ``SnapshotsGraphError`` for each other store error.
    func changeTimeline(
        of sessionId: String, for context: SnapshotsGraphContext,
        change: (_ sessionKey: String, _ owner: String) async throws -> Checkpoint?
    ) async throws -> SnapshotsGraphSnapshot? {
        guard let key = await sessionKey(sessionId) else {
            throw GraphQLToolkitError.notFound(kind: Self.sessionKind, id: sessionId)
        }
        let owner = await liveOwner(of: sessionId)
        // Before the change, so that a denied change does not occur.
        try await store.requireReadsOfTimeline(sessionKey: key)
        try await requireAvailable(sessionId)
        // The last check: the state of a caller can change during each check before it.
        try await context.requireCaller()
        do {
            guard let checkpoint = try await change(key, owner) else {
                return nil
            }
            return SnapshotsGraphSnapshot(
                checkpoint, sessionId: sessionId, sessionKey: key, owner: await hostOwner(of: checkpoint.owner))
        } catch {
            throw SnapshotsGraphError.codedFailure(error, sessionId: sessionId)
        }
    }

    /// The owner of the store that a session acts as: its live owner, after a
    /// switch of the model the Router session that replaced the first one, or
    /// else the session itself.
    ///
    /// - Parameter sessionId: The session.
    /// - Returns: The owner.
    private func liveOwner(of sessionId: String) async -> String {
        await storeOwner(sessionId) ?? sessionId
    }

    /// Refuses a session whose snapshots are not available, before a read of
    /// its timeline.
    ///
    /// The check is the owner check of the store,
    /// ``SnapshotStore/checkpoints(sessionKey:owner:)`` for the live owner of
    /// the session. It does not read the disk. When the owner does
    /// not have the key open (``SnapshotError/unavailable``, for example a
    /// released session), the read of the closed key continues. Each other
    /// error stops the read: ``SnapshotError/notAvailable(cause:)`` after a
    /// failed open of the owner or a timeline conflict of the key, and each
    /// error that the check cannot read.
    ///
    /// - Parameters:
    ///   - sessionId: The session.
    ///   - key: The session key of the session.
    /// - Throws: `SNAPSHOTS_NOT_AVAILABLE` with its cause, or the coded error
    ///   of each other error of the check.
    func requireAvailable(_ sessionId: String, key: String) async throws {
        try await requireAvailable(owner: await liveOwner(of: sessionId), key: key, sessionId: sessionId)
    }

    /// The owner check of the store for one owner and one key:
    /// ``requireAvailable(_:key:)`` runs it for the live owner of a session.
    ///
    /// - Parameters:
    ///   - owner: The owner of the store.
    ///   - key: The session key.
    ///   - sessionId: The session of the coded error.
    /// - Throws: The errors of ``requireAvailable(_:key:)``.
    func requireAvailable(owner: String, key: String, sessionId: String) async throws {
        do {
            _ = try await store.checkpoints(sessionKey: key, owner: owner)
        } catch SnapshotError.unavailable {
            return
        } catch {
            throw SnapshotsGraphError.codedFailure(error, sessionId: sessionId)
        }
    }

    /// Refuses a session whose snapshots are not available
    /// (``requireAvailable(_:key:)``), by its id alone.
    ///
    /// The session of a call can be an owner of the store, for example the
    /// Router session that a switch of the model put under a host session, so
    /// the check maps it to its host session first. A session that the host
    /// does not know has no key, and the check has nothing to refuse.
    ///
    /// - Parameter sessionId: The session: a host session, or an owner of the
    ///   store.
    /// - Throws: The errors of ``requireAvailable(_:key:)``.
    func requireAvailable(_ sessionId: String) async throws {
        let session = await hostSession(sessionId) ?? sessionId
        guard let key = await sessionKey(session) else {
            return
        }
        try await requireAvailable(session, key: key)
    }

    /// Refuses a caller whose snapshots are not available.
    ///
    /// The check reads the caller itself as the owner, under each key that it
    /// can have: its own key and the key of its host session. Then it reads
    /// the live owner of the host session (``requireAvailable(_:)``). A caller
    /// can be a Router session that a switch of the model replaced: the host
    /// then gives it another live owner, and its own failed open counts too.
    ///
    /// - Parameter caller: The session that makes the call.
    /// - Throws: The errors of ``requireAvailable(_:key:)``.
    func requireAvailableCaller(_ caller: String) async throws {
        let host = await hostSession(caller) ?? caller
        for session in Set([caller, host]) {
            if let key = await sessionKey(session) {
                try await requireAvailable(owner: caller, key: key, sessionId: caller)
            }
        }
        try await requireAvailable(caller)
    }

    /// Reads the timeline of a session from disk with its baseline first.
    /// Each timeline of the store starts with its baseline: the store records
    /// it when it makes the timeline. A session ID that is an owner of the
    /// store, for example a Router session that a later switch of the model
    /// replaced, also gets the check of its host session
    /// (``requireAvailable(_:)``), with or without a key of its own.
    ///
    /// - Parameter sessionId: The session ID.
    /// - Returns: The baseline and then the snapshots after it, oldest first,
    ///   or `nil` for a session that the host does not know, or whose session
    ///   key has no timeline.
    /// - Throws: The errors of ``timeline(of:sessionKey:)``.
    func timelineWithBaseline(of sessionId: String) async throws -> [SnapshotsGraphSnapshot]? {
        guard let key = await sessionKey(sessionId) else {
            try await requireAvailable(sessionId)
            return nil
        }
        guard let snapshots = try await timeline(of: sessionId, sessionKey: key) else {
            return nil
        }
        return [SnapshotsGraphSnapshot(baselineOf: sessionId, sessionKey: key)] + snapshots
    }

    /// Reads the timeline of a session key from disk. The read needs no
    /// owner, so it reads the timeline of an open key and of a closed key (for
    /// example the key of a released session) alike. The owner check runs
    /// before and after the read (``requireAvailable(_:key:)``): a session
    /// whose snapshots are not available gets no snapshot.
    ///
    /// - Parameters:
    ///   - sessionId: The session ID.
    ///   - key: The session key of `sessionId`.
    /// - Returns: The snapshots after the baseline, oldest first, or `nil`
    ///   when the session key has no timeline.
    /// - Throws: `SNAPSHOTS_NOT_AVAILABLE` for a session whose snapshots are
    ///   not available, and a ``SnapshotsGraphError`` for each other store
    ///   error.
    private func timeline(of sessionId: String, sessionKey key: String) async throws -> [SnapshotsGraphSnapshot]? {
        try await requireAvailable(sessionId, key: key)
        let snapshots = try await storedTimeline(of: sessionId, key: key)
        // The read takes the key again, so the state can change after the
        // first check.
        try await requireAvailable(sessionId, key: key)
        try await requireAvailable(sessionId)
        return snapshots
    }

    /// Reads the timeline of a session key from disk, with no owner check:
    /// ``timeline(of:sessionKey:)`` runs it.
    ///
    /// - Parameters:
    ///   - sessionId: The session ID.
    ///   - key: The session key of the session.
    /// - Returns: The snapshots after the baseline, oldest first, or `nil` for
    ///   a key that has no timeline.
    /// - Throws: A ``SnapshotsGraphError`` for each other store error.
    private func storedTimeline(of sessionId: String, key: String) async throws -> [SnapshotsGraphSnapshot]? {
        do {
            let checkpoints = try await store.timelineCheckpoints(sessionKey: key)
            // A timeline has many snapshots of few owners.
            var owners: [String: ToolkitID] = [:]
            for storeOwner in Set(checkpoints.map(\.owner)) {
                owners[storeOwner] = await hostOwner(of: storeOwner)
            }
            return checkpoints.map { checkpoint in
                SnapshotsGraphSnapshot(
                    checkpoint, sessionId: sessionId, sessionKey: key,
                    owner: owners[checkpoint.owner, default: ToolkitID(checkpoint.owner)])
            }
        } catch SnapshotError.noTimeline {
            return nil
        } catch {
            throw SnapshotsGraphError.codedFailure(error, sessionId: sessionId)
        }
    }
}

// MARK: - The API

/// The Graphiti engine of the `snapshots` endpoint.
struct SnapshotsGraphAPI: API {
    /// The schema of the endpoint, built once. It does not depend on a store:
    /// the resolver that a call gives holds the store.
    static let builtSchema = Result { try makeSchema() }

    /// The text of the description of the `sessionId` argument of a query,
    /// of a rollback and of a take.
    static let sessionIdDescription = "The id of the session."

    /// The root resolver.
    let resolver: SnapshotsGraphResolver

    /// The schema.
    let schema: Schema<SnapshotsGraphResolver, SnapshotsGraphContext>

    /// Builds the schema of the endpoint. The `cursor` query, the `changes`
    /// subscription and its type are in `SnapshotsGraphChanges.swift`, and
    /// the `SnapshotFileChange` type of `Snapshot.changes` is in
    /// `SnapshotsGraphFileChanges.swift`.
    ///
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema() throws -> Schema<SnapshotsGraphResolver, SnapshotsGraphContext> {
        try SchemaBuilder(SnapshotsGraphResolver.self, SnapshotsGraphContext.self)
            .addToolkitScalars()
            .addToolkitIDScalar()
            .add {
                Type(SnapshotsGraphSnapshot.self, as: "Snapshot") {
                    Field("id", at: \.id)
                        .description(
                            "The opaque id of the snapshot, for snapshot(id:) and rollbackSnapshot. Read the "
                                + "session and the index from sessionId and index.")
                    Field("sessionId", at: \.session).description("The session whose timeline holds the snapshot.")
                    Field("index", at: \.index)
                        .description(
                            "The position of the snapshot: 0 for the baseline, and from 1 for the oldest change.")
                    Field("kind", at: \.kind).description("The kind of the snapshot: the baseline or a checkpoint.")
                    Field("trigger", at: \.trigger)
                        .description(
                            "What took the snapshot: 'tool <name> (call <id>)', 'label <text>', 'manual', "
                                + "'rollback to <index>', 'pending', or 'changed while closed'. Null for the "
                                + "baseline.")
                    Field("toolCallId", at: \.toolCallId)
                        .description("The tool call that took the snapshot, or null when no tool call took it.")
                    Field("files", at: SnapshotsGraphSnapshot.changedFiles)
                        .description("The files that the snapshot changed. Null for the baseline.")
                    Field("at", at: \.at).description("The time of the snapshot. Null for the baseline.")
                    Field("owner", at: \.owner)
                        .description(
                            "The session that made the snapshot: this session, or another session of the same "
                                + "working directory, which shares its snapshots. Null for the baseline.")
                    Field("changes", at: SnapshotsGraphSnapshot.changes)
                        .description(
                            "Each file that the snapshot changed, with its unified diff. Select it only when you "
                                + "need the diffs: each one is read from disk. Null for the baseline.")
                }
                .description(
                    "One snapshot of the work tree of a session: its baseline, the state when the session opened, or "
                        + "a recorded change.")
                kindEnum()
                fileChangeType()
                pageType()
                takeInput()
                rollbackSnapshotInput()
                changeType()
            }
            .addQuery {
                listField()
                showField()
                cursorField()
            }
            .addMutation {
                takeField()
                rollbackSnapshotField()
            }
            .addSubscription {
                changesField()
            }
            .build()
    }

    /// The `SnapshotKind` enum.
    ///
    /// - Returns: The type.
    private static func kindEnum() -> SchemaType {
        Enum(SnapshotsGraphKind.self, as: "SnapshotKind") {
            Value(.baseline).description("The baseline: the state of the work tree when the session opened.")
            Value(.checkpoint).description("A checkpoint: a recorded change of the work tree.")
        }
        .description("The kind of a snapshot.")
    }
}
