// `SessionsGraphSearchTests` — the `searchSessions` field of the `sessions`
// GraphQL endpoint (D207 (d), (h), task `^c5dkdc6`).
//
// Each case registers its sessions in its own `InMemorySessionDirectory`,
// gives the endpoint of that directory a fake searcher or no searcher, and
// reads the field as the agent. The fake searcher gives a fixed page and
// records each request. No case reads a clock or waits.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for the `searchSessions` field of ``SessionsGraph``.
@Suite("SessionsGraphSearchTests")
struct SessionsGraphSearchTests {

    // MARK: - Constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The query of most cases.
    private static let queryText = "retry budget"

    /// The title of the found session.
    private static let foundTitle = "Retry budget"

    /// The title of the found session after a rename.
    private static let renamedTitle = "Retry budget, second pass"

    /// The number of hits of the found session.
    private static let hitCount = 7

    /// The wire id of the entry of the transcript hit.
    private static let entryID = "turn-3/agent-1"

    /// The snippet of the transcript hit.
    private static let snippet = "the retry budget is 3"

    /// The author of the transcript hit.
    private static let author = "agent"

    /// The start of the matched words in ``snippet``.
    private static let rangeStart = 4

    /// The end of the matched words in ``snippet``.
    private static let rangeEnd = 16

    /// The matched words of the transcript hit.
    private static let terms = ["retry", "budget"]

    /// The number of the message of the first hit.
    private static let messageNumber = 12

    /// The query of the message number of each hit.
    private static let messageNumberQuery =
        "query($query: String!) { searchSessions(query: $query) { items { hits { messageNumber } } } }"

    /// The metadata keys that the `SESSION` hit matched, not in order.
    private static let matchedKeys = ["title", "tag"]

    /// The query of the matched metadata keys of each hit.
    private static let matchedKeysQuery =
        "query($query: String!) { searchSessions(query: $query) { items { hits { matchedKeys } } } }"

    /// The cursor of the next page that the fake searcher gives.
    private static let nextCursor = "page-2"

    /// The folder that the fake searcher cannot read.
    private static let unavailableFolder = URL(fileURLWithPath: "/work/project")

    /// The folder of the tab of the client.
    private static let tabFolder = "/work/tab"

    /// The limit of a call that names `first`.
    private static let firstLimit = 5

    /// The document that asks for a score of each result, a field that the
    /// schema does not have: the place of a result is its rank.
    private static let scoreQuery = "query($query: String!) { searchSessions(query: $query) { items { score } } }"

    /// The external session of the page of the fake searcher.
    private static let externalSession = ExternalSessionSummary(
        source: "claude-code", sourceID: "3f2a9c1e-7b4d-4e8a-9c2f-1a2b3c4d5e6f", path: "project/3f2a9c1e.jsonl",
        size: 1_024, modified: Fixtures.fixedDate, cwd: URL(fileURLWithPath: "/work/project"), gitBranch: "main",
        title: "Retry budget of the parser", state: .read)

    /// The document that reads the external sessions of the page.
    private static let externalQuery = """
        query($query: String!) {
          searchSessions(query: $query) {
            externalSessions { field session { source sourceId title cwd gitBranch } }
          }
        }
        """

    /// The full document of the field: each field of each new type.
    private static let fullQuery = """
        query($query: String!) {
          searchSessions(query: $query) {
            nextCursor
            unavailableFolders
            items {
              session { id title }
              hitCount
              hits { entryId kind author at snippet ranges { start end } terms }
            }
          }
        }
        """

    /// The document that reads only the session ids of the results.
    private static let idsQuery = """
        query($query: String!) { searchSessions(query: $query) { items { session { id } } } }
        """

    /// The document that names one session and the limit.
    private static let oneSessionQuery = """
        query($query: String!, $session: ID!, $first: Int!) {
          searchSessions(query: $query, session: $session, first: $first) { items { hitCount } }
        }
        """

