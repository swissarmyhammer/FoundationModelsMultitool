// `Fetch` — the `tools.web.fetch` verb (web.md § "The surface",
// § "Corrections, not throws", and § "Fetch / The pipeline").
//
// The verb is a plain `FoundationModels.Tool` that holds the `WebContext` of
// the web capability, in the pattern of `Capabilities/Files/Read.swift`. The
// capability supplies the noun, thus the verb's `name` is the bare `fetch`
// and the surface path renders as `tools.web.fetch`.
//
// The verb checks its arguments (pipeline step 1), then asks the page reader
// of the context for one window of the page. The reader does the guard, the
// request, the body, the conversion, the page file, and the window. The verb
// is synchronous and does not conform to `BackgroundTool` (web.md
// § "Decisions", item 3).
//
// The verb has no time limit of its own. It runs as an inner `tools.web.*`
// call of `runCode`, thus the tool-level timeout of that call is its one time
// limit, and the timeout cancels the request.
//
// A non-2xx status is a normal result with the status and the content. A bad
// argument, a guard refusal, a network failure, and a type that is not text
// each stay IN BAND, as a `correction`. The verb never throws for them.
//
// A fetch in a snippet that omits `maxCharacters` gives the full page: a value
// in a snippet uses no tokens of the model, thus a smaller window only loses
// data (task `^f06gyk4`). The body goes to a file with no size limit. A host
// can set `WebFetchPolicy.maxBytes`, and `notes` tells when the download
// stopped there. A host can also mount the verb directly on a session, through
// `WebCapability.tools`. A model then reads the result, and the content fits
// in the budget that the host gives (`ToolContext.modelTextBudget`).
// `nextOffset` is then the offset of the rest.
//
// Each fetch by URL downloads the page: there is no cache. The result names
// the page file of that download in `page`. A call that gives `page` back with
// `nextOffset` reads the next window from that file, with no download.

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The arguments of `tools.web.fetch`: the URL, the format, and the window.
@Generable
struct FetchArguments {
    /// The absolute `http` or `https` URL of the page.
    @Guide(description: "The absolute http or https URL of the page, for example a url from tools.web.search.")
    var url: String

    /// The format name, or `nil` for `markdown`.
    @Guide(description: FetchArguments.formatGuide)
    var format: String?

    /// The character offset of the window, or `nil` for 0.
    ///
    /// The guide carries ``minimumOffset``, thus a guided generator cannot
    /// write a negative offset.
    @Guide(
        description: "The character offset of the window. Omit it to start at 0. Use nextOffset to read on.",
        .minimum(FetchArguments.minimumOffset))
    var offset: Int?

    /// The maximum number of characters in the window, or `nil` for the full
    /// page.
    ///
    /// The guide carries ``minimumMaxCharacters``, thus a guided generator
    /// cannot write a value that the verb refuses.
    @Guide(
        description:
            "The maximum number of characters in the window. Omit it to get the full page.",
        .minimum(FetchArguments.minimumMaxCharacters))
    var maxCharacters: Int?

    /// The page handle of an earlier result, or `nil` to download the page.
    @Guide(
        description:
            "The page of an earlier result of the same url and format. Give it with nextOffset to read the next "
            + "window with no new download. Omit it to download the page.")
    var page: String?
}

extension FetchArguments {

    /// The smallest accepted `offset`: the first character of the page. The
    /// offset has no upper end.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumOffset = 0

    /// The smallest accepted `maxCharacters`: a window with no character has
    /// no use, and its `nextOffset` does not move. The size has no upper end,
    /// because the caller selects it.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumMaxCharacters = 1

    /// The guide of `format`. The `read web` operation of ``WebTool`` reads
    /// the same text.
    static let formatGuide =
        "The format of the content: markdown (the default), text with no markdown marks, or raw with no change."
}

/// The result of `tools.web.fetch`: one window of the page, or the
/// correction that says why there is none.
///
/// `correction` and the page are exclusive. A fetch that gives a page has no
/// correction. A correction has the requested URL, status 0, and no content.
@Generable(description: "one window of the fetched page, or the correction that says why there is none.")
struct FetchResult {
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

    /// The characters of the window of the converted content.
    var content: String

    /// The number of characters in the full converted content.
    var totalCharacters: Int

    /// The `offset` of the next window, or `nil` at the end of the page.
    var nextOffset: Int?

