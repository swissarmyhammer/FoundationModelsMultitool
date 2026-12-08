// `SnapshotsGraph` — the `snapshots` GraphQL endpoint (MT-13): the
// checkpoints of each session for the clients of the host, over the one
// `SnapshotStore` that the snapshots capability and `SnapshotHook` share.
//
// The schema is in `SnapshotsGraphSchema.swift`, and its change feed and
// `changes` subscription are in `SnapshotsGraphChanges.swift`, and the diffs
// of `Checkpoint.changes` are in `SnapshotsGraphFileChanges.swift`. This file
// holds the endpoint and its coded errors.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL

/// The `snapshots` GraphQL endpoint: the checkpoint queries and the
/// `rollbackTimeline` mutation of each session, over one ``SnapshotStore``,
/// and the standard fields of the group `snapshots` (``catalogGroup``).
///
/// The endpoint has the server scope: one endpoint serves each session, and a
/// call names its session with `sessionId`. The store takes a session key (the
/// key of the session lineage) and an owner (the session ID), so the host
/// gives a resolver that maps a session ID to its session key, and the session
/// ID is the owner.
///
/// - `Query.checkpoints(sessionId:)` gives the checkpoints of a session, oldest
///   first, and `Query.checkpoint(sessionId:index:)` gives one checkpoint, or
///   `null`. The `id` of a checkpoint is `<sessionId>:<index>`, and its
///   `changes` give the unified diff of each file that it changed, read only
///   when a query selects them.
/// - `Mutation.rollbackTimeline(input:)` rolls the work tree of a session back
///   to a checkpoint, and gives the new rollback checkpoint (D95).
/// - `Query.snapshots(sessionId:filter:first:after:)` gives a page of the
///   checkpoints of a session, newest first, and `Query.snapshot(id:)` gives
///   one checkpoint by its id. With no `sessionId`, the page is of the session
///   of the call, and empty when the call has no session.
/// - `Mutation.takeSnapshot(input:)` records the work tree of a session as a
///   new checkpoint, and `Mutation.rollbackSnapshot(input:)` rolls back to the
///   checkpoint of an id. The id of a checkpoint is opaque to a caller.
///
/// Its changes follow EXTRAS-9 rule 9: `Query.cursor` gives the cursor of the
/// newest change, and `Subscription.changes(after:sessionId:)` gives each
/// change after a cursor, one `SnapshotChange` for each new checkpoint of the
/// store: a take, a pending or rollback checkpoint of a rollback, or a change
/// made while the session key was closed. The new checkpoint is `added`, with
/// the id that `checkpoint(sessionId:index:)` gives. A subscription ends with
/// `RESYNC_REQUIRED` when a change after its cursor is lost. The endpoint
/// keeps the newest ``changeLogCapacity`` changes.
///
/// One store has one change log (EXTRAS-9 rule 1): each endpoint over the
/// same store, of each ``SnapshotsCapability`` value, gives the same cursor.
///
/// The queries read the timeline of the session key from disk with no owner,
/// so a session whose key is closed (for example a released session) still
/// gives its checkpoints and their diffs. A session that the resolver does not
/// know, or whose session key has no timeline, gives no checkpoint. A rollback
/// needs the session key open for the session: a released or unknown session
/// gives the `NOT_FOUND` of the toolkit.
///
/// The agent and a device of the user read and roll back each session. An
/// external client has these three rules:
///
/// - It reads the timeline, and gets the changes, of only the sessions that it
///   owns or that its connection started.
/// - It rolls back only the sessions that it owns.
/// - It gets the `owner` of a checkpoint only when it can see that session in
///   the `sessions` endpoint: also a subagent of its session, or a session that
///   its session started. This rule needs the session directory of the host, and
///   it opens no timeline.
///
/// The name rewrite takes `rollback`, `reset` and `rewind` for
/// `rollbackTimeline`, `snapshotChanges` for `changes`, and the general query
/// verbs, for example `listCheckpoints` for `checkpoints`.
public struct SnapshotsGraph: GraphQLEndpoint {
    /// The name of the endpoint.
    public static let endpointName = "snapshots"

    /// The number of the newest changes that the change log of a store
    /// keeps: a subscription resumes after a cursor at most this many changes
    /// old, and a subscriber that falls this many changes behind gets
    /// `RESYNC_REQUIRED`.
    static let changeLogCapacity = 1024

    /// The other names that a call can write for the names of the schema,
    /// from the one alias table of the noun `snapshot` (``SnapshotNames``):
    /// `rollback`, `reset` and `rewind` for the `rollbackTimeline` mutation,
    /// and `snapshotChanges` for the `changes` subscription.
    static let rules = GraphQLNameRules(nouns: [SnapshotNames.snapshot])

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    public let version = "1"