    /// The document that reads the session ids of a search of one session.
    private static let oneSessionIDsQuery = """
        query($query: String!, $session: ID!) {
          searchSessions(query: $query, session: $session) { items { session { id } } }
        }
        """

    /// The document that names the folder of the tab and a cursor.
    private static let folderQuery = """
        query($query: String!, $folder: String!, $after: String!) {
          searchSessions(query: $query, folder: $folder, after: $after) { nextCursor }
        }
        """

    /// The document that also asks for the sessions in the Trash.
    private static let trashedQuery = """
        query($query: String!) { searchSessions(query: $query, trashed: true) { nextCursor } }
        """

    /// The document with the old argument `archived`, which the schema does
    /// not have.
    private static let archivedQuery = """
        query($query: String!) { searchSessions(query: $query, archived: true) { nextCursor } }
        """

    /// The document with the old field `results`, which the schema does not
    /// have.
    private static let resultsQuery = """
        query($query: String!) { searchSessions(query: $query) { results { hitCount } } }
        """

    /// The document with the field `nodes`, which the schema does not have.
    private static let nodesQuery = """
        query($query: String!) { searchSessions(query: $query) { nodes { hitCount } } }
        """

    /// The document with the argument `includeTrashed`, a name of the tool
    /// that the schema does not have.
    private static let includeTrashedQuery = """
        query($query: String!) { searchSessions(query: $query, includeTrashed: true) { nextCursor } }
        """

    /// The document that names a filter.
    private static let filterQuery = """
        query($query: String!, $filter: String!) { searchSessions(query: $query, filter: $filter) { nextCursor } }
        """

    /// The document that names a size of the page.
    private static let sizeQuery = """
        query($query: String!, $first: Int!) { searchSessions(query: $query, first: $first) { nextCursor } }
        """

    /// The document that reads the four fields of the page standard.
    private static let pageQuery = """
        query($query: String!) {
          searchSessions(query: $query) { items { hitCount } nextCursor unknownKeys total }
        }
        """

    /// The document that reads each field of the rows of the unified search.
    private static let rowsQuery = """
        query($query: String!) {
          searchSessions(query: $query) { items { session { id } } rows { id noun title snippet matchedKeys } }
        }
        """

    /// The matched keys of the row of a found session: the keys of its hits,
    /// sorted.
    private static let rowMatchedKeys = ["tag", "title"]

    /// The filter of the filter cases.
    private static let filterText = "agent:codex"

    /// The unknown key of the page of the fake searcher.
    private static let unknownKey = "error"

    /// The count of the sessions that match, in the page of the fake searcher.
    private static let total = 42

    /// The document that reads the unavailable folders.
    private static let foldersQuery = """
        query($query: String!) { searchSessions(query: $query) { unavailableFolders } }
        """

    /// The document with the old name `text` of the argument `query`.
    private static let oldArgumentQuery = """
        { searchSessions(text: "retry budget") { nextCursor } }
        """

    // MARK: - Helpers

    /// The sessions of one case in their own directory, and the endpoint of
    /// that directory with its searcher.
    private struct Setup {
        /// The directory of the sessions.
        let directory = InMemorySessionDirectory()

        /// The found session.
        let found: SessionSummary

        /// A second found session, in ``SessionsGraphSearchTests/tabFolder``.
        let other: SessionSummary

        /// The fake searcher, or `nil` for an endpoint with no searcher.
        let searcher: RecordingQuerySearcher?

        /// The endpoint over ``directory``. The setup holds it, because the
        /// endpoint cache holds an endpoint weakly.
        let graph: SessionsGraph

