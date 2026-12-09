import Foundation
@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport
import Testing

/// Tests for `WebFetcher`: the byte limit, the status, the response fields,
/// the text decode, the session timers, the cancel of a load, the
/// `User-Agent`, the cookies, and the unguarded request for host
/// configuration.
///
/// A `WebStub` answers each request, thus no test uses the network.
@Suite("WebFetcher")
struct WebFetcherTests {
    /// The URL of a page that each test loads.
    private static let pageURL = "https://site.example/page"

    /// The URL of a second page on the same host.
    private static let secondPageURL = "https://site.example/second"

    /// The URL of the SearXNG instance that a host runs on its own computer.
    private static let searxngURL = "http://127.0.0.1:8888/search"

    /// The `Content-Type` header name.
    private static let contentType = "Content-Type"

    /// The `User-Agent` header name.
    private static let userAgent = "User-Agent"

    /// The `Retry-After` header name.
    private static let retryAfter = "Retry-After"

    /// A `Retry-After` value: a number of seconds.
    private static let retryAfterValue = "120"

    /// The status of a rate limit.
    private static let rateLimitStatus = 429

    /// A byte limit that is small, so a test body can go past it.
    private static let smallLimit = 16

    /// A body size that is larger than 5 MiB (5 × 1024 × 1024 bytes), the
    /// old default limit of the policy.
    private static let largerThanOldLimit = 5 * 1024 * 1024 + 1

    /// A body size that is larger than ``smallLimit``.
    private static let oversizeCount = 64

    /// A media type that the session gives to the fetcher at once.
    private static let jsonType = "application/json"

    /// A reply whose body never ends.
    ///
    /// The type is ``jsonType``. The session keeps the first bytes of a
    /// `text/plain` body, and of a body with no type. It uses them to find
    /// the type. A body that never ends then never gets to the fetcher.
    private static let endlessReply = WebStubReply.endless(
        status: WebStub.okStatus, headers: [contentType: jsonType])

    /// The end of the name of the body file of a fetch.
    private static let bodyFileSuffix = ".body"

    /// The time limit of a session timer that never fires.
    private static let noTimer = TimeInterval.infinity

    /// A session timer, in seconds, that a caller sets on a request or on a
    /// session configuration. The fetcher must remove it.
    private static let callerTimerSeconds: TimeInterval = 1

    /// Loads ``pageURL`` from a stub that gives `reply` for it.
    ///
    /// - Parameters:
    ///   - reply: What the stub does with the request.
    ///   - policy: The policy of the fetcher.
    /// - Returns: The stub, and the result of the load.
    private static func loadPage(
        _ reply: WebStubReply,
        policy: WebFetchPolicy = WebFetchPolicy()
    ) async throws -> (stub: WebStub, result: Result<FetchedBody, WebFetchFailure>) {
        let stub = WebStub(routes: [pageURL: reply])
        let result = try await stub.makeFetcher(policy: policy).load(WebStub.request(to: pageURL))
        return (stub, result)
    }

    /// Loads ``pageURL`` with a `200` response of `body` and a `Content-Type`
    /// of `type`, and decodes the body as text.
    ///
    /// - Parameters:
    ///   - body: The body of the response.
    ///   - type: The `Content-Type` header, or `nil` for no header.
    /// - Returns: The result of `decodeText(_:)` on the body that the fetcher
    ///   read.
    private static func decodedPage(_ body: Data, type: String?) async throws
        -> Result<String, WebFetchFailure>
    {
        let headers = type.map { [contentType: $0] } ?? [:]
        let stub = WebStub(routes: [pageURL: .respond(status: WebStub.okStatus, headers: headers, body: body)])
        let fetcher = stub.makeFetcher()
        let fetched = try await fetcher.load(WebStub.request(to: pageURL)).get()
        return fetcher.decodeText(fetched)
    }

    // MARK: - Body

    /// The decision of the user (2026-12-07): "No limit, to a file". No
    /// standard and no service gives the size of a page.
    @Test("the default policy has no byte limit")
    func theDefaultPolicyHasNoByteLimit() {
        #expect(WebFetchPolicy().maxBytes == nil)
    }

