import Foundation
@testable import FoundationModelsMultitool
import Testing

/// Tests for the redirect check of `WebFetcher`: the guard checks each
/// redirect hop, the fetcher stops a loop at its first repeated URL, and the
/// fetcher stops after `maxRedirects` hops.
///
/// A `WebStub` answers each request, thus no test uses the network.
@Suite("WebRedirectGuard")
struct WebRedirectGuardTests {
    /// The URL of the first request of a redirect test.
    private static let startURL = "https://start.example/"

    /// The URL of the SearXNG instance that a host runs on its own computer.
    private static let searxngURL = "http://127.0.0.1:8888/search"

    /// The URL of the cloud metadata service.
    private static let metadataURL = "http://169.254.169.254/"

    /// The URL of the loopback address.
    private static let loopbackURL = "http://127.0.0.1/"

    /// The redirect count of the Fetch standard (WHATWG), section 4.5.
    private static let fetchStandardRedirectCount = 20

    /// A host limit that is above the redirect count of the Fetch standard.
    private static let hostLimitAboveTheStandard = 40

    /// The body of the page at the end of a redirect chain.
    private static let finalBody = Data("the end of the chain".utf8)

    /// The URL of hop `index` of a redirect chain. Hop 0 is the first request.
    private static func hopURL(_ index: Int) -> String {
        "https://hops.example/\(index)"
    }

    /// Makes a stub whose chain has `hops` redirects before a `200` page.
    ///
    /// - Parameter hops: The number of redirects.
    /// - Returns: The stub. The first request goes to `hopURL(0)`, and the
    ///   page is at `hopURL(hops)`.
    private static func chainStub(hops: Int) throws -> WebStub {
        var routes: [String: WebStubReply] = [:]
        for index in 0 ..< hops {
            routes[hopURL(index)] = try .redirect(location: #require(URL(string: hopURL(index + 1))))
        }
        routes[hopURL(hops)] = .respond(status: WebStub.okStatus, headers: [:], body: finalBody)
        return WebStub(routes: routes)
    }

    @Test("a redirect to http://127.0.0.1/ is refused before a request goes to that address")
    func redirectToLoopbackIsRefused() async throws {
        let stub = try WebStub(routes: [
            Self.startURL: .redirect(location: #require(URL(string: Self.loopbackURL))),
        ])
        let result = try await stub.makeFetcher()
            .load(WebStub.request(to: Self.startURL))
        let expected = WebGuardRefusal(reason: "the host 127.0.0.1 is on the blocklist")
        #expect(throws: WebFetchFailure.refused(expected)) { try result.get() }
        #expect(stub.requestedURLs == [Self.startURL])
    }

    @Test("a chain of exactly maxRedirects hops is followed to its page")
    func hopsToTheLimitAreFollowed() async throws {
        let hops = WebFetchPolicy().maxRedirects
        let stub = try Self.chainStub(hops: hops)
        let result = try await stub.makeFetcher()
            .load(WebStub.request(to: Self.hopURL(0)))
        let body = try result.get()
        #expect(body.url.absoluteString == Self.hopURL(hops))
        #expect(body.bytes == Self.finalBody)
    }

    /// The Fetch standard (WHATWG), section 4.5 "HTTP-redirect fetch": "If
    /// request's redirect count is 20, then return a network error."
    @Test("the default limit is the 20 redirects of the Fetch standard")
    func defaultLimitIsTheFetchStandard() {
        #expect(WebFetchPolicy().maxRedirects == Self.fetchStandardRedirectCount)
    }

    @Test("the hop after maxRedirects hops is refused")
    func hopAfterTheLimitIsRefused() async throws {
        let limit = WebFetchPolicy().maxRedirects
        let stub = try Self.chainStub(hops: limit + 1)
        let result = try await stub.makeFetcher()
            .load(WebStub.request(to: Self.hopURL(0)))
        #expect(throws: WebFetchFailure.tooManyRedirects(url: Self.hopURL(0), limit: limit)) {
            try result.get()
        }
        #expect(stub.requestedURLs == (0 ... limit).map(Self.hopURL))
    }

    /// RFC 9110, section 15.4: a client SHOULD detect cyclical redirections.
    /// The loop has two URLs, thus the count of the limit is not reached.
    @Test("a redirect back to a URL of the chain is refused as a loop at its first repeat")
    func redirectLoopIsRefused() async throws {
        let stub = try WebStub(routes: [
            Self.hopURL(0): .redirect(location: #require(URL(string: Self.hopURL(1)))),
            Self.hopURL(1): .redirect(location: #require(URL(string: Self.hopURL(0)))),
        ])
        let fetcher = stub.makeFetcher()
        let result = try await fetcher.load(WebStub.request(to: Self.hopURL(0)))
        #expect(throws: WebFetchFailure.redirectLoop(url: Self.hopURL(0), repeated: Self.hopURL(0))) {
            try result.get()
        }
        #expect(stub.requestedURLs == [Self.hopURL(0), Self.hopURL(1)])
        // A fetch that fails removes its body file.
        #expect(FileManager.default.subpaths(atPath: fetcher.pageFolder.path) == [])
    }

    /// The measurement of the redirect limit of `URLSession` itself. Apple
    /// does not document it. The host limit is above the Fetch standard, and
    /// the chain is longer than both.
    @Test("with a host limit above 20, the session itself stops the chain after 20 redirects, and says 20")
    func sessionLimitIsMeasured() async throws {
        let hostLimit = Self.hostLimitAboveTheStandard
        let stub = try Self.chainStub(hops: hostLimit)
        let result = try await stub.makeFetcher(policy: WebFetchPolicy(maxRedirects: hostLimit))
            .load(WebStub.request(to: Self.hopURL(0)))
        let failure = WebFetchFailure.tooManyRedirects(url: Self.hopURL(0), limit: Self.fetchStandardRedirectCount)
        #expect(throws: failure) {
            try result.get()
        }
        #expect(stub.requestedURLs == (0 ... Self.fetchStandardRedirectCount).map(Self.hopURL))
    }

    @Test("a smaller maxRedirects stops the chain sooner")
    func policyLimitIsUsed() async throws {
        let limit = 2
        let stub = try Self.chainStub(hops: limit + 1)
        let result = try await stub.makeFetcher(policy: WebFetchPolicy(maxRedirects: limit))
            .load(WebStub.request(to: Self.hopURL(0)))
        #expect(throws: WebFetchFailure.tooManyRedirects(url: Self.hopURL(0), limit: limit)) {
            try result.get()
        }
    }

    @Test("an unguarded request is sent, and its redirect to the metadata service is refused")
    func redirectOfUnguardedRequestIsRefused() async throws {
        let stub = try WebStub(routes: [
            Self.searxngURL: .redirect(location: #require(URL(string: Self.metadataURL))),
        ])
        let result = try await stub.makeFetcher()
            .load(WebStub.request(to: Self.searxngURL), guarded: false)
        let expected = WebGuardRefusal(reason: "the host 169.254.169.254 is on the blocklist")
        #expect(throws: WebFetchFailure.refused(expected)) { try result.get() }
        #expect(stub.requestedURLs == [Self.searxngURL])
    }
}
