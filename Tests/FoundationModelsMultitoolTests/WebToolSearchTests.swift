// `WebToolSearchTests` — the `search web` operation of the `web` operation
// tool: the standard `limit` and `cursor` of Extras `ListPaging` over the hits
// of the search chain, the full-page rule of the next cursor, and the cut of
// a page that does not fit the budget of the host.
//
// A `WebStub` answers each request as a SearXNG instance, thus no test uses
// the network.

import Foundation
import FoundationModels
import FoundationModelsExtras
@testable import FoundationModelsMultitool
import Testing

/// Behavioral tests for `search web` of ``WebTool``.
@Suite("WebToolSearch")
struct WebToolSearchTests {
    /// A number of hits that is more than one page of the default size.
    private static let overOnePage = ListPaging.defaultSize + 2

    /// The page size of the tests that read more than one page.
    private static let smallLimit = 3

    /// A fixture whose SearXNG instance gives a number of results for the
    /// query of the fixture.
    ///
    /// - Parameter count: The number of results of the instance.
    /// - Returns: The fixture.
    /// - Throws: When the fixture does not make.
    private static func fixture(resultCount count: Int) throws -> WebVerbFixture {
        try WebVerbFixture(routes: [
            WebVerbFixture.searxngSearchURL(): WebVerbFixture.searxngReply(resultCount: count)
        ])
    }

    /// The fields of a call with the query of the fixture, a limit and a
    /// cursor.
    ///
    /// - Parameters:
    ///   - limit: The page size, or `nil`.
    ///   - cursor: The cursor, or `nil`.
    /// - Returns: The fields.
    private static func fields(limit: Int? = nil, cursor: String? = nil)
        -> [(String, any ConvertibleToGeneratedContent)]
    {
        var fields: [(String, any ConvertibleToGeneratedContent)] = [("query", WebVerbFixture.query)]
        if let limit {
            fields.append(("limit", limit))
        }
        if let cursor {
            fields.append(("cursor", cursor))
        }
        return fields
    }

    @Test("the tool has the two operations search web and read web, in this order")
    func operationsAreSearchAndRead() throws {
        let tool = try WebVerbFixture().webTool()
        #expect(tool.operationDescriptors.map(\.opString) == ["search web", "read web"])
    }

    @Test("a search with no limit gives a page of the default size")
    func searchWithNoLimitGivesTheDefaultSize() async throws {
        let page = try await Self.fixture(resultCount: Self.overOnePage).searchWeb()
        #expect(page.items.map(\.rank) == Array(1...ListPaging.defaultSize))
    }

    @Test("a limit over the default size gives that many hits")
    func limitOverTheDefaultSizeIsAccepted() async throws {
        let page = try await Self.fixture(resultCount: Self.overOnePage).searchWeb(
            Self.fields(limit: Self.overOnePage))
        #expect(page.items.count == Self.overOnePage)
    }

    @Test("the next cursor of a full page gives the hits after its last hit")
    func cursorGivesTheNextHits() async throws {
        let fixture = try Self.fixture(resultCount: Self.overOnePage)
        let first = try await fixture.searchWeb(Self.fields(limit: Self.smallLimit))
        let cursor = try #require(first.nextCursor)

        let second = try await fixture.searchWeb(Self.fields(limit: Self.smallLimit, cursor: cursor))

        #expect(second.items.map(\.rank) == Array((Self.smallLimit + 1)...(2 * Self.smallLimit)))
    }

    @Test("a page with fewer hits than the count that was sent has no next cursor")
    func shortPageHasNoNextCursor() async throws {
        let page = try await Self.fixture(resultCount: Self.smallLimit - 1).searchWeb(
            Self.fields(limit: Self.smallLimit))
        #expect(page.nextCursor == nil)
    }

    /// The cost of the full-page rule: the provider gave the full count, so
    /// more hits may follow, and the next page can be empty.
    @Test("a full last page has a next cursor, and the page after it is empty with no next cursor")
    func fullLastPageGivesAnEmptyPage() async throws {
        let fixture = try Self.fixture(resultCount: Self.smallLimit)
        let first = try await fixture.searchWeb(Self.fields(limit: Self.smallLimit))
        let cursor = try #require(first.nextCursor)

        let second = try await fixture.searchWeb(Self.fields(limit: Self.smallLimit, cursor: cursor))

        #expect(second.items.isEmpty)
        #expect(second.nextCursor == nil)
        #expect(second.correction == nil)
    }

    @Test("a cursor that is not a cursor gives the INVALID_CURSOR correction")
    func badCursorIsCorrected() async throws {
        let page = try await WebVerbFixture().searchWeb(Self.fields(cursor: "not a cursor"))
        #expect(page.correction == "\(PageError.invalidCursor.code): \(PageError.invalidCursor.message)")
    }

    @Test("a cursor of a search of another query gives the INVALID_CURSOR correction")
    func cursorOfAnotherQueryIsCorrected() async throws {
        let fixture = try Self.fixture(resultCount: Self.overOnePage)
        let first = try await fixture.searchWeb(Self.fields(limit: Self.smallLimit))
        let cursor = try #require(first.nextCursor)

        let other = try await fixture.searchWeb([("query", "other"), ("cursor", cursor)])

        #expect(other.correction == "\(PageError.invalidCursor.code): \(PageError.invalidCursor.message)")
    }

    @Test("a cursor whose place is not a rank gives the INVALID_CURSOR correction")
    func cursorWithNoRankIsCorrected() async throws {
        let list = SearchWeb(query: WebVerbFixture.query).pageList
        let cursor = PageCursor(id: WebVerbFixture.pageURL, orderValue: .text("a"), list: list.key).text
        let page = try await WebVerbFixture().searchWeb(Self.fields(cursor: cursor))
        #expect(page.correction == "\(PageError.invalidCursor.code): \(PageError.invalidCursor.message)")
    }

    @Test("a limit of less than 1 gives the INVALID_PAGE_SIZE correction", arguments: [0, -1])
    func badLimitIsCorrected(limit: Int) async throws {
        let page = try await WebVerbFixture().searchWeb(Self.fields(limit: limit))
        #expect(page.correction == "\(PageError.pageSizeBelowOne.code): \(PageError.pageSizeBelowOne.message)")
    }

    @Test("a bad query gives the correction of the search verb")
    func badQueryIsCorrected() async throws {
        let page = try await WebVerbFixture().searchWeb([("query", " ")])
        #expect(page.correction?.contains("`query`") == true)
        #expect(page.items.isEmpty)
    }

    @Test("a page that does not fit the budget gives fewer hits, and its cursor gives the next hit")
    func cutPageCursorGivesTheNextHit() async throws {
        let fixture = try Self.fixture(resultCount: ListPaging.defaultSize)
        let whole = try await fixture.callWeb("search web", Self.fields())
        let tokens = whole.utf16.count / 2

        // No folder: the web tools have no root folder.
        let cut = try await withModelTextBudget(.units(tokens), workingDirectory: nil) { try await fixture.searchWeb() }
        let cursor = try #require(cut.nextCursor)
        let next = try await fixture.searchWeb(Self.fields(cursor: cursor))

        #expect(cut.items.count < ListPaging.defaultSize)
        #expect(next.items.first?.rank == cut.items.count + 1)
    }
}
