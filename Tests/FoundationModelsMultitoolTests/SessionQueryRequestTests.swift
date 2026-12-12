// `SessionQueryRequestTests` — the session search with the query of the
// metadata registry (^3szpszn): the request that the one port gets, how the
// values that depend on the caller get into the expression and the filter, and
// the access rule.
//
// Each case has its own `InMemorySessionDirectory`. A case that reads which
// sessions a query gives searches with the `MetadataSearcher` of the registry
// in its keyword mode, with no model. No case reads a clock or waits.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for ``SessionQuerySearcher`` and its request.
@Suite("SessionQueryRequestTests", .ownsTemporaryDirectories)
struct SessionQueryRequestTests {

    // MARK: - Constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// A word of most queries.
    private static let word = "budget"

    /// The title of the named session. Its slug is ``slug``.
    private static let title = "Retry budget"

    /// The slug of ``title``.
    private static let slug = "retry-budget"

    /// A name that names no session.
    private static let unknownName = "Test"

    /// A folder whose path has a space and a quote.
    private static let quotedFolder = URL(fileURLWithPath: "/work/my \"best\" app")

    /// A folder that is not the folder of the caller.
    private static let otherFolder = URL(fileURLWithPath: "/work/other")

    /// The limit of a call that names one.
    private static let callLimit = 5

    /// The cursor of a call that names one.
    private static let cursor = "page-2"

    /// The limit of a search of the registry: more than the items of a case.
    private static let registryLimit = 10

    /// The document of the endpoint cases.
    private static let document = """
        query($query: String!, $folder: String) {
          searchSessions(query: $query, folder: $folder) { items { session { id } } }
        }
        """

    // MARK: - Helpers

    /// Parses `text` with the parser of the registry.
    ///
    /// - Parameter text: The query.
    /// - Returns: The expression.
    /// - Throws: The error of the parser.
    private static func expression(of text: String) throws -> SearchQuery.Expression {
        try SearchQuery(parsing: text, timeZone: .gmt).expression
    }

    /// The term that keeps the sessions of one folder.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The expression.
    private static func folderTerm(_ folder: URL) -> SearchQuery.Expression {
        .term(SearchQuery.Term(text: "folder:\(folder.path)", test: .field(key: "folder", value: folder.path)))
    }

    /// The request of one search.
    ///
    /// - Parameters:
    ///   - text: The query.
    ///   - directory: The directory of the search.
    ///   - viewer: The client of the search, or `nil` for the agent.
    ///   - change: A change of the arguments: by default none. Before it, the
    ///     folder of the caller is ``SessionsToolFixtures/workingFolder``.
    /// - Returns: The request.
    /// - Throws: The refusal of the search.
    private static func request(
        of text: String, in directory: InMemorySessionDirectory = InMemorySessionDirectory(),
        viewer: GraphQLViewer? = nil, change: (inout SessionSearchArguments) -> Void = { _ in }
    ) async throws -> SessionQueryRequest {
        var arguments = SessionSearchArguments(text: text, callerFolder: Fixtures.workingFolder, timeZone: .gmt)
        change(&arguments)
        let visibility = SessionsVisibility(directory: directory, viewer: viewer)
        let query = try await visibility.query(
            of: arguments.text, callerFolder: arguments.callerFolder, timeZone: arguments.timeZone)
        return try visibility.queryRequest(
            for: arguments, query: query, filter: try await visibility.filter(of: arguments))
    }

    /// A page of the query port.
    ///
    /// - Parameters:
    ///   - sessions: The sessions of the page.
    ///   - externalSessions: The sessions of other agents.
    ///   - nextCursor: The cursor of the next page, or `nil`.
    ///   - unknownKeys: The keys that no item has.
    /// - Returns: The page.
    private static func page(
        sessions: [SessionQueryResult] = [], externalSessions: [ExternalSessionQueryResult] = [],
        nextCursor: String? = nil, unknownKeys: [String] = []
    ) -> SessionQueryPage {
        SessionQueryPage(
            sessions: sessions, externalSessions: externalSessions, nextCursor: nextCursor, unavailableFolders: [],
            unknownKeys: unknownKeys)
    }

