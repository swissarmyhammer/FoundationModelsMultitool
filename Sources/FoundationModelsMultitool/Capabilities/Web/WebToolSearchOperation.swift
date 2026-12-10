// The `search web` operation of the `web` tool: the `search` verb of the web
// capability, with the standard pages of Extras `ListPaging`.
//
// The search providers have no offset. Thus each call sends the count of the
// hits up to the end of its page — the rank in the cursor, then `limit` more —
// and cuts the page after the rank of the cursor. A provider that gives the
// full count can have more hits, so the page then has a next cursor. The cost
// of this rule: the page after a full last page is empty (the coordinator,
// 2026-12-08).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// One page of the hits of `search web`, or the correction that says why
/// there are none.
///
/// The page has the standard fields `items` and `nextCursor`, beside the
/// provider and the notes of the `search` verb.
@Generable(description: "one page of the ranked hits of a web search, or the correction that says why there are none.")
struct WebSearchPage {
    /// The provider that gave the hits, for example `braveHTML`. Empty on a
    /// correction.
    var provider: String

    /// The hits of the page, with the smallest rank first. Empty on a
    /// correction.
    var items: [WebHit]

    /// The cursor of the next page, or `nil` when no hit can follow.
    var nextCursor: String?

    /// The notes of the search, or `nil` when there are none.
    var notes: [String]?

    /// Why the search gave no hits, or `nil` when the hits stand.
    var correction: String?
}

/// Searches the web (`search web`).
@Generable
@Operation(
    verb: "search", noun: "web",
    description: """
        Find pages on the web. Gives a page of ranked hits: rank, title, url and snippet, then the cursor of the next \
        page. Use it when the answer is not in the files or in what you know, or to find the url of a page, then read \
        the best hits with read web. It never reads a page. A page whose provider gave each hit that the call asked \
        for has a next cursor, because more hits can follow; thus the last page can be empty.
        """,
    isReadOnly: true, facts: [.read, .network, .send], exposure: .tool)
struct SearchWeb {
    /// The text to search for.
    @Guide(description: "The text to search for.")
    var query: String

    /// The most hits of the page.
    @Guide(description: ListPaging.limitText)
    var limit: Int?

    /// The cursor of the page.
    @Guide(description: ListPaging.cursorText)
    var cursor: String?

    /// The age limit name.
    @Guide(description: SearchArguments.freshnessGuide)
    var freshness: String?

    /// The one host name of the hits.
    @Guide(description: SearchArguments.siteGuide)
    var site: String?
}

extension SearchWeb {
    /// The order of the hits of a search: their rank, the smallest first.
    private static let rankOrder = PageOrder<WebHit>(value: place(of:))

    /// The sentence that tells how to read a whole hit that a page cuts.
    private static let readingHit = "Read the page of the hit with read web and its url."

    /// The place of a hit in the order of a search: its rank.
    ///
    /// - Parameter hit: The hit.
    /// - Returns: The order value.
    private static func place(of hit: WebHit) -> PageOrderValue {
        .integer(Int64(hit.rank))
    }

