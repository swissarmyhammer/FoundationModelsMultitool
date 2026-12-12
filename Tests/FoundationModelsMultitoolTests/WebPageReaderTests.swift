import Foundation
@testable import FoundationModelsMultitool
import Testing

/// Tests for `WebPageReader`: the conversion of each format, the page file
/// that holds the text, the start of the text, the non-2xx page, the byte
/// limit where a body stopped, and `networkLoadCount`.
///
/// A `WebStub` answers each request, thus no test uses the network.
@Suite("WebPageReader")
struct WebPageReaderTests {
    /// The URL of the page that most tests read.
    private static let pageURL = "https://site.example/page"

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

    /// A size of the start that is shorter than ``pageMarkdown``.
    private static let smallStart = 7

    /// The number of loads when two reads each go to the network.
    private static let twoLoads = 2

    /// The number of lines of the large page. With the length of its line it is
    /// more than 5 MiB, the old default limit of a body.
    private static let largePageLines = 250_000

    /// A byte limit that is smaller than ``pageHTML``.
    private static let smallByteLimit = 16

    /// A `200` HTML reply with `html` as its body.
    ///
    /// - Parameter html: The body.
    /// - Returns: The reply.
    private static func htmlReply(_ html: String = pageHTML) -> WebStubReply {
        .respond(status: WebStub.okStatus, headers: [contentType: htmlType], body: Data(html.utf8))
    }

    /// Reads the start of the text of `url`.
    ///
    /// - Parameters:
    ///   - reader: The reader.
    ///   - url: The URL text.
    ///   - format: The format of the content.
    ///   - maxCharacters: The size of the start, or `nil` for the whole text.
    /// - Returns: The result of the read.
    private static func read(
        _ reader: WebPageReader,
        _ url: String = pageURL,
        format: WebPageFormat = .markdown,
        maxCharacters: Int? = nil
    ) async throws -> Result<DownloadedPage, WebFetchFailure> {
        try await reader.read(url: #require(URL(string: url)), format: format, maxCharacters: maxCharacters)
    }

    /// Reads a page with a new reader over a stub that serves ``htmlReply(_:)``.
    ///
    /// - Parameters:
    ///   - format: The format of the content.
    ///   - maxCharacters: The size of the start, or `nil`.
    /// - Returns: The page, and the stub. The folder of the page file goes away
    ///   with the stub, thus a test that reads the file keeps the stub.
    private static func readPage(
        format: WebPageFormat = .markdown, maxCharacters: Int? = nil
    ) async throws -> (page: DownloadedPage, stub: WebStub) {
        let stub = WebStub(routes: [pageURL: htmlReply()])
        let page = try await read(
            WebPageReader(fetcher: stub.makeFetcher()), format: format, maxCharacters: maxCharacters
        ).get()
        return (page, stub)
    }

    // MARK: - The page file

    @Test("the file of a page holds the whole converted text")
    func fileHoldsTheText() async throws {
        let (page, stub) = try await Self.readPage()
        #expect(try String(contentsOf: page.path, encoding: .utf8) == Self.pageMarkdown)
        withExtendedLifetime(stub) {}
    }

    @Test("the file of a page is in the folder of the session")
    func fileIsInTheSessionFolder() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let page = try await Self.read(WebPageReader(fetcher: stub.makeFetcher())).get()
        #expect(page.path.deletingLastPathComponent().path == stub.sessionFolder.url.path)
    }

    @Test("the name of the file is the host and the path of the url, the number of the page, and the extension")
    func fileName() async throws {
        let (page, _) = try await Self.readPage()
        #expect(page.path.lastPathComponent == "site-example-page-1.md")
    }

    @Test(
        "the extension follows the format, and a raw page follows its media type",
        arguments: [
            (WebPageFormat.markdown, "md"), (.text, "txt"), (.raw, "html")
        ])
    func fileExtension(format: WebPageFormat, expected: String) async throws {
        let (page, _) = try await Self.readPage(format: format)
        #expect(page.path.pathExtension == expected)
    }

