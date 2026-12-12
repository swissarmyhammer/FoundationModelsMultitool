import Foundation
@testable import FoundationModelsMultitool
import FoundationModels
import FoundationModelsExtras
import FoundationModelsRouter
import Testing

/// Tests for the arguments and the results of the two web verbs, `search`
/// and `fetch` (web.md § "The surface" and § "Corrections, not throws").
///
/// Each bad argument gives the documented correction, and the verb does not
/// throw. Each good bound value goes through to the network layer, which a
/// `WebStub` answers. Thus no test uses the network.
@Suite("WebVerbArgument")
struct WebVerbArgumentTests {
    // MARK: Search bounds

    /// A query length over 500, the old maximum of the verb.
    private static let longQueryLength = 501

    /// A `count` that is more than the maximum of some providers.
    private static let largeCount = 21

    /// The number of results in the reply to a search with no `count`.
    private static let manyResults = 12

    /// The site of the accepted site test.
    private static let hostSite = "developer.apple.com"

    /// The correction for a bad `query`.
    private static let queryCorrection =
        "The `query` parameter must have 1 character or more after the white space at each end is removed."

    /// The correction for a bad `count`.
    private static let countCorrection = "The `count` parameter must be a result count of 1 or more."

    /// The correction for a bad `freshness`.
    private static let freshnessCorrection = "The `freshness` parameter must be one of: day, month, week, year."

    /// The correction for a bad `site`, before the value.
    private static let siteCorrectionLead =
        "The `site` parameter must be one host name, for example developer.apple.com: "

    // MARK: Fetch bounds

    /// The smallest `maxCharacters`.
    private static let minimumMaxCharacters = 1

    /// A `maxCharacters` that is more than the old maximum, 200000.
    private static let largeMaxCharacters = 200_001

    /// The correction for a bad `url`, before the value.
    private static let urlCorrectionLead = "The `url` parameter must be an absolute http or https URL: "

    /// The correction for a bad `format`.
    private static let formatCorrection = "The `format` parameter must be one of: markdown, raw, text."

    /// The correction for a bad `offset`.
    private static let offsetCorrection = "The `offset` parameter must be a character offset of 0 or more."

    /// The correction for a bad `maxCharacters`.
    private static let maxCharactersCorrection =
        "The `maxCharacters` parameter must be a character count of 1 or more."

    /// The HTTP status of a rate limit.
    private static let tooManyRequestsStatus = 429

    /// The size of the first window of a page that a test reads by its page.
    private static let windowSize = 4

    /// A small byte limit for the truncation test.
    private static let smallByteLimit = 64

    /// The text of the plain page of the fetch tests.
    private static let pageText = "The page text."

    /// The body of the HTML page of the fetch tests. The markdown form and
    /// the raw form of it are different.
    private static let htmlPage = "<html><head><title>Page Title</title></head><body><p>Hello.</p></body></html>"

    /// A fixture whose SearXNG instance gives results for one query.
    ///
    /// - Parameters:
    ///   - query: The query that the verb must send. The default is the
    ///     query of the fixture with no other field.
    ///   - count: The number of results in the reply.
    /// - Returns: The fixture.
    private static func searchFixture(
        for query: WebSearchQuery = WebSearchQuery(text: WebVerbFixture.query), resultCount count: Int = manyResults
    ) throws -> WebVerbFixture {
        try WebVerbFixture(routes: [
            WebVerbFixture.searxngSearchURL(for: query): WebVerbFixture.searxngReply(resultCount: count)
        ])
    }

    /// A fixture whose page URL gives a plain text page.
    ///
    /// - Parameter url: The URL text of the page, as the session sends it.
    /// - Returns: The fixture.
    private static func pageFixture(url: String = WebVerbFixture.pageURL) throws -> WebVerbFixture {
        try WebVerbFixture(routes: [url: WebVerbFixture.textReply(contentType: "text/plain", body: pageText)])
    }

    // MARK: Search

    @Test(
        "a bad query gives the query correction",
        arguments: ["", "   "])
    func badQueryIsCorrected(query: String) async throws {
        let result = try await WebVerbFixture().search(query)
        #expect(result.correction == Self.queryCorrection)
        #expect(result.results.isEmpty)
    }

    @Test("a long query goes to a provider that documents no maximum")
    func longQueryIsAccepted() async throws {
        let query = String(repeating: "q", count: Self.longQueryLength)
        let result = try await Self.searchFixture(for: WebSearchQuery(text: query), resultCount: 1).search(query)
        #expect(result.correction == nil)
        #expect(result.results.count == 1)
    }

