import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The live test of the search-then-fetch snippet (docs/GUIDE.md, the `web`
/// capability), through a real `MultiTool` and with no model.
///
/// The registry comes from `MultiTool.Builder(mode: .open).withWeb(configuration:
/// .keyless)`, the public mount of a host, with the default `.ephemeral`
/// session. The snippet goes through `MultiTool.call(arguments:)`: the JSC
/// interpreter, the `tools.web` bindings, and `ToolInvoker`. The search goes
/// to the real keyless providers, and each fetch goes to a real page. A test
/// does not retry.
///
/// **A blocked provider (``BlockedProviderRule``, web.md).** The chain of
/// `.keyless` tries `duckDuckGoHTML`, then `braveHTML`, and goes to the next
/// provider after a block. When each provider blocks the search, the search
/// gives a correction and no hit. The goal snippet of web.md then returns
/// `[]`, and the correction does not reach the output. Thus the snippet of
/// this test has one added line: a search with a correction returns the
/// search itself. The output is then the block report,
/// and the rule checks it. The test does not decode that output as pages.
///
/// **The pages (``FetchedPagesRule``, card `^4dfyx4q`).** The snippet also
/// returns the `correction` of each fetch, thus the test sees a failed fetch.
/// A fetch downloads the page to a file and gives its `path`, thus the snippet
/// also returns the `path` of each page, and the test checks that a file is
/// there. Each page must have a valid URL and a title, and its fetch must not
/// fail. At least one page must have content. The snippet fetches each hit, not
/// the first 3, because the first hits can all be pages that JavaScript draws. A page that JavaScript draws gives
/// empty content, and it passes with those checks.
@Suite(
    "Live: the search-then-fetch snippet of web.md runs through runCode",
    .serialized
)
struct WebRunCodeLiveTests {
    /// The snippet of web.md § "Goal", with four changes: one added line
    /// after the search, `if (hits.correction) return hits;`, the
    /// `correction` and the `path` of each fetch in the returned pages, a fetch of each hit,
    /// not of the first 3, and a `head` of 80 characters, not 400, which
    /// keeps the pages of each hit under the cap of a return value. On
    /// 2026-11-11 the first 3 hits of the query were DocC pages, which
    /// JavaScript draws, thus no page had content and the test failed though
    /// each fetch was right.
    private static let goalSnippet = """
        const hits = await tools.web.search({ query: "swift structured concurrency" });
        if (hits.correction) return hits;
        const pages = await Promise.all(
          hits.items.map(r => tools.web.read({ url: r.url })));
        return pages.map(p => ({
          url: p.url, title: p.title, head: p.content.slice(0, 80), path: p.path,
          correction: p.correction }));
        """

    /// A live search decodes as ``SnippetSearch`` only when a provider blocks
    /// it. This test holds that form to the page of the product with no
    /// network, thus a change of the page fails each run, and not only a
    /// blocked one.
    @Test("the page of a search with a correction decodes as the search of the snippet")
    func aCorrectedPageDecodesAsTheSearch() throws {
        let correction = "No search provider gave results."
        let page = WebSearchPage(provider: "", items: [], correction: correction).generatedContent.jsonString

        guard case .search(let search) = try RunOutput.decoded(GoalSnippetOutput.self, from: page) else {
            Issue.record("the page decoded as pages: \(page)")
            return
        }
        #expect(search.result.correction == correction)
    }

    @Test("the goal snippet returns pages with a URL and a title, one with content, or a recognized block")
    func goalSnippetReturnsPages() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .withWeb(configuration: .keyless)
            .buildRegistry()

        let output = try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: Self.goalSnippet))

        switch try RunOutput.decoded(GoalSnippetOutput.self, from: output) {
        case .pages(let heads):
            FetchedPagesRule.expectPages(heads, output: output)
        case .search(let search):
            BlockedProviderRule.expectResultsOrBlock(
                search.result, providers: WebConfiguration.keyless.providers
            ) {
                Issue.record("the snippet returned the search, and the search has hits: \(output)")
            }
        }
    }
}

/// The output of the snippet of ``WebRunCodeLiveTests``: the pages, or the
/// search when the search has a correction.
private enum GoalSnippetOutput: Decodable {
    /// The pages of a search that gave hits.
    case pages([WebPageHead])

    /// The search, which the snippet returns when it has a correction.
    case search(SnippetSearch)

    /// Decodes an array as the pages, and an object as the search.
    ///
    /// - Parameter decoder: The decoder of the output.
    /// - Throws: When the output is neither form.
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let pages = try? container.decode([WebPageHead].self) {
            self = .pages(pages)
        } else {
            self = .search(try container.decode(SnippetSearch.self))
        }
    }
}

/// The page of `tools.web.search` as the snippet returns it, with the
/// fields of `WebSearchPage`.
private struct SnippetSearch: Decodable {
    /// The provider that gave the hits. Empty on a correction.
    let provider: String

    /// The hits of the page.
    let items: [SnippetHit]

    /// The notes, or `nil` when there are none.
    let notes: [String]?

    /// The correction, or `nil` when the hits stand.
    let correction: String?

    /// The same facts as the `SearchResult` that ``BlockedProviderRule``
    /// reads.
    var result: SearchResult {
        SearchResult(provider: provider, results: items.map(\.hit), notes: notes, correction: correction)
    }
}

/// One hit of ``SnippetSearch``, with the fields of `WebHit`.
private struct SnippetHit: Decodable {
    /// The position of the hit in the results, from 1.
    let rank: Int

    /// The title of the page.
    let title: String

    /// The URL of the page.
    let url: String

    /// A short text from the page.
    let snippet: String

    /// The same facts as a `WebHit`.
    var hit: WebHit {
        WebHit(rank: rank, title: title, url: url, snippet: snippet)
    }
}
