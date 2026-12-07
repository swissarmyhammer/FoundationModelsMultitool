// `WebPageReader` — the conversion, the windows, and the page cache of the web
// capability (web.md § "Fetch / The pipeline", steps 6 and 7, and the page
// cache paragraph after them).
//
// The reader loads a page with `WebFetcher`, decodes the body, and converts an
// HTML page with `HTMLMarkdown`. It writes the converted text to a file in the
// page folder of the fetcher, beside the file of the body, and gives each
// window from that file. The cache of one session keeps each page that it
// read, with no count limit ("Keep everything"), thus a snippet that reads a
// long page window by window downloads it one time. Nothing removes a file.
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

/// One window of a converted page.
struct PageWindow: Sendable, Equatable {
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

    /// `true` when the body is longer than the byte limit of the host and the
    /// page is not complete.
    let truncated: Bool
}

/// Loads pages, converts them, gives windows of them, and keeps the converted
/// pages of one session in a cache.
///
/// The cache keeps each page, with no count limit. Each page is stored under
/// the requested URL and under the final URL, each with the format. Thus a
/// second window of a URL that redirects makes no new request.
actor WebPageReader {
    /// The media types that the reader converts as HTML.
    static let htmlMediaTypes: Set<String> = ["text/html", "application/xhtml+xml"]

    /// The number of loads that went to the fetcher. A cache hit does not
    /// count. The live tests read it to prove that the cache works.
    private(set) var networkLoadCount = 0

    /// The fetcher that loads each page.
    private let fetcher: WebFetcher

    /// The converted pages of this session.
    private var cache = WebPageCache()

    /// Makes a reader with an empty cache.
    ///
    /// - Parameter fetcher: The fetcher that loads each page.
    init(fetcher: WebFetcher) {
        self.fetcher = fetcher
    }

    /// Gives one window of a page.
    ///
    /// The reader uses the cached page when the cache has one for `url` and
    /// `format`. Else it loads the page, converts it, and stores it in the
    /// cache. A failure goes into no cache entry, thus the next read tries
    /// again.
    ///
    /// - Parameters:
    ///   - url: The URL of the page.
    ///   - format: The form of the content.
    ///   - offset: The character offset of the window. It must not be
    ///     negative. An offset at or past the end gives empty content.
    ///   - maxCharacters: The maximum number of characters in the window, or
    ///     `nil` to read to the end of the page. It must be more than zero.
    /// - Returns: The window, or the failure of the load. A non-2xx status is
    ///   a window, not a failure.
    func read(
        url: URL, format: WebPageFormat, offset: Int, maxCharacters: Int?
    ) async -> Result<PageWindow, WebFetchFailure> {
        precondition(offset >= 0, "the window offset must not be negative")
        precondition(maxCharacters.map { $0 > 0 } ?? true, "the window size must be more than zero")
        let key = WebPageCacheKey(url: url, format: format)
        if let page = cache.page(for: key) {
            return page.window(offset: offset, maxCharacters: maxCharacters)
        }
        let loaded = await load(url, format: format)
        if case .success(let page) = loaded {
            cache.insert(page, keys: [key, WebPageCacheKey(url: page.url, format: format)])
        }
        return loaded.flatMap { $0.window(offset: offset, maxCharacters: maxCharacters) }
    }

    /// Loads a page with the fetcher, decodes it, and converts it.
    ///
    /// - Parameters:
    ///   - url: The URL of the page.
    ///   - format: The form of the content.
    /// - Returns: The converted page, or the failure.
    private func load(_ url: URL, format: WebPageFormat) async -> Result<ConvertedWebPage, WebFetchFailure> {
        networkLoadCount += 1
        let fetcher = fetcher
        return await fetcher.load(URLRequest(url: url)).flatMap { body in
            fetcher.decodeText(body).flatMap { text in Self.convert(text, of: body, format: format) }
                .flatMap { converted in Self.store(converted, of: body, format: format, in: fetcher) }
        }
    }

    /// Writes the converted text of a page to a file beside its body.
    ///
    /// - Parameters:
    ///   - converted: The title and the converted text.
    ///   - body: The body and the facts of its response.
    ///   - format: The form of the content, which names the file.
    ///   - fetcher: The fetcher whose page folder gets the file.
    /// - Returns: The page, or the failure of the write.
    private static func store(
        _ converted: ConvertedText, of body: FetchedBody, format: WebPageFormat, in fetcher: WebFetcher
    ) -> Result<ConvertedWebPage, WebFetchFailure> {
        do {
            let file = try fetcher.newPageFile(suffix: format.rawValue)
            try Data(converted.text.utf8).write(to: file)
            return .success(
                ConvertedWebPage(
                    body: body, title: converted.title, textFile: file, totalCharacters: converted.text.count))
        } catch {
            return .failure(.unconvertible(url: body.url.absoluteString, reason: String(describing: error)))
        }
    }

    /// Converts the decoded text of a body to `format`.
    ///
    /// - Parameters:
    ///   - text: The decoded body.
    ///   - body: The body and the facts of its response.
    ///   - format: The form of the content.
    /// - Returns: The converted page. An HTML page in the markdown or the text
    ///   format goes through ``HTMLMarkdown``. Other text is used as is. The
    ///   failure is ``WebFetchFailure/unconvertible(url:reason:)`` when the
    ///   converter cannot read the HTML.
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

/// A page after the reader converts it, as the cache keeps it: the facts of
/// the response and the file of the converted text.
private struct ConvertedWebPage: Sendable {
    /// The final URL, after each redirect.
    let url: URL

    /// The HTTP status of the final response.
    let status: Int

    /// The media type of the response, in lower case.
    let contentType: String

    /// The title of an HTML page in the markdown or the text format, else
    /// `nil`.
    let title: String?

    /// The file of the full converted text, UTF-8.
    let textFile: URL

    /// The number of characters in the converted text.
    let totalCharacters: Int

    /// `true` when the body stopped at the byte limit of the host.
    let truncated: Bool

    /// Makes a converted page from a body and the file of its converted text.
    ///
    /// - Parameters:
    ///   - body: The body and the facts of its response.
    ///   - title: The title of the page, or `nil`.
    ///   - textFile: The file of the full converted text.
    ///   - totalCharacters: The number of characters in the converted text.
    init(body: FetchedBody, title: String?, textFile: URL, totalCharacters: Int) {
        url = body.url
        status = body.status
        contentType = body.contentType
        self.title = title
        self.textFile = textFile
        self.totalCharacters = totalCharacters
        truncated = body.truncated
    }

    /// One window of the page.
    ///
    /// - Parameters:
    ///   - offset: The character offset of the window, zero or more.
    ///   - maxCharacters: The maximum number of characters in the window, or
    ///     `nil` to read to the end of the page.
    /// - Returns: The window, read from ``textFile``. An offset at or past the
    ///   end gives empty content and no next offset. The failure of a read
    ///   names the file.
    func window(offset: Int, maxCharacters: Int?) -> Result<PageWindow, WebFetchFailure> {
        let text: String
        do {
            text = try String(contentsOf: textFile, encoding: .utf8)
        } catch {
            return .failure(.unconvertible(url: url.absoluteString, reason: String(describing: error)))
        }
        let start = min(offset, totalCharacters)
        let rest = totalCharacters - start
        let length = maxCharacters.map { min($0, rest) } ?? rest
        let end = start + length
        let lower = text.index(text.startIndex, offsetBy: start)
        let content = String(text[lower..<text.index(lower, offsetBy: length)])
        return .success(
            PageWindow(
                url: url, status: status, contentType: contentType, title: title, content: content,
                totalCharacters: totalCharacters, nextOffset: end < totalCharacters ? end : nil, truncated: truncated))
    }
}

/// The key of one cache entry: a URL and a format.
private struct WebPageCacheKey: Hashable, Sendable {
    // The synthesized `Hashable` conformance reads it; periphery sees no caller.
    // periphery:ignore
    /// The absolute text of the URL.
    let url: String

    // The synthesized `Hashable` conformance reads it; periphery sees no caller.
    // periphery:ignore
    /// The form of the content.
    let format: WebPageFormat

    /// Makes a key.
    ///
    /// - Parameters:
    ///   - url: The URL of the page.
    ///   - format: The form of the content.
    init(url: URL, format: WebPageFormat) {
        self.url = url.absoluteString
        self.format = format
    }
}

/// The converted pages of one session. No count limit removes a page.
private struct WebPageCache {
    /// One page and each key that finds it.
    private struct Entry {
        /// The keys that find the page: the requested URL and the final URL,
        /// each with the format.
        let keys: Set<WebPageCacheKey>

        /// The converted page.
        let page: ConvertedWebPage
    }

    /// The pages, in the order of their store.
    private var entries: [Entry] = []

    /// Finds the page of a key.
    ///
    /// - Parameter key: The key.
    /// - Returns: The page, or `nil` when no entry has the key.
    func page(for key: WebPageCacheKey) -> ConvertedWebPage? {
        entries.first { $0.keys.contains(key) }?.page
    }

    /// Stores a page.
    ///
    /// An old entry that has one of `keys` is replaced. The new entry keeps
    /// the keys of that old entry, because each of them finds the same page.
    ///
    /// - Parameters:
    ///   - page: The page.
    ///   - keys: The keys that find the page.
    mutating func insert(_ page: ConvertedWebPage, keys: Set<WebPageCacheKey>) {
        let replaced = entries.filter { !$0.keys.isDisjoint(with: keys) }
        entries.removeAll { !$0.keys.isDisjoint(with: keys) }
        let allKeys = replaced.reduce(keys) { $0.union($1.keys) }
        entries.append(Entry(keys: allKeys, page: page))
    }
}
