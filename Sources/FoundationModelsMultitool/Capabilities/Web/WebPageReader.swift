// `WebPageReader` — the conversion, the windows, and the page files of the
// web capability (web.md § "Fetch / The pipeline", steps 6 and 7).
//
// The reader loads a page with `WebFetcher`, decodes the body, and converts an
// HTML page with `HTMLMarkdown`. It writes the converted text to a file in the
// page folder of the fetcher, beside the file of the body. Then it gives one
// window of that file.
//
// **No cache.** Each read by URL loads the page again. The page file of a
// read has a handle, as the output of a shell command has its `commandID`.
// The caller gives the handle back with the next offset, and the reader then
// reads the next window from that file with no request. This is a stored
// result that the caller names. No read by URL finds it. Nothing is used
// again unless the caller asks for it. The handles live as long as the
// reader, thus as long as the session. The files stay after it ("Keep
// everything", as the output of the shell): nothing of this package removes
// them.
//
// Each offset, each window size, and each length counts `Character` values,
// the same unit as `String.count`. Thus a window never cuts a character in
// two.

import Foundation

/// The form of the content that the reader gives.
///
/// The raw value is the name of the form in the `format` argument of
/// `tools.web.fetch`.
enum WebPageFormat: String, Sendable, Hashable, CaseIterable {
    /// Markdown. An HTML page is converted. Other text is used as is.
    case markdown

    /// Plain text. An HTML page is converted with no markdown marks. Other
    /// text is used as is.
    case text

    /// The decoded body with no change, also for an HTML page.
    case raw

    /// The form that ``HTMLMarkdown`` makes of an HTML page for this format,
    /// or `nil` when the format does not convert HTML.
    var htmlTextFormat: WebTextFormat? {
        switch self {
        case .markdown: .markdown
        case .text: .text
        case .raw: nil
        }
    }
}

/// The handle of one page file of a session: the converted text of one read
/// of one URL in one format.
struct WebPageHandle: Sendable, Hashable {
    /// The text of the handle, which a caller gives back. It is the name of
    /// the page file, with no extension.
    let text: String
}

/// One window of a converted page.
struct PageWindow: Sendable, Equatable {
    /// The handle of the page file that the window comes from. A read with
    /// this handle gives another window of the same file with no request.
    let page: WebPageHandle

    /// The final URL, after each redirect.
    let url: URL

    /// The HTTP status of the final response.
    let status: Int

    /// The media type of the response, in lower case, for example `text/html`.
    let contentType: String

    /// The title of an HTML page in the markdown or the text format, else
    /// `nil`.
    let title: String?

    /// The characters of the window.
    let content: String

    /// The number of characters in the full converted page.
    let totalCharacters: Int

    /// The offset of the next window, or `nil` when this window goes to the
    /// end of the page.
    let nextOffset: Int?

    /// The byte limit of the host where the download stopped, thus the page
    /// is not complete; or `nil` when the body is whole.
    let stoppedAtByteLimit: Int?
}

