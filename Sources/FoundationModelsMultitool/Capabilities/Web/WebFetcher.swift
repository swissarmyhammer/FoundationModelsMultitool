// `WebFetcher` — the HTTP layer of the web capability (web.md § "Fetch / The
// pipeline", steps 2 to 6, and § "Security").
//
// Each network request of the capability goes through one `WebFetcher`. The
// fetcher checks the URL with `WebAddressGuard`. It sends the request on one
// `URLSession` that keeps no cookies and no cache. It checks each redirect hop
// with the guard. It stops a redirect loop, and it stops after
// `WebFetchPolicy.maxRedirects` hops. It writes the body to a file of
// `WebFetchPolicy.pageDirectory`. `decodeText(_:)` then decodes a text body
// with its charset.
//
// **The body goes to a file, with no size limit.** This is the decision of
// the user (2026-12-07): "No limit, to a file". The download loop reads the
// cancel of its task at each byte. Thus a stop of the run ends a body that
// never ends. A fetch that fails or is cancelled removes its file. The other
// files end with the session: the end of the fetcher removes its page folder.
// A host can set `WebFetchPolicy.maxBytes`, and the fetch then stops there.
//
// The fetcher has no clock. The one time limit of a request is the tool-level
// timeout of the `runCode` call (`MultiTool.timeout(from:)`): when it fires,
// it cancels the task of the call, and the cancel stops the request. Thus the
// session and each request have no timer that can fire before it.
//
// A failure is a correction in the files vocabulary (`CorrectiveResult.swift`).
// The fetcher does not throw. A non-2xx status is not a failure: the caller
// gets the status and the body.
//
// The redirect hook, `RedirectCheck`, is in `WebAddressGuard.swift`, beside
// the guard that it calls (web.md § "Files to add or change").

import Foundation

/// The body of a response, and the facts about the response that the web
/// capability uses.
struct FetchedBody: Sendable, Equatable {
    /// The final URL, after each redirect.
    let url: URL

    /// The HTTP status of the final response.
    let status: Int

    /// The media type of the response, in lower case and with no parameters,
    /// for example `text/html`.
    let contentType: String

    /// The `charset` parameter of the content type, in lower case, or `nil`
    /// when the response gives none.
    let charset: String?

    /// The body bytes that the fetcher read, from the body file in its page
    /// folder. The file stays until the session ends. The end of the fetcher
    /// removes its page folder.
    let bytes: Data

    /// The byte limit of the host where the fetcher stopped the body, or
    /// `nil` when the body is whole.
    let stoppedAtByteLimit: Int?

    /// The `Retry-After` header of the final response, as the response gives
    /// it, or `nil` when the response has none. The fetcher has no clock,
    /// thus it does not read the time in the header; the search chain does
    /// (``ProviderCooldowns/cooldown(forRetryAfter:at:)``).
    let retryAfter: String?
}

/// A failure of the fetcher, with the correction for the model.
///
/// It is an `Error` only so it can be a `Result` failure. The fetcher never
/// throws it.
enum WebFetchFailure: CorrectiveFailure, Equatable, Sendable {
    /// The guard refused the URL of the request or of a redirect hop.
    case refused(WebGuardRefusal)

    /// The request made more redirect hops than the limit.
    case tooManyRedirects(url: String, limit: Int)

    /// A redirect hop went back to a URL of the chain: a loop (RFC 9110,
    /// section 15.4).
    case redirectLoop(url: String, repeated: String)

    /// The request failed before a response came, for example because the
    /// host did not accept the connection, or because the task of the call
    /// was cancelled.
    case network(url: String, reason: String)

    /// The media type of the response is not text.
    case notText(contentType: String)

    /// The HTML converter could not read the page.
    case unconvertible(url: String, reason: String)

    /// The page file of a response could not be written.
    case pageNotStored(url: String, reason: String)

    /// No read of this session gave this page handle.
    case unknownPage(page: String)

    /// The page handle names the page of another URL or of another format.
    /// The failure names the URL and the format of that page.
    case otherPage(page: String, url: String, format: String)

    /// The page file of a page handle does not read, for example because a
    /// person removed it.
    case unreadablePage(page: String, reason: String)

