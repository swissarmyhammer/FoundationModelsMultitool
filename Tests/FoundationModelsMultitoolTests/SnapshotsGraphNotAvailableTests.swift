// `SnapshotsGraphNotAvailableTests` — the `snapshots` endpoint and its group
// for a session whose snapshots are not available (card ^bybmrt0): after a
// working-directory mismatch or a timeline conflict, each field for that
// session gives the coded `SNAPSHOTS_NOT_AVAILABLE` with its cause, as the
// verb `list` does, and never a snapshot of another owner of the key.
//
// In the mismatch case, a first session has the key open in one work tree
// with two checkpoints, and a second session of the same key opens it from
// another work tree. In the conflict case, a second store on the same store
// folder moves the timeline, and a rollback of the session meets the
// conflict. The state can also change after the check: during a read of the
// timeline or of a diff, or while a subscription runs. Each test uses the
// fixture of `SnapshotsGraphTests`. No test reads a clock or waits for time to
// pass.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the `snapshots` endpoint and group of a session in
/// the not-available state.
@Suite("SnapshotsGraphNotAvailableTests", .ownsTemporaryDirectories)
struct SnapshotsGraphNotAvailableTests {

    /// The suite whose fixture these tests use.
    private typealias Base = SnapshotsGraphTests

    /// The session that opens the key of the fixture from another work tree.
    private static let otherTreeSession = "session-other-tree"

    /// The session that moves the timeline of the key from a second store.
    private static let otherWriter = "session-other-writer"

    /// The file that the second store of the conflict case adds.
    private static let otherWriterFile = "other-writer.txt"

    /// The code of the refusal.
    private static let notAvailableCode = "SNAPSHOTS_NOT_AVAILABLE"

    /// The index of the baseline: a rollback to it removes each file of the
    /// checkpoints.
    private static let baselineIndex = 0

    /// The selection of each snapshot that a test reads.
    private static let selection = "{ id sessionId index trigger files }"

    /// The `snapshots` query of the session of the call.
    private static let listQuery = "{ snapshots { items \(selection) } }"

    /// The `snapshots` query of a named session.
    private static let namedListQuery =
        "query($sessionId: ID) { snapshots(sessionId: $sessionId) { items \(selection) } }"

    /// The `snapshot` query of one id, with the diff of each file.
    private static let showQuery = "query($id: ID!) { snapshot(id: $id) { index files changes { path diff } } }"

    /// The old root query `checkpoints` of a session.
    private static let checkpointsQuery = "query($sessionId: ID!) { checkpoints(sessionId: $sessionId) \(selection) }"

    /// The `rollbackSnapshot` mutation.
    private static let rollbackMutation =
        "mutation($input: RollbackSnapshotInput!) { rollbackSnapshot(input: $input) \(selection) }"

    /// The `takeSnapshot` mutation.
    private static let takeMutation = "mutation($input: TakeSnapshotInput!) { takeSnapshot(input: $input) \(selection) }"

    /// The subscription of the changes after a cursor, of the session of the
    /// call.
    private static let changesSubscription =
        "subscription($after: String) { changes(after: $after) { cursor added } }"

    /// The subscription of the session of each change after a cursor.
    private static let sessionsSubscription = "subscription($after: String) { changes(after: $after) { sessionId } }"

    /// The number of snapshots that the case of a subscription with no
    /// session takes.
    private static let takes = 2

    /// The `list` of the group on the composed endpoint `sah`.
    private static let composedList = "{ snapshots { list { items \(selection) } } }"

    /// The `rollbackSnapshot` of the group on the composed endpoint `sah`.
    private static let composedRollback =
        "mutation($input: RollbackSnapshotInput!) { snapshots { rollbackSnapshot(input: $input) \(selection) } }"

    /// The subscription of the changes after a cursor, of a named session.
    private static let namedChangesSubscription =
        "subscription($after: String, $sessionId: ID) { changes(after: $after, sessionId: $sessionId) "
        + "{ cursor added } }"

    /// The session that has the key open beside the session of a running
    /// subscription, and takes a snapshot.
    private static let otherOwner = "session-other-owner"

    /// The file that ``otherOwner`` adds.
    private static let otherOwnerFile = "other-owner.txt"

    /// The host session of the model switch: the session that the host knows,
    /// whose live owner of the store is a Router session.
    private static let hostSessionId = "session-of-the-host"

