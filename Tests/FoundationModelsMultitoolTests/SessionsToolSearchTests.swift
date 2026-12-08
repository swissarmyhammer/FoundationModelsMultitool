// `SessionsToolSearchTests` — the `search sessions` operation of the
// `sessions` tool (D207 (d), (e), (g)).
//
// Each case uses its own `InMemorySessionDirectory` and a fake searcher that
// gives a fixed page and records each request. A case reads the request that
// the operation made, or the text of the answer. No case waits.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for the `search sessions` operation of ``SessionsTool``.
@Suite("SessionsToolSearchTests", .ownsTemporaryDirectories)
struct SessionsToolSearchTests {

    // MARK: - Constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The op string of the operation.
    private static let searchOp = "search sessions"

    /// The query of most cases.
    private static let queryText = "retry budget"

    /// The title of the session that the answer cases find.
    private static let foundTitle = "Retry budget"

    /// The last line of each answer: the limit of the search (D207 (d)).
    private static let limitLine = """
        The search covers the transcripts of the sessions that this server records. For the sessions of other \
        agents such as Claude Code or Codex, it covers only the title, the first and last prompts, the folder and \
        the branch.
        """

    /// The source ids of the external sessions of the order case, in the
    /// rank order of the searcher, which is not the order of the names.
    private static let rankedExternalIDs = ["external-c", "external-a", "external-b"]

    /// The line after the sessions of other agents in an answer.
    private static let externalAdviceLine = """
        To read a session of another agent, use read external session with its source and its id.
        """

    /// The session of another agent of the external answer cases.
    private static let externalSession = ExternalSessionSummary(
        source: "codex", sourceID: "019a2b3c-4d5e-7f60-8a9b-0c1d2e3f4a5b", path: "2026/11/rollout.jsonl", size: 2_048,
        modified: Fixtures.fixedDate, cwd: URL(fileURLWithPath: "/work/codex"), title: "Retry budget in Codex",
        state: .read)

    /// The words of the corrective of a server with no searcher.
    private static let noSearcherWords = "Search (⌘F)"

    /// The words of the corrective of a reference that names two sessions.
    private static let ambiguousWords = "names more than one session"

    /// A folder that is not the folder of the caller.
    private static let otherFolder = URL(fileURLWithPath: "/work/other")

    /// The limit of a call that names none.
    private static let defaultLimit = 10

    /// A limit of a call, and the limit of its request: each limit of 1 or
    /// more stays, and a smaller one is 1.
    static let limits = [
        (given: 0, asked: 1), (given: 1, asked: 1), (given: 99, asked: 99), (given: 5_000, asked: 5_000),
    ]

    /// A tag of the tag cases.
    private static let tag = "release"

    /// An agent of the agent cases, which is not ``SessionsToolFixtures/agentID``.
    private static let otherAgent = "reviewer"

    /// A date token with a month that does not exist.
    private static let wrongDateToken = "after:2026-13-01"

    /// The number of the sessions of other agents of the case of a long
    /// list.
    private static let manyExternalSessions = 25

    /// The number of hits of the session of the answer cases.
    private static let hitCount = 4

    /// The snippets of the hits of the answer cases, the best hit first.
    private static let snippets = ["the retry budget is 3", "raise the budget", "keep it", "a fourth hit"]

    /// The authors of the hits of the answer cases.
    private static let authors = ["user", "agent", "user", "agent"]

    // MARK: - Helpers

