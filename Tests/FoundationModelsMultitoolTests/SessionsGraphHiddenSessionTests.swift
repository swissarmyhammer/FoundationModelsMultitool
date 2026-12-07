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

    /// A part of a case: what the index does, and then a marker. The case waits
    /// for the marker before the next phase.
    struct Phase: Sendable {
        /// What the index does, in order.
        var steps: [Host.Step] = []

        /// The sessions that the client can see from the start of this phase.
        var owned: Set<String> = []

        /// True when the first read of the directory in this phase fails.
        var failsRead = false

        /// The rows that come in one change with the marker.
        var markerRows: [ExternalSessionSummary] = []
    }

    /// The events that an external client gets from an index, with a new
    /// directory, host and endpoint. The directory has only the sessions that a
    /// continue of the case made.
    ///
    /// - Parameters:
    ///   - phases: What the index does after the start of the subscription.
    ///   - sessions: The rows of the index before the start.
    ///   - before: What the index does during the start, before its stream
    ///     starts.
    ///   - after: What the index does during the start, after its stream starts.
    /// - Returns: The full response texts, the markers included.
    /// - Throws: What the endpoint throws.
    private static func externalEvents(
        _ phases: [Phase], sessions: [ExternalSessionSummary] = [Host.typedSession], before: [Host.Step] = [],
        after: [Host.Step] = []
    ) async throws -> [String] {
        let backing = InMemorySessionDirectory()
        for id in [newSessionID, secondSessionID] where "\(phases) \(sessions) \(before) \(after)".contains("\(id)") {
            backing.register(Fixtures.summary(id: id))
        }
        let failure = SessionReadFailure()
        let host = Host(sessions: sessions)
        host.duringStart(before: before, after: after)
        let access = ChangingSessionAccess(phases.first?.owned ?? [])
        let graph = SessionsGraph.endpoint(
            of: ForwardingSessionDirectory(backing: backing, readFailure: failure), externalSessionHost: host,
            accessSource: access)
        var responses = try await graph.subscribe(
            query: externalChangesDocument, variables: [:], operationName: nil, viewer: access.viewer
        ).makeAsyncIterator()
        var events: [String] = []
        for (number, phase) in phases.enumerated() {
            access.set(phase.owned)
            if phase.failsRead {
                failure.arm()
            }
            phase.steps.forEach(host.apply)
            var marker = Host.addedSession
            marker.title = "marker \(number)"
            host.send(indexChange(phase.markerRows + [marker]))
            repeat {
                events.append(try #require(try await responses.next()))
            } while !events[events.count - 1].contains("marker \(number)")
            #expect(!failure.isWaiting)
        }
        return events
    }

    /// A change of the index with a complete state.
    ///
    /// - Parameter changed: The changed rows.
    /// - Returns: The change.
    private static func indexChange(_ changed: [ExternalSessionSummary]) -> ExternalSessionChange {
        ExternalSessionChange(changed: changed, indexState: Host.completeIndex)
    }

    /// The step that adds or changes one row.
    ///
    /// - Parameter row: The row.
    /// - Returns: The step.
    private static func row(_ row: ExternalSessionSummary) -> Host.Step {
        .change(indexChange([row]))
    }

    /// An index with a hidden continue, and the same index without it.
    struct ContinueCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let name: String

        /// The phases of the index where a continue made a hidden session.
        let with: [Phase]

        /// The phases of the index with no hidden continue.
        let without: [Phase]

        /// The rows of the two indexes before the start.
        var sessions = [Host.typedSession]

        /// What the first index does during the start.
        var startWith: [Host.Step] = []

        /// What the second index does during the start.
        var startWithout: [Host.Step] = []

        /// The name of the case in the test report.
        var testDescription: String { name }

        /// Makes a case.
        init(
            _ name: String, with: [Phase], without: [Phase], sessions: [ExternalSessionSummary] = [Host.typedSession],
            startWith: [Host.Step] = [], startWithout: [Host.Step] = []
        ) {
            (self.name, self.with, self.without) = (name, with, without)
            (self.sessions, self.startWith, self.startWithout) = (sessions, startWith, startWithout)
        }

        /// Makes a case with one phase.
        init(
            _ name: String, with: [Host.Step], without: [Host.Step], owned: Set<String> = [],
            sessions: [ExternalSessionSummary] = [Host.typedSession], startWith: [Host.Step] = [],
            startWithout: [Host.Step] = []
        ) {
            self.init(
                name, with: [Phase(steps: with, owned: owned)], without: [Phase(steps: without, owned: owned)],
                sessions: sessions, startWith: startWith, startWithout: startWithout)
        }
    }

    /// Each place of a hidden continue: alone, with and after another change of
    /// the index, after a change of the access, with a failed read of the
    /// directory, during the start, and for a session with two files.
    static let continueCases: [ContinueCase] = {
        let unchanged = Host.typedSession
        let other = sameIDSession
        let twice = continued(continued(unchanged), as: secondSessionID)
        let new: Set = [newSessionID.ulidString]
        let progress = ExternalSessionIndexState(filesFound: 9, filesRead: 8, isComplete: false)
        return [
            ContinueCase("first change", with: [row(continued(unchanged))], without: []),
            ContinueCase(
                "after a change of the row", with: [row(renamedSession), row(continued(renamedSession))],
                without: [row(renamedSession)]),
            ContinueCase(
                "the row with the change has the new session too",
                with: [row(continued(renamedSession)), row(continued(renamedSession))], without: [row(renamedSession)]),
            ContinueCase(
                "in one change with a different row",
                with: [.change(indexChange([continued(unchanged), Host.automatedSession]))],
                without: [row(Host.automatedSession)]),
            ContinueCase(
                "before a remove and a new read of the row",
                with: [row(continued(unchanged)), .removeFile(unchanged), row(continued(unchanged))],
                without: [.removeFile(unchanged), row(unchanged)]),
            ContinueCase("two hidden continues", with: [row(continued(unchanged)), row(twice)], without: []),
            ContinueCase(
                "after a visible continue", with: [row(continued(unchanged)), row(twice)],
                without: [row(continued(unchanged))], owned: new),
            ContinueCase(
                "of a row that starts with a visible one", with: [row(twice)], without: [], owned: new,
                sessions: [continued(unchanged)]),
            ContinueCase(
                "with a new progress of the index, and then the progress alone",
                with: [
                    .change(ExternalSessionChange(changed: [continued(unchanged)], indexState: progress)),
                    .change(ExternalSessionChange(changed: [], indexState: progress)),
                ],
                without: [.change(ExternalSessionChange(changed: [], indexState: progress))]),
            ContinueCase(
                "of a row that becomes visible before a second hidden one",
                with: [
                    Phase(steps: [row(continued(unchanged))]), Phase(steps: [row(twice)], owned: new),
                    Phase(steps: [row(continued(continued(renamedSession), as: secondSessionID))], owned: new),
                ],
                without: [
                    Phase(), Phase(owned: new), Phase(steps: [row(continued(renamedSession))], owned: new),
                ]),
            ContinueCase(
                "after the client lost a visible one",
                with: [Phase(owned: new), Phase(steps: [row(twice)]), Phase(steps: [row(renamedSession)])],
                without: [Phase(owned: new), Phase(), Phase(steps: [row(renamedSession)])],
                sessions: [continued(unchanged)]),
            ContinueCase(
                "while the read of the directory fails",
                with: [Phase(steps: [row(continued(unchanged))], failsRead: true)], without: [Phase()]),
            ContinueCase(
                "with a change of the row, while the read of the directory fails",
                with: [
                    Phase(
                        steps: [.change(indexChange([continued(renamedSession), Host.automatedSession]))],
                        failsRead: true)
                ],
                without: [Phase(steps: [row(Host.automatedSession)], markerRows: [renamedSession])]),
            ContinueCase(
                "of a row that the index adds during the start", with: [row(continued(unchanged))], without: [],
                sessions: [], startWith: [row(unchanged)], startWithout: [row(unchanged)]),
            ContinueCase(
                "before a change of the row, during the start", with: [], without: [],
                startWith: [row(continued(unchanged)), row(continued(renamedSession))],
                startWithout: [row(renamedSession)]),
            ContinueCase(
                "of the first of two files with one id", with: [row(continued(unchanged))], without: [],
                sessions: [unchanged, other]),
            ContinueCase(
                "of the second of two files with one id", with: [row(continued(other))], without: [],
                sessions: [unchanged, other]),
            ContinueCase(
                "after the removal of the second of two files with one id",
                with: [.removeFile(other), row(continued(unchanged))], without: [.removeFile(other)],
                sessions: [unchanged, other]),
            ContinueCase(
                "after the removal of the first of two files with one id",
                with: [.removeFile(unchanged), row(continued(other))], without: [.removeFile(unchanged)],
                sessions: [unchanged, other]),
            ContinueCase(
                "after the removal of one of two files with one id during the start", with: [row(continued(other))],
                without: [], sessions: [unchanged, other], startWith: [.removeFile(unchanged)],
                startWithout: [.removeFile(unchanged)]),
        ]
    }()

    /// An external client gets the same events from an index where a continue
    /// made a hidden session and from an index with no hidden continue, also
    /// when the changes of the start are before the stream or in it.
    @Test("a continue that makes a hidden session gives an external client no event", arguments: continueCases)
    func aHiddenContinueGivesNoEvent(_ testCase: ContinueCase) async throws {
        for isInStream in [false, true] {
            let with = try await Self.externalEvents(
                testCase.with, sessions: testCase.sessions, before: isInStream ? [] : testCase.startWith,
                after: isInStream ? testCase.startWith : [])
            let without = try await Self.externalEvents(
                testCase.without, sessions: testCase.sessions, before: isInStream ? [] : testCase.startWithout,
                after: isInStream ? testCase.startWithout : [])

            #expect(with == without, "the changes of the start are in the stream: \(isInStream)")
        }
    }

    /// The agent, a device of the user and an external client that can see
    /// the new session get the row of the source with the new session.
    @Test("the agent, a device and a client that sees the new session get the row of the source")
    func aVisibleContinueGivesTheRow() async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(id: Self.newSessionID))
        let owner = GraphQLViewer.external(owning: [Self.newSessionID.ulidString])

        for viewer in [nil, Self.deviceViewer, owner] {
            let host = Host(sessions: [Host.typedSession])
            let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host)
            var events = try await graph.subscribe(
                query: Self.externalChangesDocument, variables: [:], operationName: nil, viewer: viewer
            ).makeAsyncIterator()
            let start = try #require(try await events.next())
            host.apply(Self.row(Self.continued(Host.typedSession)))
            let event = try #require(try await events.next())

            #expect(start.contains("\"changed\":[]"), "\(start)")
            #expect(event.contains(Self.newSessionID.ulidString), "\(event)")
        }
    }

    /// The host sends the progress of the index first. A client that waits for a
    /// complete index needs this event.
    @Test("an external client gets the progress of the start, and each change with only progress")
    func eachChangeWithNoRowGivesAnEvent() async throws {
        let plain = ExternalSessionChange(changed: [], indexState: Host.completeIndex)

        let events = try await Self.externalEvents([Phase(steps: [.change(plain), .change(plain)])])

        #expect(events.count == 4, "\(events)")
        #expect(events.first?.contains("\"isComplete\":true") == true)
    }

    /// The row is in the second read of the index, and in the stream or not. The
    /// client gets it one time.
    @Test("a row that the index adds or changes during the start gives one event", arguments: [false, true])
    func aRowOfTheStartGivesOneEvent(isInStream: Bool) async throws {
        let steps = [Self.row(Self.renamedSession), Self.row(Host.automatedSession)]

        let events = try await Self.externalEvents(
            [Phase()], before: isInStream ? [] : steps, after: isInStream ? steps : [])

        for text in ["Fix the lexer", Host.automatedSession.sourceID] {
            #expect(events.filter { $0.contains(text) }.count == 1, "\(events)")
        }
    }

    /// A client removes each row of a removed id. Thus the event of the removal
    /// also has the files of that id that the index has now: the file that stays,
    /// and a file that came back before the filter read the index.
    @Test("the removal of one of two files with one id gives the files that stay", arguments: [false, true])
    func aRemovalGivesTheFilesThatStay(comesBack: Bool) async throws {
        let steps: [Host.Step] =
            [.removeFile(Host.typedSession)] + (comesBack ? [Self.row(Host.typedSession)] : [])

        let events = try await Self.externalEvents(
            [Phase(steps: steps)], sessions: [Host.typedSession, Self.sameIDSession])

        let titles = events.reduce(into: Set<String>()) { titles, event in
            if event.contains("\"removed\":[{") { titles = [] }
            for title in ["Fix the parser", "The other file"] where event.contains(title) { titles.insert(title) }
        }
        #expect(titles == (comesBack ? ["Fix the parser", "The other file"] : ["The other file"]), "\(events)")
    }

    /// The source filters the owners of each session of the server, so the start
    /// reads it a fixed number of times.
    @Test("the start reads the access source as often with many sessions as with one")
    func theStartReadsTheAccessOnce() async throws {
        var reads: [Int] = []
        for count in [1, 20] {
            let directory = InMemorySessionDirectory()
            for _ in 0..<count {
                directory.register(Fixtures.summary())
            }
            let access = ChangingSessionAccess([])
            let graph = SessionsGraph.endpoint(
                of: directory, externalSessionHost: Host(sessions: [Self.continued(Host.typedSession)]),
                accessSource: access)
            var events = try await graph.subscribe(
                query: Self.externalChangesDocument, variables: [:], operationName: nil, viewer: access.viewer
            ).makeAsyncIterator()
            _ = try await events.next()
            reads.append(access.reads)
        }
        #expect(reads[0] == reads[1])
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
