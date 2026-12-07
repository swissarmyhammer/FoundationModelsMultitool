// `SessionQueryRequestTests` — the session search with the query of the
// metadata registry (^3szpszn): which port a search uses, how the values that
// depend on the caller get into the expression, and the access rule.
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
          searchSessions(query: $query, folder: $folder) { results { session { id } } }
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
        return try await visibility.queryRequest(for: arguments, query: query)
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
    ///   - viewer: The client of the search, or `nil` for the agent.
    ///   - change: A change of the arguments.
    /// - Returns: The refusal.
    /// - Throws: An error when the search is not refused.
    private static func refusal(
        of text: String, in directory: InMemorySessionDirectory = InMemorySessionDirectory(),
        viewer: GraphQLViewer? = nil, change: (inout SessionSearchArguments) -> Void = { _ in }
    ) async throws -> SessionsRefusal {
        let error = await #expect(throws: SessionsRefusal.self) {
            _ = try await request(of: text, in: directory, viewer: viewer, change: change)
        }
        return try #require(error)
    }

    /// The ids that a keyword search of the registry gives for a request, in
    /// a catalog that hides the archived items by default.
    ///
    /// - Parameters:
    ///   - request: The request.
    ///   - items: The items of the catalog.
    /// - Returns: The ids of the sessions of the items, for a message the id of
    ///   its session.
    /// - Throws: The error of the search.
    private static func found(
        by request: SessionQueryRequest, among items: [SessionItem]
    ) async throws -> Set<String> {
        Set(try await registryPage(of: request, among: items).hits.map(\.item.session.ulidString))
    }

    /// A page of a keyword search of the registry for a request, in a catalog
    /// that hides the archived items by default.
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
    ) async throws -> SearchPage<SessionItem> {
        let searcher = MetadataSearcher(
            items: items, mode: .retrieval,
            defaultQuery: try SearchQuery(parsing: "not:archived", timeZone: .gmt))
        let visible = request.visible.map { Set($0.map(\.ulidString)) }
        return try await searcher.search(
            query: request.query, limit: limit, snippet: nil, cursor: cursor,
            visible: { id in visible?.contains(SessionItem.session(ofItem: id)) ?? true },
            canSeeTarget: request.canSeeTarget)
    }

    /// One session, or one message of it, as an item of a catalog of the
    /// registry, in the form of the steps for a host: a session item has no
    /// reference to itself, and a message refers to its session as its parent.
    private struct SessionItem: SearchableMetadata {
        /// The text between the id of a session and the number of a message in
        /// the id of a message item.
        private static let messageSeparator = "/"

        /// The id of the session of the item.
        let session: ULID

        /// The folder of the session.
        var folder = SessionsToolFixtures.workingFolder

        /// True for an archived session.
        var isArchived = false

        /// The tags of the session.
        var tags: [String] = []

        /// The session that this session refers to as its parent, or `nil`.
        var parent: ULID?

        /// The moniker of the reference to ``parent``, or `nil` for none, which
        /// is the rule of ``SessionQuerySearcher``.
        var parentMoniker: String?

        /// True for a message of the session, false for the session item.
        var isMessage = false

        /// The id of the item: the id of the session, or for a message the id
        /// of the session and the number of the message.
        var id: String { isMessage ? session.ulidString + Self.messageSeparator + "1" : session.ulidString }

        /// The id of the session of an item, from the id of the item.
        ///
        /// - Parameter id: The id of the item.
        /// - Returns: The id of the session.
        static func session(ofItem id: String) -> String {
            String(id.prefix { String($0) != messageSeparator })
        }

        /// The message of this session, with its facts.
        var message: SessionItem {
            var message = self
            message.isMessage = true
            message.parent = nil
            return message
        }

        /// The metadata of the item. A message refers to its session as its
        /// parent, and a session refers only to ``parent``.
        var searchMetadata: SearchMetadata {
            let targets = isMessage ? [(session, nil as String?)] : parent.map { [($0, parentMoniker)] } ?? []
            return SearchMetadata(
                [
                    "folder": .text(folder.path), "archived": .bool(isArchived), "tags": .list(tags.map { .text($0) }),
                ],
                references: targets.map { target, moniker in
                    MetadataReference(
                        noun: SessionQueryRequest.sessionNoun, id: target.ulidString, moniker: moniker,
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

    // MARK: - The two ports

    @Test("the tool calls only the query port of a searcher that has it")
    func theToolUsesTheQueryPort() async throws {
        let directory = InMemorySessionDirectory()
        let searcher = RecordingQuerySearcher()
        let tool = try SessionsTool(directory: directory, searcher: searcher)

        _ = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(
                arguments: Fixtures.payload(
                    "search sessions", [("query", Self.word), ("folder", "."), ("limit", Self.callLimit)]))
        }

        let request = try #require(await searcher.queryRequests.first)
        let expected = SearchQuery.Expression.and([
            try Self.expression(of: Self.word), Self.folderTerm(Fixtures.workingFolder),
        ])
        #expect(request.query == SearchQuery(expression: expected, timeZone: .current))
        #expect(request.preferredFolder == Fixtures.workingFolder)
        #expect(request.limit == Self.callLimit)
        #expect(await searcher.transcriptRequestCount == 0)
    }

    @Test("the endpoint calls only the query port of a searcher that has it")
    func theEndpointUsesTheQueryPort() async throws {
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
        #expect(await searcher.transcriptRequestCount == 0)
    }

    @Test("a searcher with only the transcript port gets the request of that port")
    func theTranscriptPortStays() async throws {
        let searcher = RecordingTranscriptSearcher()
        let graph = SessionsGraph.endpoint(of: InMemorySessionDirectory(), searcher: searcher)

        _ = try await GraphQLReply.run(Self.document, variables: ["query": .string(Self.word)], on: graph)

        #expect(await searcher.requests.map(\.query.words) == [[Self.word]])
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
        let request = try await Self.request(of: "\(Self.word) folder:. || -is:archived", viewer: .external()) {
            $0.session = ULID()
            $0.cursor = Self.cursor
        }

        let decoded = try JSONDecoder().decode(SessionQueryRequest.self, from: try JSONEncoder().encode(request))

        #expect(decoded == request)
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
        "the limit is the limit of the call, at least 1, or the default",
        arguments: [(nil, SessionsToolInput.defaultPageSize), (0, 1), (5000, 5000)])
    func theLimitHasTheRuleOfTheSearch(limit: Int?, expected: Int) async throws {
        let request = try await Self.request(of: Self.word) { $0.limit = limit }

        #expect(request.limit == expected)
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

    // MARK: - The added terms

    @Test("an added term goes into the top and of the query, with no and in it")
    func theAddedTermsAreInAFlatAnd() async throws {
        let request = try await Self.request(of: "retry \(Self.word)") {
            $0.folder = "."
            $0.includeArchived = true
        }

        let expected = SearchQuery.Expression.and([
            try Self.expression(of: "retry"), try Self.expression(of: Self.word),
            Self.folderTerm(Fixtures.workingFolder), try Self.expression(of: "is:archived || not:archived"),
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

    @Test("archived: true gives the archived sessions and the others in a search of the registry")
    func archivedTrueGivesEachSession() async throws {
        let items = [SessionItem(session: ULID()), SessionItem(session: ULID(), isArchived: true)]

        let request = try await Self.request(of: Self.word) { $0.includeArchived = true }

        #expect(try await Self.found(by: request, among: items) == Set(items.map(\.id)))
    }

    @Test("with no archived argument a search of the registry gives no archived session")
    func noArchivedArgumentGivesNoArchivedSession() async throws {
        let open = SessionItem(session: ULID())
        let items = [open, SessionItem(session: ULID(), isArchived: true)]

        let request = try await Self.request(of: Self.word)

        #expect(try await Self.found(by: request, among: items) == [open.id])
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

    @Test("the agent and a device of the user have no visible set")
    func theUserSeesEachSession() async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary())
        let device = GraphQLViewer(clientId: "device", trust: .userDevice)

        #expect(try await Self.request(of: Self.word, in: directory).visible == nil)
        #expect(try await Self.request(of: Self.word, in: directory, viewer: device).visible == nil)
    }

    @Test("an external client that can see no session has an empty set, which gives no session")
    func anExternalClientWithNoSessionHasAnEmptySet() async throws {
        let directory = InMemorySessionDirectory()
        let hidden = Fixtures.summary()
        directory.register(hidden)

        let request = try await Self.request(of: Self.word, in: directory, viewer: .external())

        #expect(request.visible == [])
        #expect(try await Self.found(by: request, among: [SessionItem(session: hidden.id)]).isEmpty)
    }

    @Test(
        "no query gives an external client a session that it cannot see",
        arguments: [
            "budget", "x || is:archived", "not:archived", "is:archived", "x || @HIDDEN", "@HIDDEN", "id:HIDDEN",
            "^HIDDEN", "folder:/work/other", "x || folder:/work/other", "-nothing", "is:archived || not:archived",
        ])
    func noQueryGoesAroundTheAccessRule(text: String) async throws {
        let directory = InMemorySessionDirectory()
        let own = Fixtures.summary()
        let hidden = Fixtures.summary(folder: Self.otherFolder)
        let hiddenArchived = Fixtures.summary(folder: Self.otherFolder)
        for summary in [own, hidden, hiddenArchived] {
            directory.register(summary)
        }
        let sessions = [
            SessionItem(session: own.id), SessionItem(session: hidden.id, folder: Self.otherFolder),
            SessionItem(session: hiddenArchived.id, folder: Self.otherFolder, isArchived: true),
        ]
        // A session item does not refer to itself. Its message refers to it.
        let items = sessions + sessions.map(\.message)
        let query = text.replacingOccurrences(of: "HIDDEN", with: hidden.id.ulidString)
        let viewer = GraphQLViewer.external(owning: [own.id.ulidString])

        let userRequest = try await Self.request(of: query, in: directory)
        let request = try await Self.request(of: query, in: directory, viewer: viewer)

        // The user finds a hidden session with the same query, so the access
        // rule, and not the query, keeps it from the client.
        #expect(!(try await Self.found(by: userRequest, among: items)).isSubset(of: [own.id.ulidString]))
        #expect(request.visible == [own.id])
        if query == text {
            #expect(request.query == userRequest.query)
        }
        #expect(try await Self.found(by: request, among: items).isSubset(of: [own.id.ulidString]))
    }

    /// What a client sees of the search for one target.
    private struct TargetOutcome: Equatable {
        /// The places in the catalog of the items that match.
        var places: [Int] = []

        /// The unknown keys of the page.
        var unknownKeys: [String] = []

        /// The text of the refusal, with the target replaced, or `nil` for none.
        var refusal: String?

        /// Whether the query with ``otherTarget`` accepts the cursor of this query.
        /// `nil` when the first page is the last one.
        var otherQueryAcceptsCursor: Bool?
    }

    /// One form of a query with a target.
    struct TargetForm: Sendable, CustomTestStringConvertible {
        /// The query, with `%` in the place of the target.
        let text: String

        /// Whether the target has the Kelvin sign (U+212A) in the place of each K.
        /// The registry reads the two as equal.
        var hasKelvinSign = false

        /// The form, as the test report names the case.
        var testDescription: String { hasKelvinSign ? "\(text) with the Kelvin sign" : text }
    }

    /// The id of the hidden session. It has the letter K.
    private static let hiddenTarget = "01KKKKKKKKKKKKKKKKKKKKKKKK"

    /// An id that no session has. It has the letter K.
    private static let missingTarget = "01KKKKKKKKKKKKKKKKKKKKKKKM"

    /// A different id that no session has, for the use of a cursor with a
    /// different query.
    private static let otherTarget = "00000000000000000000000000"

    /// What an external client sees of the search for a target. The catalog has two
    /// sessions of the client. The first one refers to the hidden session and has
    /// the two targets as tags.
    ///
    /// - Parameters:
    ///   - target: The target.
    ///   - form: The form of the query.
    /// - Returns: What the client sees.
    /// - Throws: Each error that is not a refusal.
    private static func outcome(of target: String, in form: TargetForm) async throws -> TargetOutcome {
        let directory = InMemorySessionDirectory()
        let hidden = Fixtures.summary(id: try #require(ULID(ulidString: hiddenTarget)))
        let own = [Fixtures.summary(), Fixtures.summary()]
        ([hidden] + own).forEach(directory.register)
        let items = [
            SessionItem(session: own[0].id, tags: [hiddenTarget, missingTarget], parent: hidden.id),
            SessionItem(session: own[1].id),
        ]
        let viewer = GraphQLViewer.external(owning: Set(own.map(\.id.ulidString)))
        let written = form.hasKelvinSign ? target.replacingOccurrences(of: "K", with: "\u{212A}") : target
        do {
            let request = try await request(
                of: form.text.replacingOccurrences(of: "%", with: written), in: directory, viewer: viewer)
            let other = try await Self.request(
                of: form.text.replacingOccurrences(of: "%", with: otherTarget), in: directory, viewer: viewer)
            let page = try await registryPage(of: request, among: items)
            let next = try await registryPage(of: request, among: items, limit: 1).next
            // The ids of the sessions of the client are new in each call.
            let places = page.hits.compactMap { hit in items.firstIndex { $0.id == hit.id } }
            return TargetOutcome(
                places: places.sorted(), unknownKeys: page.unknownKeys,
                otherQueryAcceptsCursor: try await accepts(next, by: other, among: items))
        } catch let refusal as SessionsRefusal {
            return TargetOutcome(refusal: refusal.message.replacingOccurrences(of: written, with: "%"))
        }
    }

    /// Whether a request accepts a cursor.
    ///
    /// - Parameters:
    ///   - cursor: The cursor, or `nil`.
    ///   - request: The request.
    ///   - items: The items of the catalog.
    /// - Returns: `nil` for no cursor.
    /// - Throws: Each error that is not a wrong cursor.
    private static func accepts(
        _ cursor: SearchCursor?, by request: SessionQueryRequest, among items: [SessionItem]
    ) async throws -> Bool? {
        guard let cursor else {
            return nil
        }
        do {
            _ = try await registryPage(of: request, among: items, cursor: cursor)
            return true
        } catch is SearchCursorMismatch {
            return false
        }
    }

    /// The one protection is the test of the registry for the target of a
    /// reference (`canSeeTarget:`), so each key, each form of the id and the cursor
    /// tell nothing about a hidden session.
    @Test(
        "a client cannot tell a hidden target from a target that does not exist",
        arguments: [
            TargetForm(text: "@%"), TargetForm(text: "x || @%"), TargetForm(text: "parent:%"),
            TargetForm(text: "session:%"), TargetForm(text: "^%"), TargetForm(text: "id:%"),
            TargetForm(text: "-@%"), TargetForm(text: "-parent:%"),
            TargetForm(text: "budget -(#bug || @%)"), TargetForm(text: "#%"),
            TargetForm(text: "@%", hasKelvinSign: true),
            TargetForm(text: "parent:%", hasKelvinSign: true),
            TargetForm(text: "-parent:%", hasKelvinSign: true),
        ])
    func aHiddenTargetIsAsAMissingOne(form: TargetForm) async throws {
        let hidden = try await Self.outcome(of: Self.hiddenTarget, in: form)
        let missing = try await Self.outcome(of: Self.missingTarget, in: form)

        #expect(missing.otherQueryAcceptsCursor != true)
        #expect(hidden == missing)
    }

    @Test("a full id in lower case finds the sessions that refer to it", arguments: ["@%", "parent:%"])
    func aLowerCaseIDIsTheSameID(form: String) async throws {
        let parent = ULID()
        let child = SessionItem(session: ULID(), parent: parent)

        let request = try await Self.request(
            of: form.replacingOccurrences(of: "%", with: parent.ulidString.lowercased()))

        #expect(try await Self.found(by: request, among: [child, SessionItem(session: ULID())]) == [child.id])
    }

    /// A host that gives a moniker to a reference to a hidden session tells
    /// nothing of its name, because the registry removes the reference before
    /// each test.
    @Test(
        "the name of a hidden parent matches as a name that no session has, also when the host gives a moniker",
        arguments: ["parent:%", "-parent:%", "session:%"])
    func aHiddenMonikerMatchesAsAnUnknownName(form: String) async throws {
        let directory = InMemorySessionDirectory()
        let own = Fixtures.summary()
        let hidden = Fixtures.summary(title: Self.title)
        directory.register(own)
        directory.register(hidden)
        let items = [SessionItem(session: own.id, parent: hidden.id, parentMoniker: Self.slug)]
        let viewer = GraphQLViewer.external(owning: [own.id.ulidString])

        let request = try await Self.request(
            of: form.replacingOccurrences(of: "%", with: Self.slug), in: directory, viewer: viewer)
        let unknown = try await Self.request(
            of: form.replacingOccurrences(of: "%", with: Self.unknownName), in: directory, viewer: viewer)
        let foundByName = try await Self.found(by: request, among: items)
        let foundByUnknownName = try await Self.found(by: unknown, among: items)

        #expect(request.visible == [own.id])
        #expect(foundByUnknownName == (form.hasPrefix("-") ? [own.id.ulidString] : []))
        #expect(foundByName == foundByUnknownName)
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

    @Test("an id stays in the query of an external client, also the id of a hidden session", arguments: [false, true])
    func anIDStays(isHidden: Bool) async throws {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary()
        if isHidden {
            directory.register(session)
        }
        let text = "@\(session.id.ulidString)"

        let request = try await Self.request(of: text, in: directory, viewer: .external())

        #expect(request.query.expression == (try Self.expression(of: text)))
    }

    @Test(
        "a hidden name and a missing name need one read of the directory",
        arguments: ["@%", "budget -(@% || #bug)", "@% || @%"])
    func theNamesNeedOneRead(form: String) async throws {
        let directory = InMemorySessionDirectory()
        // The client sees its session only through an archived anchor, which a
        // lookup of only the open sessions must read apart.
        let anchor = Fixtures.summary()
        let own = Fixtures.summary(startedBy: anchor.id)
        for summary in [anchor, own, Fixtures.summary(title: Self.title)] {
            directory.register(summary)
        }
        _ = try await directory.archive(anchor.id, by: .user(clientID: "user"))

        for name in [Self.slug, Self.unknownName] {
            let reads = SessionDirectoryReads()
            let visibility = SessionsVisibility(
                directory: ForwardingSessionDirectory(backing: directory, reads: reads),
                viewer: .external(owning: [anchor.id.ulidString]))
            let text = form.replacingOccurrences(of: "%", with: name)
            await #expect(throws: SessionsRefusal.self) {
                _ = try await visibility.query(of: text, callerFolder: nil, timeZone: .gmt)
            }
            #expect(reads.count == 1, "name: \(name)")
        }
    }

    @Test("the slug of a session that an external client cannot see names no session")
    func aHiddenSlugNamesNoSession() async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(title: Self.title))

        let refusal = try await Self.refusal(of: "@\(Self.slug)", in: directory, viewer: .external())

        let unknown = try await Self.refusal(of: "@\(Self.slug)", viewer: .external())
        #expect(refusal.kind == .notFound)
        #expect(refusal.message == unknown.message)
    }

    @Test("a hidden session that the query port gives is not in the results of an external client")
    func theCheckAfterTheSearchStays() async throws {
        let directory = InMemorySessionDirectory()
        let own = Fixtures.summary()
        let hidden = Fixtures.summary()
        directory.register(own)
        directory.register(hidden)
        let results = [own, hidden].map { SessionQueryResult(session: $0.id, hitCount: 1, hits: []) }
        let searcher = RecordingQuerySearcher(page: Self.page(sessions: results))
        let graph = SessionsGraph.endpoint(of: directory, searcher: searcher)

        let reply = try await GraphQLReply.run(
            Self.document, variables: ["query": .string(Self.word)],
            viewer: .external(owning: [own.id.ulidString]), on: graph)

        let given = try #require(try reply.object("searchSessions")["results"] as? [[String: Any]])
        #expect(given.compactMap { ($0["session"] as? [String: Any])?["id"] as? String } == [own.id.ulidString])
        #expect(await searcher.queryRequests.map(\.visible) == [[own.id]])
    }

    // MARK: - The wrong queries

    @Test("a query with no term gives INVALID_QUERY", arguments: ["", "  \n", "-"])
    func anEmptyQueryIsAnInvalidQuery(text: String) async throws {
        let refusal = try await Self.refusal(of: text)

        #expect(refusal.kind == .invalidQuery)
        #expect(refusal.message == SessionsToolText.blankText(SessionsToolText.queryParameter))
    }

    @Test(
        "each other problem of a query gives INVALID_QUERY with the text of the registry, the term and its place",
        arguments: [
            ("budget ||", SearchQueryError.Problem.missingTerm), ("(budget", .unclosedGroup),
            ("budget )", .unmatchedClose), ("after:", .missingValue), ("after:2026-13-01", .wrongDate),
            ("updated:2026-12-02..2026-12-01", .reversedRange),
        ])
    func aWrongQueryIsAnInvalidQuery(text: String, problem: SearchQueryError.Problem) async throws {
        let thrown = #expect(throws: SearchQueryError.self) { try Self.expression(of: text) }
        let error = try #require(thrown)

        let refusal = try await Self.refusal(of: text)

        #expect(error.problem == problem)
        #expect(refusal.kind == .invalidQuery)
        let place = "from character \(error.position.lowerBound) to character \(error.position.upperBound - 1),"
        for part in [error.localizedDescription, error.term] {
            #expect(refusal.message.contains(SessionsToolText.quoted(part)), "message: \(refusal.message)")
        }
        #expect(refusal.message.contains(place), "message: \(refusal.message)")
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
        arguments: ["budget", "\"retry budget\"", "-budget", "budget || retry", "after:2026-12-01", "is:archived"])
    func aGeneralQueryAsksForTheExternalSessions(text: String) async throws {
        #expect(try await Self.request(of: text).includesExternalSessions)
        #expect(try await Self.request(of: text, viewer: .external()).includesExternalSessions)
        #expect(try await Self.request(of: text) { $0.includeArchived = true }.includesExternalSessions)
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
            nextCursor unknownKeys
            results { score hitCount session { id } }
            externalSessions { score field session { sourceId } }
          }
        }
        """

    @Test("the endpoint gives the two lists, the cursor and the unknown keys of the query port, with no score")
    func theEndpointGivesThePageOfTheQueryPort() async throws {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary()
        directory.register(session)
        let external = ExternalSessionSummary(
            source: "codex", sourceID: "external-0", path: "0.jsonl", size: 1, modified: Fixtures.fixedDate,
            state: .read)
        let field = ExternalSessionSearchResult.titleField
        let searcher = RecordingQuerySearcher(
            page: Self.page(
                sessions: [SessionQueryResult(session: session.id, hitCount: 2, hits: [])],
                externalSessions: [ExternalSessionQueryResult(session: external, field: field)],
                nextCursor: Self.cursor, unknownKeys: ["error"]))

        let reply = try await GraphQLReply.run(
            Self.pageDocument, variables: ["query": .string("error:x")],
            on: SessionsGraph.endpoint(of: directory, searcher: searcher))

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        let page = try reply.object("searchSessions")
        let result = try #require((page["results"] as? [[String: Any]])?.first)
        let externalResult = try #require((page["externalSessions"] as? [[String: Any]])?.first)
        #expect(page["nextCursor"] as? String == Self.cursor)
        #expect(page["unknownKeys"] as? [String] == ["error"])
        #expect(result["score"] is NSNull)
        #expect(result["hitCount"] as? Int == 2)
        #expect((result["session"] as? [String: Any])?["id"] as? String == session.id.ulidString)
        #expect(externalResult["score"] is NSNull)
        #expect(externalResult["field"] as? String == field)
        #expect((externalResult["session"] as? [String: Any])?["sourceId"] as? String == external.sourceID)
    }

    /// The number of bytes of a ULID.
    private static let idByteCount = 16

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

    @Test("the endpoint keeps the order of the two groups of each list, also for an external client")
    func theEndpointKeepsTheOrderOfTheGroups() async throws {
        let directory = InMemorySessionDirectory()
        let (page, sessions) = try Self.groupedPage(in: directory)
        let ids = sessions.map(\.id.ulidString)
        // The client cannot see a session in the middle of the first group.
        var visibleIDs = ids
        visibleIDs.remove(at: 1)
        let graph = SessionsGraph.endpoint(of: directory, searcher: RecordingQuerySearcher(page: page))

        for (viewer, expected) in [(nil, ids), (GraphQLViewer.external(owning: Set(visibleIDs)), visibleIDs)] {
            let reply = try await GraphQLReply.run(
                Self.pageDocument, variables: ["query": .string(Self.word)], viewer: viewer, on: graph)

            let answer = try reply.object("searchSessions")
            let results = try #require(answer["results"] as? [[String: Any]])
            let externalResults = try #require(answer["externalSessions"] as? [[String: Any]])
            #expect(results.compactMap { ($0["session"] as? [String: Any])?["id"] as? String } == expected)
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

        let answer = try await tool.call(arguments: Fixtures.payload("search sessions", [("query", Self.word)]))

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
            #"{ searchSessions(query: "plan") { results { hits { entryId messageNumber } } } }"#,
            on: SessionsGraph.endpoint(of: directory, searcher: searcher))

        let results = try #require(try reply.object("searchSessions")["results"] as? [[String: Any]])
        let hit = try #require((results.first?["hits"] as? [[String: Any]])?.first, "errors: \(reply.messages)")
        #expect(hit["entryId"] is NSNull)
        #expect(hit["messageNumber"] as? Int == 2)
    }

    @Test("the tool line of a hit with no entry id has no entry, also for an empty text", arguments: [nil, ""])
    func theToolLineOfAHitWithNoEntryIDHasNoEntry(entryID: String?) async throws {
        let directory = InMemorySessionDirectory()
        let searcher = RecordingQuerySearcher(page: Self.pageWithOneHit(entryID: entryID, in: directory))
        let tool = try SessionsTool(directory: directory, searcher: searcher)

        let answer = try await tool.call(arguments: Fixtures.payload("search sessions", [("query", "plan")]))

        let line = try #require(answer.split(separator: "\n").first { $0.contains("the plan") }, "answer: \(answer)")
        #expect(line.contains("message 2"))
        #expect(!line.contains("entry"))
    }

    @Test("the tool names the unknown keys in one line, also when no session matches")
    func theToolNamesTheUnknownKeys() async throws {
        let searcher = RecordingQuerySearcher(page: Self.page(unknownKeys: ["error", "a\nb", "trace"]))
        let tool = try SessionsTool(directory: InMemorySessionDirectory(), searcher: searcher)

        let answer = try await tool.call(arguments: Fixtures.payload("search sessions", [("query", "error:x trace:y")]))

        let lines = answer.split(separator: "\n").filter { $0.contains("these keys of the query") }
        #expect(lines.count == 1, "answer: \(answer)")
        #expect(lines.first?.contains("of the query: error, trace. ") == true, "answer: \(answer)")
    }

    @Test("a key that only an argument added is not an unknown key of the query")
    func theKeyOfAnArgumentIsNotUnknown() async throws {
        let directory = InMemorySessionDirectory()
        let searcher = RecordingQuerySearcher(page: Self.page(unknownKeys: ["error", "folder", "archived"]))
        let visibility = SessionsVisibility(directory: directory, viewer: nil)
        func unknownKeys(of text: String) async throws -> [String] {
            let arguments = SessionSearchArguments(
                text: text, folder: ".", includeArchived: true, callerFolder: Fixtures.workingFolder, timeZone: .gmt)
            return try await visibility.search(arguments, with: searcher).page.unknownKeys
        }

        #expect(try await unknownKeys(of: "error:x") == ["error"])
        #expect(try await unknownKeys(of: "-(Error:x || not:archived)") == ["error", "archived"])
    }

    @Test("with no unknown key the tool has no line for them")
    func theToolHasNoLineForNoKey() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory(), searcher: RecordingQuerySearcher())

        let answer = try await tool.call(arguments: Fixtures.payload("search sessions", [("query", Self.word)]))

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

    @Test("the hits of one hidden session need no search")
    func aHiddenSessionIsNotSearched() async throws {
        let directory = InMemorySessionDirectory()
        let hidden = Fixtures.summary()
        directory.register(hidden)
        let searcher = RecordingQuerySearcher()

        let reply = try await GraphQLReply.run(
            #"{ searchSessions(query: "budget", session: "\#(hidden.id.ulidString)") { results { hitCount } } }"#,
            viewer: .external(), on: SessionsGraph.endpoint(of: directory, searcher: searcher))

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(await searcher.queryRequests.isEmpty)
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
