// `SessionsGraphPageTests` — the behavioral suite of the `sessions` query of
// the `sessions` GraphQL endpoint: one `SessionPage` of the page standard of
// Extras (`first`, `after`, `filter`; `items`, `nextCursor`, `unknownKeys` and
// `total`), card 01M98A8HVE0Z6WPPV6E1FF5WEC.
//
// Each case registers its sessions in its own `InMemorySessionDirectory`, and
// reads them in pages through `SessionsGraph`. Each session id has its own
// second, so the id order is known before the read. No case reads a
// clock or waits.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for `Query.sessions`: each session in pages of the page
/// standard, the newest first, with the one query text as its filter.
@Suite("SessionsGraphPageTests")
struct SessionsGraphPageTests {

    // MARK: - Constants

    /// The number of sessions of the cases with more than one default page.
    private static let crowdSize = 25

    /// The page size of the small cases.
    private static let smallPageSize = 2

    /// The `sessions` query with a filter, a size and a cursor.
    private static let pageQuery =
        "query($filter: String, $first: Int, $after: String) { sessions(filter: $filter, first: $first, "
        + "after: $after) { items { id } nextCursor unknownKeys total } }"

    /// The `sessions` query, with the short id and the slug of each session.
    private static let namesPageQuery = "{ sessions { items { shortId slug } } }"

    /// The title of the session of the names case.
    private static let apiTitle = "Fix the API tests"

    /// The slug of ``apiTitle``.
    private static let apiSlug = "fix-the-api-tests"

    /// The client ID of the trash of a case.
    private static let deviceClientId = "client-device"

    /// The filter that shows the sessions in the Trash.
    private static let trashedFilter = "is:trashed"

    /// A filter of one tag.
    private static let tagFilter = "tags:release"

    /// The tag of ``tagFilter``.
    private static let tag = "release"

    /// A filter whose key no session has.
    private static let unknownKeyFilter = "colour:red"

    /// The key of ``unknownKeyFilter``.
    private static let unknownKey = "colour"

    /// A filter that does not parse: a group with no end.
    private static let badFilter = "("

    /// The `sessions` query with a filter, with the trash time of each
    /// session.
    private static let trashTimeQuery =
        "query($filter: String) { sessions(filter: $filter) { items { id trashedAt } } }"

    /// The seconds from the fixed time of the fixtures to the trash of the
    /// trash time cases: one hour.
    private static let trashOffset: TimeInterval = 3600

    // MARK: - Helpers

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// One page of a `sessions` response.
    private struct Page {
        /// The session ids of the page, in order.
        let ids: [String]

        /// The cursor of the next page, or `nil` on the last page.
        let nextCursor: String?

        /// The keys of the filter that no session has.
        let unknownKeys: [String]

        /// The count of the sessions of the whole list after the filter.
        let total: Int?
    }

    /// A live root session whose id has the time `offset` seconds after the
    /// fixed time of the fixtures, so the id order is the offset order. A
    /// whole second keeps the millisecond of the id exact.
    ///
    /// - Parameters:
    ///   - offset: The seconds after the fixed time.
    ///   - tags: The tags of the session.
    /// - Returns: The summary.
    private static func session(at offset: Int, tags: Set<String> = []) -> SessionSummary {
        let time = Fixtures.fixedDate.addingTimeInterval(TimeInterval(offset))
        return Fixtures.summary(id: ULID(timestamp: time), tags: tags)
    }

    /// Registers `count` live root sessions, one each second from `first`, in
    /// `directory`.
    ///
    /// - Parameters:
    ///   - count: The number of sessions.
    ///   - first: The second of the first session.
    ///   - directory: The directory.
    /// - Returns: The id of each session, the newest first.
    @discardableResult
    private static func registerSessions(
        _ count: Int, from first: Int = 0, in directory: InMemorySessionDirectory
    ) -> [String] {
        (first..<first + count).reversed().map { offset in
            let summary = session(at: offset)
            directory.register(summary)
            return summary.id.ulidString
        }
    }

