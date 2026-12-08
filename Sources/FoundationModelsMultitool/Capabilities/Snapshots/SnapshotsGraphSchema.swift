// The GraphQL schema of the `snapshots` endpoint (MT-13): the object type,
// the arguments, the context, the resolver and the Graphiti API over one
// `SnapshotStore`.
//
// The resolver maps a session ID to its session key with the resolver that
// the host gives. The queries read the timeline of the key from disk with no
// owner, so they also read a closed key. The rollback passes the session ID as
// the owner, the same two values that `SnapshotsContext` reads from
// `HookSession.current` for the verbs.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import Graphiti
import GraphQL

// MARK: - Object type

/// The `Checkpoint` object: one checkpoint of the timeline of a session.
struct SnapshotsGraphCheckpoint: Codable, Sendable {
    /// The separator between the session ID and the index in ``id``.
    static let idSeparator = ":"

    /// The id of the checkpoint: `<sessionId>:<index>` (EXTRAS-9 rule 6).
    let id: ToolkitID

    /// The position of the checkpoint, from 1 for the oldest checkpoint.
    let index: Int

    /// The event that took the snapshot, as text.
    let trigger: String

    /// The tool call that took the snapshot, or `nil` for each trigger that
    /// is not a tool call.
    let toolCallId: String?

    /// The files that the checkpoint changed, relative to the work tree.
    let files: [String]

    /// The time of the snapshot.
    let at: DateTime

    /// The session that made the checkpoint: ``sessionId`` itself, or another
    /// session of the same working directory, whose sessions share one key.
    /// `nil` when the viewer cannot see that other session.
    let owner: ToolkitID?

    /// The session whose timeline holds the checkpoint. Not a field: the
    /// `changes` resolver codes its errors for this session.
    let sessionId: String

    /// The session key of ``sessionId``. Not a field: the `changes` resolver
    /// reads the diffs of this key.
    let sessionKey: String

    /// Makes the object of a checkpoint of the store.
    ///
    /// - Parameters:
    ///   - checkpoint: The checkpoint of the store.
    ///   - sessionId: The session whose timeline holds the checkpoint.
    ///   - sessionKey: The session key of `sessionId`.
    ///   - owner: The host session of the owner of `checkpoint`, or `nil` when
    ///     the viewer cannot see it.
    init(_ checkpoint: Checkpoint, sessionId: String, sessionKey: String, owner: ToolkitID?) {
        self.sessionId = sessionId
        self.sessionKey = sessionKey
        id = Self.id(sessionId: sessionId, index: checkpoint.index)
        index = checkpoint.index
        trigger = SnapshotCheckpoint.text(of: checkpoint.trigger)
        toolCallId = Self.toolCallId(of: checkpoint.trigger)
        files = checkpoint.files
        at = DateTime(checkpoint.date)
        self.owner = owner
    }

    /// The id of a checkpoint: `<sessionId>:<index>`.
    ///
    /// - Parameters:
    ///   - sessionId: The session whose timeline holds the checkpoint.
    ///   - index: The index of the checkpoint.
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

/// The arguments of `Query.checkpoints`.
struct SnapshotsGraphCheckpointsArguments: Codable, Sendable {
    /// The session whose timeline the query reads.
    let sessionId: ToolkitID
}

/// The arguments of `Query.checkpoint`.
struct SnapshotsGraphCheckpointArguments: Codable, Sendable {
    /// The session whose timeline the query reads.
    let sessionId: ToolkitID

    /// The index of the checkpoint.
    let index: Int
}

/// The `RollbackTimelineInput` input object of `Mutation.rollbackTimeline`.
struct SnapshotsGraphRollbackInput: Codable, Sendable {
    /// The session whose work tree the mutation rolls back.
    let sessionId: ToolkitID

    /// The index of the checkpoint to restore. 0 is the baseline.
    let index: Int
}

/// The arguments of `Mutation.rollbackTimeline`.
struct SnapshotsGraphRollbackArguments: Codable, Sendable {
    /// The input object of the mutation.
    let input: SnapshotsGraphRollbackInput
}

// MARK: - Resolver and context

/// The context of one call of the `snapshots` endpoint.
struct SnapshotsGraphContext: GraphQLRunContext, GraphQLViewerScoping {
    /// The warnings of the call.
    let warnings = ResponseWarnings()

    /// The sessions whose id the client of the call or the subscription can
    /// know: the rule of the `sessions` endpoint. Only each `owner` reads it. It
    /// does not decide which timeline the client can read: see
    /// ``canReadTimeline(of:)``.
    let sessions: SessionsVisibility