    /// Searches, and gives the page of the hits after the cursor.
    ///
    /// - Parameter context: The web context of the tool.
    /// - Returns: The JSON text of the page, which fits in the budget of a
    ///   direct call, or of the correction.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func execute(in context: WebContext) async throws -> String {
        let list = pageList
        let request: PageRequest
        let count: Int
        do throws(PageError) {
            request = try PageRequest(size: limit, cursor: cursor)
            count = try Self.count(from: try Self.rank(after: request.after, in: list), size: request.size)
        } catch {
            return Self.correction(of: error)
        }
        let arguments = SearchArguments(query: query, count: count, freshness: freshness, site: site)
        let result = try await Search(context: context).call(arguments: arguments)
        if let correction = result.correction {
            return Self.corrected(correction)
        }
        let page: Page<WebHit>
        do throws(PageError) {
            page = try ListPaging.page(
                of: result.results, id: \.url, order: Self.rankOrder, request: request, list: list)
        } catch {
            return Self.correction(of: error)
        }
        let hasMore = result.results.count >= count
        return try await page.fitted(in: ToolContext.current?.modelTextBudget) { shown in
            Self.text(
                of: WebSearchPage(
                    provider: result.provider, items: shown,
                    nextCursor: Self.nextCursor(after: shown, of: page, in: list, hasMore: hasMore),
                    notes: result.notes))
        } readingItem: { _ in
            Self.readingHit
        }
        .text
    }

    /// The identity of the list of the hits: the query, the age limit and the
    /// host of the call, as the `search` verb reads them. A cursor of another
    /// search is thus refused before a request goes to a provider.
    var pageList: PageList {
        PageList(
            "searchWeb",
            parts: [
                query.trimmingCharacters(in: .whitespacesAndNewlines), "freshness=\(freshness?.lowercased() ?? "")",
                "site=\(site?.lowercased() ?? "")",
            ])
    }

    /// The rank of the hit of a cursor.
    ///
    /// The check of the list is also in `ListPaging.page`. It is here too
    /// because the rank sets the count of the request, which goes out before
    /// the page is cut.
    ///
    /// - Parameters:
    ///   - cursor: The cursor of the page before, or `nil` for the first page.
    ///   - list: The list of the call.
    /// - Returns: The rank, or 0 for the first page.
    /// - Throws: ``PageError/invalidCursor`` for a cursor of another list, and
    ///   for a cursor whose place is not a rank of 1 or more.
    private static func rank(after cursor: PageCursor?, in list: PageList) throws(PageError) -> Int {
        guard let cursor else {
            return 0
        }
        guard cursor.list == list.key, case .integer(let rank) = cursor.orderValue, rank >= 1,
            let start = Int(exactly: rank)
        else {
            throw .invalidCursor
        }
        return start
    }

    /// The count of the hits that a page asks the provider for: each hit up
    /// to the end of the page.
    ///
    /// - Parameters:
    ///   - start: The rank of the hit of the cursor, or 0.
    ///   - size: The size of the page.
    /// - Returns: The count.
    /// - Throws: ``PageError/invalidCursor`` when the sum is over the largest
    ///   integer.
    private static func count(from start: Int, size: Int) throws(PageError) -> Int {
        let (count, overflow) = start.addingReportingOverflow(size)
        guard !overflow else {
            throw .invalidCursor
        }
        return count
    }

    /// The cursor after the hits that a page shows.
    ///
    /// A page that shows fewer hits than it has gives the cursor of
    /// `ListPaging`. A page that shows each hit gives a cursor after its last
    /// hit when the provider gave the full count of the call, because more
    /// hits can then follow (the full-page rule).
    ///
    /// - Parameters:
    ///   - shown: The hits that the page shows, from its start.
    ///   - page: The whole page.
    ///   - list: The list of the call.
    ///   - hasMore: True when the provider gave the full count of the call.
    /// - Returns: The cursor, or `nil` when no hit can follow.
    private static func nextCursor(
        after shown: [WebHit], of page: Page<WebHit>, in list: PageList, hasMore: Bool
    ) -> String? {
        if let cursor = page.cursor(afterShowing: shown.count) {
            return cursor
        }
        guard hasMore, shown.count == page.items.count, let last = shown.last else {
            return nil
        }
        return PageCursor(id: last.url, orderValue: place(of: last), list: list.key).text
    }

    /// The page of a refused page request.
    ///
    /// - Parameter error: The error of the page request.
    /// - Returns: The JSON text of the correction: the code and the message
    ///   of the error.
    private static func correction(of error: PageError) -> String {
        corrected(error.correctionText)
    }

    /// The page that holds only a correction: no provider, no hit, no note.
    ///
    /// - Parameter message: The correction that the model reads and acts on.
    /// - Returns: The JSON text of the page.
    private static func corrected(_ message: String) -> String {
        text(of: WebSearchPage(provider: "", items: [], correction: message))
    }

    /// The JSON text of a page.
    ///
    /// - Parameter page: The page.
    /// - Returns: The text.
    private static func text(of page: WebSearchPage) -> String {
        page.generatedContent.jsonString
    }
}