    /// Calls `search sessions` as the caller, in the folder
    /// ``SessionsToolFixtures/workingFolder``.
    ///
    /// - Parameters:
    ///   - fields: The fields of the operation.
    ///   - searcher: The searcher of the tool, or `nil` for none.
    ///   - directory: The directory of the tool.
    ///   - op: The op string. ``searchOp`` when not given.
    /// - Returns: The answer of the tool.
    /// - Throws: What the tool throws.
    private static func callAsCaller(
        _ fields: [(String, any ConvertibleToGeneratedContent)],
        searcher: (any SessionTranscriptSearcher)?,
        in directory: InMemorySessionDirectory = InMemorySessionDirectory(),
        op: String = searchOp
    ) async throws -> String {
        let tool = try SessionsTool(directory: directory, searcher: searcher)
        return try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload(op, fields))
        }
    }

    /// The one request that `searcher` got.
    ///
    /// - Parameter searcher: The searcher.
    /// - Returns: The request.
    /// - Throws: An error when the searcher got no request.
    private static func onlyRequest(of searcher: RecordingTranscriptSearcher) async throws -> SessionSearchRequest {
        try #require(await searcher.requests.first)
    }

    /// Searches `query` as the caller, with a searcher that finds nothing,
    /// and gives the request of the search.
    ///
    /// - Parameters:
    ///   - query: The query.
    ///   - fields: The other fields of the operation.
    ///   - directory: The directory of the tool.
    /// - Returns: The request.
    /// - Throws: An error when the searcher got no request.
    private static func request(
        of query: String = queryText, _ fields: [(String, any ConvertibleToGeneratedContent)] = [],
        in directory: InMemorySessionDirectory = InMemorySessionDirectory()
    ) async throws -> SessionSearchRequest {
        let searcher = RecordingTranscriptSearcher()
        _ = try await callAsCaller([("query", query)] + fields, searcher: searcher, in: directory)
        return try await onlyRequest(of: searcher)
    }

    /// The hits of the answer cases.
    ///
    /// - Returns: One hit for each of ``snippets``.
    private static func hits() -> [SessionSearchHit] {
        zip(authors, snippets).map { author, snippet in
            SessionSearchHit(
                entryID: snippet, kind: .agent, author: author, date: Fixtures.fixedDate, snippet: snippet, ranges: [],
                terms: [])
        }
    }

    /// A page with one result for `session`.
    ///
    /// - Parameters:
    ///   - session: The session.
    ///   - hits: The hits of the result.
    /// - Returns: The page.
    private static func page(of session: ULID, hits: [SessionSearchHit]) -> SessionSearchPage {
        SessionSearchPage(
            sessions: [SessionSearchResult(session: session, hitCount: hitCount, hits: hits)],
            nextCursor: nil, unavailableFolders: [])
    }

    /// The day of `date` as the answer gives it: `YYYY-MM-DD` in the time
    /// zone of the server.
    ///
    /// - Parameter date: The date.
    /// - Returns: The day.
    private static func day(of date: Date) -> String {
        Date.ISO8601FormatStyle(timeZone: .current).year().month().day().format(date)
    }

    // MARK: - The answer

    @Test("search sessions gives one line for each session, at most three hits, and the limit line")
    func theAnswerListsEachSessionAndItsHits() async throws {
        let directory = InMemorySessionDirectory()
        let found = Fixtures.summary(title: Self.foundTitle)
        directory.register(found)
        let searcher = RecordingTranscriptSearcher(page: Self.page(of: found.id, hits: Self.hits()))

        let output = try await Self.callAsCaller([("query", Self.queryText)], searcher: searcher, in: directory)

        let expected = """
            @\(found.shortID) \(Self.day(of: Fixtures.fixedDate)) – \(Self.hitCount) hits \
            (\(Fixtures.workingFolder.path)) "\(Self.foundTitle)"
              entry "the retry budget is 3", "user": "the retry budget is 3"
              entry "raise the budget", "agent": "raise the budget"
              entry "keep it", "user": "keep it"
            \(Self.limitLine)
            """
        #expect(output == expected)
    }

    @Test("search sessions gives one line for each external session after the sessions, and the advice to read it")
    func theAnswerListsTheExternalSessionsAfterTheSessions() async throws {
        let directory = InMemorySessionDirectory()
        let found = Fixtures.summary(title: Self.foundTitle)
        directory.register(found)
        var page = Self.page(of: found.id, hits: [])
        page.externalSessions = [
            ExternalSessionSearchResult(
                session: Self.externalSession, field: ExternalSessionSearchResult.titleField)
        ]
        let searcher = RecordingTranscriptSearcher(page: page)

        let output = try await Self.callAsCaller([("query", Self.queryText)], searcher: searcher, in: directory)

        let expected = """
            @\(found.shortID) \(Self.day(of: found.updatedAt)) – \(Self.hitCount) hits \
            (\(Fixtures.workingFolder.path)) "\(Self.foundTitle)"
            codex \(Self.externalSession.sourceID) \(Fixtures.fixedDate.formatted(.iso8601)) (/work/codex) \
            "Retry budget in Codex"
            \(Self.externalAdviceLine)
            \(Self.limitLine)
            """
        #expect(output == expected)
    }

    @Test("search sessions with only external sessions gives their lines, not the line that no session matches")
    func onlyExternalSessionsAreNotNoMatch() async throws {
        let page = SessionSearchPage(
            sessions: [], nextCursor: nil, unavailableFolders: [],
            externalSessions: [ExternalSessionSearchResult(session: Self.externalSession, field: nil)])

        let output = try await Self.callAsCaller(
            [("query", Self.queryText)], searcher: RecordingTranscriptSearcher(page: page))

        #expect(!output.contains("No session matches"), "output was: \(output)")
        #expect(output.contains("codex \(Self.externalSession.sourceID) "), "output was: \(output)")
    }

    @Test("search sessions keeps the order of the external sessions of the searcher: the place is the rank")
    func theAnswerKeepsTheOrderOfTheExternalSessions() async throws {
        let externals = Self.rankedExternalIDs.map { id in
            var session = Self.externalSession
            session.sourceID = id
            return ExternalSessionSearchResult(session: session, field: nil)
        }
        let page = SessionSearchPage(
            sessions: [], nextCursor: nil, unavailableFolders: [], externalSessions: externals)

        let output = try await Self.callAsCaller(
            [("query", Self.queryText)], searcher: RecordingTranscriptSearcher(page: page))

        let lineIDs = output.split(separator: "\n").compactMap { line in
            Self.rankedExternalIDs.first { line.hasPrefix("codex \($0) ") }
        }
        #expect(lineIDs == Self.rankedExternalIDs, "output was: \(output)")
    }

    @Test("a coded page with no externalSessions key decodes with no external session")
    func aPageWithNoExternalKeyDecodesAsEmpty() throws {
        let data = Data(#"{"sessions":[],"unavailableFolders":[]}"#.utf8)

        let page = try JSONDecoder().decode(SessionSearchPage.self, from: data)

        #expect(page.externalSessions == [])
    }

    @Test("a coded page keeps its external sessions")
    func aPageKeepsItsExternalSessionsInCode() throws {
        let page = SessionSearchPage(
            sessions: [], nextCursor: nil, unavailableFolders: [],
            externalSessions: [
                ExternalSessionSearchResult(
                    session: Self.externalSession, field: ExternalSessionSearchResult.titleField)
            ])

        let decoded = try JSONDecoder().decode(SessionSearchPage.self, from: try JSONEncoder().encode(page))

        #expect(decoded == page)
    }

    @Test("a hit with no message number gives its entry id, so a read can start there")
    func aHitWithNoNumberGivesItsEntry() async throws {
        let directory = InMemorySessionDirectory()
        let found = Fixtures.summary(title: Self.foundTitle)
        directory.register(found)
        let hit = SessionSearchHit(
            entryID: "tool-1", kind: .tool, author: nil, date: Fixtures.fixedDate, snippet: "swift test", ranges: [],
            terms: [])
        let searcher = RecordingTranscriptSearcher(page: Self.page(of: found.id, hits: [hit]))

        let output = try await Self.callAsCaller([("query", Self.queryText)], searcher: searcher, in: directory)

        #expect(output.contains("\n  entry tool-1, tool: \"swift test\"\n"), "output was: \(output)")
    }

    @Test("a hit with a message number gives the number and the entry id, so a read can start there")
    func aHitGivesItsMessageNumber() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let found = Fixtures.summary()
        directory.register(found)
        let hit = SessionSearchHit(
            entryID: "tool-1", kind: .tool, author: nil, date: Fixtures.fixedDate, snippet: "swift test", ranges: [],
            terms: [], messageNumber: 12)
        let searcher = RecordingTranscriptSearcher(page: Self.page(of: found.id, hits: [hit]))
        let tool = try SessionsTool(directory: directory, searcher: searcher)

        let answer = try await tool.call(
            arguments: Fixtures.payload("search sessions", [("query", "swift test")]))

        #expect(answer.contains("\n  message 12, entry tool-1, tool: \"swift test\"\n"), "answer: \(answer)")
    }

    @Test("a hit of the session item and a hit with an empty entry id give no entry id")
    func aHitWithNoEntryGivesNone() async throws {
        let directory = InMemorySessionDirectory()
        let found = Fixtures.summary(title: Self.foundTitle)
        directory.register(found)
        let hits = [("01ABC", SessionSearchHit.Kind.session), ("", .tool)].map { entryID, kind in
            SessionSearchHit(
                entryID: entryID, kind: kind, author: nil, date: nil, snippet: "swift test", ranges: [], terms: [])
        }
        let searcher = RecordingTranscriptSearcher(page: Self.page(of: found.id, hits: hits))

        let output = try await Self.callAsCaller([("query", Self.queryText)], searcher: searcher, in: directory)

        #expect(
            output.contains("\n  session: \"swift test\"\n  tool: \"swift test\"\n"), "output was: \(output)")
    }

    @Test("search sessions with no hit gives the query and the limit line")
    func theAnswerWithNoHitGivesTheQuery() async throws {
        let output = try await Self.callAsCaller(
            [("query", Self.queryText)], searcher: RecordingTranscriptSearcher())

        #expect(output == "No session matches the query \"\(Self.queryText)\".\n\(Self.limitLine)")
    }

    @Test("search sessions on a server with no searcher gives the corrective that names Search (⌘F)")
    func noSearcherGivesTheCorrective() async throws {
        let output = try await Self.callAsCaller([("query", Self.queryText)], searcher: nil)

        #expect(output.contains(Self.noSearcherWords), "output was: \(output)")
    }

    @Test("a tool with no searcher uses the searcher that the endpoint of its directory keeps")
    func theEndpointKeepsTheSearcher() async throws {
        let directory = InMemorySessionDirectory()
        let searcher = RecordingTranscriptSearcher()
        let endpoint = SessionsGraph.endpoint(of: directory, searcher: searcher)

        _ = try await Self.callAsCaller([("query", Self.queryText)], searcher: nil, in: directory)

        #expect(await searcher.requests.count == 1)
        withExtendedLifetime(endpoint) {}
    }

    @Test("the verb grep is an alias of search")
    func grepIsAnAliasOfSearch() async throws {
        let searcher = RecordingTranscriptSearcher()

        _ = try await Self.callAsCaller([("query", Self.queryText)], searcher: searcher, op: "grep sessions")

        #expect(await searcher.requests.count == 1)
    }

    // MARK: - archived

    @Test("search sessions with no archived argument does not include the archived sessions")
    func noArchivedArgumentExcludesTheArchived() async throws {
        #expect(try await Self.request().includeArchived == false)
    }

    @Test("search sessions with archived true includes the archived sessions")
    func archivedTrueIncludesTheArchived() async throws {
        #expect(try await Self.request([("archived", true)]).includeArchived)
    }

    @Test("the token is:archived includes the archived sessions")
    func theArchivedTokenIncludesTheArchived() async throws {
        #expect(try await Self.request(of: "budget is:archived").includeArchived)
    }

    // MARK: - limit

    @Test("search sessions gives its cursor to the searcher")
    func theCursorGoesToTheSearcher() async throws {
        #expect(try await Self.request([("cursor", "page-2")]).cursor == "page-2")
    }

    @Test("search sessions gives the cursor of the next page when more sessions match")
    func theAnswerGivesTheNextCursor() async throws {
        let session = ULID()
        var page = Self.page(of: session, hits: Self.hits())
        page.nextCursor = "page-2"
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(id: session))

        let answer = try await Self.callAsCaller(
            [("query", Self.queryText)], searcher: RecordingTranscriptSearcher(page: page), in: directory)

        #expect(answer.contains("use search sessions with the same query and cursor page-2."), "answer: \(answer)")
    }

    @Test("a page that does not fit counts the longer list, so no session of another agent is lost")
    func aPageThatDoesNotFitCountsTheLongerList() async throws {
        let directory = InMemorySessionDirectory()
        let found = Fixtures.summary(title: Self.foundTitle)
        directory.register(found)
        let externals = (1...Self.manyExternalSessions).map { number in
            var session = Self.externalSession
            session.sourceID = "external-\(number)"
            return ExternalSessionSearchResult(session: session, field: nil)
        }
        let searcher = PagingTranscriptSearcher(
            sessions: [SessionSearchResult(session: found.id, hitCount: 1, hits: [])],
            externalSessions: externals)
        let tool = try SessionsTool(directory: directory, searcher: searcher)
        let call = Fixtures.payload(Self.searchOp, [("query", Self.queryText)])
        let whole = try await tool.call(arguments: call)

        let answer = try await withModelTextBudget(.units(whole.utf16.count / 2)) {
            try await tool.call(arguments: call)
        }

        let shown = answer.matches(of: #/(?m)^codex external-\d+ /#).count
        let cursor = try #require(answer.firstMatch(of: #/cursor (\d+)\./#)?.output.1, "answer: \(answer)")
        #expect(Int(cursor) == shown, "answer: \(answer)")
    }

    @Test("a page with no session that can be shown does not say that no session matches when more match")
    func aPageWithMoreMatchesIsNotNoMatch() async throws {
        var page = Self.page(of: ULID(), hits: Self.hits())
        page.nextCursor = "page-2"

        let answer = try await Self.callAsCaller(
            [("query", Self.queryText)], searcher: RecordingTranscriptSearcher(page: page))

        #expect(!answer.contains("No session matches"), "answer: \(answer)")
    }

    @Test("search sessions with no limit asks for 10 sessions")
    func noLimitAsksForTheDefault() async throws {
        #expect(try await Self.request().limit == Self.defaultLimit)
    }

    @Test("search sessions has no largest limit", arguments: limits)
    func aLargeLimitStays(_ limit: (given: Int, asked: Int)) async throws {
        #expect(try await Self.request([("limit", limit.given)]).limit == limit.asked)
    }

    // MARK: - The session filter

    @Test("search sessions with no session token and no folder gives no session filter")
    func noTokenGivesNoFilter() async throws {
        #expect(try await Self.request().sessions == nil)
    }

    @Test("the folder argument keeps the sessions of that folder")
    func theFolderArgumentKeepsItsSessions() async throws {
        let directory = InMemorySessionDirectory()
        let inFolder = Fixtures.summary(folder: Self.otherFolder)
        directory.register(inFolder)
        directory.register(Fixtures.summary())

        let request = try await Self.request([("folder", Self.otherFolder.path)], in: directory)

        #expect(request.sessions == [inFolder.id])
    }

    @Test("the token folder:. keeps the sessions of the folder of the caller")
    func theDotFolderTokenKeepsTheCallerFolder() async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(folder: Self.otherFolder))

        let request = try await Self.request(of: "budget folder:.", in: directory)

        let callerFolderSessions = try await directory.sessions(
            matching: SessionQuery(workingDirectory: Fixtures.workingFolder, includesRecorded: true))
        #expect(request.sessions == Set(callerFolderSessions.map(\.id)))
    }

    @Test("the tag token keeps the sessions with that tag")
    func theTagTokenKeepsItsSessions() async throws {
        let directory = InMemorySessionDirectory()
        let tagged = Fixtures.summary(tags: [Self.tag])
        directory.register(tagged)
        directory.register(Fixtures.summary())

        let request = try await Self.request(of: "budget #\(Self.tag)", in: directory)

        #expect(request.sessions == [tagged.id])
    }

    @Test("the agent token keeps the sessions of that agent")
    func theAgentTokenKeepsItsSessions() async throws {
        let directory = InMemorySessionDirectory()
        let ofAgent = Fixtures.summary(agent: Self.otherAgent)
        directory.register(ofAgent)
        directory.register(Fixtures.summary())

        let request = try await Self.request(of: "budget agent:\(Self.otherAgent)", in: directory)

        #expect(request.sessions == [ofAgent.id])
    }

    @Test("the token @<slug> keeps the session that the resolver names")
    func theSlugTokenKeepsItsSession() async throws {
        let directory = InMemorySessionDirectory()
        let named = Fixtures.summary(title: Self.foundTitle)
        directory.register(named)
        directory.register(Fixtures.summary())

        let request = try await Self.request(of: "budget @\(named.slug)", in: directory)

        #expect(request.sessions == [named.id])
    }

    @Test("a token @<slug> that names two sessions gives the ambiguous corrective and does not search")
    func anAmbiguousSlugIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let first = Fixtures.summary(title: Self.foundTitle)
        directory.register(first)
        directory.register(Fixtures.summary(title: Self.foundTitle))
        let searcher = RecordingTranscriptSearcher()

        let output = try await Self.callAsCaller(
            [("query", "budget @\(first.slug)")], searcher: searcher, in: directory)

        #expect(output.contains(Self.ambiguousWords), "output was: \(output)")
        #expect(await searcher.requests.isEmpty)
    }

    // MARK: - The preferred folder

    @Test("the preferred folder of the search is the folder of the caller session")
    func thePreferredFolderIsTheCallerFolder() async throws {
        #expect(try await Self.request().preferredFolder == Fixtures.workingFolder)
    }

    // MARK: - A wrong query

    @Test("a wrong date in the query gives the corrective that names the token and does not search")
    func aWrongDateIsACorrective() async throws {
        let searcher = RecordingTranscriptSearcher()

        let output = try await Self.callAsCaller(
            [("query", "budget \(Self.wrongDateToken)")], searcher: searcher)

        #expect(output.contains(Self.wrongDateToken), "output was: \(output)")
        #expect(await searcher.requests.isEmpty)
    }
}

