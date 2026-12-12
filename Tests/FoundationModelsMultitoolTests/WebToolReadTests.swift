// `WebToolReadTests` — the `read web` operation of the `web` operation tool:
// the verb aliases `fetch` and `open`, the `limit` in characters, and the
// opaque cursor that names the page file and the next part of it. Also the cut
// of a page that does not fit the budget of the host.
//
// A `WebStub` answers each request, thus no test uses the network.

import Foundation
import FoundationModels
import FoundationModelsExtras
@testable import FoundationModelsMultitool
import Testing

/// Behavioral tests for `read web` of ``WebTool``.
@Suite("WebToolRead")
struct WebToolReadTests {
    /// The text of the plain page of the tests.
    private static let pageText = "The page text."

    /// The number of characters of the first part of the page.
    private static let partLength = 4

    /// The correction of a cursor that is not a cursor of the page.
    private static let invalidCursorCorrection =
        "\(PageError.invalidCursor.code): \(PageError.invalidCursor.message)"

    /// A fixture whose page URL gives a page of plain text.
    ///
    /// - Parameter body: The text of the page.
    /// - Returns: The fixture.
    /// - Throws: When the fixture does not make.
    private static func fixture(body: String = pageText) throws -> WebVerbFixture {
        try WebVerbFixture(routes: [
            WebVerbFixture.pageURL: WebVerbFixture.textReply(contentType: "text/plain; charset=utf-8", body: body)
        ])
    }

    /// The fields of a read of the page URL of the fixture.
    ///
    /// - Parameters:
    ///   - limit: The most characters, or `nil`.
    ///   - cursor: The cursor, or `nil`.
    /// - Returns: The fields.
    private static func fields(limit: Int? = nil, cursor: String? = nil)
        -> [(String, any ConvertibleToGeneratedContent)]
    {
        var fields: [(String, any ConvertibleToGeneratedContent)] = [("url", WebVerbFixture.pageURL)]
        if let limit {
            fields.append(("limit", limit))
        }
        if let cursor {
            fields.append(("cursor", cursor))
        }
        return fields
    }

    @Test("a read with no limit gives the whole page and no next cursor")
    func readWithNoLimitGivesTheWholePage() async throws {
        let page = try await Self.fixture().readWeb()
        #expect(page.content == Self.pageText)
        #expect(page.nextCursor == nil)
    }

    @Test("each verb alias of read reads the page", arguments: ["fetch web", "open web"])
    func verbAliasReadsThePage(op: String) async throws {
        let page = try await Self.fixture().readWeb(op: op)
        #expect(page.content == Self.pageText)
    }

    @Test("a limit gives that many characters")
    func limitGivesThatManyCharacters() async throws {
        let page = try await Self.fixture().readWeb(Self.fields(limit: Self.partLength))
        #expect(page.content == String(Self.pageText.prefix(Self.partLength)))
    }

    @Test("the next cursor of a part gives the rest of the page")
    func cursorGivesTheRest() async throws {
        let fixture = try Self.fixture()
        let first = try await fixture.readWeb(Self.fields(limit: Self.partLength))
        let cursor = try #require(first.nextCursor)

        let rest = try await fixture.readWeb(Self.fields(cursor: cursor))

        #expect(rest.content == String(Self.pageText.dropFirst(Self.partLength)))
    }

    @Test("a cursor of another page gives the INVALID_CURSOR correction")
    func cursorOfAnotherPageIsCorrected() async throws {
        let list = ReadWeb(url: "https://other.example/page").pageList
        let cursor = PageCursor(id: WebVerbFixture.pageURL, orderValue: .integer(1), list: list.key).text
        let page = try await Self.fixture().readWeb(Self.fields(cursor: cursor))
        #expect(page.correction == Self.invalidCursorCorrection)
    }

    @Test("a cursor of a read in another format gives the INVALID_CURSOR correction")
    func cursorOfAnotherFormatIsCorrected() async throws {
        let fixture = try Self.fixture()
        let first = try await fixture.readWeb(Self.fields(limit: Self.partLength))
        let cursor = try #require(first.nextCursor)

        let raw = try await fixture.readWeb(Self.fields(cursor: cursor) + [("format", "raw")])

        #expect(raw.correction == Self.invalidCursorCorrection)
    }

    @Test("a cursor that is not a cursor gives the INVALID_CURSOR correction")
    func badCursorIsCorrected() async throws {
        let page = try await Self.fixture().readWeb(Self.fields(cursor: "not a cursor"))
        #expect(page.correction == Self.invalidCursorCorrection)
    }

    @Test("a cursor with a negative place gives the INVALID_CURSOR correction")
    func negativeCursorIsCorrected() async throws {
        let list = ReadWeb(url: WebVerbFixture.pageURL).pageList
        let cursor = PageCursor(id: WebVerbFixture.pageURL, orderValue: .integer(-1), list: list.key).text
        let page = try await Self.fixture().readWeb(Self.fields(cursor: cursor))
        #expect(page.correction == Self.invalidCursorCorrection)
    }

    @Test("a limit of less than 1 gives the limit correction", arguments: [0, -1])
    func badLimitIsCorrected(limit: Int) async throws {
        let page = try await Self.fixture().readWeb(Self.fields(limit: limit))
        #expect(page.correction == "The `limit` parameter must be a character count of 1 or more.")
    }

    @Test("a bad url gives the url correction of the fetch verb")
    func badURLIsCorrected() async throws {
        let page = try await WebVerbFixture().readWeb([("url", "not a url")])
        #expect(page.correction == "The `url` parameter must be an absolute http or https URL: not a url")
    }

    /// A model reads the result of a direct call, thus the content fits in
    /// the budget of the host, and the mark of the cut names the cursor.
    @Test("a page that does not fit the budget names the cursor of the rest, and the cursor reads on")
    func cutPageNamesTheCursor() async throws {
        let fixture = try Self.fixture(body: String(repeating: "a", count: 1_000))
        let tokens = 900

        // No folder: the web tools have no root folder.
        let cut = try await withModelTextBudget(.unitsWithoutEscapes(tokens), workingDirectory: nil) {
            try await fixture.readWeb()
        }
        let cursor = try #require(cut.nextCursor)
        let rest = try await fixture.readWeb(Self.fields(cursor: cursor))

        #expect(cut.content.contains("cursor \(cursor)"))
        #expect(!rest.content.isEmpty)
    }

    /// The cursor holds the page handle, thus the next part comes from the
    /// page file of the first read.
    @Test("the next cursor reads the rest of the page with no second request")
    func cursorMakesNoRequest() async throws {
        let fixture = try Self.fixture()
        let first = try await fixture.readWeb(Self.fields(limit: Self.partLength))
        let cursor = try #require(first.nextCursor)

        _ = try await fixture.readWeb(Self.fields(cursor: cursor))

        #expect(fixture.stub.requestedURLs == [WebVerbFixture.pageURL])
    }

    @Test("a cursor whose page this session does not hold gives the unknown page correction")
    func cursorOfAnUnknownPageIsCorrected() async throws {
        let list = ReadWeb(url: WebVerbFixture.pageURL).pageList
        let cursor = PageCursor(id: "no-such-page", orderValue: .integer(1), list: list.key).text
        let page = try await Self.fixture().readWeb(Self.fields(cursor: cursor))
        #expect(page.correction == WebFetchFailure.unknownPage(page: "no-such-page").correctiveMessage)
    }
}