    /// A Router session of the host session that a later switch of the model
    /// replaced: it is not an owner of the store.
    private static let replacedRouter = "session-of-a-replaced-router"

    /// The Router session that is the live owner of the store for the host
    /// session.
    private static let liveRouter = "session-of-the-live-router"

    /// The causes of the not-available state that each test runs with.
    private static let causes: [SnapshotUnavailableCause] = [.workingDirectoryMismatch, .timelineConflict]

    // MARK: - Setup

    /// One store whose key has checkpoints, and one session of the key whose
    /// snapshots are not available.
    private struct Setup {
        /// The fixture: the store, the endpoint, and the work tree that holds
        /// the checkpoints.
        let fixture: Base.Fixture

        /// The session whose snapshots are not available.
        let session: String

        /// The cursor of the endpoint from before the checkpoints.
        let cursor: String

        /// The cause of the not-available state.
        let cause: SnapshotUnavailableCause

        /// The endpoint of the group for ``session``: the session of the call.
        var groupEndpoint: any GraphQLEndpoint {
            fixture.graph.catalogGroup.endpoint(session)
        }

        /// The id of a checkpoint of ``session``.
        ///
        /// - Parameter index: The index of the checkpoint.
        /// - Returns: The id.
        func id(of index: Int) -> String {
            "\(session):\(index)"
        }

        /// Tells if the work tree that holds the checkpoints still has the
        /// file of the first checkpoint: a rollback to the baseline removes it.
        var keepsTheFirstFile: Bool {
            FileManager.default.fileExists(
                atPath: fixture.repository.workDirectory.appendingPathComponent(Base.firstFile).path)
        }
    }

    /// Makes the setup of a cause.
    ///
    /// - Parameter cause: The cause of the not-available state.
    /// - Returns: The setup.
    /// - Throws: What the repository, the store or the endpoint throws.
    private static func setup(_ cause: SnapshotUnavailableCause) async throws -> Setup {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        let cursor = try await GraphQLReply.cursor(of: fixture.graph)
        try await Base.makeTwoCheckpoints(in: fixture)
        let session =
            cause == .workingDirectoryMismatch
            ? try await openFromAnotherTree(fixture) : try await meetATimelineConflict(ConflictTarget(fixture))
        return Setup(fixture: fixture, session: session, cursor: cursor, cause: cause)
    }

