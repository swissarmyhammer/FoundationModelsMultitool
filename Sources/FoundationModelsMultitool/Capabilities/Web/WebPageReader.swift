// `WebPageReader` — the download, the conversion, and the page files of the
// web capability (web.md § "Fetch / The pipeline", steps 6 and 7).
//
// The reader loads a page with `WebFetcher`, decodes the body, and converts an
// HTML page with `HTMLMarkdown`. It writes the converted text to a file in the
// `WebSessionFolder` of the session, and answers with the path of that file
// and the start of its text. Reading more of the page is the ordinary read of
// the files capability, with its own windows: the web has no window of its
// own.
//
// **No cache, no handle.** Each read loads the page again, also a second read
// of one URL: it makes a new request and a new page file. Nothing is found
// again by URL. The decision of the user (2026-12-12): "why aren't you just
// downloading the web page to a file with a fetch, who cares how big it is.
// the windowing we need is just to save context in the session".
//
// **The file.** It is in `<temporary folder>/.web/<session id>/`. Its name is
// the host and the path of the URL as a slug, a number of the session, and the
// extension of the format: `docs-swift-org-swift-book-3.md`. The number makes
// the names of two reads of one URL different. The file goes away with the
// session (``WebSessionFolder``).
//
// Each count of characters is the number of `Character` values, the same unit
// as `String.count`. Thus the start that the answer gives never cuts a
// character in two.

import Foundation

/// The form of the content that the reader gives.
///
/// The raw value is the name of the form in the `format` argument of
/// `tools.web.read`.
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

/// The page that one read downloaded: its file, the facts of the response, and
/// the start of its text.
struct DownloadedPage: Sendable, Equatable {
    /// The file that holds the full converted text of the page, in UTF-8. The
    /// files tools read it.
    let path: URL

    /// The final URL, after each redirect.
    let url: URL

    /// The HTTP status of the final response.
    let status: Int

    /// The media type of the response, in lower case, for example `text/html`.
    let contentType: String

    /// The title of an HTML page in the markdown or the text format, else
    /// `nil`.
    let title: String?

    /// The first characters of the text of the file: all of them, or the
    /// first `maxCharacters`.
    let content: String

    /// The number of characters in the full text of the file.
    let totalCharacters: Int

    /// The number of bytes of the body that the download read.
    let byteCount: Int

    /// The byte limit of the host where the download stopped, thus the page
    /// is not complete; or `nil` when the body is whole.
    let stoppedAtByteLimit: Int?
}

/// Downloads pages, converts them to page files, and gives the start of each.
///
/// Each read makes a request and a new page file. Nothing is kept by URL.
actor WebPageReader {
    /// The media types that the reader converts as HTML.
    static let htmlMediaTypes: Set<String> = ["text/html", "application/xhtml+xml"]

    /// The number of loads that went to the fetcher. The tests read it to
    /// prove that two reads of one URL make two requests.
    private(set) var networkLoadCount = 0

    /// The fetcher that loads each page.
    private let fetcher: WebFetcher

    /// Makes a reader.
    ///
    /// - Parameter fetcher: The fetcher that loads each page.
    init(fetcher: WebFetcher) {
        self.fetcher = fetcher
    }

    /// Downloads a page, writes its page file, and gives the start of its
    /// text.
    ///
    /// - Parameters:
    ///   - url: The URL of the page.
    ///   - format: The form of the content.
    ///   - maxCharacters: The maximum number of characters of the start, or
    ///     `nil` for the whole text. It must be more than zero.
    /// - Returns: The page, or the failure of the load. A non-2xx status is a
    ///   page, not a failure.
    func read(url: URL, format: WebPageFormat, maxCharacters: Int?) async -> Result<DownloadedPage, WebFetchFailure> {
        precondition(maxCharacters.map { $0 > 0 } ?? true, "the size of the start must be more than zero")
        networkLoadCount += 1
        let fetcher = fetcher
        return await fetcher.load(URLRequest(url: url)).flatMap { body in
            fetcher.decodeText(body).flatMap { text in Self.convert(text, of: body, format: format) }
                .flatMap { converted in
                    Self.store(
                        converted, of: body, requestedURL: url, format: format, maxCharacters: maxCharacters,
                        in: fetcher.sessionFolder)
                }
        }
    }

    /// Writes the converted text of a page to a new page file.
    ///
    /// - Parameters:
    ///   - converted: The title and the converted text.
    ///   - body: The body and the facts of its response.
    ///   - requestedURL: The URL that the read asked for. Its host and path
    ///     make the name of the file.
    ///   - format: The form of the content, which gives the extension.
    ///   - maxCharacters: The size of the start, or `nil`.
    ///   - folder: The folder that gets the file.
    /// - Returns: The page, or ``WebFetchFailure/pageNotStored(url:reason:)``
    ///   when the file does not write.
    private static func store(
        _ converted: ConvertedText, of body: FetchedBody, requestedURL: URL, format: WebPageFormat,
        maxCharacters: Int?, in folder: WebSessionFolder
    ) -> Result<DownloadedPage, WebFetchFailure> {
        let name = PageFileName.make(
            for: requestedURL, number: folder.nextPageNumber(),
            extension: format.fileExtension(forContentType: body.contentType))
        do throws(PageFileFailure) {
            let file = try folder.makeFile(Data(converted.text.utf8), named: name)
            let start = maxCharacters.map { String(converted.text.prefix($0)) } ?? converted.text
            return .success(
                DownloadedPage(
                    path: file, url: body.url, status: body.status, contentType: body.contentType,
                    title: converted.title, content: start, totalCharacters: converted.text.count,
                    byteCount: body.bytes.count, stoppedAtByteLimit: body.stoppedAtByteLimit))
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
