// The `read web` operation of the `web` tool: the `fetch` verb of the web
// capability, with the standard `limit` in place of `maxCharacters`.
//
// The operation downloads the page to a file of the session and answers with
// the path of that file and the start of its text (a ``FetchResult``). It has
// no cursor: to read more of the page, the model reads the file with the
// `read file` operation of the files capability, with its windows.

import FoundationModels
import FoundationModelsExtras
import Operations

/// Downloads one web page to a file (`read web`, also `fetch web` and
/// `open web`).
@Generable
@Operation(
    verb: "read", noun: "web",
    description: """
        Download one web page whose url you have, for example a url from search web, to a file. Gives the path of \
        the file, the status, and the content of the page as markdown, text or raw: the whole page when you omit \
        limit; a page that does not fit in your context is cut. The whole page is in the file: read the rest with \
        read file of that path. A page with a status that is not 2xx is still a result: read status and content.
        """,
    isReadOnly: true, exposure: .tool)
struct ReadWeb {
    /// The URL of the page.
    @Guide(description: "The absolute http or https url of the page, for example a url from search web.")
    var url: String

    /// The format name.
    @Guide(description: FetchArguments.formatGuide)
    var format: String?

    /// The most characters of the content.
    @Guide(
        description:
            "Optional. The most characters of the content. Omit it to get the whole page. The whole page is in the "
            + "file whatever you give.")
    var limit: Int?
}

extension ReadWeb {
    /// The bound on `limit`: the bound of `maxCharacters` of the `fetch`
    /// verb, with the name of this parameter.
    private static let limitBound = BoundParameter(
        parameterName: "limit", typeDescription: "character count", minimum: FetchArguments.minimumMaxCharacters)

    /// Downloads the page and gives its path and its start.
    ///
    /// - Parameter context: The web context of the tool.
    /// - Returns: The JSON text of the ``FetchResult``, which fits in the
    ///   budget of a direct call, or of the correction.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func execute(in context: WebContext) async throws -> String {
        if let message = Self.limitBound.violation(limit) {
            return Fetch.text(of: FetchResult.correction(message, url: url))
        }
        let arguments = FetchArguments(url: url, format: format, maxCharacters: limit)
        return Fetch.text(of: try await Fetch(context: context).call(arguments: arguments))
    }
}

extension FetchResult {
    /// A result that holds only a correction: the requested URL, status 0,
    /// and no path and no content.
    ///
    /// - Parameters:
    ///   - message: The correction.
    ///   - url: The requested URL.
    /// - Returns: The result.
    static func correction(_ message: String, url: String) -> FetchResult {
        FetchResult(
            url: url, status: 0, contentType: "", title: nil, path: "", byteCount: 0, totalCharacters: 0,
            content: "", notes: nil, correction: message)
    }
}
