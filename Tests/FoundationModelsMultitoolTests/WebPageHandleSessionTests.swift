// `WebPageHandleSessionTests` — a page handle is valid only in the session
// that made it, while that session lives (the answer of the coordinator to
// question 2 of the design).
//
// The rule is kept in memory: the reader of a session knows only its own
// handles. The page files stay on the disk ("Keep everything", the decision
// of the user, 2026-12-07). Thus a handle of another session, or of a session
// that ended, gives the unknown page correction, and its file is not read.
//
// A `WebStub` answers each request, thus no test uses the network.

import Foundation
@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport
import Testing

/// Tests for the session of a page handle.
@Suite("WebPageHandleSession")
struct WebPageHandleSessionTests {
    /// The URL of the page of the tests.
    private static let pageURL = "https://site.example/page"

    /// The text of the page.
    private static let pageText = "The page text."

    /// The size of the first window, which leaves a next window.
    private static let windowSize = 4

    /// A stub whose page URL gives a page of plain text.
    private static func pageStub() -> WebStub {
        WebStub(routes: [
            pageURL: .respond(
                status: WebStub.okStatus, headers: ["Content-Type": "text/plain"], body: Data(pageText.utf8))
        ])
    }

    /// Makes the web context of one session over a stub.
    ///
    /// - Parameter stub: The stub that answers each request.
    /// - Returns: The context.
    private static func session(over stub: WebStub) -> WebContext {
        WebContext(
            configuration: stub.inPageDirectory(.keyless), sessionConfiguration: stub.sessionConfiguration,
            resolver: PublicHostResolver())
    }

    /// Fetches the first window of the page in a session, and gives its page
    /// handle.
    ///
    /// - Parameter context: The context of the session.
    /// - Returns: The page handle of the result.
    private static func firstPage(in context: WebContext) async throws -> String {
        try #require(try await WebVerbCall.fetch(pageURL, maxCharacters: windowSize, context: context).page)
    }

    /// Reads the next window of the page by a handle in a session.
    ///
    /// - Parameters:
    ///   - page: The page handle.
    ///   - context: The context of the session that reads.
    /// - Returns: The result.
    private static func nextWindow(of page: String, in context: WebContext) async throws -> FetchResult {
        try await WebVerbCall.fetch(pageURL, offset: windowSize, page: page, context: context)
    }

    @Test("a page handle of another session that is still open gives the unknown page correction")
    func handleOfAnotherSessionIsUnknown() async throws {
        let stub = Self.pageStub()
        let first = Self.session(over: stub)
        let page = try await Self.firstPage(in: first)

        let result = try await Self.nextWindow(of: page, in: Self.session(over: stub))

        #expect(result.correction == WebFetchFailure.unknownPage(page: page).correctiveMessage)
        withExtendedLifetime(first) {}
    }

    @Test("a page handle of a session that ended gives the unknown page correction")
    func handleAfterTheEndIsUnknown() async throws {
        let stub = Self.pageStub()
        var handle: String?
        do {
            handle = try await Self.firstPage(in: Self.session(over: stub))
        }
        let page = try #require(handle)

        let result = try await Self.nextWindow(of: page, in: Self.session(over: stub))

        #expect(result.correction == WebFetchFailure.unknownPage(page: page).correctiveMessage)
        // "Keep everything": the page files of the ended session stay.
        let files = FileManager.default.subpaths(atPath: stub.pageDirectory.path) ?? []
        #expect(files.contains { $0.hasSuffix("\(page).\(WebPageFormat.markdown.rawValue)") })
        #expect(files.contains { $0.hasSuffix(".body") })
    }

    @Test("the page handle reads the next window in its own session")
    func handleReadsInItsSession() async throws {
        let stub = Self.pageStub()
        let context = Self.session(over: stub)
        let page = try await Self.firstPage(in: context)

        let result = try await Self.nextWindow(of: page, in: context)

        #expect(result.content == String(Self.pageText.dropFirst(Self.windowSize)))
        #expect(stub.requestedURLs == [Self.pageURL])
    }
}