    /// The handle of the page file of this download. A call with this `page`
    /// and ``nextOffset`` reads the next window with no new download. `nil`
    /// on a correction.
    var page: String?

    /// Facts about the page, for example that the download stopped at the
    /// byte limit, or `nil` when there are none.
    var notes: [String]?

    /// Why the fetch gave no page, or `nil` when the page stands.
    var correction: String?
}

extension Fetch {
    // MARK: Bounds

    /// The bound on `offset`: a character offset of
    /// ``FetchArguments/minimumOffset`` or more.
    private static let offsetBound = BoundParameter(
        parameterName: "offset", typeDescription: "character offset", minimum: FetchArguments.minimumOffset)

    /// The bound on `maxCharacters`: a character count of
    /// ``FetchArguments/minimumMaxCharacters`` or more.
    private static let maxCharactersBound = BoundParameter(
        parameterName: "maxCharacters", typeDescription: "character count",
        minimum: FetchArguments.minimumMaxCharacters)

    /// The URL schemes that the verb fetches.
    private static let fetchSchemes: Set<String> = ["http", "https"]

    // MARK: Corrective messages

    /// The correction for an unknown `format`, with the accepted names.
    private static let formatCorrection = EnumParameter.unknownValueMessage(
        validNames: WebPageFormat.allCases.map(\.rawValue), parameterName: "format")

    /// The correction for a `url` that is not an absolute `http` or `https`
    /// URL.
    ///
    /// - Parameter url: The rejected value.
    /// - Returns: The correction, with the value at the end.
    private static func urlCorrection(_ url: String) -> String {
        "The `url` parameter must be an absolute http or https URL: \(url)"
    }

    /// The note of a body that stopped at the byte limit of the host.
    ///
    /// - Parameter byteLimit: The byte limit where the body stopped.
    /// - Returns: The note.
    private static func truncationNote(byteLimit: Int) -> String {
        "The download stopped at \(byteLimit) bytes. The page is not complete."
    }

    // MARK: Execution

    /// Checks the arguments, fetches the page, and gives one window of it, or
    /// the correction that says why there is none.
    ///
    /// - Parameter arguments: The URL, the format, and the window.
    /// - Returns: The window, or the correction. Nothing here throws for a bad
    ///   argument or a failed fetch. The content fits in the budget of the
    ///   call, when the host gives one.
    func call(arguments: FetchArguments) async throws -> FetchResult {
        try await window(arguments, paging: Self.offsetPaging)
    }

    /// The paging of this verb: the mark of a cut names `offset` and `page`,
    /// and the reader of the call gets the JSON text of the result.
    private static let offsetPaging = FetchPaging(
        readingOn: { page, offset in "Call \(verb) with offset \(offset) and page \(page.text) to read on." },
        text: { result in result.generatedContent.jsonString })