    /// The scope of the endpoint: the server.
    public let scope = GraphQLEndpointScope.server

    /// The root resolver over the store.
    private let resolver: SnapshotsGraphResolver

    /// The change log of the store, which the change stream of the store
    /// feeds; each endpoint over the store shares it.
    private let changes: SnapshotsGraphChangeFeed

    /// Reads the diff of one file of one checkpoint, for `Checkpoint.changes`.
    private let diff: SnapshotsGraphDiffProvider

    /// Gives the sessions of an external client at each event of a
    /// subscription, or `nil`.
    private let accessSource: (any SessionAccessSource)?

    /// The directory of the anchors of the sessions, for the rule of `owner`.
    private let directory: any SessionDirectory

    /// The session of the call: the session that the group `snapshots` gives
    /// to this endpoint (``serving(session:)``), or `nil` for a call with no
    /// session. `Query.snapshots` with no `sessionId` reads its timeline.
    private var callSession: String?

    /// Makes the endpoint over a store.
    ///
    /// Each change of the store goes to every session of its key — the
    /// owners that `SnapshotChange.owners` names — that `sessionKey` knows.
    /// The change log of a store reads the `sessionKey` resolver of the first
    /// endpoint over the store, so a host gives each endpoint over one store
    /// the same resolver.
    ///
    /// The owners of the store are the Router sessions that open a key, and
    /// a host can replace the Router session under one of its own sessions (a
    /// switch of the model). `hostSession` maps an owner to its host session:
    /// a change goes to each distinct host session of the owners of its key,
    /// and each `owner` is a host session. `storeOwner` maps a host session
    /// to its live owner for a rollback. A call names a session by its host
    /// session, and `sessionKey` takes that host session. Like `sessionKey`,
    /// the change log reads the `hostSession` of the first endpoint over the
    /// store.
    ///
    /// - Parameters:
    ///   - store: The store that the host also gives to the snapshots
    ///     capability and to `SnapshotHook`.
    ///   - sessionKey: Gives the session key of a session ID, or `nil` for a
    ///     session that the host does not know. Sessions that share a working
    ///     directory may share one key.
    ///   - hostSession: Gives the host session of an owner of the store, or
    ///     `nil` — the default — to keep the owner.
    ///   - storeOwner: Gives the live owner of the store of a host session,
    ///     or `nil` — the default — to use the host session as the owner.
    ///   - accessSource: Gives the sessions of an external client at each
    ///     event of a subscription, or `nil` — the default — to keep the
    ///     sessions of the start of the subscription.
    ///   - directory: The session directory of the `sessions` endpoint, so that
    ///     an external client gets each `owner` that the `sessions` endpoint
    ///     shows to it, for example a subagent of its session. With `nil` — the
    ///     default — the `owner` is null for a session that the client does not
    ///     own and that its connection did not start. The directory opens no
    ///     timeline: the client reads the same checkpoints with and without it.
    ///     The change log of a store reads the directory of the first endpoint
    ///     over the store.
    public init(
        store: SnapshotStore, sessionKey: @escaping @Sendable (String) async -> String?,
        hostSession: @escaping @Sendable (String) async -> String? = { _ in nil },
        storeOwner: @escaping @Sendable (String) async -> String? = { _ in nil },
        accessSource: (any SessionAccessSource)? = nil, directory: (any SessionDirectory)? = nil
    ) {
        self.init(
            store: store, sessionKey: sessionKey, hostSession: hostSession, storeOwner: storeOwner,
            accessSource: accessSource, directory: directory, changeLogCapacity: Self.changeLogCapacity)
    }

    /// Makes the endpoint over a store, with a change log of a given
    /// capacity when the store has no change log yet.
    ///
    /// - Parameters:
    ///   - store: The store.
    ///   - sessionKey: Gives the session key of a session ID, or `nil`.
    ///   - hostSession: Gives the host session of an owner of the store, or
    ///     `nil` to keep the owner.
    ///   - storeOwner: Gives the live owner of the store of a host session,
    ///     or `nil` to use the host session.
    ///   - accessSource: Gives the sessions of an external client at each
    ///     event of a subscription, or `nil`.
    ///   - directory: The session directory of the `sessions` endpoint, or
    ///     `nil`.
    ///   - changeLogCapacity: The number of the newest changes that a new
    ///     change log of the store keeps.
    ///   - diff: Reads the diff of one file of one checkpoint for
    ///     `Checkpoint.changes`, or `nil` for
    ///     `SnapshotStore.diff(sessionKey:index:path:)` of `store`.
    init(
        store: SnapshotStore, sessionKey: @escaping @Sendable (String) async -> String?,
        hostSession: @escaping @Sendable (String) async -> String? = { _ in nil },
        storeOwner: @escaping @Sendable (String) async -> String? = { _ in nil },
        accessSource: (any SessionAccessSource)? = nil, directory: (any SessionDirectory)? = nil,
        changeLogCapacity: Int, diff: SnapshotsGraphDiffProvider? = nil
    ) {
        resolver = SnapshotsGraphResolver(
            store: store, sessionKey: sessionKey, hostSession: hostSession, storeOwner: storeOwner)
        // An empty directory has no anchor, thus each chain is the session alone.
        let directory = directory ?? InMemorySessionDirectory()
        self.directory = directory
        changes = SnapshotsGraphChangeFeed.feed(
            of: store, sessionKey: sessionKey, hostSession: hostSession,
            sessions: SessionsVisibility(directory: directory, viewer: nil), capacity: changeLogCapacity)
        self.accessSource = accessSource
        self.diff = diff ?? { key, index, path in try await store.diff(sessionKey: key, index: index, path: path) }
    }