    /// The old default limit was 5 MiB (5 × 1024 × 1024 bytes).
    @Test("a body larger than 5 MiB arrives whole with the default policy")
    func aLargeBodyArrivesWhole() async throws {
        let body = Data(repeating: UInt8(ascii: "w"), count: Self.largerThanOldLimit)
        let (_, result) = try await Self.loadPage(.respond(status: WebStub.okStatus, headers: [:], body: body))
        let fetched = try result.get()
        #expect(fetched.bytes == body)
        #expect(fetched.stoppedAtByteLimit == nil)
    }

    @Test("the body of a load is in a file in the page folder of the policy")
    func theBodyIsInAFile() async throws {
        let body = Data(repeating: UInt8(ascii: "c"), count: Self.oversizeCount)
        let (stub, result) = try await Self.loadPage(.respond(status: WebStub.okStatus, headers: [:], body: body))
        _ = try result.get()
        let files = try #require(FileManager.default.subpaths(atPath: stub.pageDirectory.path))
        let bodyFiles = files.filter { $0.hasSuffix(".body") }
        #expect(try bodyFiles.map { try Data(contentsOf: stub.pageDirectory.appendingPathComponent($0)) } == [body])
    }

    /// A regular file stands where the page folder must be, thus the system
    /// cannot make the folder of the body file.
    @Test("a page folder that cannot be made gives the page-not-stored failure, not a network failure")
    func unwritablePageFolderFails() async throws {
        let stub = WebStub(routes: [Self.pageURL: .respond(status: WebStub.okStatus, headers: [:], body: Data())])
        try Data().write(to: stub.pageDirectory)

        let result = try await stub.makeFetcher().load(WebStub.request(to: Self.pageURL))

        let failure = try #require(throws: WebFetchFailure.self) { try result.get() }
        #expect(failure.correctiveMessage.hasPrefix("The page at \(Self.pageURL) could not be stored in a file: "))
    }

