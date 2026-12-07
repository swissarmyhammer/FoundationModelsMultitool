// `SessionsGraphHiddenSessionTests` — an external client learns nothing about
// a session that it cannot see, from a filter or from a subscription of the
// `sessions` endpoint (task `^aphff0e`).
//
// The cases of a filter and of `externalSessionChanges` compare the full
// answers of two directories: one with the hidden session and one without it.
// Each case fixes the order of its events: it reads the event of one action
// before the next action, or it ends with the event of a marker action. No
// case reads a clock.

import Foundation
import FoundationModelsExtras
import GraphQL
import Synchronization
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
    private typealias Host = FakeExternalSessionHost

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
    private static let newSessionID = ULID()

    /// The typed session with a new title.
    private static let renamedSession: ExternalSessionSummary = {
        var session = Host.typedSession
        session.title = "Fix the lexer"
        return session
    }()

    /// A row of the source after a continue.
    ///
    /// - Parameter session: The row before the continue.
    /// - Returns: The row with the new session.
    private static func continued(_ session: ExternalSessionSummary) -> ExternalSessionSummary {
        var session = session
        session.continuedSessions = [
            ExternalSessionContinuation(sessionID: newSessionID, createdAt: Fixtures.fixedDate)
        ]
        return session
    }

    /// The events that a client gets while the index sends `changes`.
    ///
    /// - Parameters:
    ///   - changes: The changes of the index, in order. The last one must
    ///     give the client an event.
    ///   - lastSourceID: The source id that only the last change has.
    ///   - viewer: The client of the subscription, or `nil` for the agent.
    ///   - sessions: The sessions of the index before the first change.
    /// - Returns: The full response texts, the last one included.
    /// - Throws: What the endpoint throws.
    private static func externalEvents(
        of changes: [ExternalSessionChange], until lastSourceID: String = Host.addedSession.sourceID,
        viewer: GraphQLViewer?, sessions: [ExternalSessionSummary] = [Host.typedSession]
    ) async throws -> [String] {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(id: newSessionID))
        let host = Host(sessions: sessions)
        let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host)
        let responses = try await graph.subscribe(
            query: externalChangesDocument, variables: [:], operationName: nil, viewer: viewer)
        for change in changes {
            host.send(change)
        }
        var events: [String] = []
        for try await event in responses {
            events.append(event)
            if event.contains(lastSourceID) {
                break
            }
        }
        return events
    }

    /// A change of the index with a complete state.
    ///
    /// - Parameters:
    ///   - changed: The changed rows.
    ///   - removed: The removed rows.
    /// - Returns: The change.
    private static func indexChange(
        _ changed: [ExternalSessionSummary], removed: [ExternalSessionID] = []
    ) -> ExternalSessionChange {
        ExternalSessionChange(changed: changed, removed: removed, indexState: Host.completeIndex)
    }

    /// The change that ends the events of each case.
    private static let marker = indexChange([Host.addedSession])

    /// The changes of the index with a hidden continue, and without it.
    struct ContinueCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let name: String

        /// The changes of an index where a continue made a hidden session.
        let with: [ExternalSessionChange]

        /// The changes of an index with no continue.
        let without: [ExternalSessionChange]

        /// The name of the case in the test report.
        var testDescription: String { name }
    }

    /// The continue as the first change, after a change of the row, together
    /// with a change of the row, together with a different row, and before a
    /// remove of the row.
    static let continueCases: [ContinueCase] = {
        let unchanged = Host.typedSession
        return [
            ContinueCase(name: "first change", with: [indexChange([continued(unchanged)])], without: []),
            ContinueCase(
                name: "after a change of the row",
                with: [indexChange([renamedSession]), indexChange([continued(renamedSession)])],
                without: [indexChange([renamedSession])]),
            ContinueCase(
                name: "the row with the change has the new session too",
                with: [indexChange([continued(renamedSession)]), indexChange([continued(renamedSession)])],
                without: [indexChange([renamedSession])]),
            ContinueCase(
                name: "in one change with a different row",
                with: [indexChange([continued(unchanged), Host.automatedSession])],
                without: [indexChange([Host.automatedSession])]),
            ContinueCase(
                name: "before a remove and a new read of the row",
                with: [
                    indexChange([continued(unchanged)]), indexChange([], removed: [unchanged.id]),
                    indexChange([continued(unchanged)]),
                ],
                without: [indexChange([], removed: [unchanged.id]), indexChange([unchanged])]),
        ]
    }()

    /// An external client gets the same events from an index where a continue
    /// made a hidden session and from an index with no continue.
    @Test("a continue that makes a hidden session gives an external client no event", arguments: continueCases)
    func aHiddenContinueGivesNoEvent(_ testCase: ContinueCase) async throws {
        let with = try await Self.externalEvents(of: testCase.with + [Self.marker], viewer: .external())
        let without = try await Self.externalEvents(of: testCase.without + [Self.marker], viewer: .external())

        #expect(with == without)
    }

    /// The agent, a device of the user and an external client that can see
    /// the new session get the row of the source with the new session.
    @Test("the agent, a device and a client that sees the new session get the row of the source")
    func aVisibleContinueGivesTheRow() async throws {
        let changes = [Self.indexChange([Self.continued(Host.typedSession)]), Self.marker]
        let owner = GraphQLViewer.external(owning: [Self.newSessionID.ulidString])

        for viewer in [nil, Self.deviceViewer, owner] {
            let events = try await Self.externalEvents(of: changes, viewer: viewer)
            #expect(events.count == changes.count, "\(events)")
            #expect(events.first?.contains(Self.newSessionID.ulidString) == true)
        }
    }

    /// A change with the progress of the index goes to an external client
    /// also when the client gets none of its rows.
    @Test("a hidden continue does not hide the progress of the index")
    func theProgressOfTheIndexStays() async throws {
        let progress = ExternalSessionIndexState(filesFound: 9, filesRead: 8, isComplete: false)
        let changes = [
            ExternalSessionChange(changed: [Self.continued(Host.typedSession)], indexState: progress), Self.marker,
        ]
        let plain = [ExternalSessionChange(changed: [], indexState: progress), Self.marker]

        let events = try await Self.externalEvents(of: changes, viewer: .external())
        let expected = try await Self.externalEvents(of: plain, viewer: .external())

        #expect(events == expected)
        #expect(events.count == changes.count)
    }

    // MARK: - The access at each event

    /// The viewers of a host, which a case changes between two events.
    private final class Viewers: SessionViewerSource {
        /// The ids of the sessions that the external client owns now.
        private let owned: Mutex<Set<String>>

        /// Makes the source.
        ///
        /// - Parameter sessions: The sessions that the client owns first.
        init(owning sessions: [SessionSummary]) {
            owned = Mutex(Set(sessions.map(\.id.ulidString)))
        }

        /// Changes the sessions that the client owns.
        ///
        /// - Parameter sessions: The sessions that the client owns now.
        func own(_ sessions: [SessionSummary]) {
            owned.withLock { $0 = Set(sessions.map(\.id.ulidString)) }
        }

        /// The external client with its sessions now.
        var current: GraphQLViewer {
            .external(owning: owned.withLock { $0 })
        }

        /// Gives ``current`` for the client of the case, and a viewer with no
        /// sessions for a different client.
        func viewer(ofClient clientID: String) -> GraphQLViewer {
            clientID == current.clientId ? current : GraphQLViewer(clientId: clientID, trust: .external)
        }
    }

    /// A directory with two sessions, the endpoint with a source of viewers,
    /// and the open subscription of an external client and of a device.
    private struct AccessSetup {
        /// The session whose owner changes.
        let target = Fixtures.summary()

        /// The session that the client owns at each time.
        let marker = Fixtures.summary()

        /// The directory.
        let directory = InMemorySessionDirectory()

        /// The viewers of the host.
        let viewers: Viewers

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
            viewers = Viewers(owning: ownsTarget ? [target, marker] : [marker])
            graph = SessionsGraph.endpoint(of: directory)
            graph.readViewers(from: viewers)
            let before = try await GraphQLReply.cursor(of: graph, viewer: deviceViewer)
            external = try await Changes.subscribe(to: graph, after: before, viewer: viewers.current)
            device = try await Changes.subscribe(to: graph, after: before)
        }

        /// Changes a session one time, and waits until the device got the
        /// change. The endpoint then tested the change for each client.
        ///
        /// - Parameters:
        ///   - session: The session.
        ///   - title: The new title of the session.
        /// - Throws: What the directory or the endpoint throws.
        mutating func change(_ session: SessionSummary, title: String) async throws {
            _ = try await directory.setTitle(title, of: session.id)
            #expect(try await device.nextChange().changed == [session.id.ulidString])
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
        setup.viewers.own([setup.marker])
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
        setup.viewers.own([setup.target, setup.marker])
        try await setup.change(setup.target, title: "after the take")

        #expect(
            try await setup.externalChanges(2) == [setup.marker.id.ulidString, setup.target.id.ulidString])
    }

    /// The rows of `externalSessionChanges` use the access at the event too:
    /// after the client loses the new session, the row has no link to it.
    @Test("externalSessionChanges reads the access at each event")
    func theExternalRowsReadTheAccessAtEachEvent() async throws {
        let directory = InMemorySessionDirectory()
        let new = Fixtures.summary(id: Self.newSessionID)
        directory.register(new)
        let viewers = Viewers(owning: [new])
        let host = Host(sessions: [Host.typedSession])
        let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host)
        graph.readViewers(from: viewers)
        var events = try await graph.subscribe(
            query: Self.externalChangesDocument, variables: [:], operationName: nil, viewer: viewers.current
        ).makeAsyncIterator()

        host.send(Self.indexChange([Self.continued(Host.typedSession)]))
        let before = try #require(try await events.next())
        viewers.own([])
        host.send(Self.indexChange([Self.continued(Self.renamedSession)]))
        let after = try #require(try await events.next())

        #expect(before.contains(new.id.ulidString))
        #expect(after.contains("Fix the lexer"))
        #expect(!after.contains(new.id.ulidString))
    }

    /// The source is not read for a device of the user and for the agent:
    /// both get each change, as before.
    @Test("the agent and a device get each change when the host gives a source of viewers")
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
