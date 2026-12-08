import Foundation
import Synchronization
import ULID

@testable import FoundationModelsMultitool

/// One call of ``RecordingSessionSharer``: what the operation asked the
/// sharer to do.
enum SessionSharerCall: Equatable, Sendable {
    /// `share(_:options:)`: a new share of the session with the options.
    case share(ULID, SessionShareOptions)

    /// `update(_:options:)`: a new snapshot of the session with the options.
    case update(ULID, SessionShareOptions)

    /// `stop(_:)`: the end of the share of the session.
    case stop(ULID)
}

/// The error of a fake sharer.
struct SessionSharerFailure: Error, CustomStringConvertible {
    /// The text of the failure.
    let description: String
}

/// A fake ``SessionSharer``: it keeps the shares in memory, records each
/// call that changes a share, and yields the id of a session whose share a
/// case changes "outside" through ``yieldChange(of:)``. It counts the calls
/// of ``shareChanges()``, and a case waits for the end of that stream with
/// ``waitForTheEndOfTheShareChanges()``.
///
/// The fake has the transcript text ``content``, as a real sharer has the
/// snapshot. A case reads that no answer gives it.
actor RecordingSessionSharer: SessionSharer {
    /// The fixed time of each share that the fake makes or updates.
    static let updatedAt = Date(timeIntervalSince1970: SessionsToolFixtures.fixedSecondsSince1970)

    /// The text of the snapshot that the fake keeps for each share.
    static let content = "The transcript says: the secret plan is in plan.md."

    /// The share of each session that has one.
    private(set) var shares: [ULID: SessionShare]

    /// True when each share stays private. The sharer of TestudoApp 77e3a438 does this: a share that
    /// exists keeps its access. Thus a request for access by anyone with the link gives a private share.
    private let keepsPrivate: Bool

    /// Each call that changed a share, the oldest first.
    private(set) var calls: [SessionSharerCall] = []

    /// The session of each read of a share, in order. A read is not a
    /// change, so it is not in ``calls``.
    private(set) var reads: [ULID] = []

    /// The stream of ``shareChanges()``.
    private let changes: AsyncStream<ULID>

    /// The continuation of ``changes``.
    private let changeContinuation: AsyncStream<ULID>.Continuation

    /// A stream that finishes when ``changes`` ends: when its reader stops
    /// to read it.
    private let changesEnd: AsyncStream<Void>

    /// The count of the calls of ``shareChanges()``.
    private let shareChangesCallCount = Mutex(0)

    /// Makes the sharer.
    ///
    /// - Parameters:
    ///   - shares: The shares that exist before the case. The default is no share.
    ///   - keepsPrivate: True when each share stays private. The default is false.
    init(shares: [ULID: SessionShare] = [:], keepsPrivate: Bool = false) {
        self.shares = shares
        self.keepsPrivate = keepsPrivate
        (changes, changeContinuation) = AsyncStream.makeStream(of: ULID.self)
        let (end, endContinuation) = AsyncStream.makeStream(of: Void.self)
        changesEnd = end
        changeContinuation.onTermination = { _ in endContinuation.finish() }
    }

    /// The URL of the share of a session.
    ///
    /// - Parameter session: The session.
    /// - Returns: The URL.
    static func url(of session: ULID) -> URL {
        URL(string: "https://www.icloud.com/share/\(session.ulidString)")!
    }

    /// The share that the fake makes for a session with options.
    ///
    /// - Parameters:
    ///   - session: The session.
    ///   - options: The options of the share.
    /// - Returns: The share, at ``updatedAt``.
    static func share(of session: ULID, options: SessionShareOptions) -> SessionShare {
        SessionShare(
            url: url(of: session), anyoneWithLink: options.anyoneWithLink, options: options, updatedAt: updatedAt)
    }

    /// Records the call, and keeps a new share.
    ///
    /// - Parameters:
    ///   - session: The session.
    ///   - options: The options of the share.
    /// - Returns: The new share.
    func share(_ session: ULID, options: SessionShareOptions) async throws -> SessionShare {
        calls.append(.share(session, options))
        let share = kept(Self.share(of: session, options: options))
        shares[session] = share
        return share
    }

    /// Records the call, and keeps the share with the new options.
    ///
    /// - Parameters:
    ///   - session: The session.
    ///   - options: The options of the share.
    /// - Returns: The updated share.
    /// - Throws: ``SessionSharerFailure`` when the session has no share.
    func update(_ session: ULID, options: SessionShareOptions) async throws -> SessionShare {
        calls.append(.update(session, options))
        if shares[session] == nil {
            throw SessionSharerFailure(description: "no share of \(session.ulidString)")
        }
        let share = kept(Self.share(of: session, options: options))
        shares[session] = share
        return share
    }

    /// A share as the fake keeps it: private when ``keepsPrivate`` is true.
    ///
    /// - Parameter share: The share of the options of the call.
    /// - Returns: The share.
    private func kept(_ share: SessionShare) -> SessionShare {
        guard keepsPrivate else { return share }
        return SessionShare(url: share.url, anyoneWithLink: false, options: share.options, updatedAt: share.updatedAt)
    }

    /// Records the call, and removes the share.
    ///
    /// - Parameter session: The session.
    func stop(_ session: ULID) async throws {
        calls.append(.stop(session))
        shares[session] = nil
    }

    /// The share of a session.
    ///
    /// - Parameter session: The session.
    /// - Returns: The share, or `nil` when the session has none.
    func share(of session: ULID) async throws -> SessionShare? {
        reads.append(session)
        return shares[session]
    }

    /// The ids that ``yieldChange(of:)`` gives, and one more call in
    /// ``shareChangesCalls``.
    ///
    /// - Returns: The one stream of the fake. Give it to one reader only.
    nonisolated func shareChanges() -> AsyncStream<ULID> {
        shareChangesCallCount.withLock { $0 += 1 }
        return changes
    }

    /// The count of the calls of ``shareChanges()``.
    nonisolated var shareChangesCalls: Int {
        shareChangesCallCount.withLock { $0 }
    }

    /// Returns when the stream of ``shareChanges()`` ended: its reader
    /// stopped to read it.
    nonisolated func waitForTheEndOfTheShareChanges() async {
        for await _ in changesEnd {}
    }

    /// Yields a change of the share of a session that came from outside a
    /// call of the package.
    ///
    /// - Parameter session: The session whose share changed.
    nonisolated func yieldChange(of session: ULID) {
        changeContinuation.yield(session)
    }
}

