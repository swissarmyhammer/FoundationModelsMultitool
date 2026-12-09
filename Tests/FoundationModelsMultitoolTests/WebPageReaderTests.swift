import Foundation
@testable import FoundationModelsMultitool
import Testing

/// Tests for `WebPageReader`: the conversion of each format, the windows, the
/// page handle that reads the next window from the page file, the non-2xx
/// page, the byte limit where a body stopped, and `networkLoadCount`.
///
/// A `WebStub` answers each request, thus no test uses the network.
@Suite("WebPageReader")
struct WebPageReaderTests {
    /// The URL of the page that most tests read.
    private static let pageURL = "https://site.example/page"

    /// The `http` URL that redirects to ``secureURL``.
    private static let plainURL = "http://a.test/"

    /// The `https` URL that ``plainURL`` redirects to.
    private static let secureURL = "https://a.test/"

    /// The `Content-Type` header name.
    private static let contentType = "Content-Type"

    /// The media type of an HTML page.
    private static let htmlType = "text/html"

    /// The HTML of the page that most tests read.
    private static let pageHTML = """
        <html><head><title>Page Title</title></head>
        <body><h1>Heading</h1><p>Alpha <em>beta</em> gamma.</p><p>Delta epsilon.</p></body></html>
        """

    /// The markdown of ``pageHTML``.
    private static let pageMarkdown = "# Heading\n\nAlpha *beta* gamma.\n\nDelta epsilon.\n"

    /// The plain text of ``pageHTML``.
    private static let pageText = "Heading\n\nAlpha beta gamma.\n\nDelta epsilon.\n"

    /// A window size that makes more than one window of ``pageMarkdown``.
    private static let smallWindow = 7

    /// A window size that holds each test page whole.
    private static let wholeWindow = 200_000

    /// A distance in characters past the end of ``pageMarkdown``.
    private static let pastEndDistance = 5

    /// The number of loads when two reads each go to the network.
    private static let twoLoads = 2

    /// A byte limit that is smaller than ``pageHTML``.
    private static let smallByteLimit = 16

    /// A `200` HTML reply with `html` as its body.
    ///
    /// - Parameter html: The body.
    /// - Returns: The reply.
    private static func htmlReply(_ html: String = pageHTML) -> WebStubReply {
        .respond(status: WebStub.okStatus, headers: [contentType: htmlType], body: Data(html.utf8))
    }

    /// Reads one window of `url`.
    ///
    /// - Parameters:
    ///   - reader: The reader.
    ///   - url: The URL text.
    ///   - format: The format of the content.
    ///   - offset: The character offset of the window.
    ///   - maxCharacters: The size of the window.
    /// - Returns: The result of the read.
    private static func read(
        _ reader: WebPageReader,
        _ url: String,
        format: WebPageFormat = .markdown,
        offset: Int = 0,
        maxCharacters: Int = wholeWindow
    ) async throws -> Result<PageWindow, WebFetchFailure> {
        try await reader.read(
            url: #require(URL(string: url)), format: format, offset: offset, maxCharacters: maxCharacters
        )
    }

    /// Reads one window of a page by its handle.
    ///
    /// - Parameters:
    ///   - reader: The reader.
    ///   - page: The handle of the page.
    ///   - url: The URL text that the caller gives with the handle.
    ///   - format: The format of the content.
    ///   - offset: The character offset of the window.
    /// - Returns: The result of the read.
    private static func read(
        _ reader: WebPageReader,
        page: WebPageHandle,
        _ url: String = pageURL,
        format: WebPageFormat = .markdown,
        offset: Int
    ) async throws -> Result<PageWindow, WebFetchFailure> {
        try await reader.read(
            page: page, url: #require(URL(string: url)), format: format, offset: offset,
            maxCharacters: smallWindow)
    }

    // MARK: - Windows

