// `WebPageFileLifetimeTests` — the page files of a session end with the
// session (the answer of the coordinator to question 2 of the design).
//
// The stored body belongs to one fetch that the caller holds. Each session
// writes its page files in its own folder. The folder goes away when the web
// context of the session goes away. A cancel of a fetch removes the file that
// the fetch wrote. The folder of another session stays.
//
// A `WebStub` answers each request, thus no test uses the network. The stub
// removes its own folder when it goes away. Thus each test keeps its stub
// alive to its end with `withExtendedLifetime`. Then only the end of a context
// can remove the folder of that context.

import Foundation
@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport
import Testing

/// Tests for the end of the page files of a session.
@Suite("WebPageFileLifetime")
struct WebPageFileLifetimeTests {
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

    /// Fetches the first window of the page in a session.
    ///
    /// - Parameter context: The context of the session.
    /// - Returns: The result.
    private static func firstWindow(in context: WebContext) async throws -> FetchResult {
        try await WebVerbCall.fetch(pageURL, maxCharacters: windowSize, context: context)
    }

    @Test("the page files of a session are gone after the session ends")
    func filesEndWithTheSession() async throws {
        let stub = Self.pageStub()
        var folder: URL?
        do {
            let context = Self.session(over: stub)
            _ = try await Self.firstWindow(in: context)
            folder = context.fetcher.pageFolder
            try #require(FileManager.default.fileExists(atPath: context.fetcher.pageFolder.path))
        }
        let ended = try #require(folder)
        #expect(!FileManager.default.fileExists(atPath: ended.path))
        withExtendedLifetime(stub) {}
    }

    @Test("the page files of another session stay, and its page still reads")
    func otherSessionFilesStay() async throws {
        let stub = Self.pageStub()
        let staying = Self.session(over: stub)
        let first = try await Self.firstWindow(in: staying)
        do {
            let ending = Self.session(over: stub)
            _ = try await Self.firstWindow(in: ending)
        }

        let next = try await WebVerbCall.fetch(
            Self.pageURL, offset: first.nextOffset, page: first.page, context: staying)

        #expect(next.content == String(Self.pageText.dropFirst(Self.windowSize)))
        withExtendedLifetime(stub) {}
    }

    @Test("a page handle of a session that ended gives the unknown page correction")
    func handleAfterTheEndIsUnknown() async throws {
        let stub = Self.pageStub()
        var page: String?
        do {
            let ended = Self.session(over: stub)
            page = try await Self.firstWindow(in: ended).page
        }
        let handle = try #require(page)

        let result = try await WebVerbCall.fetch(
            Self.pageURL, offset: Self.windowSize, page: handle, context: Self.session(over: stub))

        #expect(result.correction == WebFetchFailure.unknownPage(page: handle).correctiveMessage)
    }

    /// The fetcher makes the body file before it sends the request. Thus the
    /// file is there when the request arrives at the stub. The stub never
    /// answers, and the test then cancels the load.
    @Test("a cancel of a fetch removes the body file that the fetch made")
    func cancelRemovesTheBodyFile() async throws {
        let stub = WebStub(routes: [Self.pageURL: .hang])
        let fetcher = stub.makeFetcher()
        let request = try WebStub.request(to: Self.pageURL)
        let loading = try await EventRace.watch(
            { await fetcher.load(request) }, awaiting: { try? await stub.waitForRequest() },
            requiring: { !stub.requests.isEmpty }, orFail: "the load ended before its request reached the stub")
        try #require(FileManager.default.subpaths(atPath: fetcher.pageFolder.path)?.count == 1)
        loading.task.cancel()
        _ = try await loading.task.value

        #expect(FileManager.default.subpaths(atPath: fetcher.pageFolder.path) == [])
    }
}