    /// The client with the sessions that it has now, or `nil` for the agent.
    var viewer: GraphQLViewer? {
        sessions.viewer
    }

    /// The change feed of the store, for the `cursor` query and the
    /// `changes` subscription. A subscription holds it through its context.
    let changes: SnapshotsGraphChangeFeed

    /// Reads the diff of one file of one checkpoint, for `Checkpoint.changes`.
    let diff: SnapshotsGraphDiffProvider

    /// The session of the call, or `nil` for none: `Query.snapshots` with no
    /// `sessionId` reads its timeline.
    let callSession: String?

    /// Tells if the client of the call can read the timeline of a session
    /// (EXTRAS-9 rule 4): the agent and a device of the user read each one, and
    /// an external client reads only those of the sessions that it owns or that
    /// its connection started. The queries, `Checkpoint.changes` and the
    /// `changes` subscription read this rule.
    ///
    /// This is not the rule of ``sessions``. A session that a visible session
    /// started can be in a different folder, and the timeline of that folder
    /// also has the files and the diffs of hidden sessions.
    ///
    /// - Parameter sessionId: The session ID.
    /// - Returns: `true` when the client can read the timeline.
    func canReadTimeline(of sessionId: String) -> Bool {
        admits { $0.isOwnerOrStarter(of: sessionId) }
    }

