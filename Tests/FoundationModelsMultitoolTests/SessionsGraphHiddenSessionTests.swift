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

    /// The session that a second continue makes.
    private static let secondSessionID = ULID()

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
    private static func continued(
        _ session: ExternalSessionSummary, as id: ULID = newSessionID
    ) -> ExternalSessionSummary {
        var session = session
        session.continuedSessions.append(ExternalSessionContinuation(sessionID: id, createdAt: Fixtures.fixedDate))
        return session
    }

    /// A second file of the id of the typed session, in a different project.
    private static let sameIDSession: ExternalSessionSummary = {
        var session = Host.typedSession
        session.path = "-work-other/a1b2c3.jsonl"
        session.title = "The other file"
        return session
    }()

    /// The events that a client gets while the index sends `changes` and then
    /// ``marker``. The directory has only the sessions that a continue of the
    /// case made.
    ///
    /// - Parameters:
    ///   - changes: The changes of the index, in order.
    ///   - viewer: The client of the subscription, or `nil` for the agent.
    ///   - sessions: The sessions of the index before the first change.
    ///   - queryChange: A change that the index makes while the subscription
    ///     reads its rows, or `nil`.
    /// - Returns: The full response texts, the one of the marker included.
    /// - Throws: What the endpoint throws.
    private static func externalEvents(
        of changes: [ExternalSessionChange], viewer: GraphQLViewer?,
        sessions: [ExternalSessionSummary] = [Host.typedSession], during queryChange: ExternalSessionChange? = nil
    ) async throws -> [String] {
        let directory = InMemorySessionDirectory()
        let made = (changes.flatMap(\.changed) + sessions).flatMap(\.continuedSessions).map(\.sessionID)
        for id in Set(made) {
            directory.register(Fixtures.summary(id: id))
        }
        let host = Host(sessions: sessions)
        if let queryChange {
            host.sendDuringNextQuery(queryChange)
        }
        let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host)
        let responses = try await graph.subscribe(
            query: externalChangesDocument, variables: [:], operationName: nil, viewer: viewer)
        for change in changes + [marker] {
            host.send(change)
        }
        var events: [String] = []
        for try await event in responses {
            events.append(event)
            if event.contains(Host.addedSession.sourceID) {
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

        /// The rows of the index at the start, with no hidden session.
        var sessions = [Host.typedSession]

        /// The change that the index makes while the subscription reads its
        /// rows, or `nil`.
        var queryChange: ExternalSessionChange?

        /// The sessions that the client can see.
        var owned: Set<String> = []

        /// The name of the case in the test report.
        var testDescription: String { name }
    }

    /// The continue as the first change, after a change of the row, together
    /// with a change of the row, together with a different row, before a
    /// remove of the row, as a second continue, with a new progress, for a row
    /// that the index adds during the start, and for a session with two files.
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
            ContinueCase(
                name: "two hidden continues",
                with: [
                    indexChange([continued(unchanged)]),
                    indexChange([continued(continued(unchanged), as: secondSessionID)]),
                ],
                without: []),
            ContinueCase(
                name: "a hidden continue after a visible one",
                with: [
                    indexChange([continued(unchanged)]),
                    indexChange([continued(continued(unchanged), as: secondSessionID)]),
                ],
                without: [indexChange([continued(unchanged)])], owned: [newSessionID.ulidString]),
            ContinueCase(
                name: "a hidden continue of a row that starts with a visible one",
                with: [indexChange([continued(continued(unchanged), as: secondSessionID)])], without: [],
                sessions: [continued(unchanged)], owned: [newSessionID.ulidString]),
            ContinueCase(
                name: "with a new progress of the index",
                with: [
                    ExternalSessionChange(
                        changed: [continued(unchanged)],
                        indexState: ExternalSessionIndexState(filesFound: 2, filesRead: 2, isComplete: true))
                ],
                without: []),
            ContinueCase(
                name: "of a row that the index adds during the start",
                with: [indexChange([continued(unchanged)])], without: [], sessions: [],
                queryChange: indexChange([unchanged])),
            ContinueCase(
                name: "of the first of two files with one id", with: [indexChange([continued(unchanged)])],
                without: [], sessions: [unchanged, sameIDSession]),
            ContinueCase(
                name: "of the second of two files with one id", with: [indexChange([continued(sameIDSession)])],
                without: [], sessions: [unchanged, sameIDSession]),
        ]
    }()

    /// An external client gets the same events from an index where a continue
    /// made a hidden session and from an index with no continue.
    @Test("a continue that makes a hidden session gives an external client no event", arguments: continueCases)
    func aHiddenContinueGivesNoEvent(_ testCase: ContinueCase) async throws {
        let viewer = GraphQLViewer.external(owning: testCase.owned)

        let with = try await Self.externalEvents(
            of: testCase.with, viewer: viewer, sessions: testCase.sessions, during: testCase.queryChange)
        let without = try await Self.externalEvents(
            of: testCase.without, viewer: viewer, sessions: testCase.sessions, during: testCase.queryChange)

        #expect(with == without)
    }

    /// The agent, a device of the user and an external client that can see
    /// the new session get the row of the source with the new session.
    @Test("the agent, a device and a client that sees the new session get the row of the source")
    func aVisibleContinueGivesTheRow() async throws {
        let changes = [Self.indexChange([Self.continued(Host.typedSession)])]
        let owner = GraphQLViewer.external(owning: [Self.newSessionID.ulidString])

        for viewer in [nil, Self.deviceViewer, owner] {
            let events = try await Self.externalEvents(of: changes, viewer: viewer)
            #expect(events.count == changes.count + 1, "\(events)")
            #expect(events.first?.contains(Self.newSessionID.ulidString) == true)
        }
    }

    /// A change with only progress goes to an external client when the
    /// progress is new. The progress of a hidden continue does not change
    /// this.
    @Test("a change with only a new progress gives an external client one event", arguments: [false, true])
    func aNewProgressGivesOneEvent(hasContinue: Bool) async throws {
        let progress = ExternalSessionIndexState(filesFound: 9, filesRead: 8, isComplete: false)
        let hidden = ExternalSessionChange(changed: [Self.continued(Host.typedSession)], indexState: progress)
        let plain = ExternalSessionChange(changed: [], indexState: progress)

        let events = try await Self.externalEvents(
            of: (hasContinue ? [hidden] : []) + [plain, plain], viewer: .external())

        #expect(events.count == 2, "\(events)")
        #expect(events.first?.contains("\"filesFound\":9") == true)
    }

    /// Two files have one id, and the index removes one of them. A hidden
    /// continue of the file that stays gives no event. The removed file gives
    /// a row when it comes back.
    @Test("a removal of one of two files with one id keeps the last row of the other file")
    func aRemovalOfOneOfTwoFilesKeepsTheOther() async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(id: Self.newSessionID))
        let host = Host(sessions: [Host.typedSession, Self.sameIDSession])
        let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host)
        var events = try await graph.subscribe(
            query: Self.externalChangesDocument, variables: [:], operationName: nil, viewer: .external()
        ).makeAsyncIterator()

        host.replaceSessions(with: [Host.typedSession])
        host.send(Self.indexChange([], removed: [Self.sameIDSession.id]))
        host.send(Self.indexChange([Self.continued(Host.typedSession)]))
        host.send(Self.indexChange([Self.sameIDSession]))
        let removal = try #require(try await events.next())
        let next = try #require(try await events.next())

        #expect(removal.contains("\"removed\":[{"), "\(removal)")
        #expect(next.contains("The other file"), "\(next)")
    }

    /// A failed read of the directory holds the row back. The next event has
    /// the row with no hidden session, and the subscription goes on.
    @Test("a failed read of the directory holds the row until the next change")
    func aFailedReadHoldsTheRow() async throws {
        let failure = SessionReadFailure()
        let backing = InMemorySessionDirectory()
        backing.register(Fixtures.summary(id: Self.newSessionID))
        let host = Host(sessions: [Host.typedSession])
        let graph = SessionsGraph.endpoint(
            of: ForwardingSessionDirectory(backing: backing, readFailure: failure), externalSessionHost: host)
        let responses = try await graph.subscribe(
            query: Self.externalChangesDocument, variables: [:], operationName: nil, viewer: .external())
        var events = responses.makeAsyncIterator()

        failure.arm()
        host.send(Self.indexChange([Self.continued(Self.renamedSession), Host.automatedSession]))
        let during = try #require(try await events.next())
        host.send(Self.marker)
        let after = try #require(try await events.next())

        #expect(!failure.isWaiting)
        #expect(during.contains(Host.automatedSession.sourceID) && !during.contains("a1b2c3"), "\(during)")
        #expect(after.contains("Fix the lexer") && after.contains(Host.addedSession.sourceID), "\(after)")
        #expect(!after.contains(Self.newSessionID.ulidString))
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

    /// The rows of `externalSessionChanges` use the access at the event too:
    /// after the client loses the new session, the row has no link to it.
    @Test("externalSessionChanges reads the access at each event")
    func theExternalRowsReadTheAccessAtEachEvent() async throws {
        let directory = InMemorySessionDirectory()
        let new = Fixtures.summary(id: Self.newSessionID)
        directory.register(new)
        let access = ChangingSessionAccess([new.id.ulidString])
        let host = Host(sessions: [Host.typedSession])
        let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host, accessSource: access)
        var events = try await graph.subscribe(
            query: Self.externalChangesDocument, variables: [:], operationName: nil, viewer: access.viewer
        ).makeAsyncIterator()

        host.send(Self.indexChange([Self.continued(Host.typedSession)]))
        let before = try #require(try await events.next())
        access.set([])
        host.send(Self.indexChange([Self.continued(Self.renamedSession)]))
        let after = try #require(try await events.next())

        #expect(before.contains(new.id.ulidString))
        #expect(after.contains("Fix the lexer"))
        #expect(!after.contains(new.id.ulidString))
    }

    /// A hidden continue becomes visible, and then a second hidden continue
    /// publishes the row again. The second one gives no event. The next
    /// visible change gives the row with the visible session.
    @Test("a hidden continue gives no event after the client got an earlier continued session")
    func aHiddenContinueAfterAGainGivesNoEvent() async throws {
        let directory = InMemorySessionDirectory()
        let new = Fixtures.summary(id: Self.newSessionID)
        directory.register(new)
        directory.register(Fixtures.summary(id: Self.secondSessionID))
        let access = ChangingSessionAccess([])
        let host = Host(sessions: [Host.typedSession])
        let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host, accessSource: access)
        var events = try await graph.subscribe(
            query: Self.externalChangesDocument, variables: [:], operationName: nil, viewer: access.viewer
        ).makeAsyncIterator()

        host.send(Self.indexChange([Self.continued(Host.typedSession)]))
        host.send(Self.marker)
        let first = try #require(try await events.next())
        access.set([new.id.ulidString])
        host.send(Self.indexChange([Self.continued(Self.continued(Host.typedSession), as: Self.secondSessionID)]))
        host.send(Self.indexChange([Self.continued(Self.continued(Self.renamedSession), as: Self.secondSessionID)]))
        let second = try #require(try await events.next())

        #expect(first.contains(Host.addedSession.sourceID))
        #expect(second.contains("Fix the lexer") && second.contains(new.id.ulidString), "\(second)")
        #expect(!second.contains(Self.secondSessionID.ulidString))
    }

    /// The host does not know the client any more. The sessions of the start
    /// do not count, and the trust of the start stays.
    @Test("a client that the access source does not know gets no change")
    func anUnknownClientGetsNoChange() {
        let start = GraphQLViewer(clientId: "gone", trust: .external, ownedSessions: ["session"])
        let client = GraphQLClient(start: start, accessSource: ChangingSessionAccess(["session"]))

        #expect(client.viewer == GraphQLViewer(clientId: "gone", trust: .external))
    }

    /// The table of the endpoints holds each endpoint weakly. Each tool gives
    /// the source again, so the new endpoint reads it too.
    @Test("a new endpoint after the release of the first one reads the access source of its tool")
    func aNewEndpointReadsTheAccessSource() async throws {
        let directory = InMemorySessionDirectory()
        let (target, marker) = (Fixtures.summary(), Fixtures.summary())
        directory.register(target)
        directory.register(marker)
        let access = ChangingSessionAccess([target.id.ulidString, marker.id.ulidString])
        weak var released: SessionsGraph?
        do {
            let first = SessionsGraph.endpoint(of: directory, accessSource: access)
            released = first
        }
        try #require(released == nil)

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