/// Loads pages, converts them to page files, and gives windows of them.
///
/// Each read by URL makes a request and a new page file with a new handle. A
/// read by handle gives a window of the page file of that handle, and makes
/// no request.
actor WebPageReader {
    /// The media types that the reader converts as HTML.
    static let htmlMediaTypes: Set<String> = ["text/html", "application/xhtml+xml"]

    /// The number of loads that went to the fetcher. A read by handle does
    /// not count. The live tests read it to prove that a read by handle makes
    /// no download.
    private(set) var networkLoadCount = 0

    /// The fetcher that loads each page.
    private let fetcher: WebFetcher

    /// The page file of each handle that a read of this session gave.
    private var pages: [WebPageHandle: StoredWebPage] = [:]

    /// Makes a reader with no page.
    ///
    /// - Parameter fetcher: The fetcher that loads each page.
    init(fetcher: WebFetcher) {
        self.fetcher = fetcher
    }

    /// Loads a page, writes its page file, and gives one window of it.
    ///
    /// - Parameters:
    ///   - url: The URL of the page.
    ///   - format: The form of the content.
    ///   - offset: The character offset of the window. It must not be
    ///     negative. An offset at or past the end gives empty content.
    ///   - maxCharacters: The maximum number of characters in the window, or
    ///     `nil` to read to the end of the page. It must be more than zero.
    /// - Returns: The window, with the handle of the new page file, or the
    ///   failure of the load. A non-2xx status is a window, not a failure.
    func read(
        url: URL, format: WebPageFormat, offset: Int, maxCharacters: Int?
    ) async -> Result<PageWindow, WebFetchFailure> {
        Self.checkWindow(offset: offset, maxCharacters: maxCharacters)
        let loaded = await load(url, format: format)
        if case .success(let page) = loaded {
            pages[page.handle] = page
        }
        return loaded.flatMap { $0.window(offset: offset, maxCharacters: maxCharacters) }
    }

    /// Gives one window of the page file of a handle, with no request.
    ///
    /// - Parameters:
    ///   - handle: The handle that an earlier read of this reader gave.
    ///   - url: The URL that the caller gives with the handle: the requested
    ///     URL or the final URL of that read.
    ///   - format: The form of the content, which must be the form of that
    ///     read.
    ///   - offset: The character offset of the window. It must not be
    ///     negative.
    ///   - maxCharacters: The maximum number of characters in the window, or
    ///     `nil` to read to the end of the page. It must be more than zero.
    /// - Returns: The window, or a failure. A handle that no read gave gives
    ///   ``WebFetchFailure/unknownPage(page:)``. A handle of another URL or
    ///   format gives ``WebFetchFailure/otherPage(page:url:format:)``. A file
    ///   that does not read gives ``WebFetchFailure/unreadablePage(page:reason:)``.
    func read(
        page handle: WebPageHandle, url: URL, format: WebPageFormat, offset: Int, maxCharacters: Int?
    ) -> Result<PageWindow, WebFetchFailure> {
        Self.checkWindow(offset: offset, maxCharacters: maxCharacters)
        guard let page = pages[handle] else {
            return .failure(.unknownPage(page: handle.text))
        }
        guard page.format == format, [page.requestedURL, page.url].contains(url) else {
            return .failure(
                .otherPage(page: handle.text, url: page.requestedURL.absoluteString, format: page.format.rawValue))
        }
        return page.window(offset: offset, maxCharacters: maxCharacters)
    }

    /// Stops the process for a window that the verb must not ask for.
    ///
    /// - Parameters:
    ///   - offset: The character offset of the window.
    ///   - maxCharacters: The maximum number of characters, or `nil`.
    private static func checkWindow(offset: Int, maxCharacters: Int?) {
        precondition(offset >= 0, "the window offset must not be negative")
        precondition(maxCharacters.map { $0 > 0 } ?? true, "the window size must be more than zero")
    }

    /// Loads a page with the fetcher, decodes it, converts it, and writes its
    /// page file.
    ///
    /// - Parameters:
    ///   - url: The URL of the page.
    ///   - format: The form of the content.
    /// - Returns: The stored page, or the failure.
    private func load(_ url: URL, format: WebPageFormat) async -> Result<StoredWebPage, WebFetchFailure> {
        networkLoadCount += 1
        let fetcher = fetcher
        return await fetcher.load(URLRequest(url: url)).flatMap { body in
            fetcher.decodeText(body).flatMap { text in Self.convert(text, of: body, format: format) }
                .flatMap { converted in
                    Self.store(converted, of: body, requestedURL: url, format: format, in: fetcher)
                }
        }
    }

    /// Writes the converted text of a page to a new page file beside its
    /// body. The name of the file is the text of the new handle.
    ///
    /// - Parameters:
    ///   - converted: The title and the converted text.
    ///   - body: The body and the facts of its response.
    ///   - requestedURL: The URL that the read asked for.
    ///   - format: The form of the content, which is the extension of the
    ///     file.
    ///   - fetcher: The fetcher whose page folder gets the file.
    /// - Returns: The stored page, or ``WebFetchFailure/pageNotStored(url:reason:)``
    ///   when the file does not write.
    private static func store(
        _ converted: ConvertedText, of body: FetchedBody, requestedURL: URL, format: WebPageFormat,
        in fetcher: WebFetcher
    ) -> Result<StoredWebPage, WebFetchFailure> {
        let handle = WebPageHandle(text: UUID().uuidString)
        do throws(PageFileFailure) {
            let file = try fetcher.makePageFile(Data(converted.text.utf8), named: handle.text, suffix: format.rawValue)
            return .success(
                StoredWebPage(
                    handle: handle, requestedURL: requestedURL, format: format, body: body, title: converted.title,
                    textFile: file))
        } catch {
            return .failure(error.failure(of: body.url.absoluteString))
        }
    }

    /// Converts the decoded text of a body to `format`.
    ///
    /// - Parameters:
    ///   - text: The decoded body.
    ///   - body: The body and the facts of its response.
    ///   - format: The form of the content.
    /// - Returns: The title and the converted text. An HTML page in the
    ///   markdown or the text format goes through ``HTMLMarkdown``. Other text
    ///   is used as is. The failure is
    ///   ``WebFetchFailure/unconvertible(url:reason:)`` when the converter
    ///   cannot read the HTML.
    private static func convert(
        _ text: String, of body: FetchedBody, format: WebPageFormat
    ) -> Result<ConvertedText, WebFetchFailure> {
        guard htmlMediaTypes.contains(body.contentType), let htmlFormat = format.htmlTextFormat else {
            return .success(ConvertedText(title: nil, text: text))
        }
        do {
            let converted = try HTMLMarkdown.convert(html: text, baseURL: body.url, format: htmlFormat)
            return .success(ConvertedText(title: converted.title, text: converted.text))
        } catch {
            return .failure(.unconvertible(url: body.url.absoluteString, reason: String(describing: error)))
        }
    }
}

