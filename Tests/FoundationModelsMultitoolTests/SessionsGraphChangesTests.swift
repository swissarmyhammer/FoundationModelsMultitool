// `SessionsGraphChangesTests` — the behavioral suite of the `changes(after:)`
// subscription and the root `cursor` query of the `sessions` GraphQL endpoint
// (MT-10, task `^3xry2w9`).
//
// Each case registers its first sessions before it gets the endpoint, so the
// feed of the endpoint, which reads the events after it is made, sees only the
// changes that the case makes. A case reads the changes in order from a
// subscription, and proves that one action gave one change by the change of a
// later marker action. No case reads a clock.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for the `changes(after:)` subscription of the `sessions`
/// endpoint: the change of each action, the cursor, the resync, the alias,
/// and the one change log of a directory.
@Suite("SessionsGraphChangesTests", .timeLimit(.minutes(1)))
struct SessionsGraphChangesTests {

    // MARK: - Constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The subscription of each case, with every field of a change.
    private static let changesDocument =
        "subscription($after: String) { changes(after: $after) { cursor at added changed removed } }"

    /// The old names of the subscription `changes`. A document is strict, so
    /// the endpoint refuses each one.
    static let changesOldNames = ["sessionChanges", "sessionsChanges"]

    /// The tag that a tag case adds.
    private static let reviewTag = "review"

    /// The text of each message.
    private static let messageText = "The build is green again."

    /// The title that a marker action gives its session.
    private static let markerTitle = "Marker"

    /// The title that the rename case gives its session.
    private static let renameTitle = "Fix the API tests"

    /// The slug of ``renameTitle``.
    private static let renameSlug = "fix-the-api-tests"

    /// The recap that the recap case gives its session.
    private static let recap = "Fixed the two failing API tests; the CI run is green."

    /// The code of a subscription that cannot resume with no gap.
    private static let resyncRequired = "RESYNC_REQUIRED"

    /// The text between the epoch and the sequence number of a cursor.
    private static let cursorSeparator: Character = ":"

    // MARK: - Helpers

    /// One change of a response of the subscription.
    struct Change: Equatable {
        /// The cursor that resumes after the change.
        let cursor: String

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
                added: change["added"] as? [String] ?? [],
                changed: change["changed"] as? [String] ?? [],
                removed: change["removed"] as? [String] ?? [])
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

    /// Starts a subscription on `graph`.
    ///
    /// - Parameters:
    ///   - graph: The endpoint.
    ///   - cursor: The cursor to resume after.
    ///   - viewer: The client of the call, or `nil` for the agent.
    ///   - document: The subscription document, with the variable `$after`.
    /// - Returns: The subscription.
    /// - Throws: What the endpoint throws.
    static func subscribe(
        to graph: SessionsGraph, after cursor: String, viewer: GraphQLViewer? = .testClient,
        document: String = changesDocument
    ) async throws -> Subscription {
        let stream = try await graph.subscribe(
            query: document, variables: ["after": .string(cursor)], operationName: nil, viewer: viewer)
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

    /// The change of one session that a case expects.
    ///
    /// - Parameters:
    ///   - cursor: The cursor of the change, as the response gave it.
    ///   - added: The session that the change added, or `nil`.
    ///   - changed: The session that the change changed, or `nil`.
    ///   - removed: The session that the change removed, or `nil`.
    /// - Returns: The change.
    private static func change(
        cursor: String, added: ULID? = nil, changed: ULID? = nil, removed: ULID? = nil
    ) -> Change {
        Change(
            cursor: cursor, added: [added].compactMap { $0?.ulidString },
            changed: [changed].compactMap { $0?.ulidString }, removed: [removed].compactMap { $0?.ulidString })
    }

    /// A marker action: gives `marker` a new title, which changes it once.
    ///
    /// - Parameters:
    ///   - marker: The marker session.
    ///   - directory: The directory.
    /// - Throws: What the directory throws.
    private static func mark(_ marker: SessionSummary, in directory: InMemorySessionDirectory) async throws {
        _ = try await directory.setTitle(markerTitle, of: marker.id)
    }

    // MARK: - The change of each action

    /// One action on a target session, its mutation, and the target that its
    /// one change names as changed.
    struct ActionCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let name: String

        /// Makes the target ready before the endpoint exists, for example
        /// starts a turn so that a message waits in its queue.
        let prepare: @Sendable (ULID, InMemorySessionDirectory) throws -> Void

        /// The mutation document on the target.
        let mutation: @Sendable (ULID) -> String

        /// The name of the case in the test report.
        var testDescription: String { name }
    }

