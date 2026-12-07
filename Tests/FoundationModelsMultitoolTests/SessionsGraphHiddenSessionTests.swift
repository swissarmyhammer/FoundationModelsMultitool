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
    static let newSessionID = ULID()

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
    static func continued(
        _ session: ExternalSessionSummary, as id: ULID = newSessionID
    ) -> ExternalSessionSummary {
        var session = session
        session.continuedSessions.append(ExternalSessionContinuation(sessionID: id, createdAt: Fixtures.fixedDate))
        return session
    }

    /// A second file of the id of the typed session, in a different project.
    private static let sameIDSession = file("-work-other/a1b2c3.jsonl", title: "The other file")

    /// The order of the steps of the index and of the reads of the filter. Each
    /// subscription has its own reader, so a case fixes this order.
    enum Order: CaseIterable {
        /// The filter handles each step before the next step.
        case oneByOne

        /// The index does all the steps of a phase before the filter can read
        /// the index.
        case together
    }

    /// One step of an index with a hidden continue, and the step of the same
    /// index without it.
    struct Pair: Sendable {
        /// The step of the index with the hidden continue.
        let with: Host.Step

        /// The step of the index without it, or `nil` when the hidden continue
        /// alone makes the step.
        let without: Host.Step?

        /// The same step in the two indexes.
        static func both(_ step: Host.Step) -> Pair {
            Pair(with: step, without: step)
        }

        /// The same new row of a file. The index with the hidden continue also
        /// has the new session in the row.
        static func row(_ row: ExternalSessionSummary) -> Pair {
            Pair(
                with: SessionsGraphHiddenSessionTests.row(continued(row)),
                without: SessionsGraphHiddenSessionTests.row(row))
        }

        /// A step of the hidden continue.
        static func hidden(_ row: ExternalSessionSummary) -> Pair {
            Pair(with: SessionsGraphHiddenSessionTests.row(row), without: nil)
        }

        /// The step of one of the two indexes.
        func step(isWith: Bool) -> Host.Step? {
            isWith ? with : without
        }
    }

    /// A part of a case. The case waits for a marker before the next phase.
    struct Phase: Sendable {
        /// What the index does, in order.
        var steps: [Pair] = []

        /// The sessions that the client can see from the start of this phase.
        var owned: Set<String> = []

        /// The rows that wait in the index with the hidden continue, because the
        /// first read of the directory fails. The index without it gives them
        /// with the marker. `nil` when no read fails.
        var lateRows: [ExternalSessionSummary]?
    }

    /// What the index does during the start of the subscription, and after it.
    struct Script: Sendable {
        /// The rows of the index before the start.
        var sessions = [Host.typedSession]

        /// What the index does between the first read of the filter and the
        /// start of the stream.
        var beforeStream: [Pair] = []

        /// What the index does between the start of the stream and the second
        /// read of the filter.
        var inStream: [Pair] = []

        /// What the index does after the start.
        var phases: [Phase] = [Phase()]
    }

    /// The events that an external client gets from an index, with a new
    /// directory, host and endpoint. The directory has the two sessions that a
    /// continue can make.
    ///
    /// - Parameters:
    ///   - script: What the index does.
    ///   - isWith: True for the index with the hidden continue.
    ///   - order: The order of the steps and of the reads.
    /// - Returns: The full response texts, the markers included.
    /// - Throws: What the endpoint throws.
    private static func externalEvents(
        _ script: Script, isWith: Bool = true, order: Order
    ) async throws -> [String] {
        let backing = InMemorySessionDirectory()
        for id in [newSessionID, secondSessionID] {
            backing.register(Fixtures.summary(id: id))
        }
        let failure = SessionReadFailure()
        let host = Host(sessions: script.sessions)
        host.duringStart(
            before: script.beforeStream.compactMap { $0.step(isWith: isWith) },
            after: script.inStream.compactMap { $0.step(isWith: isWith) })
        // The filter reads the index two times at the start.
        host.holdQueries(after: 2)
        let access = ChangingSessionAccess(script.phases.first?.owned ?? [])
        let graph = SessionsGraph.endpoint(
            of: ForwardingSessionDirectory(backing: backing, readFailure: failure), externalSessionHost: host,
            accessSource: access)
        var responses = try await graph.subscribe(
            query: externalChangesDocument, variables: [:], operationName: nil, viewer: access.viewer
        ).makeAsyncIterator()
        var events: [String] = []
        var markers = 0

        /// Sends a marker, and reads the events until the marker.
        func flush(_ rows: [ExternalSessionSummary] = []) async throws {
            markers += 1
            var marker = Host.addedSession
            marker.title = "marker \(markers)."
            host.send(indexChange(rows + [marker]))
            host.releaseQueries()
            repeat {
                events.append(try #require(try await responses.next()))
            } while !events[events.count - 1].contains(marker.title ?? "")
            host.holdQueries()
        }

        if order == .oneByOne {
            try await flush()
        }
        for phase in script.phases {
            access.set(phase.owned)
            if isWith, phase.lateRows != nil {
                failure.arm()
            }
            let lateRows = isWith ? [] : phase.lateRows ?? []
            for (number, pair) in phase.steps.enumerated() {
                if let step = pair.step(isWith: isWith) {
                    host.apply(step)
                }
                if order == .oneByOne, number < phase.steps.count - 1 {
                    try await flush()
                }
            }
            try await flush(lateRows)
            #expect(!failure.isWaiting)
        }
        return events
    }

    /// A change of the index with a complete state.
    ///
    /// - Parameter changed: The changed rows.
    /// - Returns: The change.
    static func indexChange(_ changed: [ExternalSessionSummary]) -> ExternalSessionChange {
        ExternalSessionChange(changed: changed, indexState: Host.completeIndex)
    }

    /// The step that adds or changes one row.
    ///
    /// - Parameter row: The row.
    /// - Returns: The step.
    static func row(_ row: ExternalSessionSummary) -> Host.Step {
        .change(indexChange([row]))
    }

    /// What an index with a hidden continue does, and the same index without it.
    struct ContinueCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let name: String

        /// What the index does. The steps of the start are in
        /// ``Script/inStream``, and the test also does them before the stream.
        let script: Script

        /// The name of the case in the test report.
        var testDescription: String { name }

        /// Makes a case.
        init(
            _ name: String, _ phases: [Phase], sessions: [ExternalSessionSummary] = [Host.typedSession],
            start: [Pair] = []
        ) {
            self.name = name
            script = Script(sessions: sessions, inStream: start, phases: phases)
        }

        /// Makes a case with one phase.
        init(
            _ name: String, _ steps: [Pair] = [], owned: Set<String> = [],
            sessions: [ExternalSessionSummary] = [Host.typedSession], beforeStream: [Pair] = [], start: [Pair] = []
        ) {
            self.name = name
            script = Script(
                sessions: sessions, beforeStream: beforeStream, inStream: start,
                phases: [Phase(steps: steps, owned: owned)])
        }
    }

    /// Each place of a hidden continue: alone, with and after another change of
    /// the index, after a change of the access, with a failed read of the
    /// directory, during the start, and for a session with two files.
    static let continueCases: [ContinueCase] = {
        let first = Host.typedSession
        let other = sameIDSession
        let third = file("-work-third/a1b2c3.jsonl", title: "The third file")
        let renamedOther = file(other.path, title: "The renamed file")
        let twice = continued(continued(first), as: secondSessionID)
        let new: Set = [newSessionID.ulidString]
        let progress = ExternalSessionIndexState(filesFound: 9, filesRead: 8, isComplete: false)
        return [
            ContinueCase("first change", [.hidden(continued(first))]),
            ContinueCase("after a change of the row", [.both(row(renamedSession)), .hidden(continued(renamedSession))]),
            ContinueCase(
                "the row with the change has the new session too",
                [.row(renamedSession), .hidden(continued(renamedSession))]),
            ContinueCase(
                "in one change with a different row",
                [
                    Pair(
                        with: .change(indexChange([continued(first), Host.automatedSession])),
                        without: row(Host.automatedSession))
                ]),
            ContinueCase(
                "before a remove and a new read of the row",
                [.hidden(continued(first)), .both(.removeFile(first)), .row(first)]),
            ContinueCase("two hidden continues", [.hidden(continued(first)), .hidden(twice)]),
            ContinueCase(
                "after a visible continue", [.both(row(continued(first))), .hidden(twice)], owned: new),
            ContinueCase(
                "of a row that starts with a visible one", [.hidden(twice)], owned: new, sessions: [continued(first)]),
            ContinueCase(
                "with a new progress of the index, and then the progress alone",
                [
                    Pair(
                        with: .change(ExternalSessionChange(changed: [continued(first)], indexState: progress)),
                        without: nil),
                    .both(.change(ExternalSessionChange(changed: [], indexState: progress))),
                ]),
            ContinueCase(
                "of a row that becomes visible before a second hidden one",
                [
                    // In the two indexes, the client can see the first new
                    // session after the first phase.
                    Phase(steps: [.both(row(continued(first)))]), Phase(steps: [.hidden(twice)], owned: new),
                    Phase(
                        steps: [
                            Pair(
                                with: row(continued(continued(renamedSession), as: secondSessionID)),
                                without: row(continued(renamedSession)))
                        ], owned: new),
                ]),
            ContinueCase(
                "after the client lost a visible one",
                [Phase(owned: new), Phase(steps: [.hidden(twice)]), Phase(steps: [.both(row(renamedSession))])],
                sessions: [continued(first)]),
            ContinueCase(
                "while the read of the directory fails", [Phase(steps: [.hidden(continued(first))], lateRows: [])]),
            ContinueCase(
                "with a change of the row, while the read of the directory fails",
                [
                    Phase(
                        steps: [
                            Pair(
                                with: .change(indexChange([continued(renamedSession), Host.automatedSession])),
                                without: row(Host.automatedSession))
                        ], lateRows: [renamedSession])
                ]),
            ContinueCase(
                "of a row that the index adds during the start", [.hidden(continued(first))], sessions: [],
                start: [.both(row(first))]),
            ContinueCase(
                "before a change of the row, during the start",
                start: [.hidden(continued(first)), .row(renamedSession)]),
            ContinueCase(
                "before the removal of the file, during the start",
                start: [.hidden(continued(first)), .both(.removeFile(first))]),
            ContinueCase(
                "of the first of two files with one id", [.hidden(continued(first))], sessions: [first, other]),
            ContinueCase(
                "of the second of two files with one id", [.hidden(continued(other))], sessions: [first, other]),
            ContinueCase(
                "after the removal of the second of two files with one id",
                [.both(.removeFile(other)), .hidden(continued(first))], sessions: [first, other]),
            ContinueCase(
                "after the removal of the first of two files with one id",
                [.both(.removeFile(first)), .hidden(continued(other))], sessions: [first, other]),
            ContinueCase(
                "after the removal of one of two files with one id during the start", [.hidden(continued(other))],
                sessions: [first, other], start: [.both(.removeFile(first))]),
            ContinueCase(
                "between the removal of one of two files with one id and the change of the other one",
                [.both(.removeFile(first)), .hidden(continued(other)), .row(renamedOther)], sessions: [first, other]),
            ContinueCase(
                "between the removal of one of two files and the change of the other one, during the start",
                sessions: [first, other],
                start: [.both(.removeFile(first)), .hidden(continued(other)), .row(renamedOther)]),
            ContinueCase(
                "between two removals of one id and the change of the file that stays",
                [
                    .both(.removeFile(first)), .both(.removeFile(third)), .hidden(continued(other)),
                    .row(renamedOther),
                ], sessions: [first, other, third]),
            ContinueCase(
                "between the removals of two files with one id",
                [.both(.removeFile(first)), .hidden(continued(other)), .both(.removeFile(other))],
                sessions: [first, other]),
        ]
    }()

    /// Sequences where an external client still gets a different result, from the
    /// list of the card ``openCard``: a row that goes back to its first value
    /// before the filter read the older rows of the stream.
    static let knownDifferences: [ContinueCase] = [
        ContinueCase(
            "before a change during the start, and then the return to the first row",
            [.both(row(Host.typedSession))],
            start: [.hidden(continued(Host.typedSession)), .both(row(renamedSession))]),
        ContinueCase(
            "between a change before the stream and the return to the first row in the stream",
            beforeStream: [.both(row(renamedSession))],
            start: [.hidden(continued(renamedSession)), .both(row(Host.typedSession))]),
    ]

    /// The card of the sequences of ``knownDifferences``.
    static let openCard = "01M977DHX0FX332ZPD7CDS1QEX"

    /// The index does all the steps before the filter can read it again, so the
    /// order is fixed. The client can guess that a hidden continue is probable.
    /// It must get no id of the hidden session, and its last row must be the row
    /// of the index.
    @Test("in some sequences a hidden continue gives one more row, but no id", arguments: knownDifferences)
    func aKnownDifferenceGivesNoIDAndLosesNoRow(_ testCase: ContinueCase) async throws {
        let with = try await Self.externalEvents(testCase.script, order: .together)
        let without = try await Self.externalEvents(testCase.script, isWith: false, order: .together)

        withKnownIssue("Card \(Self.openCard): the feed does not hide the hidden continue.") {
            #expect(with == without)
        }
        for event in with {
            #expect(!event.contains(Self.newSessionID.ulidString))
        }
        for events in [with, without] {
            let titles = events.flatMap { event in ["Fix the parser", "Fix the lexer"].filter(event.contains) }
            // With no event of the row, the client has the first row.
            #expect((titles.last ?? "Fix the parser") == "Fix the parser", "\(events)")
        }
    }

    /// A file of the id of the typed session.
    private static func file(_ path: String, title: String) -> ExternalSessionSummary {
        var session = Host.typedSession
        (session.path, session.title) = (path, title)
        return session
    }

    /// An external client gets the same events from an index where a continue
    /// made a hidden session and from an index with no hidden continue, also
    /// when the changes of the start are before the stream or in it.
    @Test(
        "a continue that makes a hidden session gives an external client no event", arguments: continueCases,
        Order.allCases)
    func aHiddenContinueGivesNoEvent(_ testCase: ContinueCase, _ order: Order) async throws {
        var beforeStream = testCase.script
        (beforeStream.beforeStream, beforeStream.inStream) = (beforeStream.inStream, [])
        for script in [testCase.script, beforeStream] {
            let with = try await Self.externalEvents(script, order: order)
            let without = try await Self.externalEvents(script, isWith: false, order: order)

            #expect(with == without, "the steps before the stream: \(script.beforeStream.count)")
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
        let plain = Pair.both(.change(ExternalSessionChange(changed: [], indexState: Host.completeIndex)))

        let events = try await Self.externalEvents(
            Script(phases: [Phase(steps: [plain, plain])]), order: .together)

        #expect(events.count == 4, "\(events)")
        #expect(events.first?.contains("\"isComplete\":true") == true)
    }

    /// The row is in the second read of the index, and in the stream or not. The
    /// client gets it one time.
    @Test(
        "a row that the index adds or changes during the start gives one event", arguments: [false, true],
        Order.allCases)
    func aRowOfTheStartGivesOneEvent(isInStream: Bool, _ order: Order) async throws {
        let steps = [Pair.both(Self.row(Self.renamedSession)), .both(Self.row(Host.automatedSession))]

        let events = try await Self.externalEvents(
            Script(beforeStream: isInStream ? [] : steps, inStream: isInStream ? steps : []), order: order)

        for text in ["Fix the lexer", Host.automatedSession.sourceID] {
            #expect(events.filter { $0.contains(text) }.count == 1, "\(events)")
        }
    }

    /// The row of the first read is not an old row for all time: a file can go
    /// back to it, for example with a restore that keeps the date.
    @Test(
        "a row that changes during the start and goes back to its first value later gives an event",
        arguments: [false, true], Order.allCases)
    func aRowThatGoesBackGivesAnEvent(isInStream: Bool, _ order: Order) async throws {
        let change = [Pair.both(Self.row(Self.renamedSession))]

        let events = try await Self.externalEvents(
            Script(
                beforeStream: isInStream ? [] : change, inStream: isInStream ? change : [],
                phases: [Phase(), Phase(steps: [.both(Self.row(Host.typedSession))])]),
            order: order)

        let titles = events.flatMap { event in
            ["Fix the parser", "Fix the lexer"].filter(event.contains)
        }
        #expect(titles == ["Fix the lexer", "Fix the parser"], "\(events)")
    }

    /// A client removes each row of a removed id. Thus the event of the removal
    /// also has the files of that id that the index has now: the file that stays,
    /// and a file that came back before the filter read the index.
    @Test(
        "the removal of one of two files with one id gives the files that stay", arguments: [false, true],
        Order.allCases)
    func aRemovalGivesTheFilesThatStay(comesBack: Bool, _ order: Order) async throws {
        let steps: [Pair] =
            [.both(.removeFile(Host.typedSession))] + (comesBack ? [.both(Self.row(Host.typedSession))] : [])

        let events = try await Self.externalEvents(
            Script(sessions: [Host.typedSession, Self.sameIDSession], phases: [Phase(steps: steps)]), order: order)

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
