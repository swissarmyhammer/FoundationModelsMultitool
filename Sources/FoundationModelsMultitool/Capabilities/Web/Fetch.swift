// `Fetch` — an engine of the `web` noun tool (web.md § "The surface",
// § "Corrections, not throws", and § "Fetch / The pipeline").
//
// The engine is a plain `FoundationModels.Tool` that holds the `WebContext` of
// the web capability, in the pattern of `Capabilities/Files/Read.swift`. No
// registry mounts it as a verb: the `web` noun tool calls it for
// `tools.web.read`.
//
// **A fetch downloads the page to a file.** The verb checks its arguments
// (pipeline step 1), then asks the page reader of the context to download the
// page. The reader writes the converted text to a file in the temporary folder
// of the session (`WebSessionFolder`) and gives its path. The answer is that
// path, the facts of the response (status, content type, byte count, title),
// and the start of the text. To read more, the model reads the file with the
// ordinary read of the files capability, with its windows. The web has no
// window, no offset, no cursor, and no page handle of its own. Two fetches of
// one URL make two requests and two files.
//
// The verb is synchronous and does not conform to `BackgroundTool` (web.md
// § "Decisions", item 3). It has no time limit of its own. It runs as an
// inner `tools.web.*` call of `runCode`, thus the tool-level timeout of that
// call is its one time limit, and the timeout cancels the request.
//
// A non-2xx status is a normal result with the status and the content. A bad
// argument, a network failure, and a type that is not text each stay IN BAND,
// as a `correction`. The verb never throws for them.
//
// The start of the text is the whole text when the call omits `maxCharacters`.
// A value in a snippet uses no tokens of the model, thus a smaller start only
// loses data (task `^f06gyk4`). A direct call of a model gets a start that
// fits in the budget that the host gives (`ToolContext.modelTextBudget`): the
// content then ends with a mark that names the file and the line to read on
// from. The body goes to a file with no size limit. A host can set
// `WebFetchPolicy.maxBytes`, and `notes` tells when the download stopped
// there.

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The arguments of `tools.web.read`: the URL, the format, and the size of the
/// start of the text.
@Generable
struct FetchArguments {
    /// The absolute `http` or `https` URL of the page.
    @Guide(description: "The absolute http or https URL of the page, for example a url from tools.web.search.")
    var url: String

    /// The format name, or `nil` for `markdown`.
    @Guide(description: FetchArguments.formatGuide)
    var format: String?

    /// The maximum number of characters of the content, or `nil` for the full
    /// page.
    ///
    /// The guide carries ``minimumMaxCharacters``, thus a guided generator
    /// cannot write a value that the verb refuses.
    @Guide(
        description:
            "The maximum number of characters of the content. Omit it to get the full page. The whole page is in "
            + "the file whatever you give.",
        .minimum(FetchArguments.minimumMaxCharacters))
    var maxCharacters: Int?
}

extension FetchArguments {

    /// The smallest accepted `maxCharacters`: a content with no character
    /// has no use. The size has no upper end, because the caller selects it.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumMaxCharacters = 1

    /// The guide of `format`. The `read web` operation of ``WebTool`` reads
    /// the same text.
    static let formatGuide =
        "The format of the content: markdown (the default), text with no markdown marks, or raw with no change."
}

/// The result of `tools.web.read`: the file of the downloaded page, the facts
/// of the response, and the start of the text, or the correction that says
/// why there is none.
///
/// `correction` and the page are exclusive. A fetch that gives a page has no
/// correction. A correction has the requested URL, status 0, no path, and no
/// content.
@Generable(
    description:
        "the path of the file that holds the downloaded page, the status, and the start of its text; or the "
        + "correction that says why there is none.")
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

    /// The absolute path of the file that holds the whole page as text, in
    /// the format of the call. Read it with `read file` to read more than
    /// `content`. Empty on a correction.
    var path: String

    /// The number of bytes of the body that the download read.
    var byteCount: Int

    /// The number of characters in the whole text of the file.
    var totalCharacters: Int

    /// The start of the text of the file: all of it, or the part that the
    /// call asked for or that fits in the context of the model.
    var content: String

    /// Facts about the page, for example that the content is the start only,
    /// or that the download stopped at the byte limit, or `nil` when there are
    /// none.
    var notes: [String]?

    /// Why the fetch gave no page, or `nil` when the page stands.
    var correction: String?
}