    /// Tag, send, pin and trash, each of which gives one change of its
    /// target.
    static let actionCases: [ActionCase] = [
        ActionCase(
            name: "tag",
            prepare: { _, _ in },
            mutation: { target in
                "mutation { tagSession(input: {id: \"\(target.ulidString)\", tags: [\"\(reviewTag)\"]}) { id } }"
            }),
        ActionCase(
            name: "send to a working session",
            prepare: { target, directory in try directory.startUserTurn(of: target) },
            mutation: { target in
                "mutation { sendMessage(input: {to: \"\(target.ulidString)\", message: \"\(messageText)\"}) "
                    + "{ outcome } }"
            }),
        ActionCase(
            name: "pin",
            prepare: { _, _ in },
            mutation: { target in
                "mutation { updateSession(input: {id: \"\(target.ulidString)\", pinned: true}) { id } }"
            }),
        ActionCase(
            name: "trash",
            prepare: { _, _ in },
            mutation: { target in "mutation { trashSession(input: {id: \"\(target.ulidString)\"}) { id } }" }),
    ]

    /// Each action gives one change that names its target, with a cursor
    /// after the cursor that the subscription resumed from; the next change
    /// is the change of the marker.
    @Test("tag, send, pin and trash each give one change with a newer cursor", arguments: actionCases)
    func eachActionGivesOneChange(_ action: ActionCase) async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary()
        let marker = Fixtures.summary()
        directory.register(target)
        directory.register(marker)
        try action.prepare(target.id, directory)
        let graph = SessionsGraph.endpoint(of: directory)
        let before = try await GraphQLReply.cursor(of: graph, viewer: .testClient)
        var subscription = try await Self.subscribe(to: graph, after: before)

