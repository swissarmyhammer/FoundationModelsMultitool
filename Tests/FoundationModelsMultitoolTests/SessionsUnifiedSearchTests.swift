// `SessionsUnifiedSearchTests` — the group `sessions` in the unified search:
// the root field `search(query:first:nouns:after:folder:trashed:)` of `sah`
// (Extras `docs/SHARED-SURFACES.md`, "The unified search"; card `^n6pvmys`).
// The search page of `searchSessions` gives the rows of the unified search, so
// the composer finds `sessions` as a search group with no change of its own.
// The page also gives `rowHits`, so each row of a session has its hits, and
// `searchSessions` takes `folder` and `trashed`, so the root gives it both.
//
// `sessions` is a `server` group, not a `sessionFolder` group: a call with no
// session and no `nouns` still gives its section.
//
// Each case uses its own `InMemorySessionDirectory` and a fake searcher that
// gives a fixed page. No case reads a clock or waits.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Testing

@testable import FoundationModelsMultitool

@Suite("SessionsUnifiedSearchTests")
struct SessionsUnifiedSearchTests {
    /// The shared helpers of the unified search cases.
    private typealias Search = ComposedUnifiedSearchTests

    /// The title of the found session.
    private static let foundTitle = "Retry budget"

    /// The snippet of the hit of the found session.
    private static let snippet = "the retry budget is 3"

    /// The number of hits of the found session: more than the hits that the page gives.
    private static let hitCount = 3

    /// The entry id of the hit of the found session: the entry that a client scrolls to.
    private static let entryID = "turn-7"

    /// The author of the hit of the found session.
    private static let author = "Scout"

    /// The time of the hit of the found session.
    private static let hitDate = Date(timeIntervalSince1970: 1_780_000_000)

    /// The matched word of the hit, and its place in ``snippet``.
    private static let term = "retry"

    /// The range of ``term`` in ``snippet``.
    private static let termRange = 4..<9

    /// The folder of the tab of the client.
    private static let tabFolder = "/tmp/unified-search-tab"

    /// The selection of a section with the hits of each row.
    private static let hitsSelection =
        "{ sections { noun rows { id hitCount hits { entryId kind author at snippet ranges { start end } terms } } "
        + "error { code message } } }"

    /// The cursor of the next page that the fake searcher gives.
    private static let nextCursor = "page-2"

    /// The query of each case.
    private static let query = "query: \"retry\""

    /// The document that asks for the next rows of the sessions with a cursor.
    private static let moreQuery =
        "query($after: String) { search(query: \"retry\", nouns: [\"session\"], after: $after) "
        + "\(Search.selection) }"

    /// The sessions of one case, the endpoint of their directory with a fake
    /// searcher, and the test search groups `apples` and `zebras`.
    private struct Setup {
        /// The directory of the sessions.
        let directory = InMemorySessionDirectory()

        /// The found session.
        let found = SessionsToolFixtures.summary(title: SessionsUnifiedSearchTests.foundTitle)

        /// The fake searcher, which finds ``found``.
        let searcher: RecordingQuerySearcher

        /// The endpoint over ``directory``. The setup holds it, because the
        /// endpoint cache holds an endpoint weakly.
        let graph: SessionsGraph

        /// The unified search cases, with their probe of the test groups.
        let search = Search()

        /// Registers the found session, and gives the endpoint a searcher
        /// that finds it.
        init() {
            directory.register(found)
            searcher = RecordingQuerySearcher(
                page: SessionQueryPage(
                    sessions: [
                        SessionQueryResult(
                            session: found.id, hitCount: SessionsUnifiedSearchTests.hitCount,
                            hits: [
                                SessionSearchHit(
                                    entryID: SessionsUnifiedSearchTests.entryID, kind: .agent,
                                    author: SessionsUnifiedSearchTests.author,
                                    date: SessionsUnifiedSearchTests.hitDate,
                                    snippet: SessionsUnifiedSearchTests.snippet,
                                    ranges: [SessionsUnifiedSearchTests.termRange],
                                    terms: [SessionsUnifiedSearchTests.term])
                            ])
                    ],
                    externalSessions: [], nextCursor: SessionsUnifiedSearchTests.nextCursor, unavailableFolders: [],
                    unknownKeys: []))
            graph = SessionsGraph.endpoint(of: directory, searcher: searcher)
        }