    @Test("a page file is only readable by the user")
    func folderIsPrivate() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        _ = try await Self.read(WebPageReader(fetcher: stub.makeFetcher())).get()
        let attributes = try FileManager.default.attributesOfItem(atPath: stub.sessionFolder.url.path)
        #expect(attributes[.posixPermissions] as? Int == UserFolder.privateMode)
    }

    @Test("the scratch file of the download is removed, only the page file stays")
    func onlyThePageFileStays() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let page = try await Self.read(WebPageReader(fetcher: stub.makeFetcher())).get()
        #expect(try FileManager.default.contentsOfDirectory(atPath: stub.sessionFolder.url.path) == [page.path.lastPathComponent])
    }

    @Test("two reads of one URL make two requests, two files, and two different names")
    func eachReadOfAURLMakesARequestAndAFile() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let first = try await Self.read(reader).get()
        let second = try await Self.read(reader).get()
        #expect(stub.requestedURLs == [Self.pageURL, Self.pageURL])
        #expect(await reader.networkLoadCount == Self.twoLoads)
        #expect(first.path != second.path)
        #expect(FileManager.default.fileExists(atPath: first.path.path))
        #expect(FileManager.default.fileExists(atPath: second.path.path))
    }

    // MARK: - The start of the text

    @Test("the start is the whole text when the read gives no size")
    func startIsWhole() async throws {
        let (page, _) = try await Self.readPage()
        #expect(page.content == Self.pageMarkdown)
        #expect(page.totalCharacters == Self.pageMarkdown.count)
    }

    @Test("a size cuts the start, and the file still holds the whole text")
    func sizeCutsTheStartOnly() async throws {
        let (page, stub) = try await Self.readPage(maxCharacters: Self.smallStart)
        #expect(page.content == String(Self.pageMarkdown.prefix(Self.smallStart)))
        #expect(page.totalCharacters == Self.pageMarkdown.count)
        #expect(try String(contentsOf: page.path, encoding: .utf8) == Self.pageMarkdown)
        withExtendedLifetime(stub) {}
    }

    @Test("a page gives the final URL, the status, the content type, the title, and the byte count")
    func pageGivesResponseFields() async throws {
        let (page, _) = try await Self.readPage()
        #expect(page.url.absoluteString == Self.pageURL)
        #expect(page.status == WebStub.okStatus)
        #expect(page.contentType == Self.htmlType)
        #expect(page.title == "Page Title")
        #expect(page.byteCount == Self.pageHTML.utf8.count)
        #expect(page.stoppedAtByteLimit == nil)
    }

    // MARK: - Formats

    @Test("the text format gives the page with no markdown marks")
    func textFormatHasNoMarks() async throws {
        let (page, _) = try await Self.readPage(format: .text)
        #expect(page.content == Self.pageText)
        #expect(page.title == "Page Title")
    }

    @Test("the raw format of an HTML page gives the HTML with no change")
    func rawFormatGivesHTML() async throws {
        let (page, stub) = try await Self.readPage(format: .raw)
        #expect(page.content == Self.pageHTML)
        #expect(try String(contentsOf: page.path, encoding: .utf8) == Self.pageHTML)
        withExtendedLifetime(stub) {}
    }

    @Test("an application/xhtml+xml page is converted as HTML")
    func xhtmlIsConverted() async throws {
        let reply = WebStubReply.respond(
            status: WebStub.okStatus, headers: [Self.contentType: "application/xhtml+xml"],
            body: Data(Self.pageHTML.utf8)
        )
        let stub = WebStub(routes: [Self.pageURL: reply])
        let page = try await Self.read(WebPageReader(fetcher: stub.makeFetcher())).get()
        #expect(page.content == Self.pageMarkdown)
    }

    @Test("a text type that is not HTML is used as is in each format", arguments: [WebPageFormat.markdown, .text, .raw])
    func plainTextIsUsedAsIs(format: WebPageFormat) async throws {
        let json = #"{"name": "<b>value</b>"}"#
        let reply = WebStubReply.respond(
            status: WebStub.okStatus, headers: [Self.contentType: "application/json"], body: Data(json.utf8)
        )
        let stub = WebStub(routes: [Self.pageURL: reply])
        let page = try await Self.read(WebPageReader(fetcher: stub.makeFetcher()), format: format).get()
        #expect(page.content == json)
        #expect(page.title == nil)
    }

    @Test("a non-2xx page gives its status and its converted body")
    func notFoundPageGivesBody() async throws {
        let html = "<html><body><p>No such page.</p></body></html>"
        let reply = WebStubReply.respond(
            status: WebStub.notFoundStatus, headers: [Self.contentType: Self.htmlType], body: Data(html.utf8)
        )
        let stub = WebStub(routes: [Self.pageURL: reply])
        let page = try await Self.read(WebPageReader(fetcher: stub.makeFetcher())).get()
        #expect(page.status == WebStub.notFoundStatus)
        #expect(page.content == "No such page.\n")
    }

    @Test("a body that stops at the byte limit gives that limit on the page")
    func truncatedBodyGivesTheLimit() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.htmlReply()])
        let fetcher = stub.makeFetcher(policy: WebFetchPolicy(maxBytes: Self.smallByteLimit))
        let page = try await Self.read(WebPageReader(fetcher: fetcher), format: .raw).get()
        #expect(page.stoppedAtByteLimit == Self.smallByteLimit)
        #expect(page.byteCount == Self.smallByteLimit)
        #expect(page.content == String(Self.pageHTML.prefix(Self.smallByteLimit)))
    }

    @Test("a body that is larger than the old limit of 5 MiB is downloaded whole: no size limit by default")
    func largeBodyIsWhole() async throws {
        let line = "a line of a large page\n"
        let text = String(repeating: line, count: Self.largePageLines)
        let reply = WebStubReply.respond(
            status: WebStub.okStatus, headers: [Self.contentType: "text/plain"], body: Data(text.utf8))
        let stub = WebStub(routes: [Self.pageURL: reply])
        let page = try await Self.read(WebPageReader(fetcher: stub.makeFetcher())).get()
        #expect(page.byteCount == text.utf8.count)
        #expect(try String(contentsOf: page.path, encoding: .utf8) == text)
    }

    // MARK: - Failures

    @Test("a type that is not text gives the content-type failure at each read, and no page file")
    func notTextFailsAtEachRead() async throws {
        let reply = WebStubReply.respond(
            status: WebStub.okStatus, headers: [Self.contentType: "application/pdf"], body: Data("%PDF-1.7".utf8)
        )
        let stub = WebStub(routes: [Self.pageURL: reply])
        let reader = WebPageReader(fetcher: stub.makeFetcher())
        let failure = WebFetchFailure.notText(contentType: "application/pdf")
        let first = try await Self.read(reader)
        #expect(throws: failure) { try first.get() }
        let second = try await Self.read(reader)
        #expect(throws: failure) { try second.get() }
        #expect(await reader.networkLoadCount == Self.twoLoads)
        #expect(try FileManager.default.contentsOfDirectory(atPath: stub.sessionFolder.url.path).isEmpty)
    }

    @Test("the unconvertible failure names the URL and the reason")
    func unconvertibleMessage() {
        let failure = WebFetchFailure.unconvertible(url: Self.pageURL, reason: "the parser stopped")
        #expect(failure.correctiveMessage == "The page at \(Self.pageURL) could not be converted: the parser stopped")
    }
}