    @Test("the query is trimmed before the provider gets it")
    func queryIsTrimmed() async throws {
        let result = try await Self.searchFixture().search("  \(WebVerbFixture.query)\n")
        #expect(result.correction == nil)
    }

    @Test("a count of less than 1 gives the count correction", arguments: [0, -1])
    func badCountIsCorrected(count: Int) async throws {
        let result = try await WebVerbFixture().search(count: count)
        #expect(result.correction == Self.countCorrection)
    }

    @Test("each count of 1 or more limits the results", arguments: [1, largeCount])
    func boundCountIsAccepted(count: Int) async throws {
        let query = WebSearchQuery(text: WebVerbFixture.query, count: count)
        let fixture = try Self.searchFixture(for: query, resultCount: Self.largeCount + 1)
        let result = try await fixture.search(count: count)
        #expect(result.correction == nil)
        #expect(result.results.count == count)
    }

    @Test("a search with no count gives each result that the provider gives")
    func searchWithNoCountGivesEachResult() async throws {
        let result = try await Self.searchFixture().search()
        #expect(result.results.count == Self.manyResults)
    }

    @Test(
        "each freshness value is accepted in any case",
        arguments: [
            ("day", SearchFreshness.day), ("week", .week), ("month", .month), ("year", .year), ("DAY", .day),
            ("Week", .week)
        ])
    func freshnessIsAccepted(name: String, freshness: SearchFreshness) async throws {
        let query = WebSearchQuery(text: WebVerbFixture.query, freshness: freshness)
        let result = try await Self.searchFixture(for: query, resultCount: 1).search(freshness: name)
        #expect(result.correction == nil)
        #expect(result.results.count == 1)
    }

    @Test("an upper-case freshness gives the same result as the lower-case name")
    func upperCaseFreshnessMatchesLowerCase() async throws {
        let freshness = SearchFreshness.day
        let query = WebSearchQuery(text: WebVerbFixture.query, freshness: freshness)
        let fixture = try Self.searchFixture(for: query, resultCount: 1)
        let lowerCase = try await fixture.search(freshness: freshness.rawValue)
        let upperCase = try await fixture.search(freshness: freshness.rawValue.uppercased())
        #expect(lowerCase.results.count == 1)
        #expect(upperCase.correction == lowerCase.correction)
        #expect(upperCase.provider == lowerCase.provider)
        #expect(upperCase.results == lowerCase.results)
        #expect(upperCase.notes == lowerCase.notes)
    }

    @Test("an unknown freshness gives the freshness correction")
    func badFreshnessIsCorrected() async throws {
        let result = try await WebVerbFixture().search(freshness: "hour")
        #expect(result.correction == Self.freshnessCorrection)
    }

    @Test(
        "a site that is not one host name gives the site correction",
        arguments: ["https://apple.com/x", "apple.com/x", "apple com", "", "apple.com:443", "apple_com"])
    func badSiteIsCorrected(site: String) async throws {
        let result = try await WebVerbFixture().search(site: site)
        #expect(result.correction == Self.siteCorrectionLead + site)
    }

    @Test("a host name site goes to the provider as a site term")
    func hostNameSiteIsAccepted() async throws {
        let query = WebSearchQuery(text: WebVerbFixture.query, site: Self.hostSite)
        let result = try await Self.searchFixture(for: query, resultCount: 1).search(site: Self.hostSite)
        #expect(result.correction == nil)
        #expect(result.results.count == 1)
    }

    @Test("a stubbed search gives the provider, the hits, and no notes")
    func searchResultShape() async throws {
        let body = try KeyedProviderCase.searxng.recordedResponse()
        let reply = WebStubReply.respond(status: WebStub.okStatus, headers: WebVerbFixture.jsonHeaders, body: body)
        let fixture = try WebVerbFixture(routes: [WebVerbFixture.searxngSearchURL(): reply])
        let result = try await fixture.search()
        #expect(result.provider == "searxng")
        #expect(result.results == (try KeyedProviderCase.searxng.parse(body)))
        #expect(result.notes == nil)
        #expect(result.correction == nil)
    }

    @Test("a provider that the chain skips adds a note")
    func skippedProviderAddsANote() async throws {
        let fixture = try WebVerbFixture(
            routes: [WebVerbFixture.searxngSearchURL(): WebVerbFixture.searxngReply(resultCount: 1)],
            providers: [.braveAPI(.environment("WEB_VERB_UNSET_KEY")), WebVerbFixture.searxngProvider()])
        let result = try await fixture.search()
        #expect(result.notes == ["braveAPI: skipped, WEB_VERB_UNSET_KEY is not set."])
    }

