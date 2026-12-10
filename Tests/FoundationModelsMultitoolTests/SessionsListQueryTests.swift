// `SessionsListQueryTests` — `list sessions` of the tool takes the one query
// text of the metadata registry in `filter`, as `Query.sessions` does
// (^5aq3yh1). The flat filters that it had are gone: each query form gives the
// sessions that the old field gave, and a call with an old field gets a
// corrective that names its query form.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Testing
import ULID

@testable import FoundationModelsMultitool

/// The tests of the query text of `list sessions`.
@Suite("SessionsListQueryTests")
struct SessionsListQueryTests {
    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The working folder of ``World/elsewhere``.
    private static let otherFolder = URL(fileURLWithPath: "/work/other", isDirectory: true)

    /// The agent id of ``World/reviewer``.
    private static let otherAgent = "reviewer"

    /// The tag of ``World/tagged``.
    private static let reviewTag = "review"

    /// The filter that only ``World/tagged`` matches.
    private static let reviewFilter = "#review"

    /// A directory with one session for each old filter field: each session
    /// differs from ``plain`` in one fact.
    private struct World: Sendable {
        /// The directory.
        let directory = InMemorySessionDirectory()

        /// A live, idle root session with no tag.
        let plain = Fixtures.summary()

        /// A session in ``otherFolder``.
        let elsewhere = Fixtures.summary(folder: otherFolder)

        /// A session of ``otherAgent``.
        let reviewer = Fixtures.summary(agent: otherAgent)

        /// A session with ``reviewTag``.
        let tagged = Fixtures.summary(tags: [reviewTag])

        /// A session whose turn runs.
        let working = Fixtures.summary()

        /// A subagent of ``plain``.
        let subagent: SessionSummary

        /// A root session that ``plain`` started.
        let started: SessionSummary

        /// A session that is on disk only.
        let recorded: SessionSummary

        /// A session in the Trash.
        let trashed = Fixtures.summary()

        /// Makes the directory with each session.
        ///
        /// - Throws: The error of the directory.
        init() async throws {
            subagent = Fixtures.summary(kind: .subagent, parentID: plain.id)
            started = Fixtures.summary(startedBy: plain.id)
            var offline = Fixtures.summary()
            offline.isLive = false
            recorded = offline
            for session in [plain, elsewhere, reviewer, tagged, working, subagent, started, recorded, trashed] {
                directory.register(session)
            }
            try directory.startUserTurn(of: working.id)
            _ = try await directory.trash(trashed.id, by: .user(clientID: "test"))
        }

        /// The answer of `list sessions` with some fields.
        ///
        /// - Parameter fields: The fields of the call.
        /// - Returns: The answer.
        /// - Throws: An error of the tool.
        func list(_ fields: [(String, any ConvertibleToGeneratedContent)] = []) async throws -> String {
            try await SessionsTool(directory: directory).call(arguments: Fixtures.payload("list sessions", fields))
        }

        /// The ids of the sessions that have a line in an answer of the list.
        ///
        /// - Parameter answer: The answer.
        /// - Returns: The ids.
        /// - Throws: The error of the directory.
        func listedIDs(in answer: String) async throws -> Set<ULID> {
            let lines = answer.split(separator: "\n").filter { $0.hasPrefix("- ") }
            let all = try await directory.sessions(matching: SessionQuery(trashed: nil, includesRecorded: true))
            return Set(all.map(\.id).filter { id in lines.contains { $0.hasPrefix("- \(id.ulidString)") } })
        }
    }

    /// One old filter field of `list sessions`, with its query form.
    struct FieldCase: Sendable, CustomTestStringConvertible {
        /// The name of the old field.
        let field: String

        /// The query form, given the id of the session that the parent and the
        /// starter terms name.
        let filter: @Sendable (ULID) -> String

        /// The directory query of the old field, given the same id.
        let oldQuery: @Sendable (ULID) -> SessionQuery

        /// The name of the case in the test report.
        var testDescription: String { field }
    }

    /// Each old filter field. `includeRecorded` has no term: the list holds
    /// the recorded sessions, so its form is no filter.
    static let fieldCases = [
        FieldCase(
            field: "cwd", filter: { _ in "workingDirectory:\(otherFolder.path)" },
            oldQuery: { _ in SessionQuery(workingDirectory: otherFolder, includesRecorded: true) }),
        FieldCase(
            field: "agent", filter: { _ in "agent.id:\(otherAgent)" },
            oldQuery: { _ in SessionQuery(agentID: otherAgent, includesRecorded: true) }),
        FieldCase(
            field: "tag", filter: { _ in reviewFilter },
            oldQuery: { _ in SessionQuery(tag: reviewTag, includesRecorded: true) }),
        FieldCase(
            field: "kind", filter: { _ in "kind:subagent" },
            oldQuery: { _ in SessionQuery(kind: .subagent, includesRecorded: true) }),
        FieldCase(
            field: "state", filter: { _ in "state:working" },
            oldQuery: { _ in SessionQuery(state: .working, includesRecorded: true) }),
        FieldCase(
            field: "state trashed", filter: { _ in "is:trashed" },
            oldQuery: { _ in SessionQuery(state: .trashed, trashed: nil, includesRecorded: true) }),
        FieldCase(
            field: "parent", filter: { "parentID:\($0.ulidString)" },
            oldQuery: { SessionQuery(parentID: $0, includesRecorded: true) }),
        FieldCase(
            field: "startedBy", filter: { "startedBy:\($0.ulidString)" },
            oldQuery: { SessionQuery(startedBy: $0, includesRecorded: true) }),
        FieldCase(
            field: "includeRecorded", filter: { _ in "" },
            oldQuery: { _ in SessionQuery(includesRecorded: true) }),
    ]