        /// The groups of the composed schema: `zebras`, `sessions` and
        /// `apples`, not in the order of their names.
        ///
        /// - Returns: The groups.
        /// - Throws: An error of the schema builder of a test group.
        func groups() throws -> [GraphQLCatalogGroup] {
            try search.applesAndZebras() + [graph.catalogGroup]
        }

        /// Runs a document on the composed schema of ``groups()``.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - variables: The values of the variables of the document. The default has none.
        ///   - session: The session of the call. The default is the session of the unified search cases.
        /// - Returns: The response.
        /// - Throws: A fault of the run, or a response that does not decode.
        func run(
            _ document: String, variables: [String: Map] = [:], session: String? = Search.session
        ) async throws -> Search.Response {
            try await search.run(document, variables: variables, on: try groups(), session: session)
        }
    }

    @Test("sessions is a section of the root search, in the order of the names of the groups")
    func sessionsIsASectionInGroupNameOrder() async throws {
        let response = try await Setup().run(Search.search(Self.query))

        #expect(Search.nouns(of: response) == ["apple", SessionNames.session.singular, "zebra"], "\(response)")
    }

    @Test("with nouns [session], the root search gives the section of the sessions with the rows of searchSessions")
    func nounsSessionGivesTheRowsOfTheSessions() async throws {
        let response = try await Setup().run(Search.search(Self.query + ", nouns: [\"session\"]"))

        #expect(Search.shortForms(of: response) == ["session:-:\(Self.foundTitle)"], "\(response)")
    }

    @Test("the section of the sessions gives the nextCursor of searchSessions")
    func theSectionGivesTheNextCursor() async throws {
        let response = try await Setup().run(Search.search(Self.query + ", nouns: [\"session\"]"))

        #expect(Search.sections(of: response).first?["nextCursor"].string == Self.nextCursor, "\(response)")
    }

    @Test("the nextCursor of the section of the sessions as after, with nouns [session], goes to the searcher")
    func theNextCursorGoesToTheSearcher() async throws {
        let setup = Setup()

        _ = try await setup.run(Self.moreQuery, variables: ["after": .string(Self.nextCursor)])

        #expect(try await setup.searcher.onlyRequest().cursor == Self.nextCursor)
    }

    @Test("with nouns null, the server group sessions gives its section also for a call with no session")
    func sessionsGivesItsSectionWithNoSession() async throws {
        let response = try await Setup().run(Search.search(Self.query), session: nil)

        #expect(Search.nouns(of: response).contains(SessionNames.session.singular), "\(response)")
    }

    // MARK: - The folder and the Trash

    @Test("the folder of the root search goes to the searcher as the folder of the tab")
    func theFolderGoesToTheSearcher() async throws {
        let setup = Setup()

        _ = try await setup.run(Search.search(Self.query + ", folder: \"\(Self.tabFolder)\""))

        #expect(try await setup.searcher.onlyRequest().preferredFolder?.path == Self.tabFolder)
    }

    @Test("with no folder, the searcher gets no folder of the tab")
    func noFolderGivesNoFolderOfTheTab() async throws {
        let setup = Setup()

        _ = try await setup.run(Search.search(Self.query))

        #expect(try await setup.searcher.onlyRequest().preferredFolder == nil)
    }