        /// Registers two sessions, and gives the endpoint a searcher that
        /// finds both, or no searcher.
        ///
        /// - Parameter hasSearcher: False for an endpoint with no searcher.
        init(hasSearcher: Bool = true) {
            found = Fixtures.summary(title: SessionsGraphSearchTests.foundTitle)
            other = Fixtures.summary(folder: URL(fileURLWithPath: SessionsGraphSearchTests.tabFolder))
            directory.register(found)
            directory.register(other)
            let page = SessionQueryPage(
                sessions: [
                    SessionsGraphSearchTests.result(of: found.id), SessionsGraphSearchTests.result(of: other.id),
                ],
                externalSessions: [
                    ExternalSessionQueryResult(
                        session: SessionsGraphSearchTests.externalSession,
                        field: ExternalSessionQueryResult.titleField)
                ],
                nextCursor: SessionsGraphSearchTests.nextCursor,
                unavailableFolders: [SessionsGraphSearchTests.unavailableFolder],
                unknownKeys: [SessionsGraphSearchTests.unknownKey], total: SessionsGraphSearchTests.total)
            searcher = hasSearcher ? RecordingQuerySearcher(page: page) : nil
            graph = SessionsGraph.endpoint(of: directory, searcher: searcher)
        }

        /// Runs `document` with ``queryText`` as the `query` variable.
        ///
        /// - Parameters:
        ///   - document: The GraphQL document.
        ///   - variables: The other variables of the document.
        /// - Returns: The response.
        /// - Throws: What the endpoint throws.
        func run(_ document: String, variables: [String: Map] = [:]) async throws -> GraphQLReply {
            try await GraphQLReply.run(
                document,
                variables: variables.merging(["query": .string(SessionsGraphSearchTests.queryText)]) {
                    own, _ in own
                }, on: graph)
        }

        /// The one request that the searcher got.
        ///
        /// - Returns: The request.
        /// - Throws: An error when the setup has no searcher or the searcher
        ///   got no request.
        func onlyRequest() async throws -> SessionQueryRequest {
            let searcher = try #require(searcher)
            return try await searcher.onlyRequest()
        }

        /// The number of the requests that the searcher got.
        ///
        /// - Returns: The number.
        /// - Throws: An error when the setup has no searcher.
        func requestCount() async throws -> Int {
            try await #require(searcher).queryRequests.count
        }
    }

    /// The result of one session: a transcript hit and a `SESSION` hit.
    ///
    /// - Parameter id: The id of the session.
    /// - Returns: The result.
    private static func result(of id: ULID) -> SessionQueryResult {
        SessionQueryResult(
            session: id, hitCount: hitCount,
            hits: [
                SessionSearchHit(
                    entryID: entryID, kind: .agent, author: author, date: Fixtures.fixedDate, snippet: snippet,
                    ranges: [rangeStart..<rangeEnd], terms: terms, messageNumber: messageNumber),
                SessionSearchHit(
                    entryID: id.ulidString, kind: .session, author: nil, date: nil, snippet: foundTitle,
                    ranges: [], terms: [], matchedKeys: matchedKeys),
            ])
    }

    /// The first result of a response of ``fullQuery``.
    ///
    /// - Parameter reply: The response.
    /// - Returns: The result.
    /// - Throws: An error when the response has no result.
    private static func firstResult(of reply: GraphQLReply) throws -> [String: Any] {
        let results = try #require(try reply.object("searchSessions")["items"] as? [[String: Any]])
        return try #require(results.first, "errors: \(reply.messages)")
    }

    /// The hits of the first result of a response of ``fullQuery``.
    ///
    /// - Parameter reply: The response.
    /// - Returns: The hits.
    /// - Throws: An error when the response has no hit.
    private static func firstHits(of reply: GraphQLReply) throws -> [[String: Any]] {
        try #require(try firstResult(of: reply)["hits"] as? [[String: Any]])
    }

    /// The session ids of the results of a response.
    ///
    /// - Parameter reply: The response.
    /// - Returns: The ids, in the order of the results.
    /// - Throws: An error when the response has no result list.
    private static func resultIDs(of reply: GraphQLReply) throws -> [String] {
        let results = try #require(try reply.object("searchSessions")["items"] as? [[String: Any]])
        return results.compactMap { ($0["session"] as? [String: Any])?["id"] as? String }
    }