    @Test("the query form of each old field gives the sessions that the field gave", arguments: fieldCases)
    func aQueryFormGivesTheSessionsOfTheOldField(_ fieldCase: FieldCase) async throws {
        let world = try await World()
        let expected = Set(try await world.directory.sessions(matching: fieldCase.oldQuery(world.plain.id)).map(\.id))
        try #require(!expected.isEmpty)

        let answer = try await world.list([("filter", fieldCase.filter(world.plain.id))])

        #expect(try await world.listedIDs(in: answer) == expected, "answer: \(answer)")
    }

    @Test("the list with no filter holds the recorded sessions, and no session in the Trash")
    func theListWithNoFilterHidesTheTrash() async throws {
        let world = try await World()

        let ids = try await world.listedIDs(in: try await world.list())

        #expect(ids.contains(world.recorded.id))
        #expect(!ids.contains(world.trashed.id))
    }

    @Test("a filter that no session matches gives \"No sessions match.\"")
    func aFilterThatMatchesNoSessionSaysSo() async throws {
        let world = try await World()

        #expect(try await world.list([("filter", "#absent")]) == "No sessions match.")
    }

    @Test("a filter with a key that no session has names the key")
    func aFilterWithAnUnknownKeyNamesTheKey() async throws {
        let world = try await World()

        let answer = try await world.list([("filter", "parent:\(world.plain.id.ulidString)")])

        #expect(answer.hasPrefix("No sessions match.\n"), "answer: \(answer)")
        #expect(answer.contains("parent"), "answer: \(answer)")
    }

    @Test("a filter that does not parse is INVALID_QUERY")
    func aFilterThatDoesNotParseIsInvalidQuery() async throws {
        let world = try await World()

        let answer = try await world.list([("filter", "(")])

        #expect(answer.hasPrefix("\(SearchQueryError.code): "), "answer: \(answer)")
    }

    @Test("the next call of a filtered list gives the next sessions that match")
    func theCursorOfAFilteredListGivesTheNextPage() async throws {
        let world = try await World()
        let filter = ("filter", "kind:root")
        let first = try await world.list([filter, ("limit", 1)])
        let cursor = try #require(first.firstMatch(of: /and cursor (\S+)\.$/)?.1, "answer: \(first)")

        let second = try await world.list([filter, ("limit", 1), ("cursor", String(cursor))])

        let firstIDs = try await world.listedIDs(in: first)
        let secondIDs = try await world.listedIDs(in: second)
        #expect(secondIDs.count == 1, "answer: \(second)")
        #expect(firstIDs.isDisjoint(with: secondIDs), "answer: \(second)")
    }

    @Test("a cursor of one filter is INVALID_CURSOR with another filter")
    func aCursorOfAnotherFilterIsInvalid() async throws {
        let world = try await World()
        let first = try await world.list([("filter", "kind:root"), ("limit", 1)])
        let cursor = try #require(first.firstMatch(of: /and cursor (\S+)\.$/)?.1, "answer: \(first)")

        let answer = try await world.list([("filter", Self.reviewFilter), ("cursor", String(cursor))])

        #expect(answer.hasPrefix("\(PageError.invalidCursor.code): "), "answer: \(answer)")
    }

    /// Each old parameter name, also the aliases that it had, with a value and
    /// the text of the query form that the corrective names.
    static let retiredParameters: [(name: String, value: String, form: String)] = [
        ("cwd", "/work/other", "workingDirectory:<absolute path>"),
        ("agent", "reviewer", "agent:<id>"),
        ("agentId", "reviewer", "agent:<id>"),
        ("tag", "review", "#<tag>"),
        ("kind", "subagent", "kind:<root, subagent or fork>"),
        ("state", "trashed", "is:trashed"),
        ("parent", "01JD3W8F2K4M6P8R0T2V4X6Z8B", "parentID:<id>"),
        ("parentId", "01JD3W8F2K4M6P8R0T2V4X6Z8B", "parentID:<id>"),
        ("startedBy", "01JD3W8F2K4M6P8R0T2V4X6Z8B", "startedBy:<id>"),
        ("startedById", "01JD3W8F2K4M6P8R0T2V4X6Z8B", "startedBy:<id>"),
        ("includeRecorded", "true", "no filter"),
        ("include_recorded", "true", "no filter"),
    ]

    @Test(
        "a list with an old parameter lists nothing, and the corrective names its query form",
        arguments: retiredParameters)
    func anOldParameterGivesACorrective(_ name: String, _ value: String, _ form: String) async throws {
        let world = try await World()

        let answer = try await world.list([(name, value)])

        #expect(try await world.listedIDs(in: answer).isEmpty, "answer: \(answer)")
        #expect(answer.hasPrefix("\(SearchQueryError.code): "), "answer: \(answer)")
        #expect(answer.contains(name), "answer: \(answer)")
        #expect(answer.contains(form), "answer: \(answer)")
    }

    @Test("an old parameter with no value is not a filter, so the list runs")
    func anOldParameterWithNoValueIsIgnored() async throws {
        let world = try await World()

        let answer = try await SessionsTool(directory: world.directory).call(
            arguments: GeneratedContent(json: #"{"op": "list sessions", "tag": null, "cwd": " "}"#))

        #expect(try await world.listedIDs(in: answer).contains(world.plain.id), "answer: \(answer)")
    }

    @Test("list sessions has the parameters filter, limit and cursor, and no other")
    func theListHasTheParametersOfTheEndpoint() throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())

        let list = try #require(tool.operationDescriptors.first { $0.opString == "list sessions" })

        #expect(list.parameters.map(\.name) == ["filter", "limit", "cursor"])
    }
}