    /// Tells if the client of the call can change the timeline of a session
    /// (a rollback or a take): the agent and a device of the user change each
    /// timeline, and an external client only the timelines of the sessions
    /// that it owns now. A session that its connection started and another
    /// client took over stays visible, but the change is not its own to make.
    ///
    /// - Parameter sessionId: The session ID.
    /// - Returns: `true` when the client can change the timeline.
    func canChangeTimeline(of sessionId: String) -> Bool {
        admits { $0.owns(sessionId) }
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

    /// The `owner` of a checkpoint: its owner in the store, mapped to the host
    /// session. The sessions of one working directory share their checkpoints,
    /// so a visible session can have a checkpoint of a hidden one.
    ///
    /// - Parameters:
    ///   - storeOwner: The owner of the checkpoint in the store.
    ///   - context: The context of the call, which gives the viewer.
    /// - Returns: The host session, or `nil` when the viewer cannot see it.
    private func visibleOwner(_ storeOwner: String, context: SnapshotsGraphContext) async -> ToolkitID? {
        let owner = await hostSession(storeOwner) ?? storeOwner
        return await context.sessions.sees(sessionText: owner) ? ToolkitID(owner) : nil
    }

    /// Resolves `Query.checkpoints`.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the viewer.
    ///   - arguments: The session ID.
    /// - Returns: The checkpoints, oldest first, of an open or a closed
    ///   session key. No checkpoint for a session that the viewer cannot see,
    ///   that the host does not know, or whose session key has no timeline.
    /// - Throws: A ``SnapshotsGraphError`` for each other store error.
    func checkpoints(
        context: SnapshotsGraphContext, arguments: SnapshotsGraphCheckpointsArguments
    ) async throws -> [SnapshotsGraphCheckpoint] {
        try await timeline(of: arguments.sessionId.text, context: context) ?? []
    }

    /// Resolves `Query.checkpoint`.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the viewer.
    ///   - arguments: The session ID and the index.
    /// - Returns: The checkpoint, or `nil` when the timeline has no checkpoint
    ///   with the index, or when ``checkpoints(context:arguments:)`` gives no
    ///   checkpoint.
    /// - Throws: A ``SnapshotsGraphError`` for each other store error.
    func checkpoint(
        context: SnapshotsGraphContext, arguments: SnapshotsGraphCheckpointArguments
    ) async throws -> SnapshotsGraphCheckpoint? {
        try await checkpoint(arguments.index, of: arguments.sessionId.text, context: context)
    }

    /// Resolves `Mutation.rollbackTimeline` (D95): the work tree becomes the
    /// tree after the checkpoint, and the rollback is a new checkpoint at the
    /// end of the timeline.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the viewer.
    ///   - arguments: The session ID and the index of the checkpoint.
    /// - Returns: The new rollback checkpoint, or `nil` when the work tree
    ///   already equals the checkpoint: then the store adds no checkpoint.
    /// - Throws: `NOT_FOUND` of the toolkit for a session that the viewer
    ///   cannot roll back, that the host does not know, or that has its
    ///   session key not open; a ``SnapshotsGraphError`` for each other store
    ///   error.
    func rollbackTimeline(
        context: SnapshotsGraphContext, arguments: SnapshotsGraphRollbackArguments
    ) async throws -> SnapshotsGraphCheckpoint? {
        try await rollback(arguments.input.sessionId.text, to: arguments.input.index, context: context)
    }

    /// Rolls the work tree of a session back to a checkpoint: the work of
    /// `rollbackTimeline` and of `rollbackSnapshot`.
    ///
    /// - Parameters:
    ///   - sessionId: The session.
    ///   - index: The index of the checkpoint to restore. 0 is the baseline.
    ///   - context: The context of the call, which gives the viewer.
    /// - Returns: The new rollback checkpoint, or `nil` when the work tree
    ///   already equals the checkpoint.
    /// - Throws: The errors of ``changeTimeline(of:context:change:)``.
    func rollback(
        _ sessionId: String, to index: Int, context: SnapshotsGraphContext
    ) async throws -> SnapshotsGraphCheckpoint? {
        try await changeTimeline(of: sessionId, context: context) { key, owner in
            try await store.rollback(sessionKey: key, owner: owner, to: index)
        }
    }

    /// Makes one change of the timeline of a session: a rollback or a take.
    ///
    /// - Parameters:
    ///   - sessionId: The session.
    ///   - context: The context of the call, which gives the viewer.
    ///   - change: The change, over the session key and the owner of the
    ///     store. It gives the new checkpoint, or `nil` when the store adds
    ///     none.
    /// - Returns: The new checkpoint, or `nil` when the store adds none.
    /// - Throws: `NOT_FOUND` of the toolkit for a session that the viewer
    ///   cannot change, that the host does not know, or that has its session
    ///   key not open; a ``SnapshotsGraphError`` for each other store error.
    func changeTimeline(
        of sessionId: String, context: SnapshotsGraphContext,
        change: (_ sessionKey: String, _ owner: String) async throws -> Checkpoint?
    ) async throws -> SnapshotsGraphCheckpoint? {
        guard context.canChangeTimeline(of: sessionId), let key = await sessionKey(sessionId) else {
            throw GraphQLToolkitError.notFound(kind: Self.sessionKind, id: sessionId)
        }
        // The host session acts as its live owner of the store: after a switch
        // of the model, the Router session that replaced the first one.
        let owner = await storeOwner(sessionId) ?? sessionId
        do {
            guard let checkpoint = try await change(key, owner) else {
                return nil
            }
            return SnapshotsGraphCheckpoint(
                checkpoint, sessionId: sessionId, sessionKey: key,
                owner: await visibleOwner(checkpoint.owner, context: context))
        } catch {
            throw SnapshotsGraphError.codedFailure(error, sessionId: sessionId)
        }
    }

    /// One checkpoint of a session.
    ///
    /// - Parameters:
    ///   - index: The index of the checkpoint.
    ///   - sessionId: The session.
    ///   - context: The context of the call, which gives the viewer.
    /// - Returns: The checkpoint, or `nil` when the timeline has no checkpoint
    ///   with the index, or when ``timeline(of:context:)`` gives none.
    /// - Throws: A ``SnapshotsGraphError`` for each other store error.
    func checkpoint(
        _ index: Int, of sessionId: String, context: SnapshotsGraphContext
    ) async throws -> SnapshotsGraphCheckpoint? {
        try await timeline(of: sessionId, context: context)?.first { $0.index == index }
    }

    /// Reads the timeline of a session from disk. The read needs no owner, so
    /// it reads the timeline of an open key and of a closed key (for example
    /// the key of a released session) alike.
    ///
    /// - Parameters:
    ///   - sessionId: The session ID.
    ///   - context: The context of the call, which gives the viewer.
    /// - Returns: The checkpoints, oldest first, or `nil` for a session that
    ///   the viewer cannot see, that the host does not know, or whose session
    ///   key has no timeline.
    /// - Throws: A ``SnapshotsGraphError`` for each other store error.
    func timeline(of sessionId: String, context: SnapshotsGraphContext) async throws
        -> [SnapshotsGraphCheckpoint]?
    {
        guard context.canReadTimeline(of: sessionId), let key = await sessionKey(sessionId) else {
            return nil
        }
        do {
            let checkpoints = try await store.timelineCheckpoints(sessionKey: key)
            // A timeline has many checkpoints of few owners.
            var owners: [String: ToolkitID] = [:]
            for owner in Set(checkpoints.map(\.owner)) {
                owners[owner] = await visibleOwner(owner, context: context)
            }
            return checkpoints.map { checkpoint in
                SnapshotsGraphCheckpoint(
                    checkpoint, sessionId: sessionId, sessionKey: key, owner: owners[checkpoint.owner])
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

    /// The text of the description of the `sessionId` argument of a query.
    private static let sessionIdDescription =
        "The id of the session. An external client names only a session that it owns or that its connection "
        + "started."

    /// The text of the description of the `sessionId` of a rollback.
    private static let rollbackSessionIdDescription =
        "The id of the session. An external client rolls back only a session that it owns."

    /// The root resolver.
    let resolver: SnapshotsGraphResolver

    /// The schema.
    let schema: Schema<SnapshotsGraphResolver, SnapshotsGraphContext>

    /// Builds the schema of the endpoint. The `cursor` query, the `changes`
    /// subscription and its type are in `SnapshotsGraphChanges.swift`, and
    /// the `SnapshotFileChange` type of `Checkpoint.changes` is in
    /// `SnapshotsGraphFileChanges.swift`.
    ///
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema() throws -> Schema<SnapshotsGraphResolver, SnapshotsGraphContext> {
        try SchemaBuilder(SnapshotsGraphResolver.self, SnapshotsGraphContext.self)
            .addToolkitScalars()
            .addToolkitIDScalar()
            .add {
                Type(SnapshotsGraphCheckpoint.self, as: "Checkpoint") {
                    Field("id", at: \.id)
                        .description(
                            "The opaque id of the checkpoint, for snapshot(id:) and rollbackSnapshot. Read the "
                                + "session and the index from sessionId and index.")
                    Field("sessionId", at: \.session).description("The session whose timeline holds the checkpoint.")
                    Field("index", at: \.index)
                        .description("The position of the checkpoint, from 1 for the oldest checkpoint.")
                    Field("trigger", at: \.trigger)
                        .description(
                            "What took the snapshot: 'tool <name> (call <id>)', 'label <text>', 'manual', "
                                + "'rollback to <index>', 'pending', or 'changed while closed'.")
                    Field("toolCallId", at: \.toolCallId)
                        .description("The tool call that took the snapshot, or null when no tool call took it.")
                    Field("files", at: \.files).description("The files that the checkpoint changed.")
                    Field("at", at: \.at).description("The time of the snapshot.")
                    Field("owner", at: \.owner)
                        .description(
                            "The session that made the checkpoint: this session, or another session of the same "
                                + "working directory, which shares its checkpoints. Null when you cannot see that "
                                + "session.")
                    Field("changes", at: SnapshotsGraphCheckpoint.changes)
                        .description(
                            "Each file that the checkpoint changed, with its unified diff. Select it only when you "
                                + "need the diffs: each one is read from disk.")
                }
                .description("One checkpoint: a recorded change of the work tree of a session.")
                fileChangeType()
                Input(SnapshotsGraphRollbackInput.self, as: "RollbackTimelineInput") {
                    InputField("sessionId", at: \.sessionId).description(Self.rollbackSessionIdDescription)
                    InputField("index", at: \.index)
                        .description("The index of the checkpoint to restore. 0 is the baseline.")
                }
                .description("The checkpoint to roll the work tree of a session back to.")
                changeType()
                pageType()
                takeInput()
                rollbackSnapshotInput()
            }
            .addQuery {
                Field("checkpoints", at: SnapshotsGraphResolver.checkpoints) {
                    Argument("sessionId", at: \.sessionId).description(Self.sessionIdDescription)
                }
                .description("The checkpoints of a session, oldest first. An unknown session gives none.")
                Field("checkpoint", at: SnapshotsGraphResolver.checkpoint) {
                    Argument("sessionId", at: \.sessionId).description(Self.sessionIdDescription)
                    Argument("index", at: \.index).description("The index of the checkpoint, from 1.")
                }
                .description("One checkpoint of a session, or null when the session has no such checkpoint.")
                listField()
                showField()
                cursorField()
            }
            .addMutation {
                Field("rollbackTimeline", at: SnapshotsGraphResolver.rollbackTimeline) {
                    Argument("input", at: \.input).description("The session and the checkpoint to restore.")
                }
                .description(
                    "Makes the work tree of a session equal to the tree after a checkpoint. The rollback is a new "
                        + "checkpoint at the end of the timeline, which this gives, and the later checkpoints stay. "
                        + "Null when the work tree already equals that checkpoint. An unknown session gives "
                        + "NOT_FOUND.")
                takeField()
                rollbackSnapshotField()
            }
            .addSubscription {
                changesField()
            }
            .build()
    }
}