/// The title and the text of a page after the conversion.
private struct ConvertedText {
    /// The title of an HTML page in the markdown or the text format, else
    /// `nil`.
    let title: String?

    /// The full converted text.
    let text: String
}

/// One page file of a session, and the facts of the read that made it.
private struct StoredWebPage: Sendable {
    /// The handle of the page file.
    let handle: WebPageHandle

    /// The URL that the read asked for.
    let requestedURL: URL

    /// The form of the content of the file.
    let format: WebPageFormat

    /// The final URL, after each redirect.
    let url: URL

    /// The HTTP status of the final response.
    let status: Int

    /// The media type of the response, in lower case.
    let contentType: String

    /// The title of an HTML page in the markdown or the text format, else
    /// `nil`.
    let title: String?

    /// The file of the full converted text, in UTF-8.
    let textFile: URL

    /// The byte limit of the host where the body stopped, or `nil` when the
    /// body is whole.
    let stoppedAtByteLimit: Int?

    /// Makes a stored page from a body and the file of its converted text.
    ///
    /// - Parameters:
    ///   - handle: The handle of the page file.
    ///   - requestedURL: The URL that the read asked for.
    ///   - format: The form of the content of the file.
    ///   - body: The body and the facts of its response.
    ///   - title: The title of the page, or `nil`.
    ///   - textFile: The file of the full converted text.
    init(
        handle: WebPageHandle, requestedURL: URL, format: WebPageFormat, body: FetchedBody, title: String?,
        textFile: URL
    ) {
        self.handle = handle
        self.requestedURL = requestedURL
        self.format = format
        url = body.url
        status = body.status
        contentType = body.contentType
        self.title = title
        self.textFile = textFile
        stoppedAtByteLimit = body.stoppedAtByteLimit
    }

    /// One window of the page, read from ``textFile``.
    ///
    /// - Parameters:
    ///   - offset: The character offset of the window, zero or more.
    ///   - maxCharacters: The maximum number of characters in the window, or
    ///     `nil` to read to the end of the page.
    /// - Returns: The window. An offset at or past the end gives empty
    ///   content and no next offset. A file that does not read gives
    ///   ``WebFetchFailure/unreadablePage(page:reason:)``.
    func window(offset: Int, maxCharacters: Int?) -> Result<PageWindow, WebFetchFailure> {
        let text: String
        do {
            text = try String(contentsOf: textFile, encoding: .utf8)
        } catch {
            return .failure(.unreadablePage(page: handle.text, reason: error.localizedDescription))
        }
        // The count comes from the text that the file holds now, thus each
        // offset is an offset of that text.
        let totalCharacters = text.count
        let start = min(offset, totalCharacters)
        let rest = totalCharacters - start
        let length = maxCharacters.map { min($0, rest) } ?? rest
        let end = start + length
        let lower = text.index(text.startIndex, offsetBy: start)
        return .success(
            PageWindow(
                page: handle, url: url, status: status, contentType: contentType, title: title,
                content: String(text[lower..<text.index(lower, offsetBy: length)]),
                totalCharacters: totalCharacters, nextOffset: end < totalCharacters ? end : nil,
                stoppedAtByteLimit: stoppedAtByteLimit))
    }
}
