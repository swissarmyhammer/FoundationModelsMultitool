// `SnapshotsCapability` — the `snapshots` noun, the `snapshots` noun tool, and
// the `snapshots` GraphQL group.
//
// The model takes a workspace snapshot of its session with the one tool
// operation `take snapshot` (`tools.snapshots.take`). The list and the
// rollback of the snapshots are fields of the `snapshots` GraphQL group only,
// which the model reaches through the tool `graphql`. The type holds no logic
// of its own. It names the noun one time, it gives the one `SnapshotsTool`,
// and it gives the group of the `SnapshotsGraph` endpoint over the same
// store.
//
// **The capability does not know about hooks.** The host makes one
// `SnapshotStore` and gives it to this capability and to `SnapshotHook` of
// FoundationModelsHooks. The hook takes a snapshot on each tool event; the
// capability lets the model read and act on the same snapshots.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsHooks

/// The snapshots capability: one noun, the `snapshots` noun tool that takes a
/// workspace snapshot of the session, and the `snapshots` GraphQL group that
/// lists the snapshots and rolls them back.
///
/// ```swift
/// let store = SnapshotStore(directory: snapshotsURL)
/// let surface = try MultiTool.Builder(mode: .open)
///     .withCapability(try SnapshotsCapability(store: store))   // tools.snapshots.take
///     .build()
/// ```
///
/// The model reads `snapshots { list }` of the group first to find the index
/// of a snapshot, and then runs the `rollback` mutation of the group with
/// that index. A rollback is a revert to a point in time, as
/// in git: it becomes a new snapshot at the end of the list, and the later
/// snapshots stay. Thus a rollback can roll forward, and a rollback can
/// itself be rolled back.
///
/// **The session key is read at call time.** The capability gets no session
/// key when it is built: the registry is built before the session exists, and
/// `MultiTool.forked()` gives the same registry to a fork. Each verb reads
/// `HookSession.current` when it runs: the `sessionKey` names the timeline,
/// and the `sessionID` is the owner that the store checks. Router binds
/// `HookSession.current` for each model call. Thus a fork in a different
/// working directory acts on its own key, and a session that did not open the
/// key gets none of the snapshots of another owner. A call with no bound
/// session gives the correction of `SnapshotError.unavailable`. After a failed
/// open of the session or a timeline conflict of the key, each verb gives the
/// correction of `SnapshotError.notAvailable(cause:)`.
///
/// **A rollback inside a `runCode` snippet** makes no second snapshot. The
/// store sets its `last` tree to the restored tree, thus the `PostToolUse`
/// snapshot of that `runCode` call finds no change from the rollback. A change
/// in the snippet before the rollback goes into a `SnapshotTrigger.pending`
/// snapshot. A change in the snippet after the rollback goes into the
/// `PostToolUse` snapshot.
public struct SnapshotsCapability: Capability {

    /// The one namespace each verb of this capability renders under — the
    /// first segment of `tools.snapshots.<verb>`.
    ///
    /// The capability OWNS this noun: `MultiTool.Builder.withCapability(_:)`
    /// claims the whole `tools.snapshots` namespace, so a second registration
    /// under it fails loudly at `buildRegistry()` rather than quietly at
    /// dispatch.
    public let noun = Self.nounName

    /// The noun of the capability, for a reader with no instance, for
    /// example the alias table of its verbs (``SnapshotNames``).
    static let nounName = "snapshots"

    /// The one tool of the capability: the `snapshots` noun tool
    /// (``SnapshotsTool``). The registry renders one verb for each operation
    /// of its model view: `take`.
    public let tools: [any Tool]

    /// The `snapshots` GraphQL endpoint over the same store, built once for
    /// this capability.
    let graph: SnapshotsGraph

    /// The GraphQL catalog groups of the capability: the one group
    /// `snapshots` of its endpoint (``SnapshotsGraph/catalogGroup``).
    public var graphQLGroups: [GraphQLCatalogGroup] {
        [graph.catalogGroup]
    }

    /// Makes the snapshots capability over the store that the host gives to
    /// it, for a host whose session keys are the session IDs: the GraphQL
    /// endpoint treats a session ID as its session key.
    ///
    /// - Parameter store: The store that the host also gives to
    ///   `SnapshotHook`, which takes the snapshots on the tool events.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations of ``SnapshotsTool`` cannot be fused.
    public init(store: SnapshotStore) throws {
        try self.init(store: store, sessionKey: { sessionId in sessionId })
    }

    /// Makes the snapshots capability over the store that the host gives to
    /// it, for a host whose session keys are not the session IDs — lineage
    /// keys, or one key that the sessions of a working directory share.
    ///
    /// The initializer builds the `snapshots` tool (``SnapshotsTool``) and
    /// the ``SnapshotsGraph`` over the store.
    ///
    /// A GraphQL call names a session by its session ID, and the store takes
    /// the session key. `sessionKey` maps the one to the other. A change of
    /// the store names the sessions of its key itself (`SnapshotChange.owners`),
    /// so the endpoint needs no map back from a key to a session.
    ///
    /// The owners of the store are the Router sessions that open the key.
    /// A host whose own session outlives its Router session (a switch of the
    /// model makes a new Router session under the same host session) gives
    /// `hostSession` and `storeOwner`, which map between the two. Then each
    /// `owner` that the verbs and the endpoint give, and each `sessionId` of
    /// a change, is the host session, and a rollback through the host session
    /// acts as its live Router session.
    ///
    /// - Parameters:
    ///   - store: The store that the host also gives to `SnapshotHook`, which
    ///     takes the snapshots on the tool events.
    ///   - sessionKey: Gives the session key of a session ID, or `nil` for a
    ///     session that the host does not know.
    ///   - hostSession: Gives the host session of an owner of the store, or
    ///     `nil` — the default — to keep the owner.
    ///   - storeOwner: Gives the live owner of the store of a host session,
    ///     or `nil` — the default — to use the host session as the owner.
    ///   - accessSource: Has no effect. See ``SnapshotsGraph``. The parameter
    ///     goes with the external client (step B).
    ///   - directory: Has no effect. See ``SnapshotsGraph``. The parameter
    ///     goes with the external client (step B).
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations of ``SnapshotsTool`` cannot be fused.
    public init(
        store: SnapshotStore, sessionKey: @escaping @Sendable (String) async -> String?,
        hostSession: @escaping @Sendable (String) async -> String? = { _ in nil },
        storeOwner: @escaping @Sendable (String) async -> String? = { _ in nil },
        accessSource _: (any SessionAccessSource)? = nil, directory _: (any SessionDirectory)? = nil
    ) throws {
        tools = [try SnapshotsTool(store: store, hostSession: hostSession)]
        graph = SnapshotsGraph(
            store: store, sessionKey: sessionKey, hostSession: hostSession, storeOwner: storeOwner)
    }
}
