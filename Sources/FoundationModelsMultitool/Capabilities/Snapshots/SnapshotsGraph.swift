// `SnapshotsGraph` — the `snapshots` GraphQL endpoint (MT-13): the
// snapshots of each session for the clients of the host, over the one
// `SnapshotStore` that the snapshots capability and `SnapshotHook` share.
//
// The schema is in `SnapshotsGraphSchema.swift`, and its change feed and
// `changes` subscription are in `SnapshotsGraphChanges.swift`, and the diffs
// of `Snapshot.changes` are in `SnapshotsGraphFileChanges.swift`. This file
// holds the endpoint and its coded errors.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL

/// The `snapshots` GraphQL endpoint: the snapshot queries and mutations of
/// each session, over one ``SnapshotStore``, and the standard fields of the
/// group `snapshots` (``catalogGroup``).
///
/// The endpoint has the server scope: one endpoint serves each session, and a
/// call names its session with `sessionId`. The store takes a session key (the
/// key of the session lineage) and an owner (the session ID), so the host
/// gives a resolver that maps a session ID to its session key, and the session
/// ID is the owner.
///
/// - `Query.snapshots(sessionId:filter:first:after:)` gives a page of the
///   snapshots of a session, newest first: the checkpoints (kind
///   `CHECKPOINT`), then the baseline (index 0, kind `BASELINE`) as the last
///   item of the last page. `Query.snapshot(id:)` gives one snapshot by its
///   id, the baseline too. With no `sessionId`, the page is of the session of
///   the call, and empty when the call has no session. The `id` of a snapshot
///   is `<sessionId>:<index>`, and its `changes` give the unified diff of each
///   file that it changed, read only when a query selects them.
/// - `Mutation.takeSnapshot(input:)` records the work tree of a session as a
///   new snapshot, and `Mutation.rollbackSnapshot(input:)` rolls the work
///   tree back to the snapshot of an id, the baseline too, and gives the new
///   rollback snapshot (D95). The id of a snapshot is opaque to a caller.
///
/// Its changes follow EXTRAS-9 rule 9: `Query.cursor` gives the cursor of the
/// newest change, and `Subscription.changes(after:sessionId:)` gives each
/// change after a cursor, one `SnapshotChange` for each new snapshot of the
/// store: a take, a pending or rollback snapshot of a rollback, or a change
/// made while the session key was closed. The new snapshot is `added`, with
/// the id that `snapshot(id:)` takes. A subscription ends with
/// `RESYNC_REQUIRED` when the endpoint cannot resume after its cursor. The
/// endpoint keeps the change of each snapshot, and no count (Extras
/// `KeyedChangeLog`, keyed by checkpoint).
///
/// One store has one change log (EXTRAS-9 rule 1): each endpoint over the
/// same store, of each ``SnapshotsCapability`` value, gives the same cursor.
///
/// The queries read the timeline of the session key from disk with no owner,
/// so a session whose key is closed (for example a released session) still
/// gives its snapshots and their diffs. A session that the resolver does not
/// know, or whose session key has no timeline, gives no snapshot. A session
/// whose snapshots are not available — its open failed (for example a
/// working-directory mismatch), or its key met a timeline conflict — gets
/// `SNAPSHOTS_NOT_AVAILABLE` with its cause from each field: the queries, the
/// `cursor` and `changes` of the session, the take and the rollback. It never
/// gets the timeline of the key on disk, which can be the timeline of another
/// work tree or of another writer. A caller whose snapshots are not available
/// gets the same refusal from each field, for each session that it names: a
/// caller that the store does not trust acts on nothing. The caller is the
/// session of the group endpoint, of the tool context or of the hooks; a call
/// with none of them has no caller. A rollback needs the session key open for
/// the session: a released or unknown session gives the `NOT_FOUND` of the
/// toolkit.
///
/// A person (a viewer with the trust `.userDevice`) is not a caller: their
/// call can carry a session whose snapshots are not available, and they still
/// read and roll back a healthy session. Each other call, with no viewer (a
/// model) or with another trust, has its callers (fail closed). A session
/// whose snapshots are not available stays refused for each viewer, a person
/// also, when a field reads or changes it. This rule rests on the trust
/// `.userDevice`, which is an open question of the user: a stdio connection
/// with no header gets that trust.
///
/// An open limit of this rule: a session that is not an owner of the store key
/// can still read the timeline of the key from disk. That is a session that
/// never opened the key, a session whose open has not run yet, and a session
/// that released the key after a failed open or a conflict. The pinned API of
/// FoundationModelsHooks cannot tell such a session from a healthy released
/// session, so the endpoint cannot refuse it. The fix belongs in the store of
/// Hooks.
///
/// There is one kind of connection: a client with a valid token has full
/// access. Thus the agent and each client read and roll back each session
/// whose snapshots are available, and get the `owner` of each snapshot. Only
/// the refusal of a caller, above, is different for a person.
///
/// A document is strict (Extras SHARED-SURFACES, "GraphQL is strict"): each
/// field and argument has one name. A wrong name fails validation, with a
/// correction that names the real names.
public struct SnapshotsGraph: GraphQLEndpoint {
    /// The name of the endpoint.
    public static let endpointName = "snapshots"

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    static let schemaVersion = "1"

