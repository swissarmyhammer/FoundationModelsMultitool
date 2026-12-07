// `SessionsGraphHiddenSessionTests` — an external client learns nothing about
// a session that it cannot see, from a filter or from a subscription of the
// `sessions` endpoint (task `^aphff0e`).
//
// The cases of a filter compare the full answers of two directories: one with
// the hidden session and one without it. The cases of `externalSessionChanges`
// read one event for each change that the host sends. Each case fixes the order
// of its events: it reads the event of one action before the next action, or it
// ends with the event of a marker action. No case reads a clock.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for the filters and the subscriptions of the `sessions`
/// endpoint with a session that the client cannot see.
@Suite("SessionsGraphHiddenSessionTests", .timeLimit(.minutes(1)))
struct SessionsGraphHiddenSessionTests {

    // MARK: - Constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The fake host type.
    typealias Host = FakeExternalSessionHost

    /// The helpers of the suite of the `changes` subscription.
    private typealias Changes = SessionsGraphChangesTests

    /// A device of the user, which owns no session.
    private static let deviceViewer = SessionsGraphChangesTests.deviceViewer

    // MARK: - The filters

    /// One query with a filter on one id.
    struct FilterCase: Sendable, CustomTestStringConvertible {
        /// The field of the filter.
        let field: String

        /// The query, with the filter at `FILTER`.
        let query: String

        /// The name of the case in the test report.
        var testDescription: String { "\(field) of \(query)" }

        /// The document of the query with the filter on `id`.
        ///
        /// - Parameter id: The id.
        /// - Returns: The document.
        func document(for id: ULID) -> String {
            query.replacing("FILTER", with: "{\(field): \"\(id.ulidString)\", includeRecorded: true}")
        }
    }

    /// The fields of a session that name a different session.
    private static let linkFields = "id kind title slug parent { id } startedBy { id } children { id }"

    /// Each filter on an id, in each query that takes the filter.
    static let filterCases = ["parentId", "startedById"].flatMap { field in
        [
            FilterCase(field: field, query: "{ sessions(filter: FILTER) { \(linkFields) } }"),
            FilterCase(
                field: field, query: "{ sessionPage(filter: FILTER) { nextCursor sessions { \(linkFields) } } }"),
        ]
    }

    /// A directory with a hidden session, and two sessions that the external
    /// client owns: a fork of the hidden session, and a session that the
    /// hidden session started.
    private struct Links {
        /// The session that the client cannot see.
        let hidden = Fixtures.summary()

        /// The fork that the client owns.
        let fork: SessionSummary

        /// The started session that the client owns.
        let started: SessionSummary

        /// The endpoint, whose directory holds the hidden session or not.
        let graph: SessionsGraph

        /// The client that owns ``fork`` and ``started``.
        var viewer: GraphQLViewer {
            .external(owning: [fork.id.ulidString, started.id.ulidString])
        }

        /// Makes the directory.
        ///
        /// - Parameter hasHidden: True when the directory holds the hidden
        ///   session.
        init(hasHidden: Bool) {
            let directory = InMemorySessionDirectory()
            fork = Fixtures.summary(kind: .fork, parentID: hidden.id)
            started = Fixtures.summary(startedBy: hidden.id)
            if hasHidden {
                directory.register(hidden)
            }
            directory.register(fork)
            directory.register(started)
            graph = SessionsGraph.endpoint(of: directory)
        }

        /// Runs one query with a filter on one id.
        ///
        /// - Parameters:
        ///   - filter: The query and the field of the filter.
        ///   - id: The id of the filter.
        ///   - viewer: The client of the call, or `nil` for the agent.
        /// - Returns: The full response text.
        /// - Throws: What the endpoint throws.
        func answer(_ filter: FilterCase, id: ULID, viewer: GraphQLViewer?) async throws -> String {
            try await graph.execute(
                query: filter.document(for: id), variables: [:], operationName: nil, viewer: viewer)
        }
    }

    /// A filter on a hidden id gives the full answer of an id that no session
    /// has, in the directory with the hidden session and in the directory
    /// without it.
    @Test("a filter on a hidden id gives the answer of an id that does not exist", arguments: filterCases)
    func aFilterOnAHiddenIDGivesTheAnswerOfAMissingID(_ filter: FilterCase) async throws {
        let with = Links(hasHidden: true)
        let without = Links(hasHidden: false)

        let answers = [
            try await with.answer(filter, id: with.hidden.id, viewer: with.viewer),
            try await with.answer(filter, id: ULID(), viewer: with.viewer),
            try await without.answer(filter, id: without.hidden.id, viewer: without.viewer),
        ]

        #expect(Set(answers).count == 1, "\(answers)")
        #expect(!answers[0].contains(with.fork.id.ulidString))
        #expect(!answers[0].contains(with.started.id.ulidString))
    }

