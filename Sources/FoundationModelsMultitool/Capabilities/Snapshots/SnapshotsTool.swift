// `SnapshotsTool` — the `snapshots` tool: the operation tool of the snapshots
// noun, with ONE operation that a model sees, `take snapshot` (the unified
// namespace, 2026-12-08: "SNAPSHOTS: `take snapshot` only").
//
// The list and the rollback of the snapshots are GraphQL only: they stay in
// the `snapshots` endpoint of `SnapshotsCapability`. The tool declares the
// GraphQL-only operation `rollback snapshot` (`exposure: .graphQL`), the
// identity of the rollback mutations of that endpoint for the gate. The tool
// gives no endpoint of its own.
//
// The tool has the shape of `SessionsTool`: a public struct that holds an
// `OperationTool` of its operations. It is built BESIDE the verbs of
// `SnapshotsCapability` (`tools.snapshots.list`, `take` and `rollback`), which
// do not change. No builder mounts the tool yet.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsHooks
import Operations

/// The `snapshots` tool: take a snapshot of the work tree of the session.
///
/// ```swift
/// let store = SnapshotStore(directory: snapshotsURL)
/// let tool = try SnapshotsTool(store: store)
/// // The model calls: snapshots({ op: "take snapshot", label: "before refactor" })
/// ```
///
/// Each answer is the JSON text of the result of the `tools.snapshots.take`
/// verb: the new snapshot, `isUnchanged` when no file changed after the
/// last snapshot, or the `correction` that tells why no snapshot was taken.
///
/// **The session key is read at call time**, as the verbs of
/// ``SnapshotsCapability`` read it: from `HookSession.current`. A call with no
/// bound session gives the correction of `SnapshotError.unavailable`.
public struct SnapshotsTool: Tool, OperationDescribing {
    /// The raw payload: an `op` and the fields of one operation.
    public typealias Arguments = GeneratedContent

    /// The JSON text of the result, or a corrective text of the resolver.
    public typealias Output = String

    /// The description that the model reads.
    static let toolDescription = """
        Take a snapshot of the work tree of this session: a new checkpoint, with an optional label, that the \
        session can roll back to. Each tool call that changes files already takes a snapshot.
        """

    /// The operations of the tool, in the order of the schema.
    static let operations: [AnyOperation<SnapshotsContext>] = [
        AnyOperation(TakeSnapshotOperation.self),
        AnyOperation(RollbackSnapshotOperation.self),
    ]

    /// The tool that resolves and dispatches each call.
    let operationTool: OperationTool<SnapshotsContext>

    /// Makes the `snapshots` tool over the store that the host gives to it.
    ///
    /// - Parameters:
    ///   - store: The store that the host also gives to `SnapshotHook` and
    ///     to ``SnapshotsCapability``.
    ///   - hostSession: Gives the host session of an owner of the store, or
    ///     `nil` — the default — to keep the owner. See
    ///     ``SnapshotsCapability/init(store:sessionKey:hostSession:storeOwner:accessSource:directory:)``.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    public init(
        store: SnapshotStore, hostSession: @escaping @Sendable (String) async -> String? = { _ in nil }
    ) throws {
        operationTool = try OperationTool(
            name: SnapshotsCapability.nounName,
            description: Self.toolDescription,
            context: SnapshotsContext(store: store, hostSession: hostSession),
            operations: Self.operations,
            resolver: OperationResolver(nouns: [SnapshotNames.snapshot]),
            namesOperationsInTexts: true)
    }

    /// The model-facing name of the tool: `snapshots`.
    public var name: String {
        operationTool.name
    }

    /// The description that the model reads.
    public var description: String {
        operationTool.description
    }

    /// The fused schema of the operations.
    public var parameters: GenerationSchema {
        operationTool.parameters
    }

    /// Whether FoundationModels puts ``parameters`` into the prompt. The same
    /// value as the operation tool.
    public var includesSchemaInInstructions: Bool {
        operationTool.includesSchemaInInstructions
    }

    /// One descriptor for each operation, in tool order.
    public var operationDescriptors: [OperationDescriptor] {
        operationTool.operationDescriptors
    }

    /// The descriptor of the operation that ``call(arguments:)`` runs for
    /// `arguments`: the answer of the operation tool, which reads the short
    /// form, the verb synonyms and the verb families.
    ///
    /// - Parameter arguments: The payload of the model call.
    /// - Returns: The descriptor, or `nil` when the call runs no operation.
    public func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
        operationTool.operationDescriptor(for: arguments)
    }

    /// Resolves `arguments` to one operation and dispatches it.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The JSON text of the result, or a corrective text.
    /// - Throws: The error of `OperationTool.call(arguments:)`.
    public func call(arguments: GeneratedContent) async throws -> String {
        try await operationTool.call(arguments: arguments)
    }

    /// Dispatches one operation for a host, as a `runCode` verb does.
    ///
    /// - Parameter arguments: The payload with the `op` key and the fields of
    ///   one operation.
    /// - Returns: The JSON text of the result.
    /// - Throws: The refusal of `OperationTool.perform(_:)` for a payload
    ///   that names no operation of the tool.
    public func perform(_ arguments: GeneratedContent) async throws -> String {
        try await operationTool.perform(arguments)
    }
}