    /// The version of the schema (``schemaVersion``).
    public let version = schemaVersion

    /// The scope of the endpoint: the server.
    static let endpointScope = GraphQLEndpointScope.server

    /// The scope of the endpoint (``endpointScope``).
    public let scope = endpointScope

    /// The root resolver over the store.
    private let resolver: SnapshotsGraphResolver

    /// The change log of the store, which the change stream of the store
    /// feeds; each endpoint over the store shares it.
    private let changes: SnapshotsGraphChangeFeed

    /// Reads the diff of one file of one snapshot, for `Snapshot.changes`.
    private let diff: SnapshotsGraphDiffProvider

    /// The marks of the fields: the marks of the group `snapshots`
    /// (``marks(of:)``). The gate reads them, and the group gives the same.
    public let fieldMarks: GraphQLFieldMarks

    /// The name hints of the group `snapshots` and of this endpoint alone,
    /// from the noun table of a snapshot (``GroupNameHints``). The
    /// initializer makes them one time, after the marks.
    let groupNameHints: GroupNameHints

    /// The name hints of this endpoint alone (``GroupNameHints/package``): a door in front of the endpoint gives them
    /// in its correction of a wrong name.
    public var nameHints: [String: String] {
        groupNameHints.package
    }

    /// The schema of the endpoint, which the gate at its door checks each document against: the schema that the
    /// process built one time (``SnapshotsGraphAPI/builtSchema``), so the gate builds no schema for a call.
    static let gateSchema = GraphQLGateSchema.package(named: endpointName, built: SnapshotsGraphAPI.builtSchema)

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
    ///   - accessSource: Has no effect. Each client reads each session, so
    ///     the endpoint does not ask for the sessions of a client. The
    ///     parameter goes with the external client (step B of "The external
    ///     client goes" in the `docs/SHARED-SURFACES.md` of
    ///     FoundationModelsExtras).
    ///   - directory: Has no effect. Each client gets each `owner`, so the
    ///     endpoint reads no chain of anchors. The parameter goes with the
    ///     external client (step B).
    public init(
        store: SnapshotStore, sessionKey: @escaping @Sendable (String) async -> String?,
        hostSession: @escaping @Sendable (String) async -> String? = { _ in nil },
        storeOwner: @escaping @Sendable (String) async -> String? = { _ in nil },
        accessSource _: (any SessionAccessSource)? = nil, directory _: (any SessionDirectory)? = nil
    ) {
        self.init(
            store: store, sessionKey: sessionKey, hostSession: hostSession, storeOwner: storeOwner, diff: nil)
    }

    /// Makes the endpoint over a store, with a reader of the diffs.
    ///
    /// - Parameters:
    ///   - store: The store.
    ///   - sessionKey: Gives the session key of a session ID, or `nil`.
    ///   - hostSession: Gives the host session of an owner of the store, or
    ///     `nil` to keep the owner.
    ///   - storeOwner: Gives the live owner of the store of a host session,
    ///     or `nil` to use the host session.
    ///   - diff: Reads the diff of one file of one snapshot for
    ///     `Snapshot.changes`, or `nil` for
    ///     `SnapshotStore.diff(sessionKey:index:path:)` of `store`.
    init(
        store: SnapshotStore, sessionKey: @escaping @Sendable (String) async -> String?,
        hostSession: @escaping @Sendable (String) async -> String? = { _ in nil },
        storeOwner: @escaping @Sendable (String) async -> String? = { _ in nil },
        diff: SnapshotsGraphDiffProvider?
    ) {
        resolver = SnapshotsGraphResolver(
            store: store, sessionKey: sessionKey, hostSession: hostSession, storeOwner: storeOwner)
        changes = SnapshotsGraphChangeFeed.feed(of: store, sessionKey: sessionKey, hostSession: hostSession)
        self.diff = diff ?? { key, index, path in try await store.diff(sessionKey: key, index: index, path: path) }
        fieldMarks = Self.describedMarks()
        groupNameHints = Self.describedNameHints(marks: fieldMarks)
    }

    /// The schema that runs the documents, so that the gate reads each default as the resolver gets it.
    public var executableSchema: GraphQLSchema? {
        try? SnapshotsGraphAPI.builtSchema.get().schema
    }

    /// The schema of the endpoint in SDL. The schema is built once for each
    /// process; when that build fails, the text is empty and each call throws
    /// the error of the build.
    public var schema: String {
        Self.schemaText
    }

