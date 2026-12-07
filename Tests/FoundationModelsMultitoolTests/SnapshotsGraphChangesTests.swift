// `SnapshotsGraphChangesTests` — the behavioral suite of the `changes(after:)`
// subscription and the root `cursor` query of the `snapshots` GraphQL endpoint
// (MT-13, task `^mts9mtv`).
//
// Each case makes its own temporary git repository and its own `SnapshotStore`
// in a temporary folder, and opens two session keys on the store as
// `SnapshotHook` does on `SessionStart`. A case reads the changes in order
// from a subscription, and proves that one action gave one change by the
// change of a later marker checkpoint. No case reads a clock.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the `changes(after:)` subscription of the `snapshots`
/// endpoint: the change of each checkpoint, the cursor, the resync, the
/// alias, the one change log of a store, and the filters of a subscription.
@Suite("SnapshotsGraphChangesTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct SnapshotsGraphChangesTests {

    // MARK: - Constants

    /// The name of each temporary folder of a test. Thus a leaked folder is
    /// traceable to this suite.
    private static let testDirectoryName = "SnapshotsGraphChangesTests"

    /// The session ID of the first session of a test.
    private static let firstSessionId = "session-one"

    /// The session key that the stub resolver gives for ``firstSessionId``.
    private static let firstSessionKey = "lineage-one"

    /// The session ID of the second session of a test.
    private static let secondSessionId = "session-two"

    /// The session key that the stub resolver gives for ``secondSessionId``.
    private static let secondSessionKey = "lineage-two"

    /// A session key that the stub resolver does not know.
    private static let unknownSessionKey = "lineage-unknown"

    /// The owner of ``unknownSessionKey`` on the store.
    private static let unknownSessionId = "session-unknown"

    /// The ID of a device of the user.
    private static let deviceClientId = "client-device"

    /// A device of the user, which sees each session.
    private static let deviceViewer = GraphQLViewer(clientId: deviceClientId, trust: .userDevice)

    /// The file that the base commit holds.
    private static let baseFile = "base.txt"

    /// The index of the first checkpoint of a session.
    private static let firstIndex = 1

    /// The capacity of the change log of a resync case: one change.
    private static let smallCapacity = 1

    /// The subscription of each case, with every field of a change.
    private static let changesDocument =
        "subscription($after: String, $sessionId: ID) { changes(after: $after, sessionId: $sessionId) "
        + "{ cursor at sessionId owner added changed removed } }"

    /// The one session key that the two sessions of a shared-key case open:
    /// two sessions that stand in one working directory.
    private static let sharedSessionKey = "lineage-shared"

    /// The session key of each session of a shared-key case, by session ID.
    private static let sharedKeys = [firstSessionId: sharedSessionKey, secondSessionId: sharedSessionKey]

    /// The `checkpoint` query of the owner of one index of a session.
    private static let checkpointOwnerQuery =
        "query($sessionId: ID!, $index: Int!) { checkpoint(sessionId: $sessionId, index: $index) { id owner } }"

    /// The subscription with the alias `snapshotChanges` of `changes`.
    private static let aliasDocument =
        "subscription($after: String) { snapshotChanges(after: $after) { cursor sessionId added changed removed } }"

    /// The `checkpoint` query of one index of a session.
    private static let checkpointQuery =
        "query($sessionId: ID!, $index: Int!) { checkpoint(sessionId: $sessionId, index: $index) { id } }"

    /// The `rollbackTimeline` mutation.
    private static let rollbackMutation =
        "mutation($input: RollbackTimelineInput!) { rollbackTimeline(input: $input) { id } }"

    /// The code of a subscription that cannot resume with no gap.
    private static let resyncRequired = "RESYNC_REQUIRED"

    /// The text between the epoch and the sequence number of a cursor.
    private static let cursorSeparator: Character = ":"

    // MARK: - Helpers

    /// One change of a response of the subscription.
    struct Change: Equatable {
        /// The cursor that resumes after the change.
        let cursor: String

        /// The session whose timeline changed.
        let sessionId: String

        /// The session that made the checkpoint.
        let owner: String

        /// The ids that the change added.
        let added: [String]

        /// The ids that the change changed.
        let changed: [String]

        /// The ids that the change removed.
        let removed: [String]
    }

    /// The responses of one subscription, read in order.
    struct Subscription {
        /// The iterator of the responses.
        var responses: AsyncThrowingStream<String, Error>.AsyncIterator

        /// Reads the next response.
        ///
        /// - Returns: The response.
        /// - Throws: The error that ends the stream, or an error when the
        ///   stream ends or the response is not a JSON object.
        mutating func nextReply() async throws -> GraphQLReply {
            try GraphQLReply(json: try #require(try await responses.next()))
        }

        /// Reads the next change at the response key `key`.
        ///
        /// - Parameter key: The response key: `changes`, or the alias that
        ///   the document wrote.
        /// - Returns: The change.
        /// - Throws: An error when the response has no change at `key`.
        mutating func nextChange(at key: String = "changes") async throws -> Change {
            let reply = try await nextReply()
            #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
            let change = try reply.object(key)
            return Change(
                cursor: try #require(change["cursor"] as? String),
                sessionId: try #require(change["sessionId"] as? String),
                owner: try #require(change["owner"] as? String),
                added: try #require(change["added"] as? [String]),
                changed: try #require(change["changed"] as? [String]),
                removed: try #require(change["removed"] as? [String]))
        }

        /// Reads each response until the stream ends.
        ///
        /// - Returns: The responses.
        /// - Throws: The error that ends the stream, or an error when a
        ///   response is not a JSON object.
        mutating func remainingReplies() async throws -> [GraphQLReply] {
            var replies: [GraphQLReply] = []
            while let json = try await responses.next() {
                replies.append(try GraphQLReply(json: json))
            }
            return replies
        }
    }

    /// Two open session keys over one temporary repository, and the store
    /// that holds them.
    struct Fixture {
        /// The repository whose work tree the store records.
        let repository: TemporaryGitRepository

        /// The store of the test.
        let store: SnapshotStore

        /// Makes a repository with one base commit, a store, and the keys of
        /// ``firstSessionId`` and ``secondSessionId`` open on it.
        ///
        /// - Parameter keys: The session key of each session, by session ID.
        /// - Throws: What the repository or the store throws.
        init(keys: [String: String] = stubKeys) async throws {
            repository = try TemporaryGitRepository()
            try repository.write("base\n", to: baseFile)
            _ = try repository.commit(message: "base")
            store = SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: testDirectoryName))
            for (owner, key) in keys {
                try await store.open(sessionKey: key, owner: owner, workingDirectory: repository.workDirectory)
            }
        }

        /// Changes the work tree, and takes a manual checkpoint of a session.
        ///
        /// - Parameters:
        ///   - owner: The session ID.
        ///   - key: The session key of the session.
        /// - Returns: The index of the new checkpoint.
        /// - Throws: What the repository or the store throws, or an error when
        ///   the store makes no checkpoint.
        @discardableResult
        func take(owner: String, key: String) async throws -> Int {
            try repository.write("\(UUID().uuidString)\n", to: "\(UUID().uuidString).txt")
            let checkpoint = try await store.take(sessionKey: key, owner: owner, trigger: .manual(label: nil))
            return try #require(checkpoint).index
        }

        /// Takes a manual checkpoint of the first session.
        ///
        /// - Returns: The index of the new checkpoint.
        /// - Throws: What ``take(owner:key:)`` throws.
        @discardableResult
        func takeFirst() async throws -> Int {
            try await take(owner: firstSessionId, key: firstSessionKey)
        }

        /// Takes a manual checkpoint of the second session.
        ///
        /// - Returns: The index of the new checkpoint.
        /// - Throws: What ``take(owner:key:)`` throws.
        @discardableResult
        func takeSecond() async throws -> Int {
            try await take(owner: secondSessionId, key: secondSessionKey)
        }
    }

    /// The session key of each session of the stub resolvers, by session ID.
    private static let stubKeys = [firstSessionId: firstSessionKey, secondSessionId: secondSessionKey]

    /// The endpoint over the store of `fixture`.
    ///
    /// - Parameters:
    ///   - fixture: The fixture.
    ///   - capacity: The capacity of the change log of the store.
    ///   - keys: The session key of each session the host knows, by session
    ///     ID. The default is the stub resolver.
    ///   - hostSessions: The host session of each owner of the store. The
    ///     default maps none.
    ///   - storeOwners: The live owner of the store of each host session.
    ///     The default maps none.
    ///   - accessSource: The access source of the host. The default is none.
    ///   - directory: The session directory of the host. The default is none.
    /// - Returns: The endpoint.
    private static func graph(
        of fixture: Fixture, capacity: Int = SnapshotsGraph.changeLogCapacity, keys: [String: String] = stubKeys,
        hostSessions: [String: String] = [:], storeOwners: [String: String] = [:],
        accessSource: (any SessionAccessSource)? = nil, directory: (any SessionDirectory)? = nil
    ) -> SnapshotsGraph {
        SnapshotsGraph(
            store: fixture.store, sessionKey: { keys[$0] }, hostSession: { hostSessions[$0] },
            storeOwner: { storeOwners[$0] }, accessSource: accessSource, directory: directory,
            changeLogCapacity: capacity)
    }

    /// The `id` of one checkpoint, from the query `checkpoint`.
    ///
    /// - Parameters:
    ///   - index: The index of the checkpoint.
    ///   - sessionId: The session ID.
    ///   - graph: The endpoint.
    /// - Returns: The id.
    /// - Throws: An error when the response has no checkpoint.
    private static func checkpointId(
        _ index: Int, of sessionId: String = firstSessionId, on graph: SnapshotsGraph
    ) async throws -> String {
        let variables: [String: Map] = ["sessionId": .string(sessionId), "index": .number(Number(index))]
        let reply = try await GraphQLReply.run(
            checkpointQuery, variables: variables, viewer: Self.deviceViewer, on: graph)
        return try #require(try reply.object("checkpoint")["id"] as? String)
    }

    /// Starts a subscription on `graph`.
    ///
    /// - Parameters:
    ///   - graph: The endpoint.
    ///   - cursor: The cursor to resume after.
    ///   - sessionId: The session whose changes the subscription asks for, or
    ///     `nil` for each session.
    ///   - viewer: The client of the call, or `nil` for the agent.
    ///   - document: The subscription document, with the variable `$after`.
    /// - Returns: The subscription.
    /// - Throws: What the endpoint throws.
    private static func subscribe(
        to graph: SnapshotsGraph, after cursor: String, sessionId: String? = nil,
        viewer: GraphQLViewer? = deviceViewer, document: String = changesDocument
    ) async throws -> Subscription {
        var variables: [String: Map] = ["after": .string(cursor)]
        variables["sessionId"] = sessionId.map(Map.string)
        let stream = try await graph.subscribe(
            query: document, variables: variables, operationName: nil, viewer: viewer)
        return Subscription(responses: stream.makeAsyncIterator())
    }

    /// The sequence number of a cursor, the part after its epoch.
    ///
    /// - Parameter cursor: The cursor.
    /// - Returns: The sequence number.
    /// - Throws: An error when the cursor has no sequence number.
    private static func sequence(of cursor: String) throws -> UInt64 {
        try #require(cursor.split(separator: cursorSeparator).last.flatMap { UInt64($0) })
    }

    /// The change of one new checkpoint that a case expects.
    ///
    /// - Parameters:
    ///   - cursor: The cursor of the change, as the response gave it.
    ///   - sessionId: The session of the checkpoint.
    ///   - owner: The session that made the checkpoint, or `nil` for
    ///     `sessionId`.
    ///   - id: The id of the checkpoint.
    /// - Returns: The change.
    private static func added(
        cursor: String, sessionId: String = firstSessionId, owner: String? = nil, id: String
    ) -> Change {
        Change(
            cursor: cursor, sessionId: sessionId, owner: owner ?? sessionId, added: [id], changed: [], removed: [])
    }

    // MARK: - The change of each checkpoint

    /// One action on the first session that makes one checkpoint.
    struct ActionCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let name: String

        /// Makes the checkpoint through the endpoint or the store.
        let act: @Sendable (Fixture, SnapshotsGraph) async throws -> Void

        /// The name of the case in the test report.
        var testDescription: String { name }
    }

    /// A take on the store, and a rollback through the endpoint.
    static let actionCases: [ActionCase] = [
        ActionCase(name: "take") { fixture, _ in try await fixture.takeFirst() },
        ActionCase(name: "rollback") { _, graph in
            let input: Map = ["sessionId": .string(firstSessionId), "index": .number(Number(firstIndex))]
            let reply = try await GraphQLReply.run(
                rollbackMutation, variables: ["input": input], viewer: Self.deviceViewer, on: graph)
            #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        },
    ]

    /// Each action gives one change that adds the new checkpoint, whose id is
    /// the id that `checkpoint` gives, with a cursor after the cursor that the
    /// subscription resumed from; the next change is the marker checkpoint.
    @Test("a take or a rollback gives one change that adds the checkpoint", arguments: actionCases)
    func eachActionGivesOneChange(_ action: ActionCase) async throws {
        let fixture = try await Fixture()
        try await fixture.takeFirst()
        try await fixture.takeFirst()
        let graph = Self.graph(of: fixture)
        let before = try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer)
        var subscription = try await Self.subscribe(to: graph, after: before)

        try await action.act(fixture, graph)
        let marker = try await fixture.takeFirst()
        let first = try await subscription.nextChange()
        let second = try await subscription.nextChange()

        let newId = try await Self.checkpointId(marker - 1, on: graph)
        let markerId = try await Self.checkpointId(marker, on: graph)
        #expect(first == Self.added(cursor: first.cursor, id: newId))
        #expect(second == Self.added(cursor: second.cursor, id: markerId))
        #expect(newId == "\(Self.firstSessionId):\(marker - 1)")
        #expect(try Self.sequence(of: first.cursor) > Self.sequence(of: before))
        #expect(try Self.sequence(of: second.cursor) > Self.sequence(of: first.cursor))
    }

    /// After a change, the root query `cursor` gives the cursor of that
    /// change.
    @Test("the root cursor query gives the cursor of the newest change")
    func theCursorQueryGivesTheNewestCursor() async throws {
        let fixture = try await Fixture()
        let graph = Self.graph(of: fixture)
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer))

        try await fixture.takeFirst()
        let change = try await subscription.nextChange()

        #expect(try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer) == change.cursor)
    }

    /// `changes(after:)` with the cursor of a change gives only the later
    /// changes.
    @Test("changes after a cursor gives only the later changes")
    func changesAfterACursorGivesOnlyLaterChanges() async throws {
        let fixture = try await Fixture()
        let graph = Self.graph(of: fixture)
        var live = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer))
        try await fixture.takeFirst()
        let earlier = try await live.nextChange()
        let later = try await fixture.takeFirst()
        _ = try await live.nextChange()

        var resumed = try await Self.subscribe(to: graph, after: earlier.cursor)
        let change = try await resumed.nextChange()

        #expect(change.added == [try await Self.checkpointId(later, on: graph)])
    }

    /// A checkpoint of a session key that the host does not know gives no
    /// change: the next change is the marker checkpoint.
    @Test("a checkpoint of an unknown session key gives no change")
    func anUnknownSessionKeyGivesNoChange() async throws {
        let fixture = try await Fixture(
            keys: Self.stubKeys.merging([Self.unknownSessionId: Self.unknownSessionKey]) { known, _ in known })
        let graph = Self.graph(of: fixture)
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer))

        try await fixture.take(owner: Self.unknownSessionId, key: Self.unknownSessionKey)
        let marker = try await fixture.takeFirst()
        let change = try await subscription.nextChange()

        #expect(change.added == [try await Self.checkpointId(marker, on: graph)])
    }

    // MARK: - Resync

    /// A cursor that the endpoint cannot resume after with no gap.
    struct ResyncCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let name: String

        /// Makes the cursor, given the fixture and its endpoint, whose change
        /// log holds one change.
        let cursor: @Sendable (Fixture, SnapshotsGraph) async throws -> String

        /// The name of the case in the test report.
        var testDescription: String { name }
    }

    /// A too-old cursor, a cursor of another epoch, and a future cursor.
    static let resyncCases: [ResyncCase] = [
        ResyncCase(name: "too old") { fixture, graph in
            let old = try await GraphQLReply.cursor(of: graph, viewer: deviceViewer)
            var subscription = try await subscribe(to: graph, after: old)
            // One change more than the log holds. Each change is read before
            // the next is made.
            for _ in 0...smallCapacity {
                try await fixture.takeFirst()
                _ = try await subscription.nextChange()
            }
            return old
        },
        ResyncCase(name: "another epoch") { _, _ in
            try await GraphQLReply.cursor(of: graph(of: try await Fixture()), viewer: deviceViewer)
        },
        ResyncCase(name: "in the future") { _, graph in
            let current = try await GraphQLReply.cursor(of: graph, viewer: deviceViewer)
            let epoch = try #require(current.split(separator: cursorSeparator).first)
            return "\(epoch)\(cursorSeparator)\(try sequence(of: current) + 1)"
        },
    ]

    /// A subscription after a cursor that the log cannot resume after gives
    /// one response with `RESYNC_REQUIRED`, and then ends.
    @Test("a cursor that cannot resume gives RESYNC_REQUIRED", arguments: resyncCases)
    func aCursorThatCannotResumeGivesResync(_ resync: ResyncCase) async throws {
        let fixture = try await Fixture()
        let graph = Self.graph(of: fixture, capacity: Self.smallCapacity)
        let cursor = try await resync.cursor(fixture, graph)

        var subscription = try await Self.subscribe(to: graph, after: cursor)
        let replies = try await subscription.remainingReplies()

        #expect(replies.map(\.codes) == [[Self.resyncRequired]])
    }

    // MARK: - The alias

    /// `snapshotChanges` is an alias of `changes`: the subscription runs, and
    /// the response reports the rewrite.
    @Test("snapshotChanges works through the alias")
    func snapshotChangesWorksThroughTheAlias() async throws {
        let fixture = try await Fixture()
        let graph = Self.graph(of: fixture)
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer),
            document: Self.aliasDocument)

        let index = try await fixture.takeFirst()
        let reply = try await subscription.nextReply()

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(reply.rewrote("snapshotChanges", to: "changes"))
        let change = try reply.object("snapshotChanges")
        #expect(change["added"] as? [String] == [try await Self.checkpointId(index, on: graph)])
    }

    // MARK: - One change log for each store

    /// Two snapshots capabilities over one store give endpoints with the same
    /// cursor, before a change and after it (EXTRAS-9 rule 1).
    @Test("two SnapshotsCapability values over one store give the same cursor")
    func twoCapabilitiesGiveTheSameCursor() async throws {
        let fixture = try await Fixture(keys: [Self.firstSessionId: Self.firstSessionId])
        let graph = try #require(SnapshotsCapability(store: fixture.store).graphQLEndpoints.first as? SnapshotsGraph)
        let other = try #require(SnapshotsCapability(store: fixture.store).graphQLEndpoints.first as? SnapshotsGraph)
        let before = try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer)
        let otherBefore = try await GraphQLReply.cursor(of: other, viewer: Self.deviceViewer)
        var subscription = try await Self.subscribe(to: graph, after: before)

        try await fixture.take(owner: Self.firstSessionId, key: Self.firstSessionId)
        let change = try await subscription.nextChange()

        #expect(otherBefore == before)
        #expect(try await GraphQLReply.cursor(of: other, viewer: Self.deviceViewer) == change.cursor)
        #expect(try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer) == change.cursor)
        #expect(before != change.cursor)
    }

    // MARK: - Filters

    /// A subscription that names a session gets only the changes of that
    /// session.
    @Test("a subscription with a sessionId gets only the changes of that session")
    func aSessionIdGivesOnlyThatSession() async throws {
        let fixture = try await Fixture()
        let graph = Self.graph(of: fixture)
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer),
            sessionId: Self.secondSessionId)

        try await fixture.takeFirst()
        let index = try await fixture.takeSecond()
        let change = try await subscription.nextChange()

        let id = try await Self.checkpointId(index, of: Self.secondSessionId, on: graph)
        #expect(change == Self.added(cursor: change.cursor, sessionId: Self.secondSessionId, id: id))
    }

    /// An external client gets no change of a session that it does not own,
    /// while a device of the user gets it.
    @Test("an external client receives no change of a session that it does not own")
    func anExternalClientGetsOnlyItsSessions() async throws {
        let fixture = try await Fixture()
        let graph = Self.graph(of: fixture)
        let before = try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer)
        var external = try await Self.subscribe(
            to: graph, after: before, viewer: GraphQLViewer.external(owning: [Self.secondSessionId]))
        var device = try await Self.subscribe(to: graph, after: before)

        try await fixture.takeFirst()
        try await fixture.takeSecond()
        let externalChange = try await external.nextChange()
        let deviceChanges = [try await device.nextChange(), try await device.nextChange()]

        #expect(externalChange.sessionId == Self.secondSessionId)
        #expect(deviceChanges.map(\.sessionId) == [Self.firstSessionId, Self.secondSessionId])
        #expect(externalChange.cursor == deviceChanges.last?.cursor)
    }

    /// An external client also gets the changes of a session that its
    /// connection started and that another client owns now, and no change
    /// of another session.
    @Test("an external client receives the changes of a session that its connection started")
    func anExternalClientGetsTheSessionsItStarted() async throws {
        let fixture = try await Fixture()
        let graph = Self.graph(of: fixture)
        let before = try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer)
        var external = try await Self.subscribe(
            to: graph, after: before, viewer: GraphQLViewer.external(started: [Self.secondSessionId]))

        try await fixture.takeFirst()
        try await fixture.takeSecond()
        let externalChange = try await external.nextChange()

        #expect(externalChange.sessionId == Self.secondSessionId)
    }

    /// The client gets the change before a different client takes the
    /// session, and no change of the session after that. Its other changes
    /// continue.
    @Test("an external client that loses a session receives no later change of it")
    func aLostSessionGivesNoLaterChange() async throws {
        let fixture = try await Fixture()
        let access = ChangingSessionAccess([Self.firstSessionId, Self.secondSessionId])
        let graph = Self.graph(of: fixture, accessSource: access)
        let before = try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer)
        var external = try await Self.subscribe(to: graph, after: before, viewer: access.viewer)

        try await fixture.takeFirst()
        let first = try await external.nextChange()
        access.set([Self.secondSessionId])
        try await fixture.takeFirst()
        try await fixture.takeSecond()
        let next = try await external.nextChange()

        #expect(first.sessionId == Self.firstSessionId)
        #expect(next.sessionId == Self.secondSessionId)
    }

    // MARK: - Sessions that share one key

    /// Two sessions in one working directory share one session key. A take of
    /// either one gives one change to EACH session of the key, and each change
    /// names the session that made the checkpoint as its owner.
    @Test("a take on a shared key gives a change to each session of the key, with its owner")
    func aTakeOnASharedKeyGivesEachSessionAChange() async throws {
        let fixture = try await Fixture(keys: Self.sharedKeys)
        let graph = Self.graph(of: fixture, keys: Self.sharedKeys)
        let before = try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer)
        var all = try await Self.subscribe(to: graph, after: before)
        var second = try await Self.subscribe(to: graph, after: before, sessionId: Self.secondSessionId)

        let index = try await fixture.take(owner: Self.firstSessionId, key: Self.sharedSessionKey)
        let changes = [try await all.nextChange(), try await all.nextChange()]
        let secondChange = try await second.nextChange()

        let firstId = try await Self.checkpointId(index, of: Self.firstSessionId, on: graph)
        let secondId = try await Self.checkpointId(index, of: Self.secondSessionId, on: graph)
        // The fan-out goes in the order of the session IDs.
        #expect(
            changes == [
                Self.added(cursor: changes[0].cursor, owner: Self.firstSessionId, id: firstId),
                Self.added(
                    cursor: changes[1].cursor, sessionId: Self.secondSessionId, owner: Self.firstSessionId,
                    id: secondId),
            ])
        #expect(
            secondChange
                == Self.added(
                    cursor: secondChange.cursor, sessionId: Self.secondSessionId, owner: Self.firstSessionId,
                    id: secondId))
    }

    /// The `owner` of a checkpoint names the session that made it, read
    /// through either session of the shared key.
    @Test("a checkpoint of a shared key names its owner through each session")
    func aCheckpointOfASharedKeyNamesItsOwner() async throws {
        let fixture = try await Fixture(keys: Self.sharedKeys)
        let graph = Self.graph(of: fixture, keys: Self.sharedKeys)

        let index = try await fixture.take(owner: Self.secondSessionId, key: Self.sharedSessionKey)

        for sessionId in [Self.firstSessionId, Self.secondSessionId] {
            let variables: [String: Map] = ["sessionId": .string(sessionId), "index": .number(Number(index))]
            let reply = try await GraphQLReply.run(
                Self.checkpointOwnerQuery, variables: variables, viewer: Self.deviceViewer, on: graph)
            #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
            #expect(try reply.object("checkpoint")["owner"] as? String == Self.secondSessionId)
        }
    }

    /// A client that sees only one session of a shared key gets the checkpoints
    /// of the hidden session with no owner, in the query and in the change. The
    /// owner of its own checkpoint stays.
    @Test("an external client gets no owner that it cannot see")
    func aHiddenOwnerIsNull() async throws {
        let fixture = try await Fixture(keys: Self.sharedKeys)
        let graph = Self.graph(of: fixture, keys: Self.sharedKeys)
        let viewer = GraphQLViewer.external(owning: [Self.firstSessionId])
        let stream = try await graph.subscribe(
            query: "subscription { changes { owner } }", variables: [:], operationName: nil, viewer: viewer)
        var responses = stream.makeAsyncIterator()

        var owners: [String?] = []
        for owner in [Self.secondSessionId, Self.firstSessionId] {
            let index = try await fixture.take(owner: owner, key: Self.sharedSessionKey)
            let change = try GraphQLReply(json: try #require(try await responses.next()))
            owners.append(try change.object("changes")["owner"] as? String)
            let variables: [String: Map] = [
                "sessionId": .string(Self.firstSessionId), "index": .number(Number(index)),
            ]
            let reply = try await GraphQLReply.run(
                Self.checkpointOwnerQuery, variables: variables, viewer: viewer, on: graph)
            #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
            owners.append(try reply.object("checkpoint")["owner"] as? String)
        }

        #expect(owners == [nil, nil, Self.firstSessionId, Self.firstSessionId])
    }

    /// The number of sessions of each chain of a visibility case: a root session,
    /// its subagent, and the subagent of that one.
    private static let depths = 3

    /// A root session, its subagent, and the subagent of that one, in a directory.
    ///
    /// - Parameter directory: The directory that gets the sessions.
    /// - Returns: The sessions, the root session first.
    private static func chain(in directory: InMemorySessionDirectory) -> [SessionSummary] {
        var chain: [SessionSummary] = []
        for _ in 0..<depths {
            let parent = chain.last
            let session = SessionsToolFixtures.summary(
                kind: parent == nil ? .root : .subagent, parentID: parent?.id)
            directory.register(session)
            chain.append(session)
        }
        return chain
    }

    /// The client owns one root session. The folder has the checkpoints of that
    /// session, of a hidden root session, and of a subagent and a subagent of a
    /// subagent of each one. The `snapshots` endpoint gives each owner that
    /// `session(id:)` gives to the same client, and no other one.
    @Test("an external client gets each owner that the sessions endpoint shows", arguments: [false, true])
    func theOwnerFollowsTheSessionsEndpoint(isOwnedRoot: Bool) async throws {
        let directory = InMemorySessionDirectory()
        let chains = [Self.chain(in: directory), Self.chain(in: directory)]
        let root = chains[0][0].id.ulidString
        let viewer = GraphQLViewer.external(owning: [root])
        let keys = Dictionary(
            uniqueKeysWithValues: chains.joined().map { ($0.id.ulidString, Self.sharedSessionKey) })
        let fixture = try await Fixture(keys: keys)
        let sessions = SessionsGraph.endpoint(of: directory)
        for maker in chains[isOwnedRoot ? 0 : 1].map(\.id.ulidString) {
            // The live owner of the root session is the maker, so the rollback
            // has the maker as its owner too.
            let graph = Self.graph(of: fixture, keys: keys, storeOwners: [root: maker], directory: directory)
            let shown = try await GraphQLReply.run(
                "query($id: ID!) { session(id: $id) { id } }", variables: ["id": .string(maker)], viewer: viewer,
                on: sessions)
            let expected = shown.isNull("session") ? nil : maker
            #expect((expected != nil) == isOwnedRoot)
            let cursor = try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer)
            let stream = try await graph.subscribe(
                query: "subscription($after: String, $id: ID) { changes(after: $after, sessionId: $id) { owner } }",
                variables: ["after": .string(cursor), "id": .string(root)], operationName: nil, viewer: viewer)
            var responses = stream.makeAsyncIterator()

            let index = try await fixture.take(owner: maker, key: Self.sharedSessionKey)
            let change = try GraphQLReply(json: try #require(try await responses.next()))
            let query = try await GraphQLReply.run(
                Self.checkpointOwnerQuery,
                variables: ["sessionId": .string(root), "index": .number(Number(index))], viewer: viewer, on: graph)
            let list = try await GraphQLReply.run(
                "query($id: ID!) { checkpoints(sessionId: $id) { owner } }", variables: ["id": .string(root)],
                viewer: viewer, on: graph)
            let rollback = try await GraphQLReply.run(
                "mutation($input: RollbackTimelineInput!) { rollbackTimeline(input: $input) { owner } }",
                variables: ["input": ["sessionId": .string(root), "index": 0]], viewer: viewer, on: graph)
            // The next turn starts after the change of the rollback.
            let rollbackChange = try GraphQLReply(json: try #require(try await responses.next()))

            #expect(try change.object("changes")["owner"] as? String == expected)
            #expect(try query.object("checkpoint")["owner"] as? String == expected)
            #expect(try list.list("checkpoints").last?["owner"] as? String == expected)
            #expect(try rollback.object("rollbackTimeline")["owner"] as? String == expected)
            #expect(try rollbackChange.object("changes")["owner"] as? String == expected)
        }
    }

    /// The client owns a root session, and can see its subagent, the subagent of
    /// that one, and a session that the root session started in a different
    /// folder. It reads only the timeline of the session that it owns, with and
    /// without the directory: the timeline of the other folder has the files of
    /// hidden sessions.
    @Test("the session directory opens no timeline to an external client", arguments: [false, true])
    func theDirectoryOpensNoTimeline(hasDirectory: Bool) async throws {
        let directory = InMemorySessionDirectory()
        let chain = Self.chain(in: directory)
        let started = SessionsToolFixtures.summary(startedBy: chain[0].id)
        directory.register(started)
        let root = chain[0].id.ulidString
        let others = (chain.dropFirst() + [started]).map(\.id.ulidString)
        var keys = Dictionary(uniqueKeysWithValues: chain.map { ($0.id.ulidString, Self.sharedSessionKey) })
        keys[started.id.ulidString] = Self.secondSessionKey
        let fixture = try await Fixture(keys: keys)
        let graph = Self.graph(of: fixture, keys: keys, directory: hasDirectory ? directory : nil)
        let viewer = GraphQLViewer.external(owning: [root])
        let sessions = SessionsGraph.endpoint(of: directory)
        var external = try await graph.subscribe(
            query: "subscription { changes { sessionId } }", variables: [:], operationName: nil, viewer: viewer
        ).makeAsyncIterator()

        // The last checkpoint is of the root session, so its change comes last.
        for maker in others + [root] {
            let index = try await fixture.take(owner: maker, key: try #require(keys[maker]))
            for id in [maker, root] {
                let variables: [String: Map] = ["sessionId": .string(id), "index": .number(Number(index))]
                let list = try await GraphQLReply.run(
                    "query($sessionId: ID!) { checkpoints(sessionId: $sessionId) { index } }",
                    variables: ["sessionId": .string(id)], viewer: viewer, on: graph)
                let one = try await GraphQLReply.run(
                    Self.checkpointQuery, variables: variables, viewer: viewer, on: graph)
                let isReadable = id == root
                #expect(try list.list("checkpoints").isEmpty == !isReadable)
                if !isReadable { #expect(one.isNull("checkpoint")) }
            }
            let shown = try await GraphQLReply.run(
                "query($id: ID!) { session(id: $id) { id } }", variables: ["id": .string(maker)], viewer: viewer,
                on: sessions)
            #expect(!shown.isNull("session"))
        }
        // Each take of the shared key gives one change to the root session.
        for _ in chain {
            let change = try GraphQLReply(json: try #require(try await external.next()))
            #expect(try change.object("changes")["sessionId"] as? String == root)
        }
    }

    /// A read of the directory that fails is a fault of the machine. The client
    /// then sees less, and the query gives its answer.
    @Test("a directory that fails gives no owner to an external client, and the checkpoint stays")
    func aFailedDirectoryGivesNoOwner() async throws {
        let backing = InMemorySessionDirectory()
        let chain = Self.chain(in: backing)
        let (root, subagent) = (chain[0].id.ulidString, chain[1].id.ulidString)
        let keys = [root: Self.sharedSessionKey, subagent: Self.sharedSessionKey]
        let fixture = try await Fixture(keys: keys)
        let failure = SessionReadFailure()
        let graph = Self.graph(
            of: fixture, keys: keys, directory: ForwardingSessionDirectory(backing: backing, readFailure: failure))
        var device = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer))
        let index = try await fixture.take(owner: subagent, key: Self.sharedSessionKey)
        // The feed read the directory before it gave the change.
        _ = try await device.nextChange()

        var owners: [String?] = []
        for fails in [true, false] {
            if fails { failure.arm() }
            let reply = try await GraphQLReply.run(
                Self.checkpointOwnerQuery,
                variables: ["sessionId": .string(root), "index": .number(Number(index))],
                viewer: .external(owning: [root]), on: graph)
            #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
            owners.append(try reply.object("checkpoint")["owner"] as? String)
        }

        #expect(!failure.isWaiting)
        #expect(owners == [nil, subagent])
    }

    // MARK: - Host sessions over Router sessions

    /// The host session that two Router sessions serve: the first, and the
    /// one that replaced it on a switch of the model.
    private static let hostSessionId = "host-session"

    /// The key of the host session, which both Router sessions open.
    private static let hostKeys = [hostSessionId: sharedSessionKey]

    /// The two Router sessions, as owners of the store, by session ID.
    private static let routerKeys = [firstSessionId: sharedSessionKey, secondSessionId: sharedSessionKey]

    /// The host session of each Router session.
    private static let hostOfRouter = [firstSessionId: hostSessionId, secondSessionId: hostSessionId]

    /// Two Router owners of one key that map to one host session give ONE
    /// change of each take, under the host session, whose owner is the host
    /// session; the checkpoint names the host session as its owner too.
    @Test("two Router owners of one host session give one change under the host session")
    func twoRouterOwnersOfOneHostSessionGiveOneChange() async throws {
        let fixture = try await Fixture(keys: Self.routerKeys)
        let graph = Self.graph(of: fixture, keys: Self.hostKeys, hostSessions: Self.hostOfRouter)
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer))

        let index = try await fixture.take(owner: Self.secondSessionId, key: Self.sharedSessionKey)
        let marker = try await fixture.take(owner: Self.firstSessionId, key: Self.sharedSessionKey)
        let change = try await subscription.nextChange()
        let next = try await subscription.nextChange()

        let id = try await Self.checkpointId(index, of: Self.hostSessionId, on: graph)
        let markerId = try await Self.checkpointId(marker, of: Self.hostSessionId, on: graph)
        #expect(change == Self.added(cursor: change.cursor, sessionId: Self.hostSessionId, id: id))
        #expect(next == Self.added(cursor: next.cursor, sessionId: Self.hostSessionId, id: markerId))
        let variables: [String: Map] = ["sessionId": .string(Self.hostSessionId), "index": .number(Number(index))]
        let reply = try await GraphQLReply.run(
            Self.checkpointOwnerQuery, variables: variables, viewer: Self.deviceViewer, on: graph)
        #expect(try reply.object("checkpoint")["owner"] as? String == Self.hostSessionId)
    }

    /// After a switch of the model, only the replacement Router session owns
    /// the key. A rollback through the host session acts as that live owner,
    /// and the new checkpoint names the host session as its owner.
    @Test("a rollback through the host session works when only the replacement owns the key")
    func aRollbackThroughTheHostSessionActsAsTheLiveOwner() async throws {
        let fixture = try await Fixture(keys: Self.routerKeys)
        try await fixture.take(owner: Self.firstSessionId, key: Self.sharedSessionKey)
        await fixture.store.release(sessionKey: Self.sharedSessionKey, owner: Self.firstSessionId)
        let graph = Self.graph(
            of: fixture, keys: Self.hostKeys, hostSessions: Self.hostOfRouter,
            storeOwners: [Self.hostSessionId: Self.secondSessionId])

        let input: Map = ["sessionId": .string(Self.hostSessionId), "index": .number(0)]
        let reply = try await GraphQLReply.run(
            "mutation($input: RollbackTimelineInput!) { rollbackTimeline(input: $input) { id owner } }",
            variables: ["input": input], viewer: Self.deviceViewer, on: graph)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        let checkpoint = try reply.object("rollbackTimeline")
        #expect(checkpoint["id"] as? String == "\(Self.hostSessionId):2")
        #expect(checkpoint["owner"] as? String == Self.hostSessionId)
    }
}