    /// The fork and the started session show no link to the hidden session.
    /// The rule is the rule of the filters.
    @Test("a visible session gives no parent and no startedBy that the client cannot see")
    func aVisibleSessionShowsNoLinkToAHiddenSession() async throws {
        let links = Links(hasHidden: true)

        let reply = try await GraphQLReply.run(
            "{ sessions { id parent { id } startedBy { id } } }", viewer: links.viewer, on: links.graph)

        let sessions = try reply.list("sessions")
        #expect(sessions.count == 2)
        #expect(sessions.allSatisfy { $0["parent"] is NSNull && $0["startedBy"] is NSNull })
    }

    /// The agent, a device of the user and a client that can see the session
    /// of the filter get the sessions of the filter, as before.
    @Test(
        "the agent, a device and a client that sees the parent get the sessions of the filter", arguments: filterCases)
    func aFilterOnAVisibleIDGivesTheSessions(_ filter: FilterCase) async throws {
        let links = Links(hasHidden: true)
        let found = filter.field == "parentId" ? links.fork : links.started
        let owner = GraphQLViewer.external(
            owning: [links.hidden.id.ulidString, links.fork.id.ulidString, links.started.id.ulidString])

        for viewer in [nil, Self.deviceViewer, owner] {
            let answer = try await links.answer(filter, id: links.hidden.id, viewer: viewer)
            #expect(answer.contains("\"id\":\"\(found.id.ulidString)\""), "\(answer)")
        }
    }

    // MARK: - externalSessionChanges

    /// The subscription with each field that a continue can change.
    private static let externalChangesDocument = """
        subscription { externalSessionChanges { changed { sourceId title modified continuedSessions { id createdAt } } \
        removed { source sourceId } indexState { filesFound filesRead isComplete } } }
        """

    /// The session that a continue makes.
    static let newSessionID = ULID()

    /// The typed session with a new title.
    private static let renamedSession: ExternalSessionSummary = {
        var session = Host.typedSession
        session.title = "Fix the lexer"
        return session
    }()

    /// A row of the source after a continue.
    ///
    /// - Parameters:
    ///   - session: The row before the continue.
    ///   - id: The session that the continue makes.
    /// - Returns: The row with the new session.
    static func continued(
        _ session: ExternalSessionSummary, as id: ULID = newSessionID
    ) -> ExternalSessionSummary {
        var session = session
        session.continuedSessions.append(ExternalSessionContinuation(sessionID: id, createdAt: Fixtures.fixedDate))
        return session
    }

    /// A change of the index with a complete state.
    ///
    /// - Parameter changed: The changed rows.
    /// - Returns: The change.
    static func indexChange(_ changed: [ExternalSessionSummary]) -> ExternalSessionChange {
        ExternalSessionChange(changed: changed, indexState: Host.completeIndex)
    }