    @Test("the windows from offset 0 through each nextOffset join to the full text")
    func windowsJoinToFullText() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        var pieces: [String] = []
        var offset: Int? = 0
        while let start = offset {
            let window = try await Self.read(reader, Self.pageURL, offset: start, maxCharacters: Self.smallWindow).get()
            #expect(window.totalCharacters == Self.pageMarkdown.count)
            #expect(window.content.count <= Self.smallWindow)
            pieces.append(window.content)
            offset = window.nextOffset
        }
        #expect(pieces.joined() == Self.pageMarkdown)
        #expect(pieces.count == (Self.pageMarkdown.count + Self.smallWindow - 1) / Self.smallWindow)
    }

    @Test("a window gives the final URL, the status, the content type, and the title")
    func windowGivesResponseFields() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let window = try await Self.read(WebPageReader(fetcher: stub.makeFetcher()), Self.pageURL).get()
        #expect(window.url.absoluteString == Self.pageURL)
        #expect(window.status == WebStub.okStatus)
        #expect(window.contentType == Self.htmlType)
        #expect(window.title == "Page Title")
        #expect(window.content == Self.pageMarkdown)
        #expect(window.nextOffset == nil)
        #expect(window.stoppedAtByteLimit == nil)
    }

    @Test(
        "an offset at the end or past the end gives empty content and no next offset",
        arguments: [0, pastEndDistance]
    )
    func offsetPastEndIsEmpty(extra: Int) async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let window = try await Self.read(reader, Self.pageURL, offset: Self.pageMarkdown.count + extra).get()
        #expect(window.content.isEmpty)
        #expect(window.nextOffset == nil)
        #expect(window.totalCharacters == Self.pageMarkdown.count)
    }

    // MARK: - Formats

    @Test("the text format gives the page with no markdown marks")
    func textFormatHasNoMarks() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let window = try await Self.read(WebPageReader(fetcher: stub.makeFetcher()), Self.pageURL, format: .text).get()
        #expect(window.content == Self.pageText)
        #expect(window.title == "Page Title")
    }

    @Test("the raw format of an HTML page gives the HTML with no change")
    func rawFormatGivesHTML() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let window = try await Self.read(WebPageReader(fetcher: stub.makeFetcher()), Self.pageURL, format: .raw).get()
        #expect(window.content == Self.pageHTML)
        #expect(window.totalCharacters == Self.pageHTML.count)
    }

    @Test("an application/xhtml+xml page is converted as HTML")
    func xhtmlIsConverted() async throws {
        let reply = WebStubReply.respond(
            status: WebStub.okStatus, headers: [Self.contentType: "application/xhtml+xml"],
            body: Data(Self.pageHTML.utf8)
        )
        let stub = WebStub(routes: [Self.pageURL: reply])
        let window = try await Self.read(WebPageReader(fetcher: stub.makeFetcher()), Self.pageURL).get()
        #expect(window.content == Self.pageMarkdown)
    }

    @Test("a text type that is not HTML is used as is in each format", arguments: [WebPageFormat.markdown, .text, .raw])
    func plainTextIsUsedAsIs(format: WebPageFormat) async throws {
        let json = #"{"name": "<b>value</b>"}"#
        let reply = WebStubReply.respond(
            status: WebStub.okStatus, headers: [Self.contentType: "application/json"], body: Data(json.utf8)
        )
        let stub = WebStub(routes: [Self.pageURL: reply])
        let window = try await Self.read(WebPageReader(fetcher: stub.makeFetcher()), Self.pageURL, format: format).get()
        #expect(window.content == json)
        #expect(window.title == nil)
    }

    @Test("a non-2xx page gives its status and its converted body")
    func notFoundPageGivesBody() async throws {
        let html = "<html><body><p>No such page.</p></body></html>"
        let reply = WebStubReply.respond(
            status: WebStub.notFoundStatus, headers: [Self.contentType: Self.htmlType], body: Data(html.utf8)
        )
        let stub = WebStub(routes: [Self.pageURL: reply])
        let window = try await Self.read(WebPageReader(fetcher: stub.makeFetcher()), Self.pageURL).get()
        #expect(window.status == WebStub.notFoundStatus)
        #expect(window.content == "No such page.\n")
    }

    @Test("a body that stops at the byte limit gives that limit on the window")
    func truncatedBodyGivesTheLimit() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let fetcher = stub.makeFetcher(policy: WebFetchPolicy(maxBytes: Self.smallByteLimit))
        let window = try await Self.read(WebPageReader(fetcher: fetcher), Self.pageURL, format: .raw).get()
        #expect(window.stoppedAtByteLimit == Self.smallByteLimit)
        #expect(window.content == String(Self.pageHTML.prefix(Self.smallByteLimit)))
    }

    // MARK: - Failures

    @Test("a type that is not text gives the content-type failure at each read")
    func notTextFailsAtEachRead() async throws {
        let reply = WebStubReply.respond(
            status: WebStub.okStatus, headers: [Self.contentType: "application/pdf"], body: Data("%PDF-1.7".utf8)
        )
        let stub = WebStub(routes: [Self.pageURL: reply])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let failure = WebFetchFailure.notText(contentType: "application/pdf")
        let first = try await Self.read(reader, Self.pageURL)
        #expect(throws: failure) { try first.get() }
        let second = try await Self.read(reader, Self.pageURL)
        #expect(throws: failure) { try second.get() }
        #expect(await reader.networkLoadCount == Self.twoLoads)
    }

    @Test("the unconvertible failure names the URL and the reason")
    func unconvertibleMessage() {
        let failure = WebFetchFailure.unconvertible(url: Self.pageURL, reason: "the parser stopped")
        #expect(failure.correctiveMessage == "The page at \(Self.pageURL) could not be converted: the parser stopped")
    }

    // MARK: - Page handles

    @Test("two reads of one URL make two requests")
    func eachReadOfAURLMakesARequest() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        _ = try await Self.read(reader, Self.pageURL).get()
        _ = try await Self.read(reader, Self.pageURL).get()
        #expect(stub.requestedURLs == [Self.pageURL, Self.pageURL])
    }

    @Test("two reads of one URL give two page handles")
    func eachReadGivesItsOwnHandle() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let first = try await Self.read(reader, Self.pageURL).get()
        let second = try await Self.read(reader, Self.pageURL).get()
        #expect(first.page != second.page)
    }

    @Test("a window by its page handle reads the page file and makes no request")
    func windowByHandleMakesNoRequest() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let first = try await Self.read(reader, Self.pageURL, maxCharacters: Self.smallWindow).get()
        let offset = try #require(first.nextOffset)

        let second = try await Self.read(reader, page: first.page, offset: offset).get()

        #expect(second.content == String(Self.pageMarkdown.dropFirst(Self.smallWindow).prefix(Self.smallWindow)))
        #expect(stub.requestedURLs == [Self.pageURL])
    }

    @Test("a window by the handle of a URL that redirects accepts the requested URL and the final URL")
    func windowByHandleOfARedirect() async throws {
        let stub = try WebStub(routes: [
            Self.plainURL: .redirect(location: #require(URL(string: Self.secureURL))),
            Self.secureURL: Self.htmlReply()
        ])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let first = try await Self.read(reader, Self.plainURL, maxCharacters: Self.smallWindow).get()

        let byRequested = try await Self.read(reader, page: first.page, Self.plainURL, offset: Self.smallWindow).get()
        let byFinal = try await Self.read(reader, page: first.page, Self.secureURL, offset: Self.smallWindow).get()

        #expect(byRequested == byFinal)
        #expect(stub.requestedURLs == [Self.plainURL, Self.secureURL])
    }

    @Test("a handle that no read of the session gave is the unknown page failure")
    func unknownHandleFails() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let handle = WebPageHandle(text: "no-such-page")

        let result = try await Self.read(reader, page: handle, offset: 0)

        #expect(throws: WebFetchFailure.unknownPage(page: handle.text)) { try result.get() }
        #expect(stub.requestedURLs.isEmpty)
    }

    /// "Keep everything": nothing of the package removes a page file, but a
    /// person can.
    @Test("a handle whose page file a person removed is the unreadable page failure")
    func removedPageFileFails() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let first = try await Self.read(reader, Self.pageURL).get()
        try FileManager.default.removeItem(at: stub.pageDirectory)

        let result = try await Self.read(reader, page: first.page, offset: 0)

        let failure = try #require(throws: WebFetchFailure.self) { try result.get() }
        #expect(failure.correctiveMessage.hasPrefix("The file of the page \(first.page.text) does not read: "))
    }

    @Test("the handle of a page with another URL is the other page failure")
    func handleOfAnotherURLFails() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let first = try await Self.read(reader, Self.pageURL).get()

        let result = try await Self.read(reader, page: first.page, Self.secureURL, offset: 0)

        let failure = WebFetchFailure.otherPage(
            page: first.page.text, url: Self.pageURL, format: WebPageFormat.markdown.rawValue)
        #expect(throws: failure) { try result.get() }
    }

    @Test("the handle of a page in another format is the other page failure")
    func handleOfAnotherFormatFails() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let first = try await Self.read(reader, Self.pageURL).get()

        let result = try await Self.read(reader, page: first.page, format: .raw, offset: 0)

        let failure = WebFetchFailure.otherPage(
            page: first.page.text, url: Self.pageURL, format: WebPageFormat.markdown.rawValue)
        #expect(throws: failure) { try result.get() }
    }

    @Test("the other page failure names the page, its URL and its format")
    func otherPageMessage() {
        let failure = WebFetchFailure.otherPage(page: "p1", url: Self.pageURL, format: "markdown")
        #expect(
            failure.correctiveMessage
                == "The page p1 holds \(Self.pageURL) in the markdown format. Use that url and that format with "
                + "it, or read the url again with no page and no cursor.")
    }

    @Test("the unknown page failure names the page")
    func unknownPageMessage() {
        let failure = WebFetchFailure.unknownPage(page: "p1")
        #expect(
            failure.correctiveMessage
                == "No read of this session gave the page p1. Use the page, or the cursor, of the result whose "
                + "next part you read, or read the url again with no page and no cursor.")
    }
}
