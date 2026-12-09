// `SessionsGraphRecentPageTests` — the behavioral suite of the pages of the
// `recentSessions` query of the `sessions` GraphQL endpoint: one
// `SessionPage` of the page standard of Extras (`first`, `after`; `items`,
// `nextCursor`, `unknownKeys` and `total`) in the recent order, the last use
// first, card 01M9DQFT8WXE5C8NKPH5Z90JYF.
//
// Each case registers its sessions with fixed last-use times in its own
// `InMemorySessionDirectory`. The clock of the directory gives one fixed time
// after each registered use, thus a use during a read moves the session to
// the front of the list. No case reads a clock or waits.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the pages of `Query.recentSessions`: the used
/// sessions that are not pinned, in pages of the page standard, the last use
/// first.
@Suite("SessionsGraphRecentPageTests")
struct SessionsGraphRecentPageTests {

    // MARK: - Constants

    /// The shared fixtures of the sessions tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The page size of the cases.
    private static let smallPageSize = 2

    /// The second of the id of each used session, in the order of their
    /// uses, the first use first. Neither the ascending nor the descending
    /// id order is the use order, thus an order by id does not give the
    /// recent order. The count is two full pages and a part of a third page.
    private static let idSeconds: [TimeInterval] = [3, 0, 4, 1, 2]

    /// The number of used sessions of a case.
    private static let usedCount = idSeconds.count

    /// The number of sessions of the tie case, which have one last use: more
    /// than one page, so a page ends inside the tie.
    private static let tieCount = smallPageSize + 1

    /// The seconds from the fixed time of the fixtures to the clock of the
    /// directory: after each registered use.
    private static let clockOffset: TimeInterval = 1_000

    /// The `recentSessions` query with a size and a cursor.
    private static let pageQuery =
        "query($first: Int, $after: String) { recentSessions(first: $first, after: $after) { items { id } "
        + "nextCursor unknownKeys total } }"

    /// The `sessions` query with a size, for a cursor of another list.
    private static let sessionsQuery = "query($first: Int) { sessions(first: $first) { nextCursor } }"

    /// The name of the list field.
    private static let field = "recentSessions"

    // MARK: - Helpers

    /// One page of a `recentSessions` response.
    private struct Page {
        /// The session ids of the page, in order.
        let ids: [String]

        /// The cursor of the next page, or `nil` on the last page.
        let nextCursor: String?

        /// The count of the sessions of the whole list.
        let total: Int?
    }

    /// The time `offset` seconds after the fixed time of the fixtures.
    ///
    /// - Parameter offset: The seconds after the fixed time.
    /// - Returns: The time.
    private static func time(_ offset: TimeInterval) -> Date {
        Fixtures.fixedDate.addingTimeInterval(offset)
    }

    /// The sessions of one case: ``usedCount`` sessions that a client used,
    /// one use each second, with the ids of ``idSeconds``, a pinned session
    /// that a client used last of all, and a session that no client opened.
    private struct Recent {
        /// The directory, with a clock after each registered use.
        let directory = InMemorySessionDirectory(now: { SessionsGraphRecentPageTests.time(clockOffset) })

        /// The endpoint over the directory.
        let graph: SessionsGraph

        /// The id of each used session that is not pinned, the last use
        /// first.
        let used: [String]

        /// Registers each session.
        init() {
            let count = SessionsGraphRecentPageTests.usedCount
            let summaries = SessionsGraphRecentPageTests.idSeconds.enumerated().map { use, idSecond in
                Fixtures.summary(
                    id: ULID(timestamp: SessionsGraphRecentPageTests.time(idSecond)),
                    lastUsedAt: SessionsGraphRecentPageTests.time(TimeInterval(use + 1)))
            }
            for summary in summaries {
                directory.register(summary)
            }
            directory.register(
                Fixtures.summary(
                    pinnedAt: SessionsGraphRecentPageTests.time(0),
                    lastUsedAt: SessionsGraphRecentPageTests.time(TimeInterval(count + 1))))
            directory.register(Fixtures.summary())
            used = summaries.reversed().map(\.id.ulidString)
            graph = SessionsGraph.endpoint(of: directory)
        }

        /// Marks a session as used now, at the clock of the directory.
        ///
        /// - Parameter id: The session id.
        /// - Throws: An error of the directory.
        func use(_ id: String) async throws {
            _ = try await directory.markUsed(try #require(ULID(ulidString: id)))
        }
    }