    /// The correction that tells the model what went wrong.
    var correctiveMessage: String {
        switch self {
        case .refused(let refusal):
            refusal.correctiveMessage
        case .tooManyRedirects(let url, let limit):
            "The request made more than \(limit) redirects: \(url)"
        case .redirectLoop(let url, let repeated):
            "The request redirects in a loop back to \(repeated): \(url)"
        case .network(let url, let reason):
            "The request to \(url) failed: \(reason)"
        case .notText(let contentType):
            "The content type is not text: \(contentType). fetch reads text, HTML, JSON, and XML."
        case .unconvertible(let url, let reason):
            "The page at \(url) could not be converted: \(reason)"
        case .pageNotStored(let url, let reason):
            "The page at \(url) could not be stored in a file: \(reason). Correct this cause on the computer, "
                + "and read the url again."
        case .unknownPage(let page):
            "No read of this session gave the page \(page). Use the page, or the cursor, of the result whose next "
                + "part you read, or read the url again with no page and no cursor."
        case .otherPage(let page, let url, let format):
            "The page \(page) holds \(url) in the \(format) format. Use that url and that format with it, or read "
                + "the url again with no page and no cursor."
        case .unreadablePage(let page, let reason):
            "The file of the page \(page) does not read: \(reason). Read the url again with no page and no cursor."
        }
    }
}

/// Sends the requests of the web capability, with the guard, the redirect
/// limit, and the byte limit.
///
/// The fetcher makes one `URLSession` that sends no cookies, keeps no cookies,
/// has no URL cache, and has no timer.
final class WebFetcher: Sendable {
    /// The request header that names the client program.
    static let userAgentHeader = "User-Agent"

    /// The response header that gives the media type of the body.
    static let contentTypeHeader = "Content-Type"

    /// The response header that tells how long to wait before the next
    /// request (RFC 9110, section 10.2.3).
    static let retryAfterHeader = "Retry-After"

    /// The media type parameter that names the character encoding.
    static let charsetParameter = "charset"

    /// The media type of a response that gives no content type (RFC 9110,
    /// section 8.3).
    static let unknownContentType = "application/octet-stream"

    /// The media types, other than `text/*`, whose body is text.
    static let textMediaTypes: Set<String> = ["application/json", "application/xml"]

    /// The start of each media type whose body is text.
    static let textMediaTypePrefix = "text/"

    /// The structured syntax suffixes (RFC 6839) whose body is text, for
    /// example `application/ld+json` and `application/xhtml+xml`.
    static let textMediaTypeSuffixes = ["+json", "+xml"]

    /// The time limit of each session timer: no limit.
    ///
    /// The session applies a request timer and a resource timer to each
    /// task. The one time limit of a request is the tool-level timeout of
    /// the `runCode` call, thus no session timer may fire before it.
    /// URLSession accepts `.infinity` for the request timer, the resource
    /// timer, and `URLRequest.timeoutInterval`, and a cancel still stops the
    /// task.
    static let noTimeLimit = TimeInterval.infinity

    /// The session that sends each request. It is internal, thus a test can
    /// read its configuration.
    let session: URLSession

    /// The limits and the user agent of each request. It is internal, thus
    /// the verbs read the byte limit from it.
    let policy: WebFetchPolicy

    /// The guard that checks each URL and each redirect hop.
    private let addressGuard: WebAddressGuard

    /// The folder of the page files of this fetcher, in the page folder of
    /// the policy. The first write makes it, with
    /// ``UserFolder/privateMode``.
    let pageFolder: URL

    /// The redirect limit of `URLSession` itself. It stops a chain after the
    /// 20 hops of the Fetch standard. It does not ask the redirect check
    /// about hop 21. Apple does not document it. The test
    /// `WebRedirectGuardTests.sessionLimitIsMeasured` measures it.
    static let sessionRedirectLimit = WebFetchPolicy.fetchStandardRedirectLimit

    /// The extension of the file of a body.
    private static let bodyFileSuffix = "body"