extension Fetch {
    // MARK: Bounds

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

    /// The note of a content that is only the start of the text of the file.
    ///
    /// - Parameters:
    ///   - shown: The number of characters of the content.
    ///   - total: The number of characters of the file.
    ///   - path: The path of the file.
    /// - Returns: The note.
    private static func startNote(shown: Int, total: Int, path: String) -> String {
        "The content is the first \(shown) of \(total) characters. The whole page is in the file: read file \(path)."
    }

    /// The sentence at the end of a content that was cut to fit in the
    /// context of the model.
    ///
    /// - Parameters:
    ///   - path: The path of the file.
    ///   - line: The line of the file where the cut content stops.
    /// - Returns: The sentence.
    private static func readingOn(path: String, from line: Int) -> String {
        "Read the rest of the page with read file \(path) from line \(line)."
    }

    // MARK: Execution

    /// Checks the arguments, downloads the page to a file, and gives the path
    /// and the start of the text, or the correction that says why there is
    /// none.
    ///
    /// - Parameter arguments: The URL, the format, and the size of the start.
    /// - Returns: The result, or the correction. Nothing here throws for a bad
    ///   argument or a failed fetch. The content fits in the budget of the
    ///   call, when the host gives one.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func call(arguments: FetchArguments) async throws -> FetchResult {
        let budget = ToolContext.current?.modelTextBudget
        let corrective: (String) -> FetchResult = { message in FetchResult.correction(message, url: arguments.url) }
        let result = await request(from: arguments).resolveAsync(corrective: corrective) { request in
            await context.reader.read(url: request.url, format: request.format, maxCharacters: request.maxCharacters)
                .resolve(corrective: corrective) { Self.result(of: $0) }
        }
        return try await Self.fitting(result, in: budget)
    }

    /// The JSON text of a result: what the reader of a direct call gets.
    ///
    /// - Parameter result: The result.
    /// - Returns: The text.
    static func text(of result: FetchResult) -> String {
        result.generatedContent.jsonString
    }

    /// Makes the content of a result fit in the budget of a direct call.
    ///
    /// The mark of the cut counts UTF-16 units of the content. It names the
    /// line of the file where the cut content stops, thus `read file` reads
    /// on from it.
    ///
    /// - Parameters:
    ///   - result: The full result.
    ///   - budget: The budget of the call, or `nil` for no limit.
    /// - Returns: The result for the reader of the call.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    private static func fitting(_ result: FetchResult, in budget: ModelTextBudget?) async throws -> FetchResult {
        try await ModelTextRoom.fit(result, in: budget) { room in
            // A result with no path is a correction: it has no content to cut.
            guard !result.path.isEmpty, try await !room.holds(text(of: result)) else { return result }
            let part = ModelTextRoom.Part(text: result.content) {
                readingOn(path: result.path, from: line(after: $0, in: result.content))
            }
            let texts = try await room.fitting([part]) { text(of: showing($0[0], of: result)) }
            return showing(texts[0], of: result)
        }
    }

    /// The result with the content that fits.
    ///
    /// - Parameters:
    ///   - text: The content that fits.
    ///   - result: The full result.
    /// - Returns: The result. A cut content ends with the mark of the cut.
    private static func showing(_ text: ModelTextRoom.Fitted, of result: FetchResult) -> FetchResult {
        guard text.isCut else { return result }
        var shown = result
        shown.content = text.text
        return shown
    }

    /// The 1-based line of the file where the reading goes on after a place of
    /// the content.
    ///
    /// The lines are the lines of `read file`: ``FileLines/splitLines(_:)``,
    /// which ends a line at `\n`, `\r\n` or a lone `\r`. A place between the
    /// `\r` and the `\n` of one `\r\n` is inside that line end.
    ///
    /// - Parameters:
    ///   - end: The place, in UTF-16 units of the content.
    ///   - content: The content, which is the start of the file.
    /// - Returns: The number of lines that end before the place, plus 1.
    private static func line(after end: Int, in content: String) -> Int {
        let utf16 = content.utf16
        let place = utf16.index(utf16.startIndex, offsetBy: min(end, utf16.count))
        let shown = String(content[..<place])
        var ended = FileLines.splitLines(shown).count { !$0.terminator.isEmpty }
        if shown.hasSuffix("\r"), content[place...].hasPrefix("\n") { ended -= 1 }
        return ended + 1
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
        if let message = Self.maxCharactersBound.violation(arguments.maxCharacters) {
            return .failure(CorrectiveRejection(correctiveMessage: message))
        }
        return .success(PageRequest(url: url, format: format, maxCharacters: arguments.maxCharacters))
    }

    /// Reads an absolute `http` or `https` URL with a host.
    ///
    /// URL schemes are not case-sensitive, thus `HTTPS://` is also correct.
    ///
    /// This is the one URL rule of the web capability. The member is
    /// `internal`, not `private`, because the `url` of a URL-mode
    /// `elicitation/create` of an MCP server uses the same rule, and the integration tests also use it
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

    /// Makes the result of one downloaded page.
    ///
    /// - Parameter page: The page.
    /// - Returns: The result, with the notes of a start that is not the whole
    ///   text and of a body that stopped at the byte limit of the host.
    private static func result(of page: DownloadedPage) -> FetchResult {
        let path = page.path.path
        let notes =
            (page.content.count < page.totalCharacters
                ? [startNote(shown: page.content.count, total: page.totalCharacters, path: path)] : [])
            + (page.stoppedAtByteLimit.map { [truncationNote(byteLimit: $0)] } ?? [])
        return FetchResult(
            url: page.url.absoluteString, status: page.status, contentType: page.contentType, title: page.title,
            path: path, byteCount: page.byteCount, totalCharacters: page.totalCharacters, content: page.content,
            notes: notes.isEmpty ? nil : notes, correction: nil)
    }
}