    /// Checks the arguments, fetches the page, and gives one window of it, or
    /// the correction that says why there is none. The content of a direct
    /// call fits in the budget of the call, as `paging` gives the result to
    /// its reader.
    ///
    /// ``call(arguments:)`` gives the paging of this verb. The `read web`
    /// operation of ``WebTool`` gives its own paging, whose mark names a
    /// cursor.
    ///
    /// - Parameters:
    ///   - arguments: The URL, the format, and the window.
    ///   - paging: The sentence of the mark of a cut, and the text that the
    ///     reader of the call gets.
    /// - Returns: The window, or the correction. Nothing here throws for a bad
    ///   argument or a failed fetch.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func window(_ arguments: FetchArguments, paging: FetchPaging) async throws -> FetchResult {
        let budget = ToolContext.current?.modelTextBudget
        let corrective: (String) -> FetchResult = { message in Self.corrective(message, url: arguments.url) }
        let result = await request(from: arguments).resolveAsync(corrective: corrective) { request in
            await read(request).resolve(corrective: corrective) { Self.result(of: $0) }
        }
        return try await Self.fitting(result, from: arguments.offset ?? 0, in: budget, paging: paging)
    }

    /// Reads the window of a checked request: from the page file of its
    /// handle, or from a new download when it has none.
    ///
    /// - Parameter request: The checked request.
    /// - Returns: The window, or the failure.
    private func read(_ request: PageRequest) async -> Result<PageWindow, WebFetchFailure> {
        guard let page = request.page else {
            return await context.reader.read(
                url: request.url, format: request.format, offset: request.offset,
                maxCharacters: request.maxCharacters)
        }
        return await context.reader.read(
            page: page, url: request.url, format: request.format, offset: request.offset,
            maxCharacters: request.maxCharacters)
    }

    /// Makes the content of a window fit in the budget of a direct call.
    ///
    /// The mark of the cut counts UTF-16 units of the window. The `offset` of
    /// this verb counts characters of the page, thus the sentence in the mark
    /// and `nextOffset` give the character offset.
    ///
    /// - Parameters:
    ///   - result: The full result.
    ///   - offset: The character offset of the window.
    ///   - budget: The budget of the call, or `nil` for no limit.
    ///   - paging: The sentence of the mark, and the text that must fit.
    /// - Returns: The result for the reader of the call.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    private static func fitting(
        _ result: FetchResult, from offset: Int, in budget: ModelTextBudget?, paging: FetchPaging
    ) async throws -> FetchResult {
        try await ModelTextRoom.fit(result, in: budget) { room in
            // A result with no page is a correction: it has no content to cut.
            guard try await !room.holds(paging.text(result)), let page = result.page.map(WebPageHandle.init(text:))
            else { return result }
            let part = ModelTextRoom.Part(text: result.content) {
                paging.readingOn(page, pageOffset(of: $0, in: result, from: offset))
            }
            let texts = try await room.fitting([part]) {
                paging.text(showing($0[0], of: result, from: offset))
            }
            return showing(texts[0], of: result, from: offset)
        }
    }

    /// The result with the content that fits.
    ///
    /// - Parameters:
    ///   - text: The content that fits.
    ///   - result: The full result.
    ///   - offset: The character offset of the window.
    /// - Returns: The result. A cut content changes `nextOffset`.
    private static func showing(
        _ text: ModelTextRoom.Fitted, of result: FetchResult, from offset: Int
    ) -> FetchResult {
        guard text.isCut else { return result }
        var shown = result
        shown.content = text.text
        shown.nextOffset = pageOffset(of: text.end, in: result, from: offset)
        return shown
    }

    /// The character offset in the page of a place in a window.
    ///
    /// - Parameters:
    ///   - end: The place, in UTF-16 units of the window.
    ///   - result: The full result, whose content is the window.
    ///   - offset: The character offset of the window.
    /// - Returns: The character offset.
    private static func pageOffset(of end: Int, in result: FetchResult, from offset: Int) -> Int {
        let content = result.content
        return offset + content[..<String.Index(utf16Offset: end, in: content)].count
    }

    /// Checks the arguments and makes the request of the reader.
    ///
    /// The checks run in the order of the arguments and stop at the first
    /// failure, because a correction is one message.
    ///
    /// - Parameter arguments: The arguments of the call.
    /// - Returns: The request, or the rejection with its correction.
    private func request(from arguments: FetchArguments) -> Result<PageRequest, CorrectiveRejection> {
        guard let url = Self.httpURL(arguments.url) else {
            return .failure(CorrectiveRejection(correctiveMessage: Self.urlCorrection(arguments.url)))
        }
        guard let format = WebPageFormat(rawValue: (arguments.format ?? WebPageFormat.markdown.rawValue).lowercased())
        else {
            return .failure(CorrectiveRejection(correctiveMessage: Self.formatCorrection))
        }
        let bounds = [
            Self.offsetBound.violation(arguments.offset),
            Self.maxCharactersBound.violation(arguments.maxCharacters)
        ]
        if let message = bounds.compactMap({ $0 }).first {
            return .failure(CorrectiveRejection(correctiveMessage: message))
        }
        return .success(
            PageRequest(
                url: url, format: format, offset: arguments.offset ?? 0,
                maxCharacters: arguments.maxCharacters, page: arguments.page.map(WebPageHandle.init(text:))))
    }

    /// Reads an absolute `http` or `https` URL with a host.
    ///
    /// URL schemes are not case-sensitive, thus `HTTPS://` is also correct.
    ///
    /// This is the one URL rule of the web capability. The member is
    /// `internal`, not `private`, because the `url` of an `elicit()` request
    /// object and the `url` of a URL-mode `elicitation/create` of an MCP
    /// server use the same rule, and the integration tests also use it
    /// (through `@testable import`) to check the URL of a fetched page.
    ///
    /// - Parameter text: The value of `url`.
    /// - Returns: The URL, or `nil` when the text is not an absolute `http` or
    ///   `https` URL with a host.
    static func httpURL(_ text: String) -> URL? {
        guard let url = URL(string: text),
            let scheme = url.scheme?.lowercased(),
            fetchSchemes.contains(scheme),
            url.host()?.isEmpty == false
        else { return nil }
        return url
    }

    /// Makes the result of one window.
    ///
    /// - Parameter window: The window of the page.
    /// - Returns: The result, with the truncation note when the body stopped
    ///   at the byte limit of the host.
    private static func result(of window: PageWindow) -> FetchResult {
        FetchResult(
            url: window.url.absoluteString, status: window.status, contentType: window.contentType,
            title: window.title, content: window.content, totalCharacters: window.totalCharacters,
            nextOffset: window.nextOffset, page: window.page.text,
            notes: window.stoppedAtByteLimit.map { [truncationNote(byteLimit: $0)] }, correction: nil)
    }

    /// A result that holds only a correction: the requested URL, status 0,
    /// and no content.
    ///
    /// - Parameters:
    ///   - message: The correction that the model reads and acts on.
    ///   - url: The requested URL text.
    /// - Returns: The corrective result.
    private static func corrective(_ message: String, url: String) -> FetchResult {
        FetchResult(
            url: url, status: 0, contentType: "", title: nil, content: "", totalCharacters: 0, nextOffset: nil,
            page: nil, notes: nil, correction: message)
    }
}