    /// Moves a session to the Trash.
    ///
    /// - Parameters:
    ///   - id: The session id.
    ///   - directory: The directory.
    /// - Throws: An error of the directory.
    private static func trash(_ id: String, in directory: InMemorySessionDirectory) async throws {
        _ = try await directory.trash(try #require(ULID(ulidString: id)), by: .user(clientID: deviceClientId))
    }

    /// Runs ``pageQuery``.
    ///
    /// - Parameters:
    ///   - filter: The filter, or `nil` for none.
    ///   - first: The page size, or `nil` for the default.
    ///   - cursor: The cursor, or `nil` for the first page.
    ///   - graph: The endpoint.
    /// - Returns: The response.
    /// - Throws: What ``GraphQLReply/run(_:variables:viewer:on:)`` throws.
    private static func run(
        filter: String? = nil, first: Int? = nil, after cursor: String? = nil, on graph: SessionsGraph
    ) async throws -> GraphQLReply {
        let variables: [String: Map] = [
            "filter": filter.map(Map.string) ?? .null, "first": first.map { .number(Number($0)) } ?? .null,
            "after": cursor.map(Map.string) ?? .null,
        ]
        return try await GraphQLReply.run(pageQuery, variables: variables, on: graph)
    }

    /// Reads one page.
    ///
    /// - Parameters:
    ///   - filter: The filter, or `nil` for none.
    ///   - first: The page size, or `nil` for the default.
    ///   - cursor: The cursor, or `nil` for the first page.
    ///   - graph: The endpoint.
    /// - Returns: The page.
    /// - Throws: What ``run(filter:first:after:on:)`` throws, or an error when
    ///   the response has no page.
    private static func page(
        filter: String? = nil, first: Int? = nil, after cursor: String? = nil, on graph: SessionsGraph
    ) async throws -> Page {
        let object = try await run(filter: filter, first: first, after: cursor, on: graph).object("sessions")
        let items = try #require(object["items"] as? [[String: Any]])
        return Page(
            ids: items.compactMap { $0["id"] as? String }, nextCursor: object["nextCursor"] as? String,
            unknownKeys: object["unknownKeys"] as? [String] ?? [], total: object["total"] as? Int)
    }

    /// Reads each page from a cursor to the last page, and gives each page.
    ///
    /// - Parameters:
    ///   - cursor: The cursor of the first page to read, or `nil` for the
    ///     first page of all.
    ///   - filter: The filter, or `nil` for none.
    ///   - graph: The endpoint.
    /// - Returns: The pages, in order.
    /// - Throws: What ``page(filter:first:after:on:)`` throws, or an error
    ///   when the read does not end after more pages than sessions.
    private static func pages(
        after cursor: String? = nil, filter: String? = nil, on graph: SessionsGraph
    ) async throws -> [Page] {
        var pages: [Page] = []
        var next = cursor
        // A loop and not a `map`: each page needs the cursor of the page
        // before. The bound stops a cursor that never ends.
        for _ in 0...crowdSize + 1 {
            let page = try await page(filter: filter, after: next, on: graph)
            pages.append(page)
            next = page.nextCursor
            if next == nil {
                return pages
            }
        }
        Issue.record("The read did not end after \(crowdSize + 1) pages.")
        return pages
    }

    /// The id of each session of each page, in order.
    ///
    /// - Parameter pages: The pages.
    /// - Returns: The ids.
    private static func ids(of pages: [Page]) -> [String] {
        pages.flatMap(\.ids)
    }

    // MARK: - Pages

    @Test("with no first, a page has 10 sessions, the newest first")
    func aPageWithNoFirstHasTheDefaultSize() async throws {
        let directory = InMemorySessionDirectory()
        let registered = Self.registerSessions(Self.crowdSize, in: directory)

        let page = try await Self.page(on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == Array(registered.prefix(ListPaging.defaultSize)))
    }

    @Test("the pages give each of 25 sessions one time, the newest first")
    func thePagesGiveEachSessionOneTime() async throws {
        let directory = InMemorySessionDirectory()
        let registered = Self.registerSessions(Self.crowdSize, in: directory)

        let pages = try await Self.pages(on: SessionsGraph.endpoint(of: directory))

        #expect(Self.ids(of: pages) == registered)
    }

    @Test("first cuts the page")
    func firstCutsThePage() async throws {
        let directory = InMemorySessionDirectory()
        let registered = Self.registerSessions(Self.crowdSize, in: directory)

        let page = try await Self.page(first: Self.smallPageSize, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == Array(registered.prefix(Self.smallPageSize)))
    }

    @Test("after gives the sessions after the cursor")
    func afterGivesTheNextPage() async throws {
        let directory = InMemorySessionDirectory()
        let registered = Self.registerSessions(Self.crowdSize, in: directory)
        let graph = SessionsGraph.endpoint(of: directory)
        let first = try await Self.page(first: Self.smallPageSize, on: graph)

        let second = try await Self.page(first: Self.smallPageSize, after: first.nextCursor, on: graph)

        #expect(second.ids == Array(registered.dropFirst(Self.smallPageSize).prefix(Self.smallPageSize)))
    }

    @Test("total is the count of the whole list, on the second page too")
    func theTotalCountsTheWholeList() async throws {
        let directory = InMemorySessionDirectory()
        Self.registerSessions(Self.crowdSize, in: directory)
        let graph = SessionsGraph.endpoint(of: directory)
        let first = try await Self.page(first: Self.smallPageSize, on: graph)

        let second = try await Self.page(first: Self.smallPageSize, after: first.nextCursor, on: graph)

        #expect(second.total == Self.crowdSize)
    }

    @Test("a full last page has no next cursor")
    func aFullLastPageHasNoNextCursor() async throws {
        let directory = InMemorySessionDirectory()
        Self.registerSessions(Self.smallPageSize, in: directory)

        let page = try await Self.page(first: Self.smallPageSize, on: SessionsGraph.endpoint(of: directory))

        #expect(page.nextCursor == nil)
    }

    /// A session that starts after the first page has a newer id than each
    /// session of the list, thus it comes before the cursor: the rest of the
    /// read gives each other session one time, and loses none.
    @Test("a session that starts during the read does not move the next pages")
    func aSessionThatStartsDuringTheReadMovesNoPage() async throws {
        let directory = InMemorySessionDirectory()
        let registered = Self.registerSessions(Self.crowdSize, in: directory)
        let graph = SessionsGraph.endpoint(of: directory)
        let first = try await Self.page(on: graph)

        Self.registerSessions(1, from: Self.crowdSize, in: directory)
        let rest = try await Self.pages(after: first.nextCursor, on: graph)

        #expect(first.ids + Self.ids(of: rest) == registered)
    }

    @Test("a session that is not live is in the list")
    func aRecordedSessionIsInTheList() async throws {
        let directory = InMemorySessionDirectory()
        var recorded = Self.session(at: 0)
        recorded.isLive = false
        directory.register(recorded)

        let page = try await Self.page(on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == [recorded.id.ulidString])
    }

    // MARK: - The filter

    @Test("a session in the Trash is not in the list with no filter")
    func aTrashedSessionIsHiddenByDefault() async throws {
        let directory = InMemorySessionDirectory()
        let registered = Self.registerSessions(Self.smallPageSize, in: directory)
        try await Self.trash(registered[0], in: directory)

        let page = try await Self.page(on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == Array(registered.dropFirst()))
    }

    @Test("is:trashed gives the sessions in the Trash")
    func isTrashedGivesTheTrash() async throws {
        let directory = InMemorySessionDirectory()
        let registered = Self.registerSessions(Self.smallPageSize, in: directory)
        try await Self.trash(registered[0], in: directory)

        let page = try await Self.page(filter: Self.trashedFilter, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == [registered[0]])
    }

    @Test("a filter of a tag gives only the sessions with the tag")
    func aTagFilterGivesTheTaggedSessions() async throws {
        let directory = InMemorySessionDirectory()
        Self.registerSessions(Self.smallPageSize, in: directory)
        let tagged = Self.session(at: Self.smallPageSize, tags: [Self.tag])
        directory.register(tagged)

        let page = try await Self.page(filter: Self.tagFilter, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == [tagged.id.ulidString])
    }

    @Test("an empty first page of a filter gives the keys that no session has")
    func anEmptyPageGivesTheUnknownKeys() async throws {
        let directory = InMemorySessionDirectory()
        Self.registerSessions(Self.smallPageSize, in: directory)

        let page = try await Self.page(filter: Self.unknownKeyFilter, on: SessionsGraph.endpoint(of: directory))

        #expect(page.unknownKeys == [Self.unknownKey])
    }

    @Test("a filter that does not parse gives INVALID_QUERY")
    func aBadFilterGivesInvalidQuery() async throws {
        let reply = try await Self.run(
            filter: Self.badFilter, on: SessionsGraph.endpoint(of: InMemorySessionDirectory()))

        #expect(reply.codes == [SearchQueryError.code])
    }

    // MARK: - The cursor and the size

    @Test("a cursor of another filter gives INVALID_CURSOR")
    func aCursorOfAnotherFilterGivesInvalidCursor() async throws {
        let directory = InMemorySessionDirectory()
        Self.registerSessions(Self.crowdSize, in: directory)
        let graph = SessionsGraph.endpoint(of: directory)
        let first = try await Self.page(on: graph)

        let reply = try await Self.run(filter: Self.trashedFilter, after: first.nextCursor, on: graph)

        #expect(reply.codes == ["INVALID_CURSOR"])
    }

    @Test("a cursor that the endpoint did not give gives INVALID_CURSOR")
    func aMalformedCursorGivesInvalidCursor() async throws {
        let reply = try await Self.run(
            after: "not-a-cursor", on: SessionsGraph.endpoint(of: InMemorySessionDirectory()))

        #expect(reply.codes == ["INVALID_CURSOR"])
    }

    @Test("a first below 1 gives INVALID_PAGE_SIZE")
    func aBadSizeGivesInvalidPageSize() async throws {
        let reply = try await Self.run(first: 0, on: SessionsGraph.endpoint(of: InMemorySessionDirectory()))

        #expect(reply.codes == ["INVALID_PAGE_SIZE"])
    }

    // MARK: - The fields of a session

    /// A session in the Trash gives the time of its trash, which the clock of
    /// the directory stamped, as `trashedAt` (D204).
    @Test("is:trashed gives the trashedAt of the session in the Trash")
    func aTrashedSessionGivesItsTrashTime() async throws {
        let trashDate = Fixtures.fixedDate.addingTimeInterval(Self.trashOffset)
        let directory = InMemorySessionDirectory(now: { trashDate })
        let session = Self.session(at: 0)
        directory.register(session)
        try await Self.trash(session.id.ulidString, in: directory)

        let reply = try await GraphQLReply.run(
            Self.trashTimeQuery, variables: ["filter": .string(Self.trashedFilter)],
            on: SessionsGraph.endpoint(of: directory))

        let items = try #require(try reply.object("sessions")["items"] as? [[String: Any]])
        #expect(items.first?["trashedAt"] as? String == DateTime(trashDate).rfc3339)
    }

    /// A restore clears the trash time: the session gives `trashedAt: null`
    /// (D204).
    @Test("a restored session gives trashedAt null")
    func aRestoredSessionGivesNoTrashTime() async throws {
        let directory = InMemorySessionDirectory(now: { Fixtures.fixedDate.addingTimeInterval(Self.trashOffset) })
        let session = Self.session(at: 0)
        directory.register(session)
        try await Self.trash(session.id.ulidString, in: directory)
        _ = try await directory.putBack(session.id, by: .user(clientID: Self.deviceClientId))

        let reply = try await GraphQLReply.run(
            Self.trashTimeQuery, variables: ["filter": .null], on: SessionsGraph.endpoint(of: directory))

        let items = try #require(try reply.object("sessions")["items"] as? [[String: Any]])
        #expect(try #require(items.first)["trashedAt"] is NSNull)
    }

    /// Each session of a page has its short id and its slug.
    @Test("sessions gives the shortId and the slug of each session")
    func aPageGivesTheShortIDAndTheSlug() async throws {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary(title: Self.apiTitle)
        directory.register(session)

        let reply = try await GraphQLReply.run(Self.namesPageQuery, on: SessionsGraph.endpoint(of: directory))
        let items = try #require(try reply.object("sessions")["items"] as? [[String: Any]])

        #expect(items.first?["shortId"] as? String == session.shortID)
        #expect(items.first?["slug"] as? String == Self.apiSlug)
    }

    // MARK: - The page of the tool

    /// The number of sessions of the size cases.
    private static let sizeCount = 5

    /// One page size and the number of sessions of its first page.
    struct SizeCase: Sendable {
        /// The page size, or `nil` for no size.
        let size: Int?

        /// The number of sessions of the first page.
        let count: Int
    }

    /// No size, the largest size, a size over the number of sessions, that
    /// number, and a size under it.
    static let sizeCases = [
        SizeCase(size: nil, count: sizeCount), SizeCase(size: .max, count: sizeCount),
        SizeCase(size: .max - 1, count: sizeCount), SizeCase(size: sizeCount, count: sizeCount),
        SizeCase(size: smallPageSize, count: smallPageSize),
    ]

    @Test("a page with no size has each session, for the agent and for a client", arguments: sizeCases)
    func aPageWithNoSizeHasEachSession(_ sizeCase: SizeCase) async throws {
        let directory = InMemorySessionDirectory()
        let ids = Array(Self.registerSessions(Self.sizeCount, in: directory).reversed())

        for viewer in [nil, GraphQLViewer.testClient] {
            let page = try await SessionsVisibility(directory: directory, viewer: viewer)
                .page(matching: SessionQuery(), after: nil, size: sizeCase.size) { _ in true }

            #expect(page.summaries.map(\.id.ulidString) == Array(ids.prefix(sizeCase.count)))
            #expect(page.nextCursor?.ulidString == (sizeCase.count < ids.count ? ids[sizeCase.count - 1] : nil))
        }
    }

    @Test("the second page has the count of each session that matches, not of the sessions after the cursor")
    func theTotalCountsEachMatch() async throws {
        let directory = InMemorySessionDirectory()
        let ids = Array(Self.registerSessions(Self.sizeCount, in: directory).reversed())
        let cursor = try #require(ULID(ulidString: ids[Self.smallPageSize - 1]))

        let page = try await SessionsVisibility(directory: directory, viewer: nil)
            .page(matching: SessionQuery(), after: cursor, size: Self.smallPageSize) { _ in true }

        #expect(page.total == Self.sizeCount)
    }

    /// The number of the messages of ``FakeTranscriptMessageSource/transcript``
    /// that a read with no thoughts gives: each message but the one thought.
    private static let messagesWithNoThought = FakeTranscriptMessageSource.transcript.count - 1

    /// The size of the transcript page of the total case: smaller than the
    /// read, so the page is not the whole read.
    private static let transcriptPageSize = 1

    @Test("a transcript page has the count of each message that the read gives, also before its offset")
    func aTranscriptPageCountsEachMessageOfTheRead() throws {
        let request = try TranscriptPageRequest(
            offset: FakeTranscriptMessageSource.firstResponseNumber, entry: nil, limit: Self.transcriptPageSize,
            thoughts: nil)

        let page = try TranscriptPage(
            of: FakeTranscriptMessageSource.transcript, for: request, sessionName: SessionsToolText.sessionName(ULID()))

        #expect(page.total == Self.messagesWithNoThought)
    }
}