/// One checked request of the page reader.
private struct PageRequest {
    /// The absolute `http` or `https` URL of the page.
    let url: URL

    /// The form of the content.
    let format: WebPageFormat

    /// The maximum number of characters of the content, or `nil` for the
    /// whole text.
    let maxCharacters: Int?
}

/// Fetches one URL: downloads the page to a file of the session, and gives the
/// path, the facts of the response, and the start of the text as markdown, text,
/// or raw content.
///
/// A non-2xx page is a result with its status. A bad argument and a failed fetch each come back
/// as a `correction`, not as an error. Each call downloads the page again: there
/// is no cache. To read more of the page, read the file with `read file`.
struct Fetch: Tool {
    /// The name of this engine. No registry mounts it as a verb: it does the
    /// work of `tools.web.read`.
    let name = "fetch"

    /// The usage instructions, as the model reads them.
    let description = """
        fetch downloads one web page to a file and gives the path of the file. Use it to read a page whose \
        URL you have, for example a url from tools.web.search. The normal pattern is tools.web.search then \
        tools.web.read in one snippet. Promise.all reads pages in parallel, for example await \
        Promise.all(urls.map(url => tools.web.read({ url, limit: 5000 }))). url must be an \
        absolute http or https URL. format is markdown (the default), text, or raw. The content \
        is the full page when you omit maxCharacters. A direct call cuts a content that does not fit \
        in your context. The whole page is in the file at path, whatever the content shows: read more \
        of it with tools.files.read of that path, with its windows. Each call downloads the page again. \
        A page with a status that is not 2xx is \
        still a result: read status and content. notes tell when the download stopped at the byte \
        limit. A bad argument, a failed download, or a type that is not text \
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