    /// Runs ``pageQuery``.
    ///
    /// - Parameters:
    ///   - first: The page size, or `nil` for the default.
    ///   - cursor: The cursor, or `nil` for the first page.
    ///   - graph: The endpoint.
    /// - Returns: The response.
    /// - Throws: What ``GraphQLReply/run(_:variables:viewer:on:)`` throws.
    private static func run(
        first: Int? = nil, after cursor: String? = nil, on graph: SessionsGraph
    ) async throws -> GraphQLReply {
        let variables: [String: Map] = [
            "first": first.map { .number(Number($0)) } ?? .null, "after": cursor.map(Map.string) ?? .null,
        ]
        return try await GraphQLReply.run(pageQuery, variables: variables, on: graph)
    }

    /// Reads one page.
    ///
    /// - Parameters:
    ///   - first: The page size, or `nil` for the default.
    ///   - cursor: The cursor, or `nil` for the first page.
    ///   - graph: The endpoint.
    /// - Returns: The page.
    /// - Throws: What ``run(first:after:on:)`` throws, or an error when the
    ///   response has no page.
    private static func page(
        first: Int? = smallPageSize, after cursor: String? = nil, on graph: SessionsGraph
    ) async throws -> Page {
        let object = try await run(first: first, after: cursor, on: graph).object(field)
        let items = try #require(object["items"] as? [[String: Any]])
        return Page(
            ids: items.compactMap { $0["id"] as? String }, nextCursor: object["nextCursor"] as? String,
            total: object["total"] as? Int)
    }

    /// Reads each page of ``smallPageSize`` from a cursor to the last page,
    /// and gives the id of each session of each page.
    ///
    /// - Parameters:
    ///   - cursor: The cursor of the first page to read, or `nil` for the
    ///     first page of all.
    ///   - graph: The endpoint.
    /// - Returns: The ids, in order.
    /// - Throws: What ``page(first:after:on:)`` throws, or an error when the
    ///   read does not end after more pages than sessions.
    private static func ids(after cursor: String? = nil, on graph: SessionsGraph) async throws -> [String] {
        var ids: [String] = []
        var next = cursor
        // A loop and not a `map`: each page needs the cursor of the page
        // before. The bound stops a cursor that never ends: each page has one
        // session or more, thus a read has at most one page for each session.
        for _ in 0...usedCount {
            let page = try await page(after: next, on: graph)
            ids += page.ids
            next = page.nextCursor
            if next == nil {
                return ids
            }
        }
        Issue.record("The read did not end after \(usedCount + 1) pages.")
        return ids
    }

    // MARK: - Pages

    @Test("the pages give each used session that is not pinned one time, the last use first")
    func thePagesAreInTheRecentOrder() async throws {
        let recent = Recent()

        let ids = try await Self.ids(on: recent.graph)

        #expect(ids == recent.used)
    }

    @Test("total is the count of the whole list, on the second page too")
    func theTotalCountsTheWholeList() async throws {
        let recent = Recent()
        let first = try await Self.page(on: recent.graph)

        let second = try await Self.page(after: first.nextCursor, on: recent.graph)

        #expect(first.total == Self.usedCount && second.total == Self.usedCount)
    }

    /// Sessions with one last use come in the descending order of their ids,
    /// and the keyset of the cursor holds that order: a page that ends inside
    /// the tie loses no session and gives no session two times.
    @Test("sessions with one last use come in the descending id order, also across a page")
    func sessionsWithOneLastUseComeInTheDescendingIDOrder() async throws {
        let directory = InMemorySessionDirectory(now: { Self.time(Self.clockOffset) })
        let tied = (0..<Self.tieCount).map { _ in Fixtures.summary(lastUsedAt: Self.time(1)) }
        for summary in tied {
            directory.register(summary)
        }

        let ids = try await Self.ids(on: SessionsGraph.endpoint(of: directory))

        #expect(ids == tied.map(\.id.ulidString).sorted(by: >))
    }

    // MARK: - A use between two pages