/// A fake searcher that gives pages: each list of a page has at most the
/// limit of the request, and the cursor is the place of the next item in the
/// two lists.
private actor PagingTranscriptSearcher: SessionTranscriptSearcher {
    /// The sessions of this server that match, the best first.
    let sessions: [SessionSearchResult]

    /// The sessions of other agents that match, the best first.
    let externalSessions: [ExternalSessionSearchResult]

    /// Makes the searcher.
    ///
    /// - Parameters:
    ///   - sessions: The sessions of this server that match.
    ///   - externalSessions: The sessions of other agents that match.
    init(sessions: [SessionSearchResult], externalSessions: [ExternalSessionSearchResult]) {
        self.sessions = sessions
        self.externalSessions = externalSessions
    }

    /// Gives the page at the cursor of the request.
    ///
    /// - Parameter request: The request of the search.
    /// - Returns: The page.
    func search(_ request: SessionSearchRequest) async throws -> SessionSearchPage {
        let start = request.cursor.flatMap { Int($0) } ?? 0
        let end = start + request.limit
        let hasMore = end < max(sessions.count, externalSessions.count)
        return SessionSearchPage(
            sessions: Array(sessions.dropFirst(start).prefix(request.limit)), nextCursor: hasMore ? String(end) : nil,
            unavailableFolders: [], externalSessions: Array(externalSessions.dropFirst(start).prefix(request.limit)))
    }
}