    @Test("a folder that is not absolute gives the error of the sessions in their section, and the other sections stay")
    func relativeFolderIsTheErrorOfTheSectionOfTheSessions() async throws {
        let response = try await Setup().run(Search.search("query: \"fuji\", folder: \"tab\""))

        #expect(
            Search.shortForms(of: response) == [
                "apple:-:Fuji,Gala", "session:\(SessionsRefusal.Kind.invalidSession.rawValue):", "zebra:-:Zed",
            ], "\(response)")
    }

    @Test("trashed true of the root search also searches the sessions in the Trash")
    func trashedAlsoSearchesTheTrash() async throws {
        let setup = Setup()

        _ = try await setup.run(Search.search(Self.query + ", trashed: true"))

        #expect(try await setup.searcher.onlyRequest().query.expression == Self.expression(withTrash: true))
    }

    @Test("with no trashed, the root search does not search the sessions in the Trash")
    func noTrashedDoesNotSearchTheTrash() async throws {
        let setup = Setup()

        _ = try await setup.run(Search.search(Self.query))

        #expect(try await setup.searcher.onlyRequest().query.expression == Self.expression(withTrash: false))
    }

    /// Gives the expression that the searcher gets for the query `retry`.
    ///
    /// - Parameter withTrash: `true` for a search that also covers the Trash.
    /// - Returns: The expression.
    /// - Throws: An error of the parse of the query.
    private static func expression(withTrash: Bool) throws -> SearchQuery.Expression {
        let words = try SearchQuery(parsing: term, timeZone: .current).expression
        guard withTrash else {
            return words
        }
        return .and(
            words.conjuncts + [try SearchQuery(parsing: "is:trashed || not:trashed", timeZone: .current).expression])
    }

    // MARK: - The hits

    /// Gives the first row of the section of the sessions of a response.
    ///
    /// - Parameter response: The response.
    /// - Returns: The row.
    /// - Throws: A failed requirement when the response has no such row.
    private static func sessionRow(of response: Search.Response) throws -> Map {
        let section = try #require(
            Search.sections(of: response).first { section in
                section["noun"].string == SessionNames.session.singular
            }, "\(response)")
        return try #require(section["rows"].array?.first, "\(response)")
    }

    @Test("the row of a session gives the id of the session and the count of its hits")
    func theRowGivesTheSessionAndItsHitCount() async throws {
        let setup = Setup()

        let row = try Self.sessionRow(of: try await setup.run(Search.search(Self.query, selection: Self.hitsSelection)))

        #expect(row["id"].string == setup.found.id.ulidString)
        #expect(row["hitCount"].int == Self.hitCount)
    }

    @Test("the hit of the row of a session gives the entry to scroll to, and what the transcript marks")
    func theHitGivesTheEntryToScrollTo() async throws {
        let response = try await Setup().run(Search.search(Self.query, selection: Self.hitsSelection))

        let hit = try #require(try Self.sessionRow(of: response)["hits"].array?.first, "\(response)")
        #expect(hit["entryId"].string == Self.entryID)
        #expect(hit["kind"].string == SessionsGraphSearchHitKind.agent.rawValue)
        #expect(hit["author"].string == Self.author)
        #expect(hit["at"].string == DateTime(Self.hitDate).rfc3339)
        #expect(hit["snippet"].string == Self.snippet)
        #expect(hit["ranges"].array?.map { range in [range["start"].int, range["end"].int] }
            == [[Self.termRange.lowerBound, Self.termRange.upperBound]])
        #expect(hit["terms"].array?.compactMap(\.string) == [Self.term])
    }

    @Test("the row of a noun whose search gives no hits has no hit beside the rows of the sessions")
    func theOtherRowsHaveNoHit() async throws {
        let response = try await Setup().run(Search.search("query: \"fuji\"", selection: Self.hitsSelection))

        let apples = try #require(Search.sections(of: response).first, "\(response)")
        #expect(apples["rows"].array?.map { row in row["hitCount"].int } == [0, 0], "\(response)")
        #expect(apples["rows"].array?.map { row in row["hits"].array?.count } == [0, 0], "\(response)")
    }
}