    /// The cursor holds the last-use time and the id of the last session of
    /// its page. A use of that session moves it to the front, and the next
    /// pages start after the time in the cursor: they give each other session
    /// one time, and not the used session again.
    @Test("a use of the last session of a page between two pages does not move the next pages")
    func aUseOfTheCursorSessionMovesNoPage() async throws {
        let recent = Recent()
        let first = try await Self.page(on: recent.graph)

        try await recent.use(recent.used[Self.smallPageSize - 1])
        let rest = try await Self.ids(after: first.nextCursor, on: recent.graph)

        #expect(rest == Array(recent.used.dropFirst(Self.smallPageSize)))
    }

    /// A session of a later page that is used between two pages moves to the
    /// front, before the cursor. The next pages give each other session one
    /// time, and no session of the pages before again; the used session is
    /// at the front of a new read.
    @Test("a use of a session of a later page between two pages moves it to the front of a new read")
    func aUseOfALaterSessionMovesItToTheFront() async throws {
        let recent = Recent()
        let first = try await Self.page(on: recent.graph)
        let moved = recent.used[Self.usedCount - 1]

        try await recent.use(moved)
        let rest = try await Self.ids(after: first.nextCursor, on: recent.graph)
        let newRead = try await Self.page(on: recent.graph)

        #expect(rest == Array(recent.used.dropFirst(Self.smallPageSize).dropLast()))
        #expect(newRead.ids.first == moved)
    }

    // MARK: - The cursor and the size

    @Test("a first below 1 gives INVALID_PAGE_SIZE")
    func aBadSizeGivesInvalidPageSize() async throws {
        let reply = try await Self.run(first: 0, on: Recent().graph)

        #expect(reply.codes == ["INVALID_PAGE_SIZE"])
    }

    @Test("a cursor that the endpoint did not give gives INVALID_CURSOR")
    func aMalformedCursorGivesInvalidCursor() async throws {
        let reply = try await Self.run(after: "not-a-cursor", on: Recent().graph)

        #expect(reply.codes == ["INVALID_CURSOR"])
    }

    @Test("a cursor of the sessions list gives INVALID_CURSOR")
    func aCursorOfTheSessionsListGivesInvalidCursor() async throws {
        let recent = Recent()
        let other = try await GraphQLReply.run(
            Self.sessionsQuery, variables: ["first": .number(Number(Self.smallPageSize))], on: recent.graph)
        let cursor = try #require(try other.object("sessions")["nextCursor"] as? String)

        let reply = try await Self.run(after: cursor, on: recent.graph)

        #expect(reply.codes == ["INVALID_CURSOR"])
    }

    /// The old argument `limit` is gone, with no alias: `first` is the one
    /// name of the size.
    @Test("the old argument limit gives GRAPHQL_VALIDATION_FAILED")
    func theOldLimitArgumentIsRefused() async throws {
        let reply = try await GraphQLReply.run(
            "{ recentSessions(limit: \(Self.smallPageSize)) { items { id } } }", on: Recent().graph)

        #expect(reply.codes == ["GRAPHQL_VALIDATION_FAILED"], "errors: \(reply.messages)")
    }

    // MARK: - The page standard

    @Test("the pages of the Recent list conform, and its cursor opens no other list")
    func thePagesConform() async throws {
        let directory = InMemorySessionDirectory(now: { Self.time(Self.clockOffset) })
        let sessions = (1...GraphQLPageConformance.itemCount).map { second in
            Fixtures.summary(lastUsedAt: Self.time(TimeInterval(second)))
        }
        for summary in sessions {
            directory.register(summary)
        }
        // The check sends the cursor of the first page to each other list. A
        // real searcher and a real host refuse a cursor that they did not
        // give: the searcher and the host of this case refuse that cursor.
        let firstCursor = try #require(
            try await Self.page(first: nil, on: SessionsGraph.endpoint(of: directory)).nextCursor)
        let endpoint = SessionsGraph.endpoint(
            of: directory, searcher: RecordingQuerySearcher(failure: SessionSearchError.invalidCursor(firstCursor)),
            externalSessionHost: FakeExternalSessionHost(invalidCursor: firstCursor))

        let problems = await GraphQLPageConformance.problems(
            ofList: Self.field, on: endpoint,
            otherLists: [
                "searchSessions": #"query: "a""#,
                SessionNames.messagesField: #"sessionId: "\#(sessions[0].id.ulidString)""#,
            ])

        #expect(problems == [])
    }
}
