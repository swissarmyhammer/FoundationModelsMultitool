// `SessionsUnifiedSearchTests` — the group `sessions` in the unified search:
// the root field `search(query:first:nouns:after:)` of `sah` (Extras
// `docs/SHARED-SURFACES.md`, "The unified search"; card `^n6pvmys`). The
// search page of `searchSessions` gives the rows of the unified search, so the
// composer finds `sessions` as a search group with no change of its own.
//
// `sessions` is a `server` group, not a `sessionFolder` group: a call with no
// session and no `nouns` still gives its section.
//
// Each case uses its own `InMemorySessionDirectory` and a fake searcher that
// gives a fixed page. No case reads a clock or waits.

import Foundation
import FoundationModelsExtras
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

    /// The number of hits of the found session.
    private static let hitCount = 1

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
                                    entryID: nil, kind: .agent, author: nil, date: nil,
                                    snippet: SessionsUnifiedSearchTests.snippet, ranges: [], terms: [])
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
}
