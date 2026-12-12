// `WebToolReadTests` — the `read web` operation of the `web` operation tool:
// the verb aliases `fetch` and `open`, the `limit` in characters, and the path
// of the file that holds the page. It has no cursor. Also the cut of a page
// that does not fit the budget of the host.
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

    /// The number of characters of the start of the page.
    private static let startLength = 4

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
    /// - Parameter limit: The most characters, or `nil`.
    /// - Returns: The fields.
    private static func fields(limit: Int? = nil) -> [(String, any ConvertibleToGeneratedContent)] {
        var fields: [(String, any ConvertibleToGeneratedContent)] = [("url", WebVerbFixture.pageURL)]
        if let limit {
            fields.append(("limit", limit))
        }
        return fields
    }

    @Test("a read with no limit gives the whole page, its path, and no note")
    func readWithNoLimitGivesTheWholePage() async throws {
        let fixture = try Self.fixture()
        let page = try await fixture.readWeb()
        #expect(page.content == Self.pageText)
        #expect(page.notes == nil)
        #expect(try String(contentsOfFile: page.path, encoding: .utf8) == Self.pageText)
        withExtendedLifetime(fixture) {}
    }

    @Test("each verb alias of read reads the page", arguments: ["fetch web", "open web"])
    func verbAliasReadsThePage(op: String) async throws {
        let page = try await Self.fixture().readWeb(op: op)
        #expect(page.content == Self.pageText)
    }

    @Test("a limit gives that many characters, and the file holds the whole page")
    func limitGivesThatManyCharacters() async throws {
        let fixture = try Self.fixture()
        let page = try await fixture.readWeb(Self.fields(limit: Self.startLength))
        #expect(page.content == String(Self.pageText.prefix(Self.startLength)))
        #expect(try String(contentsOfFile: page.path, encoding: .utf8) == Self.pageText)
        withExtendedLifetime(fixture) {}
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
    /// the budget of the host, and the mark of the cut names the file.
    @Test("a page that does not fit the budget names the file of the rest")
    func cutPageNamesTheFile() async throws {
        let fixture = try Self.fixture(body: String(repeating: "a", count: 1_000))
        let tokens = 900

        // No folder: the web tools have no root folder.
        let cut = try await withModelTextBudget(.unitsWithoutEscapes(tokens), workingDirectory: nil) {
            try await fixture.readWeb()
        }

        #expect(cut.content.contains("read file \(cut.path) from line 1."))
        #expect(try String(contentsOfFile: cut.path, encoding: .utf8).count == 1_000)
    }

    @Test("two reads of one URL make two requests")
    func eachReadMakesARequest() async throws {
        let fixture = try Self.fixture()
        _ = try await fixture.readWeb()
        _ = try await fixture.readWeb()
        #expect(fixture.stub.requestedURLs == [WebVerbFixture.pageURL, WebVerbFixture.pageURL])
    }
}