    @Test("a failed search gives a correction and no results")
    func failedSearchIsCorrected() async throws {
        let blocked = WebVerbFixture.textReply(status: Self.tooManyRequestsStatus, contentType: "text/plain", body: "")
        let fixture = try WebVerbFixture(routes: [WebVerbFixture.searxngSearchURL(): blocked])
        let result = try await fixture.search()
        #expect(
            result.correction
                == [WebSearchChain.correctionLead, "searxng: blocked (HTTP 429).", WebSearchChain.correctionWaitStep]
                .joined(separator: " "))
        #expect(result.results.isEmpty)
        #expect(result.provider.isEmpty)
    }
}

/// The fetch tests and the tests of both verbs. They are in an extension,
/// thus each part of the suite stays short.
extension WebVerbArgumentTests {
    // MARK: Fetch

    @Test(
        "a URL that is not absolute http or https gives the url correction",
        arguments: ["ftp://x", "not a url", "/relative/page", "https://", "mailto:someone@site.example"])
    func badURLIsCorrected(url: String) async throws {
        let result = try await WebVerbFixture().fetch(url)
        #expect(result.correction == Self.urlCorrectionLead + url)
        #expect(result.content.isEmpty)
    }

    @Test("an upper-case scheme is an http URL")
    func upperCaseSchemeIsAccepted() async throws {
        let url = "HTTPS://site.example/page"
        let result = try await Self.pageFixture(url: url).fetch(url)
        #expect(result.correction == nil)
        #expect(result.content == Self.pageText)
    }

    @Test("each format value is accepted in any case", arguments: ["markdown", "text", "raw", "RAW"])
    func formatIsAccepted(format: String) async throws {
        let result = try await Self.pageFixture().fetch(format: format)
        #expect(result.correction == nil)
    }

    @Test("an upper-case format gives the same content as the lower-case name")
    func upperCaseFormatMatchesLowerCase() async throws {
        let fixture = try WebVerbFixture(routes: [
            WebVerbFixture.pageURL: WebVerbFixture.textReply(contentType: "text/html", body: Self.htmlPage)
        ])
        let format = WebPageFormat.raw
        let lowerCase = try await fixture.fetch(format: format.rawValue)
        let upperCase = try await fixture.fetch(format: format.rawValue.uppercased())
        #expect(upperCase.correction == nil)
        #expect(upperCase.content == lowerCase.content)
        #expect(upperCase.content == Self.htmlPage)
    }

    @Test("an unknown format gives the format correction")
    func badFormatIsCorrected() async throws {
        let result = try await WebVerbFixture().fetch(format: "pdf")
        #expect(result.correction == Self.formatCorrection)
    }

    @Test("a negative offset gives the offset correction")
    func negativeOffsetIsCorrected() async throws {
        let result = try await WebVerbFixture().fetch(offset: -1)
        #expect(result.correction == Self.offsetCorrection)
    }

    @Test("an offset of 0 is accepted")
    func zeroOffsetIsAccepted() async throws {
        let result = try await Self.pageFixture().fetch(offset: 0)
        #expect(result.correction == nil)
    }

    @Test(
        "a maxCharacters of less than 1 gives the maxCharacters correction",
        arguments: [minimumMaxCharacters - 1, -1])
    func badMaxCharactersIsCorrected(maxCharacters: Int) async throws {
        let result = try await WebVerbFixture().fetch(maxCharacters: maxCharacters)
        #expect(result.correction == Self.maxCharactersCorrection)
    }

    @Test(
        "each maxCharacters of 1 or more gives a window of that size",
        arguments: [minimumMaxCharacters, largeMaxCharacters])
    func boundMaxCharactersIsAccepted(maxCharacters: Int) async throws {
        let result = try await Self.pageFixture().fetch(maxCharacters: maxCharacters)
        #expect(result.correction == nil)
        #expect(result.content == String(Self.pageText.prefix(maxCharacters)))
    }