    /// Opens the key of `fixture` for ``otherTreeSession`` from another work
    /// tree, on the same store. The open fails with a working-directory
    /// mismatch.
    ///
    /// - Parameter fixture: The fixture whose key the session opens.
    /// - Returns: The session.
    /// - Throws: What the repository throws, or an error when the open does
    ///   not fail with the mismatch.
    private static func openFromAnotherTree(_ fixture: Base.Fixture) async throws -> String {
        let otherTree = try TemporaryGitRepository()
        await #expect(throws: SnapshotError.workingDirectoryMismatch) {
            try await fixture.store.open(
                sessionKey: Base.sessionKey, owner: otherTreeSession, workingDirectory: otherTree.workDirectory)
        }
        return otherTreeSession
    }

    /// What a timeline conflict of the session of a fixture needs, as values
    /// that a resolver closure can hold.
    private struct ConflictTarget: Sendable {
        /// The store whose session meets the conflict.
        let store: SnapshotStore

        /// The folder that holds the shadow repositories of ``store``.
        let storeDirectory: URL

        /// The work tree that ``store`` records.
        let workDirectory: URL

        /// Takes the values of a fixture.
        ///
        /// - Parameter fixture: The fixture.
        init(_ fixture: Base.Fixture) {
            store = fixture.store
            storeDirectory = fixture.storeDirectory
            workDirectory = fixture.repository.workDirectory
        }
    }

    /// Moves the timeline of the key from a second store on the same store
    /// folder, and then rolls the session of the target back: the rollback
    /// meets the conflict.
    ///
    /// - Parameter target: The store and the folders of the fixture.
    /// - Returns: The session of the fixture.
    /// - Throws: What the file system or the stores throw.
    @discardableResult
    private static func meetATimelineConflict(_ target: ConflictTarget) async throws -> String {
        let otherStore = SnapshotStore(directory: target.storeDirectory)
        try await otherStore.open(
            sessionKey: Base.sessionKey, owner: otherWriter, workingDirectory: target.workDirectory)
        try "other\n".write(
            to: target.workDirectory.appendingPathComponent(otherWriterFile), atomically: true, encoding: .utf8)
        _ = try await otherStore.take(sessionKey: Base.sessionKey, owner: otherWriter, trigger: .manual(label: nil))
        await #expect(throws: SnapshotError.timelineConflict) {
            try await target.store.rollback(sessionKey: Base.sessionKey, owner: Base.sessionId, to: Base.firstIndex)
        }
        return Base.sessionId
    }

    /// Tells if a reply is the refusal of the cause of a setup: one error,
    /// `SNAPSHOTS_NOT_AVAILABLE`, with the message that names the cause.
    ///
    /// - Parameters:
    ///   - reply: The reply.
    ///   - setup: The setup.
    /// - Returns: `true` for that refusal.
    private static func isRefusal(_ reply: GraphQLReply, of setup: Setup) -> Bool {
        reply.codes == [notAvailableCode]
            && reply.messages == [SnapshotsGraphError.notAvailable(cause: setup.cause).message]
    }

    /// The `RollbackSnapshotInput` of the baseline of the session of a setup.
    ///
    /// - Parameter setup: The setup.
    /// - Returns: The variables of the mutation.
    private static func baselineRollback(of setup: Setup) -> [String: Map] {
        ["input": ["id": .string(setup.id(of: baselineIndex))]]
    }

    // MARK: - The queries

    /// The group's `list` for the session gives the refusal, and no snapshot.
    @Test("the group's list of a not-available session gives SNAPSHOTS_NOT_AVAILABLE", arguments: causes)
    func theGroupListIsRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)

        let reply = try await GraphQLReply.run(Self.listQuery, on: setup.groupEndpoint)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// `snapshots(sessionId:)` that names the session gives the refusal.
    @Test("snapshots that names a not-available session gives SNAPSHOTS_NOT_AVAILABLE", arguments: causes)
    func theNamedListIsRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)

        let reply = try await GraphQLReply.run(
            Self.namedListQuery, variables: ["sessionId": .string(setup.session)], on: setup.fixture.graph)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// The group's `show` of an id of the session, with the diffs of
    /// `Snapshot.changes`, gives the refusal.
    @Test("the group's show of a not-available session gives SNAPSHOTS_NOT_AVAILABLE", arguments: causes)
    func theGroupShowIsRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)

        let reply = try await GraphQLReply.run(
            Self.showQuery, variables: ["id": .string(setup.id(of: Base.firstIndex))], on: setup.groupEndpoint)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// The old root query `checkpoints` of the session gives the refusal.
    @Test("checkpoints of a not-available session gives SNAPSHOTS_NOT_AVAILABLE", arguments: causes)
    func theOldCheckpointsQueryIsRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)

        let reply = try await GraphQLReply.run(
            Self.checkpointsQuery, variables: ["sessionId": .string(setup.session)], on: setup.fixture.graph)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// The group's `cursor` for the session gives the refusal.
    @Test("the group's cursor of a not-available session gives SNAPSHOTS_NOT_AVAILABLE", arguments: causes)
    func theGroupCursorIsRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)

        let reply = try await GraphQLReply.run("{ cursor }", on: setup.groupEndpoint)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    // MARK: - The subscription

    /// The group's subscription of the changes for the session gives the
    /// refusal, and not the changes of the checkpoints of the key.
    @Test("the group's changes of a not-available session gives SNAPSHOTS_NOT_AVAILABLE", arguments: causes)
    func theGroupChangesAreRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)
        var responses = try await setup.groupEndpoint.subscribe(
            query: Self.changesSubscription, variables: ["after": .string(setup.cursor)], operationName: nil,
            viewer: nil
        ).makeAsyncIterator()

        let reply = try GraphQLReply(json: try #require(try await responses.next()))

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// A subscription that started while the snapshots of the session were
    /// available gives the refusal for a change that comes after the session
    /// opened its key from another work tree.
    @Test(
        "a running subscription refuses a change after its session is not available", arguments: [true, false])
    func aRunningSubscriptionIsRefused(namesItsSession: Bool) async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        try await fixture.store.open(
            sessionKey: Base.sessionKey, owner: Self.otherOwner, workingDirectory: fixture.repository.workDirectory)
        let setup = Setup(
            fixture: fixture, session: Base.sessionId, cursor: try await GraphQLReply.cursor(of: fixture.graph),
            cause: .workingDirectoryMismatch)
        var variables: [String: Map] = ["after": .string(setup.cursor)]
        variables["sessionId"] = namesItsSession ? .string(setup.session) : nil
        var responses = try await setup.groupEndpoint.subscribe(
            query: Self.namedChangesSubscription, variables: variables, operationName: nil, viewer: nil
        ).makeAsyncIterator()
        let otherTree = try TemporaryGitRepository()
        await #expect(throws: SnapshotError.workingDirectoryMismatch) {
            try await fixture.store.open(
                sessionKey: Base.sessionKey, owner: setup.session, workingDirectory: otherTree.workDirectory)
        }
        try fixture.repository.write("other\n", to: Self.otherOwnerFile)
        _ = try await fixture.store.take(
            sessionKey: Base.sessionKey, owner: Self.otherOwner, trigger: .manual(label: nil))

        let reply = try GraphQLReply(json: try #require(try await responses.next()))

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    // MARK: - A state that changes during a read

    /// Makes a fixture with two checkpoints, whose session meets its
    /// timeline conflict later, during a read.
    ///
    /// - Returns: The setup.
    /// - Throws: What the repository, the store or the endpoint throws.
    private static func setupBeforeAConflict() async throws -> Setup {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        let cursor = try await GraphQLReply.cursor(of: fixture.graph)
        try await Base.makeTwoCheckpoints(in: fixture)
        return Setup(fixture: fixture, session: Base.sessionId, cursor: cursor, cause: .timelineConflict)
    }

    /// A timeline conflict that the session meets after the check, while the
    /// endpoint reads the timeline, gives the refusal, and not the list. The
    /// `hostSession` resolver runs during that read, so it makes the
    /// conflict there.
    @Test("a conflict during the read of the timeline gives SNAPSHOTS_NOT_AVAILABLE")
    func aConflictDuringTheTimelineReadIsRefused() async throws {
        let setup = try await Self.setupBeforeAConflict()
        let target = ConflictTarget(setup.fixture)
        let graph = SnapshotsGraph(
            store: setup.fixture.store, sessionKey: { _ in Base.sessionKey },
            hostSession: { _ in
                _ = try? await Self.meetATimelineConflict(target)
                return nil
            })

        let reply = try await GraphQLReply.run(
            Self.namedListQuery, variables: ["sessionId": .string(setup.session)], on: graph)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// A timeline conflict that the session meets while the endpoint reads a
    /// diff of `Snapshot.changes` gives the refusal, and not the diff.
    @Test("a conflict during the read of a diff gives SNAPSHOTS_NOT_AVAILABLE")
    func aConflictDuringADiffReadIsRefused() async throws {
        let setup = try await Self.setupBeforeAConflict()
        let target = ConflictTarget(setup.fixture)
        let graph = SnapshotsGraph(
            store: setup.fixture.store, sessionKey: { _ in Base.sessionKey },
            diff: { _, _, _ in
                try await Self.meetATimelineConflict(target)
                return "diff"
            })

        let reply = try await GraphQLReply.run(
            Self.showQuery, variables: ["id": .string(setup.id(of: Base.firstIndex))], on: graph)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// A diff of a snapshot of a replaced Router id is refused also when the
    /// snapshots of the live owner of its host session become not available
    /// during the read of the diff.
    @Test("a diff of a replaced Router id refuses its host session after the read")
    func aDiffOfAReplacedRouterChecksTheHostSession() async throws {
        let setup = try await Self.setupBeforeAConflict()
        let store = setup.fixture.store
        let otherTree = try TemporaryGitRepository()
        let otherDirectory = otherTree.workDirectory
        let graph = SnapshotsGraph(
            store: store, sessionKey: { _ in Base.sessionKey },
            hostSession: { owner in owner == Self.replacedRouter ? Self.hostSessionId : nil },
            storeOwner: { session in session == Self.hostSessionId ? Self.liveRouter : nil },
            diff: { _, _, _ in
                await #expect(throws: SnapshotError.workingDirectoryMismatch) {
                    try await store.open(
                        sessionKey: Base.sessionKey, owner: Self.liveRouter, workingDirectory: otherDirectory)
                }
                return "diff"
            })
        let replaced = Setup(
            fixture: setup.fixture, session: Self.replacedRouter, cursor: setup.cursor, cause: setup.cause)

        let reply = try await GraphQLReply.run(
            Self.showQuery, variables: ["id": .string(replaced.id(of: Base.firstIndex))], on: graph)

        #expect(reply.codes.contains("SNAPSHOTS_NOT_AVAILABLE"), "codes: \(reply.codes)")
        withExtendedLifetime(otherTree) {}
    }

    /// Whether the host of a test forgot its session.
    private final class HostMemory: Sendable {
        /// The state, behind a lock: the resolvers of one call can run at
        /// once.
        let forgot = Mutex(false)
    }

    /// A timeline conflict during the read of a diff gives the refusal also
    /// when the host forgets the session during that read: the check after the
    /// read takes the session key of the snapshot, and does not ask the host
    /// for it again.
    @Test("a diff read refuses its key also when the host forgot the session during the read")
    func aDiffReadChecksTheKeyOfItsSnapshot() async throws {
        let setup = try await Self.setupBeforeAConflict()
        let target = ConflictTarget(setup.fixture)
        let memory = HostMemory()
        let graph = SnapshotsGraph(
            store: setup.fixture.store,
            sessionKey: { _ in memory.forgot.withLock { $0 } ? nil : Base.sessionKey },
            diff: { _, _, _ in
                try await Self.meetATimelineConflict(target)
                memory.forgot.withLock { $0 = true }
                return "diff"
            })

        let reply = try await GraphQLReply.run(
            Self.showQuery, variables: ["id": .string(setup.id(of: Base.firstIndex))], on: graph)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    // MARK: - The session of the call after a model switch

    /// The endpoint of the group after a switch of the model: the session of
    /// the call is the Router session, which is the live owner of the store,
    /// and the host knows the key of its own session only.
    ///
    /// - Parameter setup: The setup whose session is the Router session.
    /// - Returns: The endpoint.
    private static func endpointAfterAModelSwitch(of setup: Setup) -> any GraphQLEndpoint {
        let router = setup.session
        let graph = SnapshotsGraph(
            store: setup.fixture.store,
            sessionKey: { session in session == hostSessionId ? Base.sessionKey : nil },
            hostSession: { owner in owner == router ? hostSessionId : nil },
            storeOwner: { session in session == hostSessionId ? router : nil })
        return graph.catalogGroup.endpoint(router)
    }

    /// The group's `cursor` for a Router session of a host session whose
    /// snapshots are not available gives the refusal.
    @Test("the cursor of a Router session maps to its host session before the check", arguments: causes)
    func theCursorOfARouterSessionIsRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)

        let reply = try await GraphQLReply.run("{ cursor }", on: Self.endpointAfterAModelSwitch(of: setup))

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// The group's subscription for a Router session of a host session whose
    /// snapshots are not available gives the refusal.
    @Test("the changes of a Router session map to its host session before the check", arguments: causes)
    func theChangesOfARouterSessionAreRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)
        var responses = try await Self.endpointAfterAModelSwitch(of: setup).subscribe(
            query: Self.changesSubscription, variables: ["after": .string(setup.cursor)], operationName: nil,
            viewer: nil
        ).makeAsyncIterator()

        let reply = try GraphQLReply(json: try #require(try await responses.next()))

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// The `snapshots` query that names a Router session that a later switch
    /// of the model replaced gives the refusal when the snapshots of the live
    /// owner of its host session are not available, whether the host has a key
    /// for the Router id or not.
    @Test(
        "snapshots that names a replaced Router id of a not-available session gives SNAPSHOTS_NOT_AVAILABLE",
        arguments: causes, [true, false])
    func theNamedRouterSessionIsRefused(cause: SnapshotUnavailableCause, hasAKey: Bool) async throws {
        let setup = try await Self.setup(cause)
        let liveRouter = setup.session
        let graph = SnapshotsGraph(
            store: setup.fixture.store,
            sessionKey: { session in
                session == Self.hostSessionId || (hasAKey && session == Self.replacedRouter) ? Base.sessionKey : nil
            },
            hostSession: { owner in
                owner == liveRouter || owner == Self.replacedRouter ? Self.hostSessionId : nil
            },
            storeOwner: { session in session == Self.hostSessionId ? liveRouter : nil })

        let reply = try await GraphQLReply.run(
            Self.namedListQuery, variables: ["sessionId": .string(Self.replacedRouter)], on: graph)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    // MARK: - A subscription with no session

    /// A subscription that names no session, with no session of the call,
    /// gives no change of a session whose snapshots are not available. It
    /// still gives the changes of each other session.
    @Test("a subscription with no session gives no change of a not-available session")
    func aSubscriptionWithNoSessionDropsTheNotAvailableSession() async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        try await fixture.store.open(
            sessionKey: Base.sessionKey, owner: Self.otherOwner, workingDirectory: fixture.repository.workDirectory)
        let cursor = try await GraphQLReply.cursor(of: fixture.graph)
        let otherTree = try TemporaryGitRepository()
        await #expect(throws: SnapshotError.workingDirectoryMismatch) {
            try await fixture.store.open(
                sessionKey: Base.sessionKey, owner: Base.sessionId, workingDirectory: otherTree.workDirectory)
        }
        var responses = try await fixture.graph.subscribe(
            query: Self.sessionsSubscription, variables: ["after": .string(cursor)], operationName: nil, viewer: nil
        ).makeAsyncIterator()
        for file in [Self.otherOwnerFile, Self.otherWriterFile] {
            try fixture.repository.write("other\n", to: file)
            _ = try await fixture.store.take(
                sessionKey: Base.sessionKey, owner: Self.otherOwner, trigger: .manual(label: nil))
        }

        var sessions: [String] = []
        for _ in 0..<Self.takes {
            let reply = try GraphQLReply(json: try #require(try await responses.next()))
            sessions.append(try #require(try reply.object("changes")["sessionId"] as? String))
        }

        #expect(sessions == Array(repeating: Self.otherOwner, count: Self.takes))
    }

    // MARK: - The mutations

    /// The group's `rollbackSnapshot` of an id of the session gives the
    /// refusal.
    @Test("the group's rollbackSnapshot of a not-available session gives SNAPSHOTS_NOT_AVAILABLE", arguments: causes)
    func theGroupRollbackIsRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)

        let reply = try await GraphQLReply.run(
            Self.rollbackMutation, variables: Self.baselineRollback(of: setup), on: setup.groupEndpoint)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// The group's `rollbackSnapshot` of an id of the session changes no
    /// file of the work tree that holds the checkpoints.
    @Test("the group's rollbackSnapshot of a not-available session changes no file", arguments: causes)
    func theGroupRollbackChangesNoFile(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)

        _ = try await GraphQLReply.run(
            Self.rollbackMutation, variables: Self.baselineRollback(of: setup), on: setup.groupEndpoint)

        #expect(setup.keepsTheFirstFile)
    }

    /// The group's `takeSnapshot` for the session gives the refusal.
    @Test("the group's takeSnapshot of a not-available session gives SNAPSHOTS_NOT_AVAILABLE", arguments: causes)
    func theGroupTakeIsRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)
        let input: Map = ["sessionId": .string(setup.session), "label": .string(Base.firstLabel)]

        let reply = try await GraphQLReply.run(Self.takeMutation, variables: ["input": input], on: setup.groupEndpoint)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    // MARK: - The composed endpoint

    /// Runs a document on the composed endpoint `sah` of the group, for the
    /// session of a setup.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - variables: The values of the variables of the document.
    ///   - setup: The setup.
    /// - Returns: The reply.
    /// - Throws: The error of the composition or of the run.
    private static func runComposed(
        _ document: String, variables: [String: Map] = [:], on setup: Setup
    ) async throws -> GraphQLReply {
        let composed = try ComposedGraphQLEndpoint(
            groups: [setup.fixture.graph.catalogGroup], gate: .rootRunWithNoHostRule)
        return try await GraphQLReply.run(
            document, variables: variables,
            on: composed.with(session: setup.session, gate: .rootRunWithNoHostRule))
    }

    /// `snapshots { list }` on the composed endpoint `sah` for the session
    /// gives the refusal.
    @Test("the composed list of a not-available session gives SNAPSHOTS_NOT_AVAILABLE", arguments: causes)
    func theComposedListIsRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)

        let reply = try await Self.runComposed(Self.composedList, on: setup)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    /// `snapshots { rollbackSnapshot }` on the composed endpoint `sah` for an
    /// id of the session gives the refusal.
    @Test("the composed rollbackSnapshot of a not-available session gives SNAPSHOTS_NOT_AVAILABLE", arguments: causes)
    func theComposedRollbackIsRefused(cause: SnapshotUnavailableCause) async throws {
        let setup = try await Self.setup(cause)

        let reply = try await Self.runComposed(
            Self.composedRollback, variables: Self.baselineRollback(of: setup), on: setup)

        #expect(Self.isRefusal(reply, of: setup), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }
}
