// `SnapshotsContext` — the one context of the snapshots capability: the
// shared store, and the read of the session key and the owner at call time.
//
// The capability does NOT get a session key when it is built. The registry is
// built before the session exists, and `MultiTool.forked()` gives the same
// registry to a fork. Thus each verb reads `HookSession.current` when it runs: its
// `sessionKey` names the timeline, and its `sessionID` is the owner that the
// store checks. Router binds `HookSession.current` for each model call, and a
// fork in a different working directory has its own key. A session that did
// not open the key cannot take or roll back a snapshot of another owner of the
// key. The reads of the `snapshots` GraphQL group need no owner: they also
// read the timeline of a closed key (`SnapshotsGraphSchema.swift`).
//
// A failure stays IN BAND, as a `correction`. It is never thrown: a call with
// no bound session, each `SnapshotError` of the store, and an error of libgit2
// are each a fact that the model reads inside the same answer.

import Foundation
import FoundationModelsHooks

/// The context that each verb of the snapshots capability reads: the store
/// that the host gives to the capability.
struct SnapshotsContext: Sendable {

    /// The store that the capability and `SnapshotHook` share.
    let store: SnapshotStore

    /// Gives the host session of an owner of the store, or `nil` to keep the
    /// owner. The owners of the store are the sessions of Router, and a host
    /// can replace the Router session of one of its own sessions (a switch
    /// of the model), so the model reads the host session as the maker of a
    /// snapshot.
    var hostSession: @Sendable (String) async -> String? = { _ in nil }

    /// The snapshot that the model reads, with its owner mapped to the host
    /// session.
    ///
    /// - Parameter checkpoint: The snapshot of the store.
    /// - Returns: The snapshot for the model.
    func modelCheckpoint(_ checkpoint: Checkpoint) async -> SnapshotRecord {
        SnapshotRecord(checkpoint, owner: await hostSession(checkpoint.owner) ?? checkpoint.owner)
    }

    /// The snapshot that the model reads, or `nil` for no snapshot.
    ///
    /// - Parameter checkpoint: The snapshot of the store, or `nil`.
    /// - Returns: The snapshot for the model, or `nil`.
    func modelCheckpoint(_ checkpoint: Checkpoint?) async -> SnapshotRecord? {
        guard let checkpoint else { return nil }
        return await modelCheckpoint(checkpoint)
    }

    /// The snapshots that the model reads, in the same order.
    ///
    /// - Parameter checkpoints: The snapshots of the store.
    /// - Returns: The snapshots for the model.
    func modelCheckpoints(_ checkpoints: [Checkpoint]) async -> [SnapshotRecord] {
        var mapped: [SnapshotRecord] = []
        for checkpoint in checkpoints {
            mapped.append(await modelCheckpoint(checkpoint))
        }
        return mapped
    }

    /// Runs `operation` on the store for the session key and the owner of
    /// the bound session.
    ///
    /// The session key and the owner (the session ID) are read from
    /// `HookSession.current` at call time. When no session is bound, the
    /// operation does not run, and the result is the correction of
    /// ``SnapshotError/unavailable``.
    ///
    /// - Parameter operation: The store operation, which gets the store, the
    ///   session key and the owner.
    /// - Returns: The value of the operation, or the correction that says why
    ///   there is no value.
    /// - Throws: `CancellationError` when the calling task is cancelled. Each
    ///   other error becomes a correction.
    func perform<Value: Sendable>(
        _ operation: @Sendable (SnapshotStore, String, String) async throws -> Value
    ) async throws -> Result<Value, CorrectiveRejection> {
        guard let session = HookSession.current else {
            return .failure(CorrectiveRejection(correctiveMessage: SnapshotError.unavailable.correctiveMessage))
        }
        do {
            return .success(try await operation(store, session.sessionKey, session.sessionID))
        } catch let error as SnapshotError {
            return .failure(CorrectiveRejection(correctiveMessage: error.correctiveMessage))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return .failure(CorrectiveRejection(correctiveMessage: Self.failureCorrection(for: error)))
        }
    }

    /// The correction for an error of libgit2 or of the file system.
    ///
    /// - Parameter error: The error that the store threw.
    /// - Returns: The correction that the model reads.
    private static func failureCorrection(for error: any Error) -> String {
        "The snapshot operation failed: \(error). \(seeCheckpoints)"
    }

    /// The sentence that tells the model where to read the checkpoints: the
    /// field `list` of the `snapshots` GraphQL group, through the tool
    /// `graphql`.
    static let seeCheckpoints =
        "Read `{ snapshots { list { items { index trigger files } } } }` with the `graphql` tool to see the "
        + "checkpoints."

}