    // MARK: - The results

    @Test("a result of searchSessions has no score field")
    func aResultHasNoScore() async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.scoreQuery)

        #expect(reply.codes == ["GRAPHQL_VALIDATION_FAILED"], "errors: \(reply.messages)")
    }

    @Test("a search of one session gives only that session, also when the searcher gives another")
    func aSearchOfOneSessionGivesOnlyThatSession() async throws {
        let setup = Setup()

        let reply = try await setup.run(
            Self.oneSessionIDsQuery, variables: ["session": .string(setup.other.id.ulidString)])

        #expect(try Self.resultIDs(of: reply) == [setup.other.id.ulidString])
    }

    @Test("searchSessions gives the hit count of each result")
    func searchSessionsGivesTheHitCount() async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.fullQuery)

        #expect(try Self.firstResult(of: reply)["hitCount"] as? Int == Self.hitCount)
    }

    @Test("searchSessions gives the entry id, the kind, the author and the snippet of a hit")
    func searchSessionsGivesTheFactsOfAHit() async throws {
        let setup = Setup()

        let hit = try #require(try Self.firstHits(of: try await setup.run(Self.fullQuery)).first)

        #expect(
            [hit["entryId"], hit["kind"], hit["author"], hit["snippet"]] as? [String]
                == [Self.entryID, "AGENT", Self.author, Self.snippet])
    }

    @Test("searchSessions gives the date of a hit as a DateTime")
    func searchSessionsGivesTheDateOfAHit() async throws {
        let setup = Setup()

        let hit = try #require(try Self.firstHits(of: try await setup.run(Self.fullQuery)).first)

        #expect(hit["at"] as? String == DateTime(Fixtures.fixedDate).rfc3339)
    }

    @Test("searchSessions gives the ranges of the matched words of a hit")
    func searchSessionsGivesTheRanges() async throws {
        let setup = Setup()

        let hit = try #require(try Self.firstHits(of: try await setup.run(Self.fullQuery)).first)

        let ranges = try #require(hit["ranges"] as? [[String: Int]])
        #expect(ranges == [["start": Self.rangeStart, "end": Self.rangeEnd]])
    }

    @Test("searchSessions gives the matched words of a hit")
    func searchSessionsGivesTheTerms() async throws {
        let setup = Setup()

        let hit = try #require(try Self.firstHits(of: try await setup.run(Self.fullQuery)).first)

        #expect(hit["terms"] as? [String] == Self.terms)
    }

    @Test("searchSessions gives the message number of a hit, and null for a hit with no number")
    func searchSessionsGivesTheMessageNumber() async throws {
        let hits = try Self.firstHits(of: try await Setup().run(Self.messageNumberQuery))

        #expect(hits.map { $0["messageNumber"] as? Int } == [Self.messageNumber, nil])
    }

    @Test("searchSessions gives the sorted matched keys of each hit, and none for a hit that matched no key")
    func searchSessionsGivesTheMatchedKeys() async throws {
        let hits = try Self.firstHits(of: try await Setup().run(Self.matchedKeysQuery))

        #expect(hits.map { $0["matchedKeys"] as? [String] } == [[], Self.matchedKeys.sorted()])
    }

    @Test("searchSessions gives a SESSION hit with no author, no date, no range and no term")
    func searchSessionsGivesASessionHit() async throws {
        let setup = Setup()

        let hit = try #require(try Self.firstHits(of: try await setup.run(Self.fullQuery)).last)

        #expect(hit["kind"] as? String == "SESSION")
        #expect(hit["author"] is NSNull)
        #expect(hit["at"] is NSNull)
        #expect(hit["ranges"] as? [[String: Int]] == [])
        #expect(hit["terms"] as? [String] == [])
    }

    @Test("searchSessions gives the results in the order of the searcher")
    func searchSessionsKeepsTheOrderOfTheSearcher() async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.idsQuery)

        #expect(try Self.resultIDs(of: reply) == [setup.found.id.ulidString, setup.other.id.ulidString])
    }

    @Test("searchSessions gives the next cursor of the searcher")
    func searchSessionsGivesTheNextCursor() async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.fullQuery)

        #expect(try reply.object("searchSessions")["nextCursor"] as? String == Self.nextCursor)
    }

    @Test("searchSessions gives the path of each unavailable folder of a visible result")
    func searchSessionsGivesTheUnavailableFolders() async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.foldersQuery)

        #expect(
            try reply.object("searchSessions")["unavailableFolders"] as? [String] == [Self.unavailableFolder.path])
    }

    // MARK: - The external sessions

    @Test("searchSessions gives the field and the session of each external result")
    func searchSessionsGivesTheExternalResults() async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.externalQuery)

        let results = try #require(
            try reply.object("searchSessions")["externalSessions"] as? [[String: Any]], "errors: \(reply.messages)")
        let result = try #require(results.first)
        let session = try #require(result["session"] as? [String: Any])
        #expect(results.count == 1)
        #expect(result["field"] as? String == "title")
        #expect(
            [session["source"], session["sourceId"], session["title"], session["cwd"], session["gitBranch"]]
                as? [String]
                == [
                    Self.externalSession.source, Self.externalSession.sourceID, "Retry budget of the parser",
                    "/work/project", "main",
                ])
    }

    // MARK: - The session of a result

    @Test("the session of a result gives the facts of the directory")
    func theSessionOfAResultGivesTheFactsOfTheDirectory() async throws {
        let setup = Setup()

        let session = try #require(
            try Self.firstResult(of: try await setup.run(Self.fullQuery))["session"] as? [String: Any])

        #expect(session["title"] as? String == Self.foundTitle)
    }

    @Test("the session of a result gives the name after a rename")
    func theSessionOfAResultGivesTheNameAfterARename() async throws {
        let setup = Setup()
        _ = try await setup.directory.setTitle(Self.renamedTitle, of: setup.found.id)

        let session = try #require(
            try Self.firstResult(of: try await setup.run(Self.fullQuery))["session"] as? [String: Any])

        #expect(session["title"] as? String == Self.renamedTitle)
    }

    // MARK: - The request

    @Test("searchSessions gives the searcher the query that the registry parses")
    func searchSessionsGivesTheParsedQuery() async throws {
        let setup = Setup()

        _ = try await setup.run(Self.idsQuery)

        #expect(try await setup.onlyRequest().query == SearchQuery(parsing: Self.queryText, timeZone: .current))
    }

    @Test("searchSessions with no argument asks for 10 sessions, the first page and no filter")
    func searchSessionsHasTheDefaults() async throws {
        let setup = Setup()

        _ = try await setup.run(Self.idsQuery)

        let request = try await setup.onlyRequest()
        #expect(request.limit == ListPaging.defaultSize)
        #expect(request.cursor == nil)
        #expect(request.session == nil)
        #expect(request.filter == nil)
    }

    @Test("searchSessions(session:) asks for each hit of that session, up to first")
    func searchSessionsWithASessionAsksForEachHitOfIt() async throws {
        let setup = Setup()

        _ = try await setup.run(
            Self.oneSessionQuery,
            variables: ["session": .string(setup.found.id.ulidString), "first": .number(Number(Self.firstLimit))])

        let request = try await setup.onlyRequest()
        #expect(request.session == setup.found.id)
        #expect(request.limit == Self.firstLimit)
    }

    @Test("searchSessions(session:) with a text that is not a session id gives INVALID_SESSION")
    func searchSessionsWithAWrongSessionIDGivesTheRefusal() async throws {
        let setup = Setup()

        let reply = try await setup.run(
            Self.oneSessionQuery,
            variables: ["session": .string("not-an-id"), "first": .number(Number(Self.firstLimit))])

        #expect(reply.codes == ["INVALID_SESSION"])
    }

    @Test("searchSessions(folder:) makes the folder of the tab the preferred folder")
    func searchSessionsWithAFolderPrefersIt() async throws {
        let setup = Setup()

        _ = try await setup.run(
            Self.folderQuery, variables: ["folder": .string(Self.tabFolder), "after": .string(Self.nextCursor)])

        #expect(try await setup.onlyRequest().preferredFolder?.path == Self.tabFolder)
    }

    @Test("searchSessions(after:) gives the cursor to the searcher")
    func searchSessionsGivesTheCursor() async throws {
        let setup = Setup()

        _ = try await setup.run(
            Self.folderQuery, variables: ["folder": .string(Self.tabFolder), "after": .string(Self.nextCursor)])

        #expect(try await setup.onlyRequest().cursor == Self.nextCursor)
    }

    @Test("searchSessions(trashed: true) adds is:trashed || not:trashed to the query")
    func searchSessionsWithTrashedAsksForTheTrash() async throws {
        let setup = Setup()

        _ = try await setup.run(Self.trashedQuery)

        let expected = SearchQuery.Expression.and(
            try SearchQuery(parsing: Self.queryText, timeZone: .current).expression.conjuncts
                + [try SearchQuery(parsing: "is:trashed || not:trashed", timeZone: .current).expression])
        #expect(try await setup.onlyRequest().query.expression == expected)
    }

    @Test("searchSessions(filter:) gives the filter to the searcher apart from the query")
    func searchSessionsGivesTheFilter() async throws {
        let setup = Setup()

        _ = try await setup.run(Self.filterQuery, variables: ["filter": .string(Self.filterText)])

        let request = try await setup.onlyRequest()
        #expect(request.filter == (try SearchQuery(parsing: Self.filterText, timeZone: .current)))
        #expect(request.query == (try SearchQuery(parsing: Self.queryText, timeZone: .current)))
    }

    @Test("searchSessions with a first below 1 gives INVALID_PAGE_SIZE and does not search", arguments: [0, -1])
    func aSizeBelowOneIsRefused(_ first: Int) async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.sizeQuery, variables: ["first": .number(Number(first))])

        #expect(reply.codes == [PageError.pageSizeBelowOne.code], "errors: \(reply.messages)")
        #expect(try await setup.requestCount() == 0)
    }

    @Test("searchSessions gives the items, the next cursor, the unknown keys and the total of the searcher")
    func searchSessionsGivesThePageStandard() async throws {
        let setup = Setup()

        let page = try await setup.run(
            Self.pageQuery, variables: ["query": .string("\(Self.queryText) \(Self.unknownKey):x")]
        ).object("searchSessions")

        #expect((page["items"] as? [[String: Any]])?.count == 2)
        #expect(page["nextCursor"] as? String == Self.nextCursor)
        #expect(page["unknownKeys"] as? [String] == [Self.unknownKey])
        #expect(page["total"] as? Int == Self.total)
    }

    // MARK: - The rows of the unified search

    /// The rows of a response of ``rowsQuery``.
    ///
    /// - Parameter reply: The response.
    /// - Returns: The rows, in the order of the page.
    /// - Throws: An error when the response has no row list.
    private static func rows(of reply: GraphQLReply) throws -> [[String: Any]] {
        try #require(try reply.object("searchSessions")["rows"] as? [[String: Any]], "errors: \(reply.messages)")
    }

    @Test("searchSessions gives one row for each item, with the id of its session, in the order of the items")
    func searchSessionsGivesARowForEachItem() async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.rowsQuery)

        #expect(try Self.rows(of: reply).compactMap { $0["id"] as? String } == Self.resultIDs(of: reply))
    }

    @Test("the row of a session has the noun session")
    func theRowOfASessionHasTheNounSession() async throws {
        let setup = Setup()

        let rows = try Self.rows(of: try await setup.run(Self.rowsQuery))

        #expect(Set(rows.compactMap { $0["noun"] as? String }) == [SessionNames.session.singular])
    }

    @Test("the row of a session has its title as title, and its slug when it has no title")
    func theRowOfASessionHasTheNameOfTheSession() async throws {
        let setup = Setup()

        let rows = try Self.rows(of: try await setup.run(Self.rowsQuery))

        #expect(rows.compactMap { $0["title"] as? String } == [Self.foundTitle, setup.other.slug])
    }

    @Test("the row of a session has the snippet of its best hit")
    func theRowOfASessionHasTheSnippetOfTheBestHit() async throws {
        let setup = Setup()

        let rows = try Self.rows(of: try await setup.run(Self.rowsQuery))

        #expect(rows.first?["snippet"] as? String == Self.snippet)
    }

    @Test("the row of a session has the matched keys of each of its hits, sorted")
    func theRowOfASessionHasTheMatchedKeysOfItsHits() async throws {
        let setup = Setup()

        let rows = try Self.rows(of: try await setup.run(Self.rowsQuery))

        #expect(rows.first?["matchedKeys"] as? [String] == Self.rowMatchedKeys)
    }

    // MARK: - The refusals

    @Test("searchSessions on an endpoint with no searcher gives MISSING_SEARCHER with the corrective of the tool")
    func searchSessionsWithNoSearcherGivesTheRefusal() async throws {
        let setup = Setup(hasSearcher: false)

        let reply = try await setup.run(Self.idsQuery)

        #expect(reply.codes == ["MISSING_SEARCHER"])
        #expect(reply.messages == [SessionsToolText.noSearcher])
    }

    // MARK: - The old names

    @Test("searchSessions refuses text with a correction that names query")
    func searchSessionsRefusesText() async throws {
        let setup = Setup()

        let reply = try await GraphQLReply.run(Self.oldArgumentQuery, on: setup.graph)

        #expect(reply.refusesWrongName(correctingTo: "query"), "errors: \(reply.messages)")
    }

    // MARK: - The wrong names

    /// The tool takes `includeTrashed` for `trashed`, but the endpoint has no
    /// alias: each wrong name of the page and of the Trash fails before the
    /// search, and its correction names the real name.
    @Test(
        "searchSessions refuses a wrong name of the page or of the Trash with a correction that names the real name",
        arguments: [
            (archivedQuery, "trashed"), (includeTrashedQuery, "trashed"),
            (resultsQuery, GraphQLPage.itemsField), (nodesQuery, GraphQLPage.itemsField),
        ])
    func searchSessionsCorrectsAWrongName(_ document: String, realName: String) async throws {
        let setup = Setup()

        let reply = try await setup.run(document)

        #expect(reply.refusesWrongName(correctingTo: realName), "errors: \(reply.messages)")
        #expect(try await setup.requestCount() == 0)
    }

    // MARK: - The schema

    @Test(
        "the SDL has the searchSessions field and its types",
        arguments: [
            "searchSessions(", "type SessionSearchConnection", "type SessionSearchResult", "type SessionSearchHit",
            "type TextRange", "enum SessionSearchHitKind", "type ExternalSessionSearchResult",
            "externalSessions: [ExternalSessionSearchResult!]!", "items: [SessionSearchResult!]!",
            "trashed: Boolean = false", "first: Int = 10", "filter: String", "rows: [SearchRow!]!", "type SearchRow",
        ])
    func theSchemaHasTheSearchTypes(part: String) {
        let graph = SessionsGraph.endpoint(of: InMemorySessionDirectory())

        #expect(graph.schema.contains(part))
    }
}