    /// The SDL of the schema that the process built one time (``SnapshotsGraphAPI/builtSchema``), or the error of
    /// that build.
    static var builtSDL: Result<String, any Error> {
        GraphQLCatalogGroup.sdl(of: SnapshotsGraphAPI.builtSchema)
    }

    /// Runs one GraphQL document.
    ///
    /// The gate runs at the door for each call, and its denial is final
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:gateSchema:)``):
    /// a mutation of a call with no viewer and no `ToolContext` has no known
    /// origin, and gives `UNKNOWN_CALLER`; a document that does not parse,
    /// does not validate or cannot run never reaches the engine. A wrong
    /// name gets its correction with the real name of a name hint of the
    /// endpoint (``nameHints``).
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent. The
    ///     gate at the door reads it, and a person (the trust `.userDevice`)
    ///     is not a caller whose snapshots must be available.
    /// - Returns: The GraphQL response as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        let hints = nameHints
        return try await gatedRun(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: hints,
            gateSchema: Self.gateSchema
        ) {
            try await api().respond(
                to: query, variables: variables, operationName: operationName, nameHints: hints,
                formattedWith: .sortedKeys, context: context(of: viewer))
        }
    }

    /// Starts one GraphQL subscription: `changes(after:sessionId:)`. The
    /// stream gives one response for each new snapshot, and ends with one
    /// `RESYNC_REQUIRED` response when a change after the cursor is lost.
    ///
    /// The gate runs at the door first, and its denial is final
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:gateSchema:)``):
    /// a denied document gives one response with the denial, and the stream
    /// ends with no run of the engine.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent. The
    ///     gate at the door reads it, and a person (the trust `.userDevice`)
    ///     is not a caller whose snapshots must be available.
    /// - Returns: The GraphQL response of each event as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        let hints = nameHints
        return try await gatedFeed(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: hints,
            gateSchema: Self.gateSchema
        ) {
            try await api().subscribe(
                to: query, variables: variables, operationName: operationName, nameHints: hints,
                formattedWith: .sortedKeys, context: context(of: viewer))
        }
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

    /// The context of one call: the session of the call, the callers, if a
    /// person makes it, and the change feed, the diff provider and the
    /// resolver of this endpoint. The callers are read here, in the task of
    /// the call.
    ///
    /// - Parameter viewer: The client that makes the call, or `nil` for the
    ///   agent.
    /// - Returns: The context.
    private func context(of viewer: GraphQLViewer?) -> SnapshotsGraphContext {
        let hookSession = HookSession.current
        let callers = [callSession, ToolContext.current?.sessionID.ulidString, hookSession?.sessionID]
        return SnapshotsGraphContext(
            changes: changes, diff: diff, callSession: callSession, callers: Set(callers.compactMap(\.self)),
            isOfAPerson: viewer.isPerson, hookSession: hookSession, resolver: resolver)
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

    /// `INVALID_CHECKPOINT`: the timeline has no snapshot with the index.
    case invalidCheckpoint(index: Int)

    /// `WORKING_DIRECTORY_MISMATCH`: the snapshots of the session key belong
    /// to a different working folder.
    case workingDirectoryMismatch

    /// `CONFLICTING_TIMELINE`: another writer changed the timeline after the
    /// session read it.
    case conflictingTimeline

    /// `UNREADABLE_TIMELINE`: the timeline holds a snapshot that cannot be
    /// read.
    case unreadableTimeline

    /// `SESSION_KEY_OPEN`: the snapshots cannot be removed while a session has
    /// them open.
    case sessionKeyOpen

    /// `INVALID_SESSION_KEY`: the session key is not a valid name for its
    /// snapshots.
    case invalidSessionKey

    /// `FILE_NOT_IN_CHECKPOINT`: the path is not one of the files that the
    /// snapshot changed.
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
            "The session key of this session has no snapshot timeline, thus the session has no snapshot."
        case .invalidCheckpoint(let index):
            "There is no snapshot \(index). A valid index is from 0 (the baseline, the state when the session "
                + "opened) to the count of snapshots. Query snapshots to see the indexes."
        case .workingDirectoryMismatch:
            "The snapshots of this session key belong to a different working folder, thus no snapshot is "
                + "available for this working folder."
        case .conflictingTimeline:
            "Another writer changed the snapshot timeline of this session after this session read it. The call "
                + "recorded no snapshot. \(Self.noMoreSnapshots)"
        case .unreadableTimeline:
            "The snapshot timeline of this session holds a snapshot that cannot be read. \(Self.noMoreSnapshots)"
        case .sessionKeyOpen:
            "The snapshots of this session cannot be removed while a session has them open. The snapshots did "
                + "not change."
        case .invalidSessionKey:
            "The session key of this session is not a valid name for its snapshots, thus the session has no "
                + "snapshot."
        case .fileNotInCheckpoint(let path):
            "The file \(path) is not one of the files that this snapshot changed. Query the files of the "
                + "snapshot to see its paths."
        }
    }
}