        let reply = try await GraphQLReply.run(action.mutation(target.id), viewer: .testClient, on: graph)
        try await Self.mark(marker, in: directory)
        let first = try await subscription.nextChange()
        let second = try await subscription.nextChange()

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(first == Self.change(cursor: first.cursor, changed: target.id))
        #expect(second == Self.change(cursor: second.cursor, changed: marker.id))
        #expect(try Self.sequence(of: first.cursor) > Self.sequence(of: before))
        #expect(try Self.sequence(of: second.cursor) > Self.sequence(of: first.cursor))
    }

    // MARK: - The change of a restore and of an empty of the Trash

    /// The changes of one restore of the directory: one for its
    /// `stateChanged` event and one for its `putBack` event.
    private static let changesOfARestore = 2

    /// Moves each session in `sessions` to the Trash, before the endpoint
    /// exists.
    ///
    /// - Parameters:
    ///   - sessions: The sessions.
    ///   - directory: The directory.
    /// - Throws: What the directory throws.
    private static func trash(_ sessions: [SessionSummary], in directory: InMemorySessionDirectory) async throws {
        for session in sessions {
            _ = try await directory.trash(session.id, by: .user(clientID: GraphQLViewer.testClientId))
        }
    }

    /// The `putBack` event gives one `changed` entry of its session. A
    /// restore of the directory sends `stateChanged` and then `putBack`, thus
    /// the target has two changes, and the next change is the change of the
    /// marker.
    @Test("a restore gives one changed entry for its putBack event")
    func aRestoreGivesOneChangeForItsEvent() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary()
        let marker = Fixtures.summary()
        directory.register(target)
        directory.register(marker)
        try await Self.trash([target], in: directory)
        let graph = SessionsGraph.endpoint(of: directory)
        let before = try await GraphQLReply.cursor(of: graph, viewer: .testClient)
        var subscription = try await Self.subscribe(to: graph, after: before)

        _ = try await directory.putBack(target.id, by: .user(clientID: GraphQLViewer.testClientId))
        try await Self.mark(marker, in: directory)
        let changes = [
            try await subscription.nextChange(), try await subscription.nextChange(),
            try await subscription.nextChange(),
        ]

        #expect(
            changes == [
                Self.change(cursor: changes[0].cursor, changed: target.id),
                Self.change(cursor: changes[1].cursor, changed: target.id),
                Self.change(cursor: changes[2].cursor, changed: marker.id),
            ])
    }

    /// The `restoreSession` mutation gives the changes of the restore of the
    /// directory: each change has one `changed` entry, the target, and the
    /// next change is the change of the marker.
    @Test("restoreSession gives one changed entry of its session in each change")
    func theRestoreMutationGivesOneChangedEntry() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary()
        let marker = Fixtures.summary()
        directory.register(target)
        directory.register(marker)
        try await Self.trash([target], in: directory)
        let graph = SessionsGraph.endpoint(of: directory)
        let before = try await GraphQLReply.cursor(of: graph, viewer: .testClient)
        var subscription = try await Self.subscribe(to: graph, after: before)

        let reply = try await GraphQLReply.run(
            "mutation { restoreSession(input: {id: \"\(target.id.ulidString)\"}) { id } }",
            viewer: .testClient, on: graph)
        try await Self.mark(marker, in: directory)
        var changes: [Change] = []
        for _ in 0...Self.changesOfARestore {
            changes.append(try await subscription.nextChange())
        }

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(
            changes.map(\.changed)
                == Array(repeating: [target.id.ulidString], count: Self.changesOfARestore) + [[marker.id.ulidString]]
        )
    }

    /// The `deleted` event of an empty of the Trash gives one `removed`
    /// entry of its session: the session left the server. The next change is
    /// the change of the marker.
    @Test("emptyTrash gives one removed entry of each deleted session")
    func anEmptyTrashGivesOneRemovedEntry() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary()
        let marker = Fixtures.summary()
        directory.register(target)
        directory.register(marker)
        try await Self.trash([target], in: directory)
        let graph = SessionsGraph.endpoint(of: directory)
        let before = try await GraphQLReply.cursor(of: graph, viewer: .testClient)
        var subscription = try await Self.subscribe(to: graph, after: before)

        let reply = try await GraphQLReply.run(
            "mutation { emptyTrash(input: {}) { count } }", viewer: .testClient, on: graph)
        try await Self.mark(marker, in: directory)
        let first = try await subscription.nextChange()
        let second = try await subscription.nextChange()

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(first == Self.change(cursor: first.cursor, removed: target.id))
        #expect(second == Self.change(cursor: second.cursor, changed: marker.id))
    }

    // MARK: - The change of a message that waits

    /// A target that does not take a message at the send, and the outcome of
    /// the send to it.
    struct WaitingTargetCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let name: String

        /// True when the target is in memory. A live target works, thus the
        /// message waits in its queue. A recorded target is not live, thus
        /// the message waits in its inbox.
        let isLive: Bool

        /// The outcome of the send, as the response gives it.
        let outcome: String

        /// The name of the case in the test report.
        var testDescription: String { name }
    }

    /// A working target, which queues the message, and a recorded target,
    /// which writes it to its inbox.
    static let waitingTargetCases: [WaitingTargetCase] = [
        WaitingTargetCase(name: "working target", isLive: true, outcome: "QUEUED"),
        WaitingTargetCase(name: "recorded target", isLive: false, outcome: "SENT"),
    ]

    /// The query of the count of the unread messages of a session.
    private static let unreadQuery = "query($id: ID!) { session(id: $id) { unreadCount } }"

    /// Makes a target that does not take a message at the send, and adds it
    /// to `directory`.
    ///
    /// - Parameters:
    ///   - waiting: The case of the target.
    ///   - directory: The directory.
    /// - Returns: The summary of the target.
    /// - Throws: What the directory throws.
    private static func waitingTarget(
        _ waiting: WaitingTargetCase, in directory: InMemorySessionDirectory
    ) throws -> SessionSummary {
        var target = Fixtures.summary()
        target.isLive = waiting.isLive
        directory.register(target)
        if waiting.isLive {
            try directory.startUserTurn(of: target.id)
        }
        return target
    }

    /// The `sendMessage` mutation of one message to `target`.
    ///
    /// - Parameter target: The target session.
    /// - Returns: The mutation document.
    private static func sendMutation(to target: ULID) -> String {
        "mutation { sendMessage(input: {to: \"\(target.ulidString)\", message: \"\(messageText)\"}) { outcome } }"
    }

    /// A send to a target that does not take the message now gives one
    /// change of the target at the send, before the target takes the
    /// message: the next change is the change of the marker. The
    /// `unreadCount` of the target is then 1, so a client that reads the
    /// changes shows the current count.
    @Test(
        "a send to a waiting target gives a changed entry at the send, and unreadCount is then 1",
        arguments: waitingTargetCases)
    func aSendToAWaitingTargetGivesAChangeAtTheSend(_ waiting: WaitingTargetCase) async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = try Self.waitingTarget(waiting, in: directory)
        let marker = Fixtures.summary()
        directory.register(marker)
        let graph = SessionsGraph.endpoint(of: directory)
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: .testClient))

        let reply = try await GraphQLReply.run(Self.sendMutation(to: target.id), viewer: .testClient, on: graph)
        try await Self.mark(marker, in: directory)
        let changes = [try await subscription.nextChange(), try await subscription.nextChange()]
        let session = try await graph.execute(
            query: Self.unreadQuery, variables: ["id": .string(target.id.ulidString)], operationName: nil,
            viewer: .testClient)

        #expect(try reply.list("sendMessage").map { $0["outcome"] as? String } == [waiting.outcome])
        #expect(changes.map(\.changed) == [[target.id.ulidString], [marker.id.ulidString]])
        #expect(try GraphQLReply(json: session).object("session")["unreadCount"] as? Int == 1)
    }

    /// Each change of the Pinned or Recent list gives one change of its
    /// session (D118): an unpin, and a client that opens a session, which
    /// marks it as used. A second pin changes no list, thus it gives no
    /// change, and the next change is the change of the marker.
    @Test("an unpin and a use each give one change, and a second pin gives none")
    func eachChangeOfTheListsGivesOneChange() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let pinned = Fixtures.summary(pinnedAt: Fixtures.fixedDate)
        let used = Fixtures.summary()
        let marker = Fixtures.summary()
        directory.register(pinned)
        directory.register(used)
        directory.register(marker)
        let graph = SessionsGraph.endpoint(of: directory)
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: .testClient))

        let repin = try await GraphQLReply.run(
            "mutation { updateSession(input: {id: \"\(pinned.id.ulidString)\", pinned: true}) { id } }",
            viewer: .testClient, on: graph)
        let unpin = try await GraphQLReply.run(
            "mutation { updateSession(input: {id: \"\(pinned.id.ulidString)\", pinned: false}) { id } }",
            viewer: .testClient, on: graph)
        _ = try await directory.markUsed(used.id)
        try await Self.mark(marker, in: directory)
        let changes = [
            try await subscription.nextChange(), try await subscription.nextChange(),
            try await subscription.nextChange(),
        ]

        #expect(repin.codes.isEmpty, "errors: \(repin.messages)")
        #expect(unpin.codes.isEmpty, "errors: \(unpin.messages)")
        #expect(changes.map(\.changed) == [[pinned.id.ulidString], [used.id.ulidString], [marker.id.ulidString]])
    }

    /// A new recap comes as `factsChanged` (D206 (f)), thus it gives one
    /// `changed` entry of its session, and the next change is the change of
    /// the marker.
    @Test("a new recap gives one changed entry of its session")
    func aNewRecapGivesOneChange() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary()
        let marker = Fixtures.summary()
        directory.register(target)
        directory.register(marker)
        let graph = SessionsGraph.endpoint(of: directory)
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: .testClient))

        try directory.setRecap(of: target.id, Self.recap, at: Fixtures.fixedDate)
        try await Self.mark(marker, in: directory)
        let changes = [try await subscription.nextChange(), try await subscription.nextChange()]

        #expect(changes.map(\.changed) == [[target.id.ulidString], [marker.id.ulidString]])
    }

    /// A rename gives one change of its session, and the session then has
    /// the slug of the new title, thus a client that reads the changes keeps
    /// the slug of its list current.
    @Test("a rename gives a changed entry, and the session then has the new slug")
    func aRenameGivesAChangeAndTheNewSlug() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary()
        directory.register(target)
        let graph = SessionsGraph.endpoint(of: directory)
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: .testClient))
        let id = target.id.ulidString

        let rename = try await GraphQLReply.run(
            "mutation { updateSession(input: {id: \"\(id)\", title: \"\(Self.renameTitle)\"}) { id } }",
            viewer: .testClient, on: graph)
        let change = try await subscription.nextChange()
        let session = try await GraphQLReply.run(
            "{ session(id: \"\(id)\") { slug } }", viewer: .testClient, on: graph
        ).object("session")

        #expect(rename.codes.isEmpty, "errors: \(rename.messages)")
        #expect(change == Self.change(cursor: change.cursor, changed: target.id))
        #expect(session["slug"] as? String == Self.renameSlug)
    }

    /// A start gives the new root session as added (section 11.5), then the
    /// change of its first turn, each with a newer cursor.
    @Test("a start gives the new session as added, then the change of its first turn")
    func aStartGivesAddedThenTheTurn() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let graph = SessionsGraph.endpoint(of: directory)
        let before = try await GraphQLReply.cursor(of: graph, viewer: .testClient)
        var subscription = try await Self.subscribe(to: graph, after: before)

        let reply = try await GraphQLReply.run(
            "mutation { startSession(input: {agentId: \"\(Fixtures.agentID)\", message: \"\(Self.messageText)\"}) "
                + "{ id } }", viewer: .testClient, on: graph)
        let startedID = try #require(try reply.object("startSession")["id"] as? String)
        let started = try #require(ULID(ulidString: startedID))
        let added = try await subscription.nextChange()
        let turn = try await subscription.nextChange()

        #expect(added == Self.change(cursor: added.cursor, added: started))
        #expect(turn == Self.change(cursor: turn.cursor, changed: started))
        #expect(try Self.sequence(of: added.cursor) > Self.sequence(of: before))
        #expect(try Self.sequence(of: turn.cursor) > Self.sequence(of: added.cursor))
    }

    /// A fork gives the new session as added (D205): the directory sends
    /// `started` for the fork, with the kind `fork`.
    @Test("a fork gives the new session as added")
    func aForkGivesAdded() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let source = Fixtures.summary()
        directory.register(source)
        let graph = SessionsGraph.endpoint(of: directory)
        let before = try await GraphQLReply.cursor(of: graph, viewer: .testClient)
        var subscription = try await Self.subscribe(to: graph, after: before)

        let reply = try await GraphQLReply.run(
            "mutation { forkSession(input: {id: \"\(source.id.ulidString)\"}) { id } }", viewer: .testClient,
            on: graph)
        let forkID = try #require(try reply.object("forkSession")["id"] as? String)
        let fork = try #require(ULID(ulidString: forkID))
        let added = try await subscription.nextChange()

        #expect(added == Self.change(cursor: added.cursor, added: fork))
    }

    /// After a change, the root query `cursor` gives the cursor of that
    /// change.
    @Test("the root cursor query gives the cursor of the newest change")
    func theCursorQueryGivesTheNewestCursor() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let marker = Fixtures.summary()
        directory.register(marker)
        let graph = SessionsGraph.endpoint(of: directory)
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: .testClient))

        try await Self.mark(marker, in: directory)
        let change = try await subscription.nextChange()

        #expect(try await GraphQLReply.cursor(of: graph, viewer: .testClient) == change.cursor)
    }

    // MARK: - Resync

    /// A cursor that the endpoint cannot resume after with no gap.
    struct ResyncCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let name: String

        /// Makes the cursor, given the endpoint, its directory and one
        /// session of the directory.
        let cursor: @Sendable (SessionsGraph, InMemorySessionDirectory, SessionSummary) async throws -> String

        /// The name of the case in the test report.
        var testDescription: String { name }
    }

    /// A cursor of another epoch, and a future cursor.
    static let resyncCases: [ResyncCase] = [
        ResyncCase(name: "another epoch") { _, _, _ in
            try await GraphQLReply.cursor(
                of: SessionsGraph.endpoint(of: InMemorySessionDirectory()), viewer: .testClient)
        },
        ResyncCase(name: "in the future") { graph, _, _ in
            let current = try await GraphQLReply.cursor(of: graph, viewer: .testClient)
            let epoch = try #require(current.split(separator: cursorSeparator).first)
            return "\(epoch)\(cursorSeparator)\(try sequence(of: current) + 1)"
        },
    ]

    /// One more change than the 1 024 that the log kept before. The log
    /// (Extras `KeyedChangeLog`) keeps the newest change of each session and
    /// no count, so no number of changes makes a cursor too old.
    static let changesPastTheOldLog = 1025

    /// A client far behind gets the newest change of the session, and no
    /// `RESYNC_REQUIRED`: a change means "read the session again", so the
    /// older changes of the session carry nothing more.
    @Test("a cursor before more than 1 024 changes of one session gives its newest change, not RESYNC_REQUIRED")
    func aCursorFarBehindGivesTheNewestChange() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let session = Fixtures.summary()
        directory.register(session)
        let graph = SessionsGraph.endpoint(of: directory)
        let old = try await GraphQLReply.cursor(of: graph, viewer: .testClient)
        var live = try await Self.subscribe(to: graph, after: old)
        var newest: Change?
        // Each change is read before the next is made, so the feed of the
        // directory loses none.
        for index in 0..<Self.changesPastTheOldLog {
            _ = try await directory.setTitle("\(Self.markerTitle) \(index)", of: session.id)
            newest = try await live.nextChange()
        }

        var behind = try await Self.subscribe(to: graph, after: old)
        let first = try await behind.nextChange()

        #expect(first == newest)
    }

    /// A subscription after a cursor that the log cannot resume after gives
    /// one response with `RESYNC_REQUIRED`, and then ends.
    @Test("a cursor that cannot resume gives RESYNC_REQUIRED", arguments: resyncCases)
    func aCursorThatCannotResumeGivesResync(_ resync: ResyncCase) async throws {
        let directory = Fixtures.directoryWithLauncher()
        let session = Fixtures.summary()
        directory.register(session)
        let graph = SessionsGraph.endpoint(of: directory)
        let cursor = try await resync.cursor(graph, directory, session)

        var subscription = try await Self.subscribe(to: graph, after: cursor)
        let replies = try await subscription.remainingReplies()

        #expect(replies.map(\.codes) == [[Self.resyncRequired]])
    }

    // MARK: - The old names

    /// Each old name of `changes`: a document is strict, so the subscription
    /// does not start, and its one response is the correction that names
    /// `changes`.
    @Test("each old name of changes is refused with a correction that names changes", arguments: changesOldNames)
    func eachOldNameOfChangesIsRefused(_ oldName: String) async throws {
        let graph = SessionsGraph.endpoint(of: Fixtures.directoryWithLauncher())
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: .testClient),
            document: "subscription($after: String) { \(oldName)(after: $after) { cursor } }")

        let reply = try await subscription.nextReply()

        #expect(reply.refusesWrongName(correctingTo: "changes"), "errors: \(reply.messages)")
    }

    /// `since` is no argument of `changes`: the correction names `after`.
    @Test("changes refuses since with a correction that names after")
    func changesRefusesSince() async throws {
        let graph = SessionsGraph.endpoint(of: Fixtures.directoryWithLauncher())
        var subscription = try await Self.subscribe(
            to: graph, after: try await GraphQLReply.cursor(of: graph, viewer: .testClient),
            document: "subscription($after: String) { changes(since: $after) { cursor } }")

        let reply = try await subscription.nextReply()

        #expect(reply.refusesWrongName(correctingTo: GraphQLPage.afterArgument), "errors: \(reply.messages)")
    }

    // MARK: - One change log for each directory

    /// Two copies of the tool give endpoints with the same cursor, before a
    /// change and after it (EXTRAS-9 rule 1).
    @Test("two copies of the tool give endpoints with the same cursor")
    func copiesOfTheToolGiveTheSameCursor() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let marker = Fixtures.summary()
        directory.register(marker)
        let tool = try SessionsTool(directory: directory)
        let copy = tool
        let graph = try #require(tool.graphQLEndpoints.first as? SessionsGraph)
        let copiedGraph = try #require(copy.graphQLEndpoints.first as? SessionsGraph)
        let before = try await GraphQLReply.cursor(of: graph, viewer: .testClient)
        var subscription = try await Self.subscribe(to: graph, after: before)

        try await Self.mark(marker, in: directory)
        let change = try await subscription.nextChange()

        #expect(try await GraphQLReply.cursor(of: copiedGraph, viewer: .testClient) == change.cursor)
        #expect(try await GraphQLReply.cursor(of: graph, viewer: .testClient) == change.cursor)
        #expect(before != change.cursor)
    }

    // MARK: - The elicitation events

    /// The session of each elicitation event.
    private static let elicitationSessionID = ULID()

    /// The id of the item of each elicitation event.
    private static let elicitationID = ULID()

    /// One event of each elicitation case of the directory, each of the
    /// session ``elicitationSessionID``. The open time is the reference date:
    /// no case reads a clock.
    static let elicitationEvents: [SessionDirectoryEvent] = [
        .elicitationOpened(
            PendingElicitation(
                id: elicitationID,
                kind: .question(
                    ElicitationRequest(
                        message: "Open the page.", elicitationId: elicitationID,
                        url: URL(filePath: "/elicitation"))),
                sessionId: elicitationSessionID, agentPath: [], source: .model,
                openedAt: Date(timeIntervalSinceReferenceDate: 0), sensitive: false, state: .open)),
        .elicitationStateChanged(id: elicitationID, sessionId: elicitationSessionID, state: .waitsForCompletion),
        .elicitationClosed(
            id: elicitationID, sessionId: elicitationSessionID, state: .answered, reason: .answered),
    ]

    /// An elicitation event changes its session, with no lookup, so that a
    /// client reads the session again.
    @Test("an elicitation event gives one change of its session", arguments: elicitationEvents)
    func anElicitationEventChangesItsSession(_ event: SessionDirectoryEvent) {
        let change = event.sessionChange

        #expect(change.sessionID == Self.elicitationSessionID)
        #expect(change.kind == .changed)
    }
}