/// A fake ``SessionSharer`` whose each call fails, also the read of a share
/// when ``failsRead`` is true. It has no ``SessionSharer/shareChanges()`` of
/// its own, so it gives the default.
struct FailingSessionSharer: SessionSharer {
    /// The error of each call.
    let failure: SessionSharerFailure

    /// True when the read of a share fails too.
    var failsRead = true

    /// The share that a read gives when ``failsRead`` is false.
    var readShare: SessionShare?

    /// Throws ``failure``.
    ///
    /// - Parameters:
    ///   - session: The session.
    ///   - options: The options of the share.
    /// - Returns: Never.
    /// - Throws: ``failure``.
    func share(_ session: ULID, options: SessionShareOptions) async throws -> SessionShare {
        throw failure
    }

    /// Throws ``failure``.
    ///
    /// - Parameters:
    ///   - session: The session.
    ///   - options: The options of the share.
    /// - Returns: Never.
    /// - Throws: ``failure``.
    func update(_ session: ULID, options: SessionShareOptions) async throws -> SessionShare {
        throw failure
    }

    /// Throws ``failure``.
    ///
    /// - Parameter session: The session.
    /// - Throws: ``failure``.
    func stop(_ session: ULID) async throws {
        throw failure
    }

    /// Gives ``readShare``, or throws ``failure`` when ``failsRead`` is true.
    ///
    /// - Parameter session: The session.
    /// - Returns: ``readShare``.
    /// - Throws: ``failure`` when ``failsRead`` is true.
    func share(of session: ULID) async throws -> SessionShare? {
        guard !failsRead else {
            throw failure
        }
        return readShare
    }
}