/// How a read of a page tells its reader where the rest of the page starts.
///
/// `tools.web.fetch` names the page handle and the character offset of the
/// rest. The `read web` operation of ``WebTool`` names a cursor that holds the
/// same handle and offset.
struct FetchPaging: Sendable {
    /// The sentence at the end of a cut content, from the page handle and
    /// the character offset of the rest of the page.
    let readingOn: @Sendable (_ page: WebPageHandle, _ offset: Int) -> String

    /// The text that the reader of the call gets for a result. A cut keeps
    /// this text in the budget of the call.
    let text: @Sendable (FetchResult) -> String
}

/// One checked request of the page reader.
private struct PageRequest {
    /// The absolute `http` or `https` URL of the page.
    let url: URL

    /// The form of the content.
    let format: WebPageFormat

    /// The character offset of the window.
    let offset: Int

    /// The maximum number of characters in the window, or `nil` to read to
    /// the end of the page.
    let maxCharacters: Int?

    /// The handle of the page file to read, or `nil` to download the page.
    let page: WebPageHandle?
}

/// Fetches one URL, and gives the page as markdown, text, or raw content, in
/// windows.
///
/// ```swift
/// // In a snippet the model writes:
/// //   const page = await tools.web.fetch({ url: "https://www.swift.org/", maxCharacters: 5000 });
/// ```
///
/// The guard refuses a private, loopback, or local address. A non-2xx page is
/// a result with its status. A bad argument and a failed fetch each come back
/// as a `correction`, not as an error. Each call with no `page` downloads the
/// page. A call with the `page` of a result reads another window of that page
/// file, with no new download.
struct Fetch: Tool {
    /// The verb that this tool renders as, after the web noun:
    /// `tools.web.fetch`.
    let name = Fetch.verb

    /// The text of ``name``, which the mark of a cut also names.
    private static let verb = "fetch"

    /// The usage instructions, as the model reads them.
    let description = """
        fetch downloads one web page and gives its content. Use it to read a page whose URL you \
        have, for example a url from tools.web.search. The normal pattern is tools.web.search then \
        tools.web.fetch in one snippet. Promise.all fetches pages in parallel, for example await \
        Promise.all(urls.map(url => tools.web.fetch({ url, maxCharacters: 5000 }))). url must be an \
        absolute http or https URL. format is markdown (the default), text, or raw. The content \
        is the full page when you omit maxCharacters. A direct call cuts a content that does not fit \
        in your context. nextOffset is the offset of the next window, or null at \
        the end of the page. Give page and nextOffset of a result to read the next window with no new \
        download. A page with a status that is not 2xx is \
        still a result: read status and content. notes tell when the download stopped at the byte \
        limit. A bad argument, a refused address, a failed download, or a type that is not text \
        comes back as a correction rather than as an error — read it, correct the call, and ask \
        again.
        """

    /// The web context that this verb fetches with, which the web capability
    /// owns.
    ///
    /// The compiler-synthesized memberwise initializer needs only this
    /// property, thus the capability makes the verb as `Fetch(context:)`.
    let context: WebContext
}
