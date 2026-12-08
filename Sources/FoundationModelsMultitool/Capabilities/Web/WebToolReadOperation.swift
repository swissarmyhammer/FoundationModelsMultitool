// The `read web` operation of the `web` tool: the `fetch` verb of the web
// capability, with the standard `limit` and `cursor` in place of
// `maxCharacters` and `offset`.
//
// The cursor is opaque. It is an Extras `PageCursor` whose list is the URL and
// the format of the call, and whose place is the character offset of the next
// part of the page. Thus a cursor names the page and the next part of it, and
// a cursor of another page or of another format is refused with
// `INVALID_CURSOR`.

import FoundationModels
import FoundationModelsExtras
import Operations

/// One part of a page of `read web`, or the correction that says why there is
/// none.
///
/// The fields are those of the result of the `fetch` verb, with `nextCursor`
/// in place of `nextOffset`.
@Generable(description: "one part of a web page, or the correction that says why there is none.")
struct WebReadPage {
    /// The final URL, after the redirects. On a correction, the requested
    /// URL.
    var url: String

    /// The HTTP status. A non-2xx status is a result, not a correction. 0 on
    /// a correction.
    var status: Int

    /// The media type from the response, for example `text/html`. Empty on a
    /// correction.
    var contentType: String

    /// The title of an HTML page, or `nil`.
    var title: String?

    /// The characters of the part of the converted content.
    var content: String

    /// The number of characters in the full converted content.
    var totalCharacters: Int

    /// The cursor of the next part, or `nil` at the end of the page.
    var nextCursor: String?

    /// Facts about the page, for example that the download stopped at the
    /// byte limit, or `nil` when there are none.
    var notes: [String]?

    /// Why the read gave no page, or `nil` when the page stands.
    var correction: String?
}

/// Reads one web page (`read web`, also `fetch web` and `open web`).
@Generable
@Operation(
    verb: "read", noun: "web",
    description: """
        Read one web page whose url you have, for example a url from search web. Gives the content of the page as \
        markdown, text or raw, then the cursor of the next part. The content is the whole page when you omit limit; \
        a page that does not fit in your context is cut, and the cursor reads on. A page with a status that is not \
        2xx is still a result: read status and content.
        """,
    isReadOnly: true)
struct ReadWeb {
    /// The URL of the page.
    @Guide(description: "The absolute http or https url of the page, for example a url from search web.")
    var url: String

    /// The format name.
    @Guide(description: FetchArguments.formatGuide)
    var format: String?

    /// The most characters of the part.
    @Guide(description: "Optional. The most characters of the part. Omit it to get the whole page.")
    var limit: Int?

    /// The cursor of the part.
    @Guide(description: "Optional. The nextCursor of the part before, from a read of the same url and format.")
    var cursor: String?
}

extension ReadWeb {
    /// The bound on `limit`: the bound of `maxCharacters` of the `fetch`
    /// verb, with the name of this parameter.
    private static let limitBound = BoundParameter(
        parameterName: "limit", typeDescription: "character count", minimum: FetchArguments.minimumMaxCharacters)

    /// Reads the part of the page that the cursor names.
    ///
    /// - Parameter context: The web context of the tool.
    /// - Returns: The JSON text of the part, which fits in the budget of a
    ///   direct call, or of the correction.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func execute(in context: WebContext) async throws -> String {
        let offset: Int?
        do throws(PageError) {
            offset = try cursor.map(characterOffset(of:))
        } catch {
            return Self.text(of: Self.correction(error.correctionText, url: url))
        }
        if let message = Self.limitBound.violation(limit) {
            return Self.text(of: Self.correction(message, url: url))
        }
        let arguments = FetchArguments(url: url, format: format, offset: offset, maxCharacters: limit)
        let paging = Self.paging(of: url, in: pageList)
        return paging.text(try await Fetch(context: context).window(arguments, paging: paging))
    }

    /// The identity of the list of the parts of the page: the URL and the
    /// format of the call. The format changes the characters of the content,
    /// thus an offset of one format is not an offset of another.
    var pageList: PageList {
        PageList("readWeb", parts: [url, "format=\((format ?? WebPageFormat.markdown.rawValue).lowercased())"])
    }

    /// The character offset that a cursor names.
    ///
    /// - Parameter text: The cursor text.
    /// - Returns: The offset.
    /// - Throws: ``PageError/invalidCursor`` for a text that is not a cursor,
    ///   a cursor of another url or format, and a place that is not an offset
    ///   of 0 or more.
    private func characterOffset(of text: String) throws(PageError) -> Int {
        guard let cursor = PageCursor(parsing: text), cursor.list == pageList.key,
            case .integer(let place) = cursor.orderValue,
            place >= FetchArguments.minimumOffset, let offset = Int(exactly: place)
        else {
            throw .invalidCursor
        }
        return offset
    }

    /// The paging of a read of a page: the mark of a cut names the cursor of
    /// the rest, and the reader gets the JSON text of the part.
    ///
    /// - Parameters:
    ///   - url: The URL of the call, which each cursor names.
    ///   - list: The list of the call.
    /// - Returns: The paging.
    private static func paging(of url: String, in list: PageList) -> FetchPaging {
        FetchPaging(
            readingOn: { offset in "Call read web with cursor \(cursor(of: url, at: offset, in: list)) to read on." },
            text: { result in text(of: part(of: result, url: url, in: list)) })
    }

    /// The cursor of a part of a page.
    ///
    /// - Parameters:
    ///   - url: The URL of the call.
    ///   - offset: The character offset of the part.
    ///   - list: The list of the call.
    /// - Returns: The cursor text.
    private static func cursor(of url: String, at offset: Int, in list: PageList) -> String {
        PageCursor(id: url, orderValue: .integer(Int64(offset)), list: list.key).text
    }

    /// The part of a result of the `fetch` verb.
    ///
    /// - Parameters:
    ///   - result: The result.
    ///   - url: The URL of the call, which the next cursor names.
    ///   - list: The list of the call.
    /// - Returns: The part.
    private static func part(of result: FetchResult, url: String, in list: PageList) -> WebReadPage {
        WebReadPage(
            url: result.url, status: result.status, contentType: result.contentType, title: result.title,
            content: result.content, totalCharacters: result.totalCharacters,
            nextCursor: result.nextOffset.map { cursor(of: url, at: $0, in: list) }, notes: result.notes,
            correction: result.correction)
    }

    /// A part that holds only a correction: the requested URL, status 0, and
    /// no content.
    ///
    /// - Parameters:
    ///   - message: The correction.
    ///   - url: The requested URL.
    /// - Returns: The part.
    private static func correction(_ message: String, url: String) -> WebReadPage {
        WebReadPage(url: url, status: 0, contentType: "", content: "", totalCharacters: 0, correction: message)
    }

    /// The JSON text of a part.
    ///
    /// - Parameter part: The part.
    /// - Returns: The text.
    private static func text(of part: WebReadPage) -> String {
        part.generatedContent.jsonString
    }
}