    /// Makes a fetcher.
    ///
    /// - Parameters:
    ///   - sessionConfiguration: The configuration of the session. The
    ///     fetcher uses a copy with no cookies, no URL cache, and no timer,
    ///     thus the caller's object does not change. A test gives a
    ///     configuration whose `protocolClasses` holds a stub.
    ///   - policy: The limits and the user agent of each request.
    ///   - addressGuard: The guard that checks each URL and each redirect hop.
    init(sessionConfiguration: URLSessionConfiguration, policy: WebFetchPolicy, addressGuard: WebAddressGuard) {
        let configuration = (sessionConfiguration.copy() as? URLSessionConfiguration) ?? sessionConfiguration
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = Self.noTimeLimit
        configuration.timeoutIntervalForResource = Self.noTimeLimit
        session = URLSession(configuration: configuration)
        self.policy = policy
        self.addressGuard = addressGuard
        pageFolder = policy.pageDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    /// Ends the session: it stops each request, and removes the page folder
    /// of this fetcher. The page files of a session thus end with the
    /// session, as the answer to question 2 of the design says.
    deinit {
        session.invalidateAndCancel()
        guard FileManager.default.fileExists(atPath: pageFolder.path) else { return }
        Self.remove(pageFolder)
    }

    /// Removes a page file of a fetch that failed or was cancelled, or the
    /// page folder of a session that ended. A file that does not go away
    /// gets a record in the log.
    ///
    /// - Parameter item: The page file or the page folder.
    private static func remove(_ item: URL) {
        do {
            try FileManager.default.removeItem(at: item)
        } catch {
            MultitoolTelemetry.logger.log(
                .webPageFilesNotRemoved, level: .error, metadata: MultitoolTelemetry.errorMetadata(of: error))
        }
    }

    /// Writes a new file in ``pageFolder``, and makes the folder when it is
    /// not there.
    ///
    /// - Parameters:
    ///   - contents: The bytes of the file.
    ///   - name: The name of the file, with no extension.
    ///   - suffix: The extension of the file name.
    /// - Returns: The URL of the file.
    /// - Throws: ``PageFileFailure`` when the system cannot make the folder
    ///   or the file.
    func makePageFile(
        _ contents: Data = Data(), named name: String = UUID().uuidString, suffix: String
    ) throws(PageFileFailure) -> URL {
        let file = pageFolder.appendingPathComponent(name).appendingPathExtension(suffix)
        try PageFileFailure.wrapping {
            try UserFolder.makePrivate(pageFolder)
            try contents.write(to: file, options: .withoutOverwriting)
        }
        return file
    }

    /// Sends `request` and reads its body.
    ///
    /// When the request has no `User-Agent` header, the fetcher sets the one
    /// of the policy. A request that sets its own `User-Agent` keeps it.
    ///
    /// The load has no time limit of its own. A cancel of the calling task,
    /// for example from the timeout of the `runCode` call, stops the request
    /// and ends the load with the network failure.
    ///
    /// - Parameters:
    ///   - request: The request.
    ///   - guarded: `true` to check the URL of the request with the guard.
    ///     `false` is only for a URL of the host configuration, for example
    ///     the base URL of a SearXNG instance. The guard still checks each
    ///     redirect hop of an unguarded request.
    /// - Returns: The body, or the failure. A non-2xx status is a body, not a
    ///   failure.
    func load(_ request: URLRequest, guarded: Bool = true) async -> Result<FetchedBody, WebFetchFailure> {
        await send(prepare(request), guarded: guarded)
    }

    /// Decodes a text body.
    ///
    /// The text media types are `text/*`, `application/json`,
    /// `application/xml`, and each type with a `+json` or `+xml` suffix, for
    /// example `application/xhtml+xml`. The fetcher decodes with the charset
    /// of the response, else with UTF-8. A byte sequence that is not correct
    /// UTF-8, for example at the end of a truncated body, becomes U+FFFD.
    ///
    /// - Parameter body: The body that ``load(_:guarded:)`` read.
    /// - Returns: The text, or the failure for a media type that is not text.
    func decodeText(_ body: FetchedBody) -> Result<String, WebFetchFailure> {
        guard Self.isText(body.contentType) else {
            return .failure(.notText(contentType: body.contentType))
        }
        let encoding = body.charset.flatMap(Self.encoding(named:)) ?? .utf8
        if let text = String(bytes: body.bytes, encoding: encoding) {
            return .success(text)
        }
        // The strict decode failed. The lossy UTF-8 decode is intended here: it
        // changes each byte sequence that is not correct into U+FFFD.
        // swiftlint:disable:next optional_data_string_conversion
        return .success(String(decoding: body.bytes, as: UTF8.self))
    }

    /// Adds the policy `User-Agent` when the request has none, and removes the
    /// session timer of the request.
    ///
    /// A request that the caller made has a timer of its own (60 seconds by
    /// default), and that timer replaces the request timer of the session.
    /// Thus the fetcher sets it to ``noTimeLimit`` on each request.
    ///
    /// - Parameter request: The request of the caller.
    /// - Returns: The request to send.
    private func prepare(_ request: URLRequest) -> URLRequest {
        var prepared = request
        if prepared.value(forHTTPHeaderField: Self.userAgentHeader) == nil {
            prepared.setValue(policy.userAgent, forHTTPHeaderField: Self.userAgentHeader)
        }
        prepared.timeoutInterval = Self.noTimeLimit
        return prepared
    }

    /// Checks the URL, sends the request, and reads the body.
    ///
    /// - Parameters:
    ///   - request: The request to send.
    ///   - guarded: `true` to check the URL of the request with the guard.
    /// - Returns: The body, or the failure.
    private func send(_ request: URLRequest, guarded: Bool) async -> Result<FetchedBody, WebFetchFailure> {
        let target = request.url?.absoluteString ?? ""
        if guarded, let refusal = await checkURL(of: request) {
            return .failure(.refused(refusal))
        }
        let file: URL
        do throws(PageFileFailure) {
            file = try makePageFile(suffix: Self.bodyFileSuffix)
        } catch {
            return .failure(error.failure(of: target))
        }
        let result = await transfer(request, to: file)
        if case .failure = result {
            Self.remove(file)
        }
        return result
    }

    /// Sends the request, and writes the body to its file.
    ///
    /// - Parameters:
    ///   - request: The request to send. Its URL passed the guard.
    ///   - file: The empty body file, which the caller made before the
    ///     request.
    /// - Returns: The body, or the failure. The caller removes the file of a
    ///   failure, also of a cancel.
    private func transfer(_ request: URLRequest, to file: URL) async -> Result<FetchedBody, WebFetchFailure> {
        let target = request.url?.absoluteString ?? ""
        let redirects = RedirectCheck(addressGuard: addressGuard, limit: policy.maxRedirects, origin: target)
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: redirects)
            if let failure = redirects.failure {
                bytes.task.cancel()
                return .failure(failure)
            }
            return try .success(await read(bytes, response: response, to: file))
        } catch let error as PageFileFailure {
            return .failure(error.failure(of: target))
        } catch let error as URLError where error.code == .httpTooManyRedirects {
            let limit = min(policy.maxRedirects, Self.sessionRedirectLimit)
            return .failure(redirects.failure ?? .tooManyRedirects(url: target, limit: limit))
        } catch {
            return .failure(redirects.failure ?? .network(url: target, reason: error.localizedDescription))
        }
    }

    /// Checks the URL of `request` with the guard.
    ///
    /// - Parameter request: The request to send.
    /// - Returns: The refusal, or `nil` when the URL is allowed.
    private func checkURL(of request: URLRequest) async -> WebGuardRefusal? {
        guard let url = request.url else {
            return WebGuardRefusal(reason: "the request has no URL")
        }
        return await addressGuard.check(url)
    }

    /// Writes the body to its file, at most `maxBytes` of it when the host
    /// set a limit, and reads the facts of the response.
    ///
    /// - Parameters:
    ///   - bytes: The body stream of the response.
    ///   - response: The final response.
    ///   - file: The empty body file.
    /// - Returns: The body.
    /// - Throws: The error of the body stream, or `CancellationError`. Also
    ///   ``PageFileFailure`` for a file that does not write or read. Also
    ///   `URLError(.badServerResponse)` for a response that is not an HTTP
    ///   response with a URL.
    private func read(
        _ bytes: URLSession.AsyncBytes, response: URLResponse, to file: URL
    ) async throws -> FetchedBody {
        guard let http = response as? HTTPURLResponse, let url = http.url else {
            bytes.task.cancel()
            throw URLError(.badServerResponse)
        }
        let stoppedAtByteLimit: Int?
        let body: Data
        do {
            stoppedAtByteLimit = try await write(bytes, to: file)
            body = try PageFileFailure.wrapping { try Data(contentsOf: file) }
        } catch {
            // Each exit stops the data task, as the other exits do: a body
            // with no size limit must not download on after the fetch ended.
            bytes.task.cancel()
            throw error
        }
        let (contentType, charset) = Self.mediaType(of: http.value(forHTTPHeaderField: Self.contentTypeHeader))
        return FetchedBody(
            url: url, status: http.statusCode, contentType: contentType, charset: charset, bytes: body,
            stoppedAtByteLimit: stoppedAtByteLimit, retryAfter: http.value(forHTTPHeaderField: Self.retryAfterHeader)
        )
    }

    /// Writes a body stream to a file, and stops at the byte limit of the
    /// host when the policy has one.
    ///
    /// The loop reads the cancel of its task at each byte, thus a cancel ends
    /// a body that never ends.
    ///
    /// - Parameters:
    ///   - bytes: The body stream of the response.
    ///   - file: The empty file that gets the body.
    /// - Returns: The byte limit when the body stopped there, else `nil`.
    /// - Throws: The error of the body stream, `CancellationError`, or
    ///   ``PageFileFailure`` for a write that fails.
    private func write(_ bytes: URLSession.AsyncBytes, to file: URL) async throws -> Int? {
        let handle = try PageFileFailure.wrapping { try FileHandle(forWritingTo: file) }
        defer { try? handle.close() }
        let writeSize = try Self.preferredWriteSize(of: handle)
        var pending = Data()
        var count = 0
        var stoppedAtByteLimit: Int?
        for try await byte in bytes {
            try Task.checkCancellation()
            if let maxBytes = policy.maxBytes, count >= maxBytes {
                stoppedAtByteLimit = maxBytes
                bytes.task.cancel()
                break
            }
            pending.append(byte)
            count += 1
            if pending.count >= writeSize {
                try PageFileFailure.wrapping { try handle.write(contentsOf: pending) }
                pending.removeAll(keepingCapacity: true)
            }
        }
        try PageFileFailure.wrapping { try handle.write(contentsOf: pending) }
        return stoppedAtByteLimit
    }

    /// The count of bytes that the download loop writes to a file at one
    /// time. It is the preferred I/O block size of that file. The file system
    /// gives it (`st_blksize` of `fstat`).
    ///
    /// - Parameter handle: The handle of the open file.
    /// - Returns: The block size, one byte or more.
    /// - Throws: ``PageFileFailure`` when `fstat` fails.
    private static func preferredWriteSize(of handle: FileHandle) throws(PageFileFailure) -> Int {
        var status = stat()
        guard fstat(handle.fileDescriptor, &status) == 0 else {
            throw PageFileFailure(reason: String(cString: strerror(errno)))
        }
        return max(Int(status.st_blksize), 1)
    }

    /// Reads the media type and the charset of a `Content-Type` header.
    ///
    /// The fetcher reads the header itself and does not use
    /// `URLResponse.mimeType`, because `mimeType` can guess a type from the
    /// body when the header is missing.
    ///
    /// - Parameter header: The `Content-Type` header, for example
    ///   `Text/HTML; charset="UTF-8"`, or `nil` when the response has none.
    /// - Returns: The media type in lower case, else ``unknownContentType``;
    ///   and the `charset` parameter in lower case with no quotes, else `nil`.
    private static func mediaType(of header: String?) -> (type: String, charset: String?) {
        let parts = (header ?? "").split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let type = parts.first.flatMap { $0.isEmpty ? nil : $0 } ?? unknownContentType
        let charset = parts.dropFirst().lazy
            .map { $0.split(separator: "=", maxSplits: 1) }
            .first { $0.first?.trimmingCharacters(in: .whitespaces) == charsetParameter }
            .flatMap { $0.dropFirst().first }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }
        return (type, charset)
    }

    /// Tells if a media type has a text body.
    ///
    /// - Parameter contentType: The media type, in lower case.
    /// - Returns: `true` for `text/*`, a type in ``textMediaTypes``, and a
    ///   type with a suffix in ``textMediaTypeSuffixes``.
    private static func isText(_ contentType: String) -> Bool {
        contentType.hasPrefix(textMediaTypePrefix)
            || textMediaTypes.contains(contentType)
            || textMediaTypeSuffixes.contains { contentType.hasSuffix($0) }
    }

    /// Finds the string encoding of an IANA charset name.
    ///
    /// - Parameter charset: The charset name, for example `iso-8859-1`.
    /// - Returns: The encoding, or `nil` when the name is not known.
    private static func encoding(named charset: String) -> String.Encoding? {
        let encoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        guard encoding != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
    }
}

/// A page file that does not write or read. The fetcher and the page reader
/// give it to the caller as ``WebFetchFailure/pageNotStored(url:reason:)``.
struct PageFileFailure: Error {
    /// Why the file operation failed, as the system tells it.
    let reason: String

    /// The failure of the fetch of a page, for its caller.
    ///
    /// - Parameter url: The URL text of the page.
    /// - Returns: ``WebFetchFailure/pageNotStored(url:reason:)``.
    func failure(of url: String) -> WebFetchFailure {
        .pageNotStored(url: url, reason: reason)
    }

    /// Runs one file operation, and gives its error as a page file failure.
    ///
    /// - Parameter operation: The file operation.
    /// - Returns: The value of the operation.
    /// - Throws: ``PageFileFailure`` with the text of the error.
    static func wrapping<Value>(_ operation: () throws -> Value) throws(PageFileFailure) -> Value {
        do {
            return try operation()
        } catch {
            throw PageFileFailure(reason: error.localizedDescription)
        }
    }
}
