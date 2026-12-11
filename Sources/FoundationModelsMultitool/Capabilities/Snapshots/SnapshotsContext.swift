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
    /// Asks each check about the files of the timeline of the call, before a take or a rollback
    /// (`SnapshotStore.requireReadsOfTimeline(sessionKey:)`). A call with no session changes nothing, and
    /// ``perform(_:)`` gives its correction.
    ///
    /// - Throws: The denial of a check, or ``ReadReachRefusal``.
    func requireReads() async throws {
        guard let session = HookSession.current else { return }
        try await store.requireReadsOfTimeline(sessionKey: session.sessionKey)
    }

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

extension SnapshotStore {

    /// Records the files that a result about the changed files of a timeline reaches (`ReadReach`).
    ///
    /// The list of the changed files of a checkpoint tells of each file of the work tree whether it changed. When
    /// the files cannot be listed, the result does not leave the call.
    ///
    /// - Parameter sessionKey: The session key of the timeline, or `nil` when it is not known.
    func noteReadsOfTimeline(sessionKey: String?) async {
        guard ReadReach.isOpen else { return }
        guard let files = await filesOfTimeline(sessionKey: sessionKey) else {
            ReadReach.noteUnlisted()
            return
        }
        ReadReach.note(files)
    }

    /// Asks each check about the files of a timeline before a change of it: a take or a rollback. The change reads,
    /// and a rollback writes, files that no argument names.
    ///
    /// - Parameter sessionKey: The session key of the timeline.
    /// - Throws: The denial of a check, or ``ReadReachRefusal``.
    func requireReadsOfTimeline(sessionKey: String) async throws {
        guard ReadReach.isOpen else { return }
        guard let files = await filesOfTimeline(sessionKey: sessionKey) else {
            throw ReadReachRefusal.unlistedFiles
        }
        try await ReadReach.require(files)
    }

    /// The changes of a snapshot with no diff of a file that the running call cannot read: a diff holds the content
    /// of its file, so it meets `read file` of that file (``FileReadAccess``), also in the answer of a take or a
    /// rollback. With no work tree for the timeline, no diff stays.
    ///
    /// - Parameters:
    ///   - changes: The changes, with the paths relative to the work tree.
    ///   - sessionKey: The session key of the timeline.
    /// - Returns: The changes, in the same order.
    func hidingUnreadableDiffs(
        of changes: [SnapshotsGraphFileChange], sessionKey: String
    ) async -> [SnapshotsGraphFileChange] {
        let workTree = await workTree(sessionKey: sessionKey)
        var shown: [SnapshotsGraphFileChange] = []
        for change in changes {
            if let workTree,
                await FileReadAccess.canRead([workTree.appendingPathComponent(change.path).path(percentEncoded: false)])
            {
                shown.append(change)
            } else {
                shown.append(SnapshotsGraphFileChange(path: change.path, diff: SnapshotsGraphFileChange.hiddenDiff))
            }
        }
        return shown
    }

    /// The work tree of the working directory that a timeline recorded.
    ///
    /// - Parameter sessionKey: The session key of the timeline.
    /// - Returns: The folder, or `nil` when it cannot be found.
    private func workTree(sessionKey: String) async -> URL? {
        guard let workingDirectory = try? await timelineSummary(sessionKey: sessionKey).workingDirectory,
            case .success(let location) = GitContext.locateRepository(containing: workingDirectory)
        else {
            return nil
        }
        return location.workDirectory
    }

    /// Each file of the work tree of a timeline, and each file that a checkpoint of it names, as absolute paths.
    ///
    /// The paths of a checkpoint are relative to the work tree of the working directory that the timeline recorded.
    ///
    /// - Parameter sessionKey: The session key of the timeline, or `nil`.
    /// - Returns: The files, or `nil` when they cannot be listed.
    private func filesOfTimeline(sessionKey: String?) async -> [String]? {
        guard let sessionKey,
            let workTree = await workTree(sessionKey: sessionKey),
            let listed = try? LibGit2Repository(discoveringFrom: workTree).listedFiles(),
            let checkpoints = try? await timelineCheckpoints(sessionKey: sessionKey)
        else {
            return nil
        }
        // By the bytes, so that the check gets each of two files whose paths Swift calls equal.
        return (listed + checkpoints.flatMap(\.files)).uniquedByBytes().map { file in
            workTree.appendingPathComponent(file).path(percentEncoded: false)
        }
    }
}

extension SnapshotError: CorrectiveFailure {

    /// The last sentence of each correction after which no snapshot
    /// operation of the session can give a value.
    private static let stopCallingSnapshots = "Do not call tools.snapshots again in this session."

    /// The correction that tells the model why the operation gave no value,
    /// and what to do next.
    ///
    /// The operations and the fields of this capability call only the list,
    /// take and rollback operations of the store. Thus ``sessionKeyOpen``, ``invalidSessionKey``
    /// and ``unreadableTimeline`` come only from an open or a remove that a
    /// caller of ``SnapshotsContext/perform(_:)`` runs, and ``noTimeline``
    /// comes only from `SnapshotStore.timelineSummary(sessionKey:)`, which no
    /// verb calls. ``fileNotInCheckpoint(path:)`` comes only from the file
    /// reads of the store, which no verb calls. Each case has its own text all
    /// the same.
    ///
    /// ``unavailable`` means that no session is bound, that the session did
    /// not open its session key, or that its working folder is not in a git
    /// work tree. ``notAvailable(cause:)`` means that an earlier open of the
    /// session or a timeline conflict of the key stopped the snapshots of the
    /// session; its text names only the cause case, never a path or the text
    /// of a file.
    var correctiveMessage: String {
        switch self {
        case .unavailable:
            "No snapshots are available for this session: no session is bound to the call, this session did not "
                + "open its session key, or the working folder of the session is not in a git work tree. "
                + Self.stopCallingSnapshots
        case .notAvailable(let cause):
            "Snapshots are not available for this session: \(cause.rawValue). \(Self.stopCallingSnapshots)"
        case .noTimeline:
            "This session key has no snapshot timeline, thus no snapshot is available for this session. "
                + Self.stopCallingSnapshots
        case .invalidCheckpoint(let index):
            "There is no checkpoint \(index). A valid index is from 0 (the baseline, the state when the "
                + "session opened) to the count of checkpoints. \(SnapshotsContext.seeCheckpoints)"
        case .workingDirectoryMismatch:
            "The snapshots of this session key belong to a different working folder, thus no snapshot is "
                + "available for this working folder."
        case .timelineConflict:
            "Another writer changed the snapshot timeline of this session after this session read it, for "
                + "example a second app instance on the same session. The operation recorded no checkpoint, and "
                + "the checkpoints of this session are not current. \(Self.stopCallingSnapshots)"
        case .unreadableTimeline:
            "The snapshot timeline of this session holds a checkpoint that cannot be read, thus no snapshot is "
                + "available for this session. \(Self.stopCallingSnapshots)"
        case .sessionKeyOpen:
            "The snapshots of this session cannot be removed while a session has them open. The checkpoints did "
                + "not change. \(SnapshotsContext.seeCheckpoints)"
        case .invalidSessionKey:
            "The session key of this session is not a valid name for its snapshots, thus no snapshot is "
                + "available for this session. \(Self.stopCallingSnapshots)"
        case .fileNotInCheckpoint(let path):
            "The file \(path) is not one of the files that this checkpoint changed. "
                + SnapshotsContext.seeCheckpoints
        }
    }
}