    /// The schema of the endpoint in SDL. The schema is built once for each
    /// process; when that build fails, the text is empty and each call throws
    /// the error of the build.
    public var schema: String {
        switch SnapshotsGraphAPI.builtSchema {
        case .success(let built):
            printSchema(schema: built.schema)
        case .failure:
            ""
        }
    }

    /// Runs one GraphQL document.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent.
    /// - Returns: The GraphQL response as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        try await api().respond(
            to: query, variables: variables, operationName: operationName, rules: Self.rules,
            formattedWith: .sortedKeys, context: context(of: GraphQLClient(start: viewer)))
    }

    /// Starts one GraphQL subscription: `changes(after:sessionId:)`, or its
    /// alias `snapshotChanges`. The stream gives one response for each new
    /// checkpoint that the viewer can see, and ends with one
    /// `RESYNC_REQUIRED` response when a change after the cursor is lost. With
    /// an access source, each event reads the sessions of an external client
    /// again.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent.
    /// - Returns: The GraphQL response of each event as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await api().subscribe(
            to: query, variables: variables, operationName: operationName, rules: Self.rules,
            formattedWith: .sortedKeys,
            context: context(of: GraphQLClient(start: viewer, accessSource: accessSource)))
    }

    /// Gives this endpoint with a session of the call.
    ///
    /// The endpoint shares its store, its change log and its resolver with
    /// this one. Only the session that `Query.snapshots` reads with no
    /// `sessionId` is different.
    ///
    /// - Parameter session: The session of the call, or `nil` for none.
    /// - Returns: The endpoint.
    func serving(session: String?) -> SnapshotsGraph {
        var graph = self
        graph.callSession = session
        return graph
    }

    /// The context of one call: its viewer, the session of the call, and the
    /// change feed and the diff provider of this endpoint.
    ///
    /// - Parameter client: The client that makes the call.
    /// - Returns: The context.
    private func context(of client: GraphQLClient) -> SnapshotsGraphContext {
        SnapshotsGraphContext(
            sessions: SessionsVisibility(directory: directory, client: client), changes: changes, diff: diff,
            callSession: callSession)
    }

    /// The Graphiti engine of a call: the schema of the process and the
    /// resolver of this endpoint.
    ///
    /// - Returns: The engine.
    /// - Throws: The error of a schema build that failed.
    private func api() throws -> SnapshotsGraphAPI {
        SnapshotsGraphAPI(resolver: resolver, schema: try SnapshotsGraphAPI.builtSchema.get())
    }
}

/// The coded errors of the `snapshots` endpoint: one for each error of the
/// store, with an `UPPER_SNAKE` code in `extensions.code`.
///
/// ``SnapshotError/unavailable`` has no case here: for the endpoint it means
/// an unknown session, so ``coded(_:sessionId:)`` gives the `NOT_FOUND` of the
/// toolkit for it.
enum SnapshotsGraphError: CodedError, Equatable {
    /// `SNAPSHOTS_NOT_AVAILABLE`: an earlier open of the session or a timeline
    /// conflict of its key stopped the snapshots of the session.
    case notAvailable(cause: SnapshotUnavailableCause)

    /// `NO_TIMELINE`: the session key has no snapshot timeline.
    case noTimeline

    /// `INVALID_CHECKPOINT`: the timeline has no checkpoint with the index.
    case invalidCheckpoint(index: Int)

    /// `WORKING_DIRECTORY_MISMATCH`: the snapshots of the session key belong
    /// to a different working folder.
    case workingDirectoryMismatch

    /// `CONFLICTING_TIMELINE`: another writer changed the timeline after the
    /// session read it.
    case conflictingTimeline

    /// `UNREADABLE_TIMELINE`: the timeline holds a checkpoint that cannot be
    /// read.
    case unreadableTimeline

    /// `SESSION_KEY_OPEN`: the snapshots cannot be removed while a session has
    /// them open.
    case sessionKeyOpen