    /// The events that an external client gets: the first element of the host,
    /// and one event for each change after it. The directory has the session
    /// that a continue makes, and the client sees it only when it owns it.
    ///
    /// - Parameters:
    ///   - changes: The changes that the host sends after its first element.
    ///   - owned: The sessions that the client owns.
    /// - Returns: The full response texts.
    /// - Throws: What the endpoint throws.
    private static func externalEvents(
        of changes: [ExternalSessionChange], owned: Set<String> = []
    ) async throws -> [String] {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(id: newSessionID))
        let host = Host(sessions: [Host.typedSession])
        let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host)
        var responses = try await graph.subscribe(
            query: externalChangesDocument, variables: [:], operationName: nil,
            viewer: GraphQLViewer.external(owning: owned)
        ).makeAsyncIterator()
        // The host follows the stream before it gives the first element.
        var events = [try #require(try await responses.next())]
        for change in changes {
            host.send(change)
            events.append(try #require(try await responses.next()))
        }
        return events
    }

    /// The host sends the row again after a continue. An external client that
    /// cannot see the new session gets the row with no id of it. The first
    /// element of the host gives an event too, with the progress of the index.
    @Test("a hidden continue gives the row with no id of the hidden session")
    func aHiddenContinueGivesTheRowWithNoID() async throws {
        let events = try await Self.externalEvents(of: [Self.indexChange([Self.continued(Host.typedSession)])])

        #expect(events.count == 2)
        #expect(events.first?.contains("\"isComplete\":true") == true, "\(events)")
        #expect(events.last?.contains("Fix the parser") == true, "\(events)")
        #expect(events.allSatisfy { !$0.contains(Self.newSessionID.ulidString) }, "\(events)")
    }

    /// The feed drops no row that the client can see. A row that goes back to
    /// an earlier value reaches the client too, so its last row is the row of
    /// the index, whatever state the client read between the two.
    @Test("a row that goes back to its earlier value reaches an external client")
    func aRowThatGoesBackReachesTheClient() async throws {
        let events = try await Self.externalEvents(
            of: [Self.indexChange([Self.renamedSession]), Self.indexChange([Host.typedSession])])

        let titles = events.dropFirst().flatMap { event in ["Fix the parser", "Fix the lexer"].filter(event.contains) }
        #expect(titles == ["Fix the lexer", "Fix the parser"], "\(events)")
    }

    /// An external client that can see the new session gets it in the row.
    @Test("a continue that the client can see gives the row with the new session")
    func aVisibleContinueGivesTheNewSession() async throws {
        let events = try await Self.externalEvents(
            of: [Self.indexChange([Self.continued(Host.typedSession)])], owned: [Self.newSessionID.ulidString])

        #expect(events.last?.contains(Self.newSessionID.ulidString) == true, "\(events)")
    }

    /// The agent and a device of the user get the row of the source with the
    /// new session.
    @Test("the agent and a device get the row of the source with the new session")
    func theAgentAndADeviceGetTheContinue() async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(id: Self.newSessionID))

        for viewer in [nil, Self.deviceViewer] {
            let host = Host(sessions: [Host.typedSession])
            let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host)
            var events = try await graph.subscribe(
                query: Self.externalChangesDocument, variables: [:], operationName: nil, viewer: viewer
            ).makeAsyncIterator()
            let start = try #require(try await events.next())
            host.send(Self.indexChange([Self.continued(Host.typedSession)]))
            let event = try #require(try await events.next())

            #expect(start.contains("\"changed\":[]"), "\(start)")
            #expect(event.contains(Self.newSessionID.ulidString), "\(event)")
        }
    }

    /// A change with only the progress of the index reaches the client. A
    /// client that waits for a complete index needs it.
    @Test("each change with only progress reaches an external client")
    func eachChangeWithNoRowGivesAnEvent() async throws {
        let plain = ExternalSessionChange(changed: [], indexState: Host.completeIndex)

        let events = try await Self.externalEvents(of: [plain, plain])

        #expect(events.count == 3)
        #expect(events.allSatisfy { $0.contains("\"isComplete\":true") }, "\(events)")
    }

    /// The source filters the owners of each session of the server. An event
    /// with a continued row reads it one time, so each answer of the event has
    /// the same access, with many sessions as with one.
    @Test("an event with a continued row reads the access source one time", arguments: [1, 20])
    func anEventReadsTheAccessOnce(sessionCount: Int) async throws {
        let directory = InMemorySessionDirectory()
        for _ in 0..<sessionCount {
            directory.register(Fixtures.summary())
        }
        let access = ChangingSessionAccess([])
        let host = Host(sessions: [Host.typedSession])
        let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host, accessSource: access)
        var events = try await graph.subscribe(
            query: Self.externalChangesDocument, variables: [:], operationName: nil, viewer: access.viewer
        ).makeAsyncIterator()
        _ = try await events.next()
        let before = access.reads

        host.send(Self.indexChange([Self.continued(Host.typedSession)]))
        _ = try await events.next()

        #expect(access.reads - before == 1)
    }

    // MARK: - The access at each event

    /// A directory with two sessions, the endpoint with a source of viewers,
    /// and the open subscription of an external client and of a device.
    private struct AccessSetup {
        /// The session whose owner changes.
        let target = Fixtures.summary()

        /// The session that the client owns at each time.
        let marker = Fixtures.summary()

        /// The directory.
        let directory = InMemorySessionDirectory()

        /// The access source of the host.
        let access: ChangingSessionAccess

        /// The endpoint.
        let graph: SessionsGraph

        /// The subscription of the external client.
        var external: SessionsGraphChangesTests.Subscription

        /// The subscription of the device of the user.
        var device: SessionsGraphChangesTests.Subscription

        /// Makes the directory, and starts the two subscriptions.
        ///
        /// - Parameter ownsTarget: True when the client owns the target at
        ///   the start.
        /// - Throws: What the endpoint throws.
        init(ownsTarget: Bool) async throws {
            directory.register(target)
            directory.register(marker)
            access = ChangingSessionAccess(Set((ownsTarget ? [target, marker] : [marker]).map(\.id.ulidString)))
            graph = SessionsGraph.endpoint(of: directory, accessSource: access)
            let before = try await GraphQLReply.cursor(of: graph, viewer: deviceViewer)
            external = try await Changes.subscribe(to: graph, after: before, viewer: access.viewer)
            device = try await Changes.subscribe(to: graph, after: before)
        }

        /// Changes a session one time, and waits until the endpoint tested the
        /// change for each client.
        ///
        /// The log gives a change to one subscriber after the other, and the
        /// device can be the first. The log answers the cursor query only
        /// after the last subscriber.
        ///
        /// - Parameters:
        ///   - session: The session.
        ///   - title: The new title of the session.
        /// - Throws: What the directory or the endpoint throws.
        mutating func change(_ session: SessionSummary, title: String) async throws {
            _ = try await directory.setTitle(title, of: session.id)
            #expect(try await device.nextChange().changed == [session.id.ulidString])
            _ = try await GraphQLReply.cursor(of: graph, viewer: deviceViewer)
        }

        /// The sessions of the next changes of the external client.
        ///
        /// - Parameter count: The number of changes.
        /// - Returns: The ids of the changed sessions, in order.
        /// - Throws: What the endpoint throws.
        mutating func externalChanges(_ count: Int) async throws -> [String] {
            var ids: [String] = []
            for _ in 0..<count {
                ids += try await external.nextChange().changed
            }
            return ids
        }
    }

    /// The client gets the change before the loss. After the loss, it gets
    /// no event of the loss and no change of the session, and its other
    /// changes continue.
    @Test("a client that loses a session gets no later change of it")
    func aLostSessionGivesNoLaterChange() async throws {
        var setup = try await AccessSetup(ownsTarget: true)

        try await setup.change(setup.target, title: "before the loss")
        setup.access.set([setup.marker.id.ulidString])
        try await setup.change(setup.target, title: "after the loss")
        try await setup.change(setup.marker, title: "marker")

        #expect(
            try await setup.externalChanges(2) == [setup.target.id.ulidString, setup.marker.id.ulidString])
    }

    /// The client gets no change before it gets the session, and each change
    /// after that.
    @Test("a client that gets a session later gets the changes from that time")
    func aSessionThatComesLaterGivesItsChanges() async throws {
        var setup = try await AccessSetup(ownsTarget: false)

        try await setup.change(setup.target, title: "before the take")
        try await setup.change(setup.marker, title: "marker")
        setup.access.set([setup.target.id.ulidString, setup.marker.id.ulidString])
        try await setup.change(setup.target, title: "after the take")

        #expect(
            try await setup.externalChanges(2) == [setup.marker.id.ulidString, setup.target.id.ulidString])
    }

    /// The host does not know the client any more. The sessions of the start
    /// do not count, and the trust of the start stays.
    @Test("a client that the access source does not know gets no change")
    func anUnknownClientGetsNoChange() {
        let start = GraphQLViewer(clientId: "gone", trust: .external, ownedSessions: ["session"])
        let client = GraphQLClient(start: start, accessSource: ChangingSessionAccess(["session"]))

        #expect(client.viewer == GraphQLViewer(clientId: "gone", trust: .external))
    }

    /// The table of the endpoints holds each endpoint weakly, so a later tool
    /// can make a new endpoint. Each tool gives the source again, so the
    /// endpoint that a tool makes reads it. The case makes the endpoint with the
    /// tool: a parallel test can hold an endpoint of the table for a short time,
    /// so a case cannot know when the table releases one.
    @Test("an endpoint that a tool makes reads the access source of the tool")
    func aNewEndpointReadsTheAccessSource() async throws {
        let directory = InMemorySessionDirectory()
        let (target, marker) = (Fixtures.summary(), Fixtures.summary())
        directory.register(target)
        directory.register(marker)
        let access = ChangingSessionAccess([target.id.ulidString, marker.id.ulidString])

        let tool = try SessionsTool(directory: directory, accessSource: access)
        let graph = SessionsGraph.endpoint(of: directory)
        let before = try await GraphQLReply.cursor(of: graph, viewer: Self.deviceViewer)
        var external = try await Changes.subscribe(to: graph, after: before, viewer: access.viewer)
        access.set([marker.id.ulidString])
        _ = try await directory.setTitle("after the loss", of: target.id)
        _ = try await directory.setTitle("marker", of: marker.id)

        #expect(try await external.nextChange().changed == [marker.id.ulidString])
        withExtendedLifetime(tool) {}
    }

    /// The source is not read for a device of the user and for the agent:
    /// both get each change, as before.
    @Test("the agent and a device get each change when the host gives an access source")
    func theAgentAndADeviceGetEachChange() async throws {
        var setup = try await AccessSetup(ownsTarget: false)
        let cursor = try await GraphQLReply.cursor(of: setup.graph, viewer: Self.deviceViewer)
        var agent = try await Changes.subscribe(to: setup.graph, after: cursor, viewer: nil)

        try await setup.change(setup.target, title: "target")
        try await setup.change(setup.marker, title: "marker")

        let changes = [try await agent.nextChange().changed, try await agent.nextChange().changed]
        #expect(changes == [[setup.target.id.ulidString], [setup.marker.id.ulidString]])
    }
}