    /// A host can mount the verb on a session with no `runCode`. A model then
    /// reads the result, thus the content fits in the budget of the host. One
    /// emoji has two UTF-16 units, and `nextOffset` counts characters.
    @Test("the content of a direct call fits in the budget of the host, and nextOffset tells where the rest starts")
    func directCallFitsInTheBudget() async throws {
        let body = String(repeating: "\u{1F389}", count: 1_000)
        let tokens = 900
        let start = 5
        let fixture = try WebVerbFixture(routes: [
            WebVerbFixture.pageURL: WebVerbFixture.textReply(contentType: "text/plain; charset=utf-8", body: body)
        ])

        // No folder: the web tools have no root folder.
        let result = try await withModelTextBudget(.units(tokens), workingDirectory: nil) {
            try await fixture.fetch(offset: start)
        }

        let shown = try #require(shownPart(of: result.content), "the content was: \(result.content)")
        let nextOffset = try #require(result.nextOffset)
        #expect(!shown.isEmpty)
        #expect(nextOffset == start + shown.count)
        #expect(result.content.contains("with offset \(nextOffset) and page "))
        #expect(result.generatedContent.jsonString.utf16.count <= tokens)
    }

    /// The result of the full page has no `nextOffset`, and the result of a part
    /// has one. The mark of the cut names the page, thus the next call reads
    /// the page file and makes no request.
    @Test("the result of a cut page fits in the budget of the host together with its nextOffset")
    func aCutPageFitsWithItsNextOffset() async throws {
        let fixture = try WebVerbFixture(routes: [
            WebVerbFixture.pageURL: WebVerbFixture.textReply(
                contentType: "text/plain", body: String(repeating: "a", count: 1_000))
        ])
        let tokens = 900

        // No folder: the web tools have no root folder.
        let result = try await withModelTextBudget(.unitsWithoutEscapes(tokens), workingDirectory: nil) {
            try await fixture.fetch()
        }

        let nextOffset = try #require(result.nextOffset)
        let page = try #require(result.page)
        #expect(ModelTextBudget.countWithoutEscapes(result.generatedContent.jsonString) <= tokens)
        #expect(result.content.contains("Call fetch with offset \(nextOffset) and page \(page) to read on."))
    }

    @Test("a direct call with no budget and no maxCharacters gives the full page")
    func directCallWithNoBudgetIsWhole() async throws {
        let result = try await Self.pageFixture().fetch()
        #expect(result.content == Self.pageText)
        #expect(result.nextOffset == nil)
    }

    @Test("a stubbed HTML page gives the URL, the status, the type, the title, and the content")
    func fetchResultShape() async throws {
        let fixture = try WebVerbFixture(routes: [
            WebVerbFixture.pageURL: WebVerbFixture.textReply(
                contentType: "text/html; charset=utf-8", body: Self.htmlPage)
        ])
        let result = try await fixture.fetch()
        #expect(result.url == WebVerbFixture.pageURL)
        #expect(result.status == WebStub.okStatus)
        #expect(result.contentType == "text/html")
        #expect(result.title == "Page Title")
        #expect(result.content == "Hello.\n")
        #expect(result.totalCharacters == result.content.count)
        #expect(result.nextOffset == nil)
        #expect(result.notes == nil)
        #expect(result.correction == nil)
    }

    @Test("a non-2xx page is a normal result with its status and its content")
    func notFoundPageIsAResult() async throws {
        let fixture = try WebVerbFixture(routes: [
            WebVerbFixture.pageURL: WebVerbFixture.textReply(
                status: WebStub.notFoundStatus, contentType: "text/plain", body: Self.pageText)
        ])
        let result = try await fixture.fetch()
        #expect(result.status == WebStub.notFoundStatus)
        #expect(result.content == Self.pageText)
        #expect(result.correction == nil)
    }

    @Test("a failed fetch gives a correction and no content")
    func failedFetchIsCorrected() async throws {
        let fixture = try WebVerbFixture(routes: [WebVerbFixture.pageURL: .fail(.cannotConnectToHost)])
        let result = try await fixture.fetch()
        let correction = try #require(result.correction)
        #expect(correction.hasPrefix("The request to \(WebVerbFixture.pageURL) failed: "))
        #expect(result.content.isEmpty)
        #expect(result.url == WebVerbFixture.pageURL)
    }

    @Test("a body larger than the byte limit gives the truncation note")
    func truncatedBodyAddsANote() async throws {
        let body = String(repeating: "x", count: Self.smallByteLimit * 2)
        let fixture = try WebVerbFixture(
            routes: [WebVerbFixture.pageURL: WebVerbFixture.textReply(contentType: "text/plain", body: body)],
            policy: WebFetchPolicy(maxBytes: Self.smallByteLimit))
        let result = try await fixture.fetch()
        #expect(result.notes == ["The download stopped at 64 bytes. The page is not complete."])
        #expect(result.content.count == Self.smallByteLimit)
        #expect(result.correction == nil)
    }

    // MARK: Page handles