    /// The refusal of one search.
    ///
    /// - Parameters:
    ///   - text: The query.
    ///   - directory: The directory of the search.
    ///   - change: A change of the arguments.
    /// - Returns: The refusal.
    /// - Throws: An error when the search is not refused.
    private static func refusal(
        of text: String, in directory: InMemorySessionDirectory = InMemorySessionDirectory(),
        change: (inout SessionSearchArguments) -> Void = { _ in }
    ) async throws -> SessionsRefusal {
        let error = await #expect(throws: SessionsRefusal.self) {
            _ = try await request(of: text, in: directory, change: change)
        }
        return try #require(error)
    }

    /// The ids that a keyword search of the registry gives for a request. The
    /// registry hides the Trash by default.
    ///
    /// - Parameters:
    ///   - request: The request.
    ///   - items: The items of the catalog.
    /// - Returns: The ids of the sessions of the items.
    /// - Throws: The error of the search.
    private static func found(
        by request: SessionQueryRequest, among items: [SessionItem]
    ) async throws -> Set<String> {
        Set(try await registryPage(of: request, among: items).hits.map(\.item.session.ulidString))
    }

    /// A page of a keyword search of the registry for a request, with its query
    /// and its filter. The registry hides the Trash by default.
    ///
    /// - Parameters:
    ///   - request: The request.
    ///   - items: The items of the catalog.
    ///   - limit: The most items of the page.
    ///   - cursor: The cursor of the page, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: The error of the search.
    private static func registryPage(
        of request: SessionQueryRequest, among items: [SessionItem], limit: Int = registryLimit,
        cursor: SearchCursor? = nil
    ) async throws -> FoundationModelsMetadataRegistry.SearchPage<SessionItem> {
        let searcher = MetadataSearcher(items: items, mode: .retrieval)
        let visible = request.visible.map { Set($0.map(\.ulidString)) }
        return try await searcher.search(
            query: request.query, filter: request.filter, limit: limit, snippet: nil, cursor: cursor,
            visible: { id in visible?.contains(id) ?? true })
    }

    /// One session as an item of a catalog of the registry, in the form of the
    /// steps for a host: a session item has no reference to itself.
    private struct SessionItem: SearchableMetadata {
        /// The noun of a cross reference to a session.
        static let sessionNoun = "session"

        /// The id of the session of the item.
        let session: ULID

        /// The folder of the session.
        var folder = SessionsToolFixtures.workingFolder

        /// True for a session in the Trash.
        var isTrashed = false

        /// The session that this session refers to as its parent, or `nil`.
        var parent: ULID?

        /// The id of the item: the id of the session.
        var id: String { session.ulidString }

        /// The metadata of the item: a session with no tags. The item refers
        /// only to ``parent``, with no moniker, which is the rule of
        /// ``SessionQuerySearcher``.
        var searchMetadata: SearchMetadata {
            SearchMetadata(
                [
                    "folder": .text(folder.path), SearchMetadata.Key.trashed: .bool(isTrashed),
                    SearchMetadata.Key.tags: .list([]),
                ],
                references: (parent.map { [$0] } ?? []).map { target in
                    MetadataReference(
                        noun: SessionItem.sessionNoun, id: target.ulidString, moniker: nil,
                        role: MetadataReference.Role.parent)
                })
        }

        /// The text of the item, which has ``SessionQueryRequestTests/word``.
        ///
        /// - Returns: The text.
        func renderBlock() -> String {
            "raise the retry \(SessionQueryRequestTests.word)"
        }
    }

    // MARK: - The port

    @Test("the tool gives the searcher the query of the registry")
    func theToolGivesTheRegistryQuery() async throws {
        let directory = InMemorySessionDirectory()
        let searcher = RecordingQuerySearcher()
        let tool = try SessionsTool(directory: directory, searcher: searcher)

        _ = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.run(
                Fixtures.payload(
                    "search sessions", [("query", Self.word), ("folder", "."), ("limit", Self.callLimit)]))
        }

        let request = try #require(await searcher.queryRequests.first)
        let expected = SearchQuery.Expression.and([
            try Self.expression(of: Self.word), Self.folderTerm(Fixtures.workingFolder),
        ])
        #expect(request.query == SearchQuery(expression: expected, timeZone: .current))
        #expect(request.preferredFolder == Fixtures.workingFolder)
        #expect(request.limit == Self.callLimit)
    }

    @Test("the endpoint gives the searcher the query of the registry")
    func theEndpointGivesTheRegistryQuery() async throws {
        let searcher = RecordingQuerySearcher()
        let graph = SessionsGraph.endpoint(of: InMemorySessionDirectory(), searcher: searcher)

        let reply = try await GraphQLReply.run(
            Self.document,
            variables: ["query": .string("\(Self.word) folder:."), "folder": .string(Self.otherFolder.path)], on: graph)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        let request = try #require(await searcher.queryRequests.first)
        let expected = SearchQuery.Expression.and([
            try Self.expression(of: Self.word), Self.folderTerm(Self.otherFolder),
        ])
        #expect(request.query == SearchQuery(expression: expected, timeZone: .current))
    }

    @Test("a query port that fails gives SEARCH_FAILED")
    func aFailedQueryPortGivesTheRefusal() async throws {
        let searcher = RecordingQuerySearcher(failure: CocoaError(.fileReadUnknown))
        let graph = SessionsGraph.endpoint(of: InMemorySessionDirectory(), searcher: searcher)

        let reply = try await GraphQLReply.run(Self.document, variables: ["query": .string(Self.word)], on: graph)

        #expect(reply.codes == ["SEARCH_FAILED"])
    }

    @Test("a coded request of the query port keeps its values")
    func theRequestKeepsItsValuesInCode() async throws {
        let request = try await Self.request(of: "\(Self.word) folder:. || -is:trashed", viewer: .testClient) {
            $0.session = ULID()
            $0.cursor = Self.cursor
            $0.filter = "agent:main folder:."
        }

        let decoded = try JSONDecoder().decode(SessionQueryRequest.self, from: try JSONEncoder().encode(request))

        #expect(decoded == request)
    }

    @Test("a coded page of the query port keeps its values")
    func thePageKeepsItsValuesInCode() throws {
        let hit = SessionSearchHit(
            entryID: "tool-1", kind: .tool, author: "claude", date: Fixtures.fixedDate, snippet: "the retry budget",
            ranges: [4..<9], terms: ["retry"], messageNumber: 3)
        let external = ExternalSessionSummary(
            source: "codex", sourceID: "external-0", path: "0.jsonl", size: 1, modified: Fixtures.fixedDate,
            state: .read)
        let page = SessionQueryPage(
            sessions: [SessionQueryResult(session: ULID(), hitCount: 3, hits: [hit])],
            externalSessions: [
                ExternalSessionQueryResult(session: external, field: ExternalSessionQueryResult.titleField)
            ],
            nextCursor: Self.cursor, unavailableFolders: [Self.otherFolder], unknownKeys: ["error"],
            total: Self.hostTotal)

        let decoded = try JSONDecoder().decode(SessionQueryPage.self, from: try JSONEncoder().encode(page))

        #expect(decoded == page)
    }

    @Test("a hit sorts the metadata keys that it matched")
    func theHitSortsItsMatchedKeys() {
        let hit = Self.keyHit(matchedKeys: ["title", "tag", "agent"])

        #expect(hit.matchedKeys == ["agent", "tag", "title"])
    }

    @Test("a coded hit keeps the metadata keys that it matched")
    func theHitKeepsItsMatchedKeysInCode() throws {
        let hit = Self.keyHit(matchedKeys: ["title", "tag"])

        let decoded = try JSONDecoder().decode(SessionSearchHit.self, from: try JSONEncoder().encode(hit))

        #expect(decoded == hit)
    }

    @Test("a decoded hit sorts the metadata keys that it matched")
    func theDecodedHitSortsItsMatchedKeys() throws {
        let json = #"""
            {"kind": "session", "snippet": "the retry budget", "ranges": [], "terms": [],
             "matchedKeys": ["title", "tag"]}
            """#

        let decoded = try JSONDecoder().decode(SessionSearchHit.self, from: Data(json.utf8))

        #expect(decoded.matchedKeys == ["tag", "title"])
    }

    /// A `SESSION` hit that matched metadata keys.
    ///
    /// - Parameter matchedKeys: The keys that the hit matched.
    /// - Returns: The hit.
    private static func keyHit(matchedKeys: [String]) -> SessionSearchHit {
        SessionSearchHit(
            entryID: nil, kind: .session, author: nil, date: nil, snippet: "the retry budget", ranges: [],
            terms: [], matchedKeys: matchedKeys)
    }

    // MARK: - The page

    @Test("the session, the cursor and the folder of the caller go into the request as they are")
    func thePageArgumentsGoIntoTheRequest() async throws {
        let session = ULID()

        let request = try await Self.request(of: Self.word) {
            $0.session = session
            $0.cursor = Self.cursor
        }

        #expect(request.session == session)
        #expect(request.cursor == Self.cursor)
        #expect(request.preferredFolder == Fixtures.workingFolder)
    }

    @Test(
        "the limit is the limit of the call, with no maximum, or the default",
        arguments: [(nil, SessionsToolInput.defaultPageSize), (1, 1), (5000, 5000)])
    func theLimitHasTheRuleOfTheSearch(limit: Int?, expected: Int) async throws {
        let request = try await Self.request(of: Self.word) { $0.limit = limit }

        #expect(request.limit == expected)
    }

    @Test("a limit below 1 is the shared INVALID_PAGE_SIZE", arguments: [0, -1])
    func aLimitBelowOneIsInvalidPageSize(limit: Int) async throws {
        await #expect(throws: SessionsRefusal.self) {
            _ = try await Self.request(of: Self.word) { $0.limit = limit }
        }
    }

    // MARK: - The folder

    @Test(
        "folder:. becomes the folder of the caller in each position, and the form of the query stays",
        arguments: [
            "folder:.", "budget folder:.", "budget || folder:.", "-folder:.", "budget (#bug || folder:.)",
            "budget -(folder:. #bug)", "(budget folder:.) || (retry -folder:.)", "folder:\".\" budget",
        ])
    func theDotIsTheCallerFolderInEachPosition(text: String) async throws {
        let absolute = text.replacingOccurrences(of: "\".\"", with: ".")
            .replacingOccurrences(of: "folder:.", with: "folder:\(Fixtures.workingFolder.path)")

        let request = try await Self.request(of: text)

        #expect(request.query.expression == (try Self.expression(of: absolute)))
    }

    @Test("a caller folder with a space and a quote in its path is one term", arguments: ["folder:.", "-folder:."])
    func aFolderWithASpaceAndAQuoteIsOneTerm(text: String) async throws {
        let request = try await Self.request(of: text) { $0.callerFolder = Self.quotedFolder }

        let term = Self.folderTerm(Self.quotedFolder)
        #expect(request.query.expression == (text.hasPrefix("-") ? .not(term) : term))
    }

    @Test("a folder: value that starts with ~ becomes a path in the home folder")
    func theTildeExpands() async throws {
        let folder = URL(fileURLWithPath: NSString(string: "~/notes").expandingTildeInPath)

        let request = try await Self.request(of: "folder:~/notes")

        #expect(request.query.expression == Self.folderTerm(folder))
    }

    @Test("an absolute folder: value loses its . and .. parts")
    func anAbsoluteFolderIsStandardized() async throws {
        let request = try await Self.request(of: "folder:/work/./project/../other/")

        #expect(request.query.expression == Self.folderTerm(Self.otherFolder))
    }

    @Test("a relative folder: value gives INVALID_QUERY", arguments: ["folder:notes", "budget || -folder:notes"])
    func aRelativeFolderIsRefused(text: String) async throws {
        #expect(try await Self.refusal(of: text).kind == .invalidQuery)
    }

    @Test("folder:. in a call with no caller folder gives INVALID_QUERY")
    func theDotWithNoCallerFolderIsRefused() async throws {
        let refusal = try await Self.refusal(of: "folder:.") { $0.callerFolder = nil }

        #expect(refusal.kind == .invalidQuery)
    }

    // MARK: - The filter

    @Test("the filter goes into the request apart from the query, with folder:. as the folder of the caller")
    func theFilterIsApartFromTheQuery() async throws {
        let request = try await Self.request(of: Self.word) { $0.filter = "folder:. #bug" }

        let expected = SearchQuery.Expression.and([
            Self.folderTerm(Fixtures.workingFolder), try Self.expression(of: "#bug"),
        ])
        #expect(request.filter?.expression == expected)
        #expect(request.query.expression == (try Self.expression(of: Self.word)))
    }

    @Test("an @ name of the filter becomes the full id of the session")
    func theNameOfTheFilterIsTheFullID() async throws {
        let directory = InMemorySessionDirectory()
        let named = Fixtures.summary(title: Self.title)
        directory.register(named)

        let request = try await Self.request(of: Self.word, in: directory) { $0.filter = "-@\(Self.slug)" }

        #expect(request.filter?.expression == (try Self.expression(of: "-@\(named.id.ulidString)")))
    }

    @Test("a filter that is nil or blank is no filter", arguments: [nil, "", "  \n"])
    func aBlankFilterIsNoFilter(filter: String?) async throws {
        #expect(try await Self.request(of: Self.word) { $0.filter = filter }.filter == nil)
    }

    @Test("a filter that does not parse gives INVALID_QUERY", arguments: ["(", "|| budget", "after:2026-13-01"])
    func aWrongFilterIsRefused(filter: String) async throws {
        #expect(try await Self.refusal(of: Self.word) { $0.filter = filter }.kind == .invalidQuery)
    }

    @Test("a filter with a fact of a session of this server asks for no session of another agent")
    func aFilterOfOwnFactsAsksForNoExternalSession() async throws {
        #expect(!(try await Self.request(of: Self.word) { $0.filter = "#bug" }.includesExternalSessions))
        #expect(try await Self.request(of: Self.word) { $0.filter = "retry" }.includesExternalSessions)
    }

    @Test("a filter excludes each session that does not pass it in a search of the registry")
    func theFilterExcludes() async throws {
        let inFolder = SessionItem(session: ULID(), folder: Self.otherFolder)
        let items = [inFolder, SessionItem(session: ULID())]

        let request = try await Self.request(of: Self.word) { $0.filter = "folder:\(Self.otherFolder.path)" }

        #expect(try await Self.found(by: request, among: items) == [inFolder.id])
    }

    @Test("a filter is:trashed gives only the sessions in the Trash in a search of the registry")
    func theTrashFilterGivesOnlyTheTrash() async throws {
        let trashed = SessionItem(session: ULID(), isTrashed: true)
        let items = [SessionItem(session: ULID()), trashed]

        let request = try await Self.request(of: Self.word) { $0.filter = "is:trashed" }

        #expect(try await Self.found(by: request, among: items) == [trashed.id])
    }

    @Test("a key of the filter that no session has stays an unknown key of the page")
    func theKeyOfTheFilterIsUnknown() async throws {
        let searcher = RecordingQuerySearcher(page: Self.page(unknownKeys: ["error", "trace"]))
        let visibility = SessionsVisibility(directory: InMemorySessionDirectory(), viewer: nil)
        let arguments = SessionSearchArguments(
            text: "error:x", filter: "trace:y", callerFolder: Fixtures.workingFolder, timeZone: .gmt)

        let page = try await visibility.search(arguments, with: searcher).page

        #expect(page.unknownKeys == ["error", "trace"])
    }

    // MARK: - The added terms

    @Test("an added term goes into the top and of the query, with no and in it")
    func theAddedTermsAreInAFlatAnd() async throws {
        let request = try await Self.request(of: "retry \(Self.word)") {
            $0.folder = "."
            $0.includeTrashed = true
        }

        let expected = SearchQuery.Expression.and([
            try Self.expression(of: "retry"), try Self.expression(of: Self.word),
            Self.folderTerm(Fixtures.workingFolder), try Self.expression(of: "is:trashed || not:trashed"),
        ])
        #expect(request.query.expression == expected)
    }

    @Test("an added term applies to each side of an or")
    func theAddedTermIsOutsideAnOr() async throws {
        let text = "retry || \(Self.word)"

        let request = try await Self.request(of: text) { $0.folder = Self.otherFolder.path }

        let expected = SearchQuery.Expression.and([
            try Self.expression(of: text), Self.folderTerm(Self.otherFolder),
        ])
        #expect(request.query.expression == expected)
    }

    @Test("trashed: true gives the sessions in the Trash and the others in a search of the registry")
    func trashedTrueGivesEachSession() async throws {
        let items = [SessionItem(session: ULID()), SessionItem(session: ULID(), isTrashed: true)]

        let request = try await Self.request(of: Self.word) { $0.includeTrashed = true }

        #expect(try await Self.found(by: request, among: items) == Set(items.map(\.id)))
    }

    @Test("with no trashed argument a search of the registry gives no session in the Trash")
    func noTrashedArgumentGivesNoTrashedSession() async throws {
        let open = SessionItem(session: ULID())
        let items = [open, SessionItem(session: ULID(), isTrashed: true)]

        let request = try await Self.request(of: Self.word)

        #expect(try await Self.found(by: request, among: items) == [open.id])
    }

    @Test("is:trashed gives only the sessions in the Trash in a search of the registry")
    func isTrashedGivesOnlyTheTrash() async throws {
        let trashed = SessionItem(session: ULID(), isTrashed: true)
        let items = [SessionItem(session: ULID()), trashed]

        let request = try await Self.request(of: "\(Self.word) is:trashed")

        #expect(try await Self.found(by: request, among: items) == [trashed.id])
    }

    /// `archived` is no key of a session: the Trash is `trashed`, with no
    /// alias. As for each key that no item has, the registry gives no error:
    /// the term matches no session, and the page names the key.
    @Test("is:archived gives no session and the unknown key archived in a search of the registry")
    func isArchivedIsAnUnknownKey() async throws {
        let items = [SessionItem(session: ULID()), SessionItem(session: ULID(), isTrashed: true)]

        let page = try await Self.registryPage(of: try await Self.request(of: "\(Self.word) is:archived"), among: items)

        #expect(page.hits.isEmpty)
        #expect(page.unknownKeys == ["archived"])
    }

    @Test("the folder argument keeps the sessions of that folder in a search of the registry")
    func theFolderArgumentKeepsItsSessions() async throws {
        let quoted = SessionItem(session: ULID(), folder: Self.quotedFolder)
        let items = [quoted, SessionItem(session: ULID())]

        let request = try await Self.request(of: Self.word) {
            $0.callerFolder = Self.quotedFolder
            $0.folder = "."
        }

        #expect(try await Self.found(by: request, among: items) == [quoted.id])
    }

    // MARK: - The session names

    @Test(
        "an @ name becomes the full id in each position, and the form of the query stays",
        arguments: ["@%", "budget @%", "budget || @%", "-@%", "budget -(#bug || @%)"])
    func theNameIsTheFullIDInEachPosition(form: String) async throws {
        let directory = InMemorySessionDirectory()
        let named = Fixtures.summary(title: Self.title)
        directory.register(named)
        let expected = try Self.expression(of: form.replacingOccurrences(of: "%", with: named.id.ulidString))

        for name in [Self.slug, named.shortID, named.id.ulidString, named.id.ulidString.lowercased()] {
            let text = form.replacingOccurrences(of: "%", with: name)
            let request = try await Self.request(of: text, in: directory)
            #expect(request.query.expression == expected, "query: \(text)")
        }
    }

    @Test("an @ name of two sessions gives AMBIGUOUS_REFERENCE", arguments: ["@\(slug)", "budget || -@\(slug)"])
    func anAmbiguousNameIsRefused(text: String) async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(title: Self.title))
        directory.register(Fixtures.summary(title: Self.title))

        #expect(try await Self.refusal(of: text, in: directory).kind == .ambiguousReference)
    }

    @Test("an @ name that names no session gives NOT_FOUND with the corrective of today")
    func anUnknownNameIsRefused() async throws {
        let refusal = try await Self.refusal(of: "budget @\(Self.unknownName)")

        #expect(refusal.kind == .notFound)
        #expect(refusal.message == SessionsToolText.notASessionID("@\(Self.unknownName)"))
    }

    @Test(
        "an excluded @ name that names no session gives a corrective with the form that excludes the text",
        arguments: ["budget -@\(unknownName)", "budget -(#bug || @\(unknownName))"])
    func anUnknownExcludedNameIsRefusedWithTheQuotedForm(text: String) async throws {
        let refusal = try await Self.refusal(of: text)

        #expect(refusal.kind == .notFound)
        #expect(refusal.message.contains("-\"@\(Self.unknownName)\""), "message: \(refusal.message)")
    }

    @Test("the form of that corrective is a query that excludes the text")
    func theQuotedFormExcludesThePhrase() async throws {
        let request = try await Self.request(of: "-\"@\(Self.unknownName)\"")

        let phrase = SearchQuery.Term(text: "@\(Self.unknownName)", test: .phrase)
        #expect(request.query.expression == .not(.term(phrase)))
    }

    // MARK: - The access rule

    @Test("the agent and a client have no visible set")
    func eachCallerSeesEachSession() async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary())

        #expect(try await Self.request(of: Self.word, in: directory).visible == nil)
        #expect(try await Self.request(of: Self.word, in: directory, viewer: .testClient).visible == nil)
    }

    @Test("a full id in lower case finds the sessions that refer to it", arguments: ["@%", "parent:%"])
    func aLowerCaseIDIsTheSameID(form: String) async throws {
        let parent = ULID()
        let child = SessionItem(session: ULID(), parent: parent)

        let request = try await Self.request(
            of: form.replacingOccurrences(of: "%", with: parent.ulidString.lowercased()))

        #expect(try await Self.found(by: request, among: [child, SessionItem(session: ULID())]) == [child.id])
    }

    @Test("the user finds the sessions that refer to a session by its id", arguments: ["@%", "parent:%"])
    func theUserFindsTheReferences(form: String) async throws {
        let directory = InMemorySessionDirectory()
        let parent = Fixtures.summary()
        directory.register(parent)
        let child = SessionItem(session: ULID(), parent: parent.id)

        let request = try await Self.request(
            of: form.replacingOccurrences(of: "%", with: parent.id.ulidString), in: directory)

        #expect(try await Self.found(by: request, among: [child, SessionItem(session: ULID())]) == [child.id])
    }

    @Test("a full id stays in the query of a client, also an id that no session has", arguments: [false, true])
    func anIDStays(isRegistered: Bool) async throws {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary()
        if isRegistered {
            directory.register(session)
        }
        let text = "@\(session.id.ulidString)"

        let request = try await Self.request(of: text, in: directory, viewer: .testClient)

        #expect(request.query.expression == (try Self.expression(of: text)))
    }

    // MARK: - The wrong queries

    @Test("a query with no term gives INVALID_QUERY with the message of the registry", arguments: ["", "  \n", "-"])
    func anEmptyQueryIsAnInvalidQuery(text: String) async throws {
        let thrown = #expect(throws: SearchQueryError.self) { try Self.expression(of: text) }
        let error = try #require(thrown)

        let refusal = try await Self.refusal(of: text)

        #expect(refusal.kind == .invalidQuery)
        #expect(refusal.message == error.message)
    }

    @Test(
        "each other problem of a query gives INVALID_QUERY with the message and the place of the registry",
        arguments: [
            ("|| budget", SearchQueryError.Problem.missingTerm), ("budget )", .unmatchedClose),
            ("after: budget", .missingValue), ("after:2026-13-01", .wrongDate),
            ("updated:2026-12-02..2026-12-01", .reversedRange),
        ])
    func aWrongQueryIsAnInvalidQuery(text: String, problem: SearchQueryError.Problem) async throws {
        let thrown = #expect(throws: SearchQueryError.self) { try Self.expression(of: text) }
        let error = try #require(thrown)

        let refusal = try await Self.refusal(of: text)

        #expect(error.problem == problem)
        #expect(refusal.kind == .invalidQuery)
        // The one error of the registry, as each noun gives it: its message, and
        // the place of the problem as `start` and `end` in `extensions`.
        #expect(refusal.message == error.message)
        #expect(refusal.extensionFields == error.extensionFields)
        #expect(!refusal.extensionFields.isEmpty)
    }

    /// The line rule of the tool (SessionsToolText+Lines.swift): a quoted term of
    /// a wrong query with a line break gives a one-line answer, because the
    /// registry gives the part of the query as a JSON string.
    @Test("a wrong query whose quoted term has a line break gives a one-line answer")
    func aQuotedLineBreakGivesOneLine() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory(), searcher: RecordingQuerySearcher())

        let answer = try await tool.run(
            Fixtures.payload("search sessions", [("query", "after:\"2026\n-13\"")]))

        #expect(answer.hasPrefix("\(SearchQueryError.code): "), "answer: \(answer)")
        #expect(!answer.contains("\n"), "answer: \(answer)")
    }

    /// The number of levels of a very deep query: the depth that the registry
    /// tests (48e17f3). A walk with recursion needs more than the stack of a thread
    /// for it.
    static let deepLevelCount = 100_000

    /// A query that the registry parses into an expression of
    /// ``deepLevelCount`` levels: each level is one "not" with one "and".
    /// No item has the word "absent", so each "and" below a "not" fails, and each
    /// session of the catalog passes the query.
    static let deepQuery =
        word + " " + String(repeating: "-(absent ", count: deepLevelCount) + "missing"
        + String(repeating: ")", count: deepLevelCount)

    /// The body is an exit test, so that a stack overflow stops only its own
    /// process, and the other tests report.
    @Test("a very deep query goes through the reader, the search and the cursor of the next page")
    func aDeepQueryDoesNotStopTheProcess() async {
        await #expect(processExitsWith: .success) {
            let items = [SessionItem(session: ULID()), SessionItem(session: ULID())]
            let request = try await SessionQueryRequestTests.request(of: SessionQueryRequestTests.deepQuery)

            let first = try await SessionQueryRequestTests.registryPage(of: request, among: items, limit: 1)
            let cursor = try #require(first.next)
            let next = try await SessionQueryRequestTests.registryPage(
                of: request, among: items, limit: 1, cursor: SearchCursor(cursor.description))

            #expect(request.query.expression.terms.count == SessionQueryRequestTests.deepLevelCount + 2)
            #expect(Set((first.hits + next.hits).map(\.id)) == Set(items.map(\.id)))
        }
    }

    // MARK: - The sessions of other agents

    @Test(
        "a query that can match a session of another agent asks for them",
        arguments: ["budget", "\"retry budget\"", "-budget", "budget || retry", "after:2026-12-01", "is:trashed"])
    func aGeneralQueryAsksForTheExternalSessions(text: String) async throws {
        #expect(try await Self.request(of: text).includesExternalSessions)
        #expect(try await Self.request(of: text, viewer: .testClient).includesExternalSessions)
        #expect(try await Self.request(of: text) { $0.includeTrashed = true }.includesExternalSessions)
    }

    @Test(
        "a query with a fact of a session of this server asks for no session of another agent",
        arguments: [
            "budget #bug", "tags:bug", "budget || agent:main", "-folder:.", "budget -(retry || #bug)",
            "@00000000000000000000000001", "not:tags",
        ])
    func aQueryOfOwnFactsAsksForNoExternalSession(text: String) async throws {
        #expect(!(try await Self.request(of: text).includesExternalSessions))
    }

    @Test("the folder argument and the one session ask for no session of another agent")
    func theArgumentsAskForNoExternalSession() async throws {
        #expect(!(try await Self.request(of: Self.word) { $0.folder = "." }.includesExternalSessions))
        #expect(!(try await Self.request(of: Self.word) { $0.session = ULID() }.includesExternalSessions))
    }

    // MARK: - The answer

    /// The document that reads each field of a page.
    private static let pageDocument = """
        query($query: String!, $after: String) {
          searchSessions(query: $query, after: $after) {
            nextCursor unknownKeys total
            items { hitCount session { id } }
            externalSessions { field session { sourceId } }
          }
        }
        """

    @Test("the endpoint gives the two lists, the cursor, the unknown keys and the total of the query port")
    func theEndpointGivesThePageOfTheQueryPort() async throws {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary()
        directory.register(session)
        let external = ExternalSessionSummary(
            source: "codex", sourceID: "external-0", path: "0.jsonl", size: 1, modified: Fixtures.fixedDate,
            state: .read)
        let field = ExternalSessionQueryResult.titleField
        var hostPage = Self.page(
            sessions: [SessionQueryResult(session: session.id, hitCount: 2, hits: [])],
            externalSessions: [ExternalSessionQueryResult(session: external, field: field)],
            nextCursor: Self.cursor, unknownKeys: ["error"])
        hostPage.total = Self.hostTotal
        let searcher = RecordingQuerySearcher(page: hostPage)

        let reply = try await GraphQLReply.run(
            Self.pageDocument, variables: ["query": .string("error:x")],
            on: SessionsGraph.endpoint(of: directory, searcher: searcher))

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        let page = try reply.object("searchSessions")
        let result = try #require((page["items"] as? [[String: Any]])?.first)
        let externalResult = try #require((page["externalSessions"] as? [[String: Any]])?.first)
        #expect(page["nextCursor"] as? String == Self.cursor)
        #expect(page["unknownKeys"] as? [String] == ["error"])
        #expect(page["total"] as? Int == Self.hostTotal)
        #expect(result["hitCount"] as? Int == 2)
        #expect((result["session"] as? [String: Any])?["id"] as? String == session.id.ulidString)
        #expect(externalResult["field"] as? String == field)
        #expect((externalResult["session"] as? [String: Any])?["sourceId"] as? String == external.sourceID)
    }

    /// The number of bytes of a ULID.
    private static let idByteCount = 16

    /// The count of the matches that the fake host gives, larger than its page.
    private static let hostTotal = 7

    /// A page with two groups in each list, whose order is not the order of an
    /// id, a date, a folder or a title.
    ///
    /// - Parameter directory: The directory, which gets each session of the page.
    /// - Returns: The page, and the sessions of this server in its order.
    /// - Throws: An error when the fixture cannot make an id.
    private static func groupedPage(
        in directory: InMemorySessionDirectory
    ) throws -> (page: SessionQueryPage, sessions: [SessionSummary]) {
        // The numbers 2, 3, 1 are in no sorted order, up or down.
        let order: [(number: UInt8, folder: URL)] = [
            (2, Fixtures.workingFolder), (3, Fixtures.workingFolder), (1, Fixtures.workingFolder),
            (5, otherFolder), (6, otherFolder), (4, otherFolder),
        ]
        let sessions = try order.map { entry in
            Fixtures.summary(
                id: try #require(ULID(ulidData: Data(repeating: entry.number, count: idByteCount))),
                title: "Title \(entry.number)", folder: entry.folder,
                lastUsedAt: Fixtures.fixedDate.addingTimeInterval(Double(entry.number)))
        }
        sessions.forEach(directory.register)
        let externalSessions = order.map { entry in
            ExternalSessionQueryResult(
                session: ExternalSessionSummary(
                    source: "codex", sourceID: "external-\(entry.number)", path: "\(entry.number).jsonl",
                    size: Int64(entry.number), modified: Fixtures.fixedDate.addingTimeInterval(Double(entry.number)),
                    cwd: entry.folder, state: .read),
                field: nil)
        }
        let page = page(
            sessions: sessions.map { SessionQueryResult(session: $0.id, hitCount: 1, hits: []) },
            externalSessions: externalSessions)
        return (page, sessions)
    }

    @Test("the endpoint keeps the order of the two groups of each list, for the agent and for a client")
    func theEndpointKeepsTheOrderOfTheGroups() async throws {
        let directory = InMemorySessionDirectory()
        let (page, sessions) = try Self.groupedPage(in: directory)
        let ids = sessions.map(\.id.ulidString)
        let graph = SessionsGraph.endpoint(of: directory, searcher: RecordingQuerySearcher(page: page))

        for viewer in [nil, GraphQLViewer.testClient] {
            let reply = try await GraphQLReply.run(
                Self.pageDocument, variables: ["query": .string(Self.word)], viewer: viewer, on: graph)

            let answer = try reply.object("searchSessions")
            let results = try #require(answer["items"] as? [[String: Any]])
            let externalResults = try #require(answer["externalSessions"] as? [[String: Any]])
            #expect(results.compactMap { ($0["session"] as? [String: Any])?["id"] as? String } == ids)
            #expect(
                externalResults.compactMap { ($0["session"] as? [String: Any])?["sourceId"] as? String }
                    == page.externalSessions.map(\.session.sourceID))
        }
    }

    @Test("the tool keeps the order of the two groups of each list")
    func theToolKeepsTheOrderOfTheGroups() async throws {
        let directory = InMemorySessionDirectory()
        let (page, sessions) = try Self.groupedPage(in: directory)
        let tool = try SessionsTool(directory: directory, searcher: RecordingQuerySearcher(page: page))

        let answer = try await tool.run(Fixtures.payload("search sessions", [("query", Self.word)]))

        let names = sessions.compactMap(\.title) + page.externalSessions.map(\.session.sourceID)
        let places = names.compactMap { answer.range(of: $0)?.lowerBound }
        #expect(places.count == names.count, "answer: \(answer)")
        #expect(places == places.sorted(), "answer: \(answer)")
    }

    /// The host also gives a key that the query does not have. The answer does not
    /// have it, so a host cannot add a line to the answer.
    /// A page with one session whose one hit has `entryID`.
    ///
    /// - Parameters:
    ///   - entryID: The entry id of the hit, as the host gives it.
    ///   - directory: The directory, which gets the session.
    /// - Returns: The page.
    private static func pageWithOneHit(entryID: String?, in directory: InMemorySessionDirectory) -> SessionQueryPage {
        let session = Fixtures.summary()
        directory.register(session)
        let hit = SessionSearchHit(
            entryID: entryID, kind: .plan, author: nil, date: nil, snippet: "the plan", ranges: [], terms: [],
            messageNumber: 2)
        return page(sessions: [SessionQueryResult(session: session.id, hitCount: 1, hits: [hit])])
    }

    @Test("a hit with no entry id gives null as its entryId, also for an empty text", arguments: [nil, ""])
    func aHitWithNoEntryIDGivesNull(entryID: String?) async throws {
        let directory = InMemorySessionDirectory()
        let searcher = RecordingQuerySearcher(page: Self.pageWithOneHit(entryID: entryID, in: directory))

        let reply = try await GraphQLReply.run(
            #"{ searchSessions(query: "plan") { items { hits { entryId messageNumber } } } }"#,
            on: SessionsGraph.endpoint(of: directory, searcher: searcher))

        let results = try #require(try reply.object("searchSessions")["items"] as? [[String: Any]])
        let hit = try #require((results.first?["hits"] as? [[String: Any]])?.first, "errors: \(reply.messages)")
        #expect(hit["entryId"] is NSNull)
        #expect(hit["messageNumber"] as? Int == 2)
    }

    @Test("the tool line of a hit with no entry id has no entry, also for an empty text", arguments: [nil, ""])
    func theToolLineOfAHitWithNoEntryIDHasNoEntry(entryID: String?) async throws {
        let directory = InMemorySessionDirectory()
        let searcher = RecordingQuerySearcher(page: Self.pageWithOneHit(entryID: entryID, in: directory))
        let tool = try SessionsTool(directory: directory, searcher: searcher)

        let answer = try await tool.run(Fixtures.payload("search sessions", [("query", "plan")]))

        let line = try #require(answer.split(separator: "\n").first { $0.contains("the plan") }, "answer: \(answer)")
        #expect(line.contains("message 2"))
        #expect(!line.contains("entry"))
    }

    @Test("the tool names the unknown keys in one line, also when no session matches")
    func theToolNamesTheUnknownKeys() async throws {
        let searcher = RecordingQuerySearcher(page: Self.page(unknownKeys: ["error", "a\nb", "trace"]))
        let tool = try SessionsTool(directory: InMemorySessionDirectory(), searcher: searcher)

        let answer = try await tool.run(Fixtures.payload("search sessions", [("query", "error:x trace:y")]))

        let lines = answer.split(separator: "\n").filter { $0.contains("these keys of the query") }
        #expect(lines.count == 1, "answer: \(answer)")
        #expect(lines.first?.contains("of the query: error, trace. ") == true, "answer: \(answer)")
    }

    @Test("a key that only an argument added is not an unknown key of the query")
    func theKeyOfAnArgumentIsNotUnknown() async throws {
        let directory = InMemorySessionDirectory()
        let searcher = RecordingQuerySearcher(page: Self.page(unknownKeys: ["error", "folder", "trashed"]))
        let visibility = SessionsVisibility(directory: directory, viewer: nil)
        func unknownKeys(of text: String) async throws -> [String] {
            let arguments = SessionSearchArguments(
                text: text, folder: ".", includeTrashed: true, callerFolder: Fixtures.workingFolder, timeZone: .gmt)
            return try await visibility.search(arguments, with: searcher).page.unknownKeys
        }

        #expect(try await unknownKeys(of: "error:x") == ["error"])
        #expect(try await unknownKeys(of: "-(Error:x || not:trashed)") == ["error", "trashed"])
    }

    @Test("with no unknown key the tool has no line for them")
    func theToolHasNoLineForNoKey() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory(), searcher: RecordingQuerySearcher())

        let answer = try await tool.run(Fixtures.payload("search sessions", [("query", Self.word)]))

        #expect(!answer.contains("these keys of the query"))
    }

    @Test("a cursor that the query port cannot use gives INVALID_CURSOR")
    func aWrongCursorGivesTheRefusal() async throws {
        let searcher = RecordingQuerySearcher(failure: SessionSearchError.invalidCursor(Self.cursor))
        let graph = SessionsGraph.endpoint(of: InMemorySessionDirectory(), searcher: searcher)

        let withCursor = try await GraphQLReply.run(
            Self.pageDocument, variables: ["query": .string(Self.word), "after": .string(Self.cursor)], on: graph)
        let withNone = try await GraphQLReply.run(
            Self.pageDocument, variables: ["query": .string(Self.word)], on: graph)

        #expect(withCursor.codes == ["INVALID_CURSOR"])
        #expect(withNone.codes == ["SEARCH_FAILED"])
    }

    // MARK: - The time zone

    @Test("a day starts at midnight in the time zone of the search")
    func aDayStartsInTheTimeZoneOfTheSearch() async throws {
        let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let start = try Date("2026-11-30T15:00:00Z", strategy: .iso8601)

        let request = try await Self.request(of: "after:2026-12-01") { $0.timeZone = zone }

        let term = SearchQuery.Term(
            text: "after:2026-12-01", test: .dates(key: "updated", range: SearchDateRange(start: start, end: nil)))
        #expect(request.query == SearchQuery(expression: .term(term), timeZone: zone))
    }
}