    /// `INVALID_SESSION_KEY`: the session key is not a valid name for its
    /// snapshots.
    case invalidSessionKey

    /// `FILE_NOT_IN_CHECKPOINT`: the path is not one of the files that the
    /// checkpoint changed.
    case fileNotInCheckpoint(path: String)

    /// The last sentence of each message after which the session gets no
    /// snapshot.
    private static let noMoreSnapshots = "The session gets no snapshot until it opens its session key again."

    /// Gives the coded error of a store call that failed.
    ///
    /// An error that is not a ``SnapshotError`` is a failure of libgit2 or of
    /// the file system. Its text can have an absolute path, and a client must
    /// not see where a folder is on the disk. Thus the message has only the
    /// type of that error.
    ///
    /// - Parameters:
    ///   - error: The error of the call.
    ///   - sessionId: The session of the call.
    /// - Returns: The error of ``coded(_:sessionId:)`` for a
    ///   ``SnapshotError``, else the `INTERNAL` of the toolkit.
    static func codedFailure(_ error: any Error, sessionId: String) -> any CodedError {
        if let error = error as? SnapshotError {
            return coded(error, sessionId: sessionId)
        }
        return GraphQLToolkitError.internalFailure(
            detail: "The snapshots of the session cannot be read or changed (\(type(of: error))).")
    }

    /// Gives the coded error of an error of the store.
    ///
    /// - Parameters:
    ///   - error: The error of the store.
    ///   - sessionId: The session of the call.
    /// - Returns: The `NOT_FOUND` of the toolkit for
    ///   ``SnapshotError/unavailable``, else the case of this type.
    static func coded(_ error: SnapshotError, sessionId: String) -> any CodedError {
        switch error {
        case .unavailable:
            GraphQLToolkitError.notFound(kind: SnapshotsGraphResolver.sessionKind, id: sessionId)
        case .notAvailable(let cause):
            Self.notAvailable(cause: cause)
        case .noTimeline:
            Self.noTimeline
        case .invalidCheckpoint(let index):
            Self.invalidCheckpoint(index: index)
        case .workingDirectoryMismatch:
            Self.workingDirectoryMismatch
        case .timelineConflict:
            Self.conflictingTimeline
        case .unreadableTimeline:
            Self.unreadableTimeline
        case .sessionKeyOpen:
            Self.sessionKeyOpen
        case .invalidSessionKey:
            Self.invalidSessionKey
        case .fileNotInCheckpoint(let path):
            Self.fileNotInCheckpoint(path: path)
        }
    }

    /// The code of the error, for example `INVALID_CHECKPOINT`.
    var code: String {
        switch self {
        case .notAvailable: "SNAPSHOTS_NOT_AVAILABLE"
        case .noTimeline: "NO_TIMELINE"
        case .invalidCheckpoint: "INVALID_CHECKPOINT"
        case .workingDirectoryMismatch: "WORKING_DIRECTORY_MISMATCH"
        case .conflictingTimeline: "CONFLICTING_TIMELINE"
        case .unreadableTimeline: "UNREADABLE_TIMELINE"
        case .sessionKeyOpen: "SESSION_KEY_OPEN"
        case .invalidSessionKey: "INVALID_SESSION_KEY"
        case .fileNotInCheckpoint: "FILE_NOT_IN_CHECKPOINT"
        }
    }

    /// The message of the error: what is wrong, and how to correct the call.
    var message: String {
        switch self {
        case .notAvailable(let cause):
            "Snapshots are not available for this session: \(cause.rawValue). \(Self.noMoreSnapshots)"
        case .noTimeline:
            "The session key of this session has no snapshot timeline, thus the session has no checkpoint."
        case .invalidCheckpoint(let index):
            "There is no checkpoint \(index). A valid index is from 0 (the baseline, the state when the session "
                + "opened) to the count of checkpoints. Query checkpoints to see the indexes."
        case .workingDirectoryMismatch:
            "The snapshots of this session key belong to a different working folder, thus no snapshot is "
                + "available for this working folder."
        case .conflictingTimeline:
            "Another writer changed the snapshot timeline of this session after this session read it. The call "
                + "recorded no checkpoint. \(Self.noMoreSnapshots)"
        case .unreadableTimeline:
            "The snapshot timeline of this session holds a checkpoint that cannot be read. \(Self.noMoreSnapshots)"
        case .sessionKeyOpen:
            "The snapshots of this session cannot be removed while a session has them open. The checkpoints did "
                + "not change."
        case .invalidSessionKey:
            "The session key of this session is not a valid name for its snapshots, thus the session has no "
                + "snapshot."
        case .fileNotInCheckpoint(let path):
            "The file \(path) is not one of the files that this checkpoint changed. Query the files of the "
                + "checkpoint to see its paths."
        }
    }
}