    @Test("two fetches of one URL make two requests")
    func eachFetchMakesARequest() async throws {
        let fixture = try Self.pageFixture()
        _ = try await fixture.fetch()
        _ = try await fixture.fetch()
        #expect(fixture.stub.requestedURLs == [WebVerbFixture.pageURL, WebVerbFixture.pageURL])
    }

    @Test("a fetch with the page and the nextOffset of a result reads the next window with no request")
    func pageAndNextOffsetReadTheNextWindow() async throws {
        let fixture = try Self.pageFixture()
        let first = try await fixture.fetch(maxCharacters: Self.windowSize)
        let page = try #require(first.page)
        let offset = try #require(first.nextOffset)

        let second = try await fixture.fetch(offset: offset, page: page)

        #expect(second.content == String(Self.pageText.dropFirst(Self.windowSize)))
        #expect(fixture.stub.requestedURLs == [WebVerbFixture.pageURL])
    }

    @Test("a fetch with a page that no fetch of the session gave gives the unknown page correction")
    func unknownPageIsCorrected() async throws {
        let result = try await Self.pageFixture().fetch(page: "no-such-page")
        #expect(result.correction == WebFetchFailure.unknownPage(page: "no-such-page").correctiveMessage)
        #expect(result.page == nil)
    }

    // MARK: The verbs

    @Test("neither verb conforms to BackgroundTool")
    func neitherVerbIsABackgroundTool() throws {
        let context = try WebVerbFixture().context
        #expect(!((Search(context: context) as Any) is any BackgroundTool))
        #expect(!((Fetch(context: context) as Any) is any BackgroundTool))
    }

    @Test("each engine has its name, and its description names search then read and Promise.all")
    func verbNamesAndDescriptions() throws {
        let context = try WebVerbFixture().context
        let search = Search(context: context)
        let fetch = Fetch(context: context)
        #expect(search.name == "search")
        #expect(fetch.name == "fetch")
        for description in [search.description, fetch.description] {
            #expect(description.contains("tools.web.search"))
            #expect(description.contains("tools.web.read"))
            #expect(description.contains("Promise.all"))
        }
    }
}

/// The tests of the bounds in the generation schemas of the two web verbs.
///
/// A guided generator reads each bound from the schema, thus it cannot write
/// a value that the verb always refuses. The renderer writes each numeric
/// guide of the schema as a `(range …)` or a `(minimum …)` clause, thus the
/// rendered documentation shows the bounds that a guided generator reads.
extension WebVerbArgumentTests {
    // MARK: Bounds in the generation schema

    /// The smallest `offset` of a fetch.
    private static let minimumOffset = 0

    /// The smallest `count` of a search.
    private static let minimumCount = 1

    /// Renders the surface documentation of a web verb from its generation
    /// schema.
    ///
    /// - Parameter tool: The verb to render.
    /// - Returns: The rendered documentation of the verb.
    private static func renderedDoc(of tool: some Tool) throws -> String {
        try ToolAPIRenderer.render(tool).doc
    }

    @Test("the search schema bounds count to the minimum the verb accepts")
    func searchSchemaBoundsCount() throws {
        let doc = try Self.renderedDoc(of: Search(context: try WebVerbFixture().context))
        #expect(doc.contains("(minimum \(Self.minimumCount))"), "doc was: \(doc)")
    }

    @Test("the fetch schema bounds offset to the minimum the verb accepts")
    func fetchSchemaBoundsOffset() throws {
        let doc = try Self.renderedDoc(of: Fetch(context: try WebVerbFixture().context))
        #expect(doc.contains("(minimum \(Self.minimumOffset))"), "doc was: \(doc)")
    }

    @Test("the fetch schema bounds maxCharacters to the minimum the verb accepts")
    func fetchSchemaBoundsMaxCharacters() throws {
        let doc = try Self.renderedDoc(of: Fetch(context: try WebVerbFixture().context))
        #expect(doc.contains("(minimum \(Self.minimumMaxCharacters))"), "doc was: \(doc)")
    }

    /// The one time limit of a fetch is the tool-level timeout of the
    /// `runCode` call, thus the schema gives the model no time limit to set.
    @Test("the fetch schema has the url, format, offset, maxCharacters, and page fields, and no timeout field")
    func fetchSchemaHasNoTimeout() throws {
        let data = try JSONEncoder().encode(FetchArguments.generationSchema)
        let schema = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let properties = try #require(schema["properties"] as? [String: Any])
        #expect(properties.keys.sorted() == ["format", "maxCharacters", "offset", "page", "url"])
    }
}