    /// The body never ends. Thus only a cancel of the data task stops it.
    /// The check of the task state comes before each wait. A lost cancel
    /// thus fails the test at once and does not hang it.
    @Test("a page folder that cannot be made stops the download of the body")
    func unwritablePageFolderStopsTheDownload() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.endlessReply])
        try Data().write(to: stub.pageDirectory)
        let fetcher = stub.makeFetcher()

        let result = try await fetcher.load(WebStub.request(to: Self.pageURL))

        try #require(await fetcher.session.allTasks.allSatisfy { $0.state != .running })
        let failure = try #require(throws: WebFetchFailure.self) { try result.get() }
        #expect(failure.correctiveMessage.hasPrefix("The page at \(Self.pageURL) could not be stored in a file: "))
        try await stub.waitForStop()
        #expect(stub.stoppedURLs == [Self.pageURL])
    }

    @Test("the page-not-stored failure names the page, the reason, and the next step")
    func pageNotStoredMessage() {
        let failure = PageFileFailure(reason: "the disk is full").failure(of: Self.pageURL)
        #expect(
            failure.correctiveMessage
                == "The page at \(Self.pageURL) could not be stored in a file: the disk is full. Correct this "
                + "cause on the computer, and read the url again.")
    }

    /// The stub sends the response and the first part of a body that never
    /// ends. A load that does not end on the cancel waits for the next byte
    /// with no end.
    ///
    /// The cancel comes after the event of the fetcher: it made the body
    /// file. The stub can send its first part before the session gave the
    /// response to the fetcher. A cancel at that event of the stub then stops
    /// the request before the fetcher made the file.
    ///
    /// The wait for the file also ends when the load ended, and the test then
    /// fails at once — see
    /// ``EventRace/watch(_:untilOpen:orFail:sourceLocation:)``. It also ends
    /// when the folder does not read, and the count of the body files then
    /// fails.
    @Test("a cancel ends the download of a body that never ends")
    func aCancelEndsTheDownload() async throws {
        let stub = WebStub(routes: [Self.pageURL: Self.endlessReply])
        let fetcher = stub.makeFetcher()
        // The watch needs the folder. The fetcher makes its folder with the
        // same call, and that call accepts a folder that exists.
        try UserFolder.makePrivate(fetcher.pageFolder)
        let bodyFileWatch = try FolderEntryWatch(folder: fetcher.pageFolder, suffix: Self.bodyFileSuffix)
        defer { bodyFileWatch.stop() }
        let request = try WebStub.request(to: Self.pageURL)
        let loading = try await EventRace.watch(
            { await fetcher.load(request) }, untilOpen: bodyFileWatch.ended,
            orFail: "the load ended before the fetcher made the body file")
        loading.task.cancel()
        // The event of the stub: the session stopped the load. The cancel of
        // the task of the load stops the session task. Thus this event comes
        // also when the loop of the fetcher does not read the cancel.
        try await stub.waitForStop()
        let result = try await loading.task.value

        let failure = #expect(throws: WebFetchFailure.self) { try result.get() }
        #expect(failure?.correctiveMessage.hasPrefix("The request to \(Self.pageURL) failed: ") == true)
        #expect(stub.stoppedURLs == [Self.pageURL])
        // "Keep everything": the body file of the cancelled fetch stays.
        let files = FileManager.default.subpaths(atPath: fetcher.pageFolder.path) ?? []
        #expect(files.filter { $0.hasSuffix(Self.bodyFileSuffix) }.count == 1)
    }

    @Test("a body larger than maxBytes stops at the limit and names the limit")
    func bodyPastLimitIsTruncated() async throws {
        let body = Data(repeating: UInt8(ascii: "a"), count: Self.oversizeCount)
        let (_, result) = try await Self.loadPage(
            .respond(status: WebStub.okStatus, headers: [:], body: body),
            policy: WebFetchPolicy(maxBytes: Self.smallLimit)
        )
        let fetched = try result.get()
        #expect(fetched.bytes == body.prefix(Self.smallLimit))
        #expect(fetched.stoppedAtByteLimit == Self.smallLimit)
    }

    @Test("a body of exactly maxBytes is complete and names no limit")
    func bodyAtLimitIsComplete() async throws {
        let body = Data(repeating: UInt8(ascii: "b"), count: Self.smallLimit)
        let (_, result) = try await Self.loadPage(
            .respond(status: WebStub.okStatus, headers: [:], body: body),
            policy: WebFetchPolicy(maxBytes: Self.smallLimit)
        )
        let fetched = try result.get()
        #expect(fetched.bytes == body)
        #expect(fetched.stoppedAtByteLimit == nil)
    }

    @Test("a non-2xx status is a normal result with its body")
    func notFoundIsNormalResult() async throws {
        let body = Data("no such page".utf8)
        let (_, result) = try await Self.loadPage(
            .respond(status: WebStub.notFoundStatus, headers: [:], body: body)
        )
        let fetched = try result.get()
        #expect(fetched.status == WebStub.notFoundStatus)
        #expect(fetched.bytes == body)
    }

    @Test("the Retry-After header of the response is in the body")
    func retryAfterIsRead() async throws {
        let (_, result) = try await Self.loadPage(
            .respond(status: Self.rateLimitStatus, headers: [Self.retryAfter: Self.retryAfterValue], body: Data())
        )
        #expect(try result.get().retryAfter == Self.retryAfterValue)
    }

    @Test("a response with no Retry-After header gives nil")
    func missingRetryAfterIsNil() async throws {
        let (_, result) = try await Self.loadPage(.respond(status: Self.rateLimitStatus, headers: [:], body: Data()))
        #expect(try result.get().retryAfter == nil)
    }

    @Test("the final URL, the media type, and the charset come from the last response")
    func responseFieldsAreRead() async throws {
        let stub = try WebStub(routes: [
            Self.pageURL: .redirect(location: #require(URL(string: Self.secondPageURL))),
            Self.secondPageURL: .respond(
                status: WebStub.okStatus, headers: [Self.contentType: #"Text/HTML; Charset="UTF-8""#], body: Data()
            ),
        ])
        let result = try await stub.makeFetcher().load(WebStub.request(to: Self.pageURL))
        let fetched = try result.get()
        #expect(fetched.url.absoluteString == Self.secondPageURL)
        #expect(fetched.status == WebStub.okStatus)
        #expect(fetched.contentType == "text/html")
        #expect(fetched.charset == "utf-8")
    }

    // MARK: - Text decode

    @Test("a PDF content type gives the content-type failure")
    func pdfIsNotText() async throws {
        let decoded = try await Self.decodedPage(Data("%PDF-1.7".utf8), type: "application/pdf")
        let failure = WebFetchFailure.notText(contentType: "application/pdf")
        #expect(throws: failure) { try decoded.get() }
        #expect(
            failure.correctiveMessage
                == "The content type is not text: application/pdf. fetch reads text, HTML, JSON, and XML."
        )
    }

    @Test("a response with no content type gives the content-type failure")
    func missingTypeIsNotText() async throws {
        let decoded = try await Self.decodedPage(Data("bytes".utf8), type: nil)
        #expect(throws: WebFetchFailure.notText(contentType: "application/octet-stream")) {
            try decoded.get()
        }
    }

    @Test("a JSON body decodes as text")
    func jsonDecodes() async throws {
        let json = #"{"name": "café"}"#
        let decoded = try await Self.decodedPage(Data(json.utf8), type: Self.jsonType)
        #expect(try decoded.get() == json)
    }

    @Test("a charset=iso-8859-1 body decodes with that charset")
    func latin1Decodes() async throws {
        let latin1 = try #require("café".data(using: .isoLatin1))
        let decoded = try await Self.decodedPage(latin1, type: "text/plain; charset=iso-8859-1")
        #expect(try decoded.get() == "café")
    }

    @Test(
        "each text media type decodes as UTF-8 when it has no charset",
        arguments: [
            "text/plain", "TEXT/Plain", "text/html", "application/xml", "application/xhtml+xml",
            "application/ld+json", "application/rss+xml",
        ]
    )
    func textTypeDecodes(type: String) async throws {
        let text = "naïve"
        let decoded = try await Self.decodedPage(Data(text.utf8), type: type)
        #expect(try decoded.get() == text)
    }

    // MARK: - No clock

    /// The one time limit of a web request is the tool-level timeout of the
    /// `runCode` call. Thus the request carries no session timer of its own,
    /// also when the caller set a timer on the request.
    @Test("a request goes out with no session timer, also when the caller set one")
    func requestHasNoSessionTimer() async throws {
        let stub = WebStub(routes: [Self.pageURL: .respond(status: WebStub.okStatus, headers: [:], body: Data())])
        var request = try WebStub.request(to: Self.pageURL)
        request.timeoutInterval = Self.callerTimerSeconds
        _ = try await stub.makeFetcher().load(request).get()
        #expect(stub.requests.map(\.timeoutInterval) == [Self.noTimer])
    }

    /// The session has no request timer and no resource timer, thus no
    /// session timer can end a load before the `runCode` timeout does. The
    /// fetcher changes a copy, thus the configuration of the caller keeps
    /// its own timers.
    @Test("the session has no request timer and no resource timer")
    func sessionHasNoTimers() {
        let callerConfiguration = WebStub(routes: [:]).sessionConfiguration
        callerConfiguration.timeoutIntervalForRequest = Self.callerTimerSeconds
        callerConfiguration.timeoutIntervalForResource = Self.callerTimerSeconds
        let fetcher = WebFetcher(
            sessionConfiguration: callerConfiguration, policy: WebFetchPolicy(),
            addressGuard: WebAddressGuard(resolver: PublicHostResolver())
        )
        let configuration = fetcher.session.configuration
        #expect(configuration.timeoutIntervalForRequest == Self.noTimer)
        #expect(configuration.timeoutIntervalForResource == Self.noTimer)
        #expect(callerConfiguration.timeoutIntervalForRequest == Self.callerTimerSeconds)
        #expect(callerConfiguration.timeoutIntervalForResource == Self.callerTimerSeconds)
    }

    /// The stub never answers, thus only the cancel of the calling task can
    /// end the load. The test waits for the request at the stub, then
    /// cancels, then reads the result. It reads no real time (card
    /// `^tm4x2hp`: no test checks the speed of the machine).
    ///
    /// The wait for the request also ends when the load ended, and the test
    /// then fails at once — see
    /// ``EventRace/watch(_:awaiting:requiring:orFail:sourceLocation:)``.
    @Test("a cancel of the calling task ends a load whose server never answers, and stops the request")
    func cancelEndsHangingLoad() async throws {
        let stub = WebStub(routes: [Self.pageURL: .hang])
        let fetcher = stub.makeFetcher()
        let request = try WebStub.request(to: Self.pageURL)
        // The event of the stub: the request arrived.
        let loading = try await EventRace.watch(
            { await fetcher.load(request) }, awaiting: { try? await stub.waitForRequest() },
            requiring: { !stub.requests.isEmpty }, orFail: "the load ended before its request reached the stub")
        loading.task.cancel()
        let result = try await loading.task.value
        let failure = #expect(throws: WebFetchFailure.self) { try result.get() }
        #expect(failure?.correctiveMessage.hasPrefix("The request to \(Self.pageURL) failed: ") == true)
        // The event of the stub: the session stopped the load. No second
        // event exists: the load already ended, and a hang route never
        // completes, thus a missed stop sends no other event.
        try await stub.waitForStop()
        #expect(stub.stoppedURLs == [Self.pageURL])
    }

    // MARK: - Failures

    @Test("a connection failure gives the network failure with the URL")
    func connectionFailureIsNetworkFailure() async throws {
        let (_, result) = try await Self.loadPage(.fail(.cannotConnectToHost))
        let failure = #expect(throws: WebFetchFailure.self) { try result.get() }
        #expect(failure?.correctiveMessage.hasPrefix("The request to \(Self.pageURL) failed: ") == true)
    }

    // MARK: - Request headers

    @Test("a request with no User-Agent sends the User-Agent of the policy")
    func policyUserAgentIsSent() async throws {
        let agent = "PolicyAgent/2.0"
        let (stub, result) = try await Self.loadPage(
            .respond(status: WebStub.okStatus, headers: [:], body: Data()),
            policy: WebFetchPolicy(userAgent: agent)
        )
        _ = try result.get()
        #expect(stub.requests.map { $0.headers[Self.userAgent] } == [agent])
    }

    @Test("a request with its own User-Agent keeps it")
    func ownUserAgentIsKept() async throws {
        let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"
        let stub = WebStub(routes: [
            Self.pageURL: .respond(status: WebStub.okStatus, headers: [:], body: Data()),
        ])
        var request = try WebStub.request(to: Self.pageURL)
        request.setValue(agent, forHTTPHeaderField: Self.userAgent)
        _ = try await stub.makeFetcher().load(request).get()
        #expect(stub.requests.map { $0.headers[Self.userAgent] } == [agent])
    }

    @Test("the session sends no cookies, keeps no cookies, and has no URL cache")
    func sessionHasNoCookiesAndNoCache() {
        let callerConfiguration = WebStub(routes: [:]).sessionConfiguration
        let fetcher = WebFetcher(
            sessionConfiguration: callerConfiguration, policy: WebFetchPolicy(),
            addressGuard: WebAddressGuard(resolver: PublicHostResolver())
        )
        let configuration = fetcher.session.configuration
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.httpCookieAcceptPolicy == .never)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.urlCache == nil)
        #expect(callerConfiguration.httpShouldSetCookies)
    }

    // MARK: - Guard

    @Test("a guarded request to a loopback address is refused and not sent")
    func guardedLoopbackIsRefused() async throws {
        let stub = WebStub(routes: [
            Self.searxngURL: .respond(status: WebStub.okStatus, headers: [:], body: Data()),
        ])
        let result = try await stub.makeFetcher().load(WebStub.request(to: Self.searxngURL))
        let expected = WebGuardRefusal(reason: "the host 127.0.0.1 is on the blocklist")
        #expect(throws: WebFetchFailure.refused(expected)) { try result.get() }
        #expect(stub.requests.isEmpty)
    }

    @Test("with guarded: false, a request to http://127.0.0.1:8888/search is sent")
    func unguardedRequestIsSent() async throws {
        let body = Data(#"{"results": []}"#.utf8)
        let stub = WebStub(routes: [
            Self.searxngURL: .respond(status: WebStub.okStatus, headers: [:], body: body),
        ])
        let result = try await stub.makeFetcher().load(WebStub.request(to: Self.searxngURL), guarded: false)
        #expect(try result.get().bytes == body)
        #expect(stub.requestedURLs == [Self.searxngURL])
    }
}
