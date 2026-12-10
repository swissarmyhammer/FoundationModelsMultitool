import Foundation
@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport
import Testing

/// Tests for the cooldown of a provider after HTTP 429 or 503. They test the
/// time of the cooldown from the `Retry-After` header (RFC 9110, section
/// 10.2.3), the skip of a provider in its cooldown, and the end of the
/// cooldown.
///
/// Each chain gets a ``ManualClock``. Its time moves only when the test calls
/// `sleep`, and that call does not wait in real time. A `WebStub` answers each
/// request, thus no test uses the network.
@Suite("ProviderCooldown")
struct ProviderCooldownTests {
    /// The status of a rate limit.
    private static let rateLimitStatus = 429

    /// The status of a service that is not available.
    private static let unavailableStatus = 503

    /// A short `Retry-After` value in seconds.
    private static let shortRetrySeconds = 5

    /// A `Retry-After` value in seconds of one hour: the store had a maximum
    /// of 10 minutes before.
    private static let longRetrySeconds = 3_600

    /// A `Retry-After` value in seconds that is larger than the largest
    /// `Int64`.
    private static let hugeRetrySeconds = "99999999999999999999999"

    /// A time that is shorter than the short `Retry-After` time by one second.
    private static let oneSecondBeforeShortEnd = Duration.seconds(4)

    /// A time that moves the clock past the end of the short cooldown.
    private static let pastShortEnd = Duration.seconds(6)

    /// The `Retry-After` header name.
    private static let retryAfterHeader = "Retry-After"

    /// An HTTP date in the IMF-fixdate form.
    private static let httpDate = "Wed, 21 Oct 2015 07:28:00 GMT"

    /// ``httpDate`` in the obsolete RFC 850 form, with a two-digit year.
    private static let rfc850Date = "Wednesday, 21-Oct-15 07:28:00 GMT"

    /// ``httpDate`` in the obsolete form of the C function `asctime()`. The day
    /// has two characters: a space and the digit for a day below 10.
    private static let asctimeDate = "Wed Oct 21 07:28:00 2015"

    /// A day below 10 in the `asctime()` form, with the space of the padding.
    private static let asctimeShortDay = "Sun Nov  6 08:49:37 1994"

    /// The time of ``asctimeShortDay`` as seconds after 1970-01-01 00:00:00 UTC.
    private static let asctimeShortDayEpochSeconds: TimeInterval = 784_111_777

    /// The time of each read of a `Retry-After` that is not a date: a fixed
    /// instant, thus no test reads the clock.
    private static let fixedNow = Date(timeIntervalSince1970: year2026EpochSeconds)

    /// 2026-01-01 00:00:00 UTC as seconds after 1970-01-01 00:00:00 UTC.
    private static let year2026EpochSeconds: TimeInterval = 1_767_225_600

    /// 2060-01-01 00:00:00 UTC as seconds after 1970-01-01 00:00:00 UTC.
    private static let year2060EpochSeconds: TimeInterval = 2_840_140_800

    /// 2076-01-01 00:00:00 UTC, exactly 50 years after 2026-01-01, as seconds
    /// after 1970-01-01 00:00:00 UTC.
    private static let year2076EpochSeconds: TimeInterval = 3_345_062_400

    /// 1976-01-01 00:00:01 UTC, the year one second more than 50 years after
    /// 2026-01-01, as seconds after 1970-01-01 00:00:00 UTC.
    private static let firstSecondOf1976EpochSeconds: TimeInterval = 189_302_401

    /// 1976-01-02 00:00:00 UTC as seconds after 1970-01-01 00:00:00 UTC.
    private static let secondDayOf1976EpochSeconds: TimeInterval = 189_388_800

    /// 1980-01-01 00:00:00 UTC as seconds after 1970-01-01 00:00:00 UTC.
    private static let year1980EpochSeconds: TimeInterval = 315_532_800

    /// The time of ``httpDate`` as seconds after 1970-01-01 00:00:00 UTC.
    private static let httpDateEpochSeconds: TimeInterval = 1_445_412_480

    /// The number of seconds between the time of the call and ``httpDate``
    /// in the HTTP date test.
    private static let secondsBeforeHTTPDate = 90

    /// The URL of the endpoint of the fake provider `name`.
    ///
    /// - Parameter name: The name of the provider.
    /// - Returns: The URL text.
    private static func endpoint(_ name: String) -> String {
        "https://\(name.lowercased()).example/search"
    }

    /// The URL of a URL text.
    ///
    /// - Parameter text: The absolute URL text.
    /// - Returns: The URL.
    /// - Throws: When `text` is not a URL.
    private static func url(_ text: String) throws -> URL {
        try #require(URL(string: text))
    }

    /// A provider with a fake adapter whose endpoint is ``endpoint(_:)`` of
    /// its name.
    ///
    /// - Parameters:
    ///   - provider: The provider.
    ///   - name: The name of the provider.
    /// - Returns: The provider and its adapter.
    /// - Throws: When the endpoint is not a URL.
    private static func fake(
        _ provider: WebSearchProvider, _ name: String
    ) throws -> (WebSearchProvider, any SearchProviderAdapter) {
        try (provider, FakeSearchAdapter(name: name, endpoint: url(endpoint(name))))
    }

    /// The two providers of the tests: `braveHTML` first, then
    /// `duckDuckGoHTML`.
    ///
    /// - Returns: The providers and their adapters.
    /// - Throws: When an endpoint is not a URL.
    private static func providers() throws -> [(WebSearchProvider, any SearchProviderAdapter)] {
        try [fake(.braveHTML, "braveHTML"), fake(.duckDuckGoHTML, "duckDuckGoHTML")]
    }

    /// A `200` reply with one hit in the line format of ``FakeSearchAdapter``.
    private static let hitsReply = WebStubReply.respond(
        status: WebStub.okStatus, headers: ["Content-Type": "text/plain"],
        body: Data("Result\thttps://result.example/1".utf8))

    /// A reply that asks for a wait.
    ///
    /// - Parameters:
    ///   - status: The status of the reply. The default is HTTP 429.
    ///   - retryAfter: The value of the `Retry-After` header, or `nil` for a
    ///     reply with no such header.
    /// - Returns: The reply.
    private static func rateLimitReply(status: Int = rateLimitStatus, retryAfter: String? = nil) -> WebStubReply {
        var headers = ["Content-Type": "text/plain"]
        headers[retryAfterHeader] = retryAfter
        return .respond(status: status, headers: headers, body: Data("slow down".utf8))
    }

    /// Makes a chain over ``providers()`` whose first provider gives `reply`,
    /// searches two times, and gives the outcome of the second search.
    ///
    /// - Parameters:
    ///   - reply: The reply of `braveHTML`.
    ///   - stub: Set to the stub, for the count of the requests.
    /// - Returns: The outcome of the second search.
    /// - Throws: When an endpoint is not a URL.
    private static func secondSearch(after reply: WebStubReply) async throws -> (SearchOutcome, WebStub) {
        let stub = WebStub(routes: [endpoint("braveHTML"): reply, endpoint("duckDuckGoHTML"): hitsReply])
        let chain = try chain(stub, clock: ManualClock())
        _ = await chain.search(WebSearchQuery(text: "swift"))
        return (await chain.search(WebSearchQuery(text: "swift")), stub)
    }

    /// The number of requests that `stub` got for the provider `name`.
    ///
    /// - Parameters:
    ///   - stub: The stub.
    ///   - name: The name of the provider.
    /// - Returns: The count.
    private static func requestCount(_ stub: WebStub, _ name: String) -> Int {
        stub.requestedURLs.filter { $0 == endpoint(name) }.count
    }

    /// Makes a chain over ``providers()`` with `clock`.
    ///
    /// - Parameters:
    ///   - stub: The stub that answers each request.
    ///   - clock: The clock of the cooldowns.
    /// - Returns: The chain.
    /// - Throws: When an endpoint is not a URL.
    private static func chain(_ stub: WebStub, clock: ManualClock) throws -> WebSearchChain {
        try WebSearchChain(
            providers: providers(), fetcher: stub.makeFetcher(), environment: [:], clock: clock,
            date: { fixedNow })
    }

    // MARK: - The skip

    /// The service gave no time, thus the provider is skipped only in the
    /// search that got the reply.
    @Test("HTTP 429 with no Retry-After starts no cooldown, and the next search asks the provider again")
    func rateLimitWithoutRetryAfterStartsNoCooldown() async throws {
        let (outcome, stub) = try await Self.secondSearch(after: Self.rateLimitReply())
        #expect(outcome.hitNotes == ["braveHTML: skipped, blocked (HTTP 429)."])
        #expect(Self.requestCount(stub, "braveHTML") == 2)
    }

    @Test("HTTP 503 with Retry-After starts a cooldown, and the next search skips the provider")
    func unavailableWithRetryAfterStartsCooldown() async throws {
        let (outcome, stub) = try await Self.secondSearch(
            after: Self.rateLimitReply(status: Self.unavailableStatus, retryAfter: String(Self.shortRetrySeconds)))
        #expect(outcome.hitNotes == ["braveHTML: skipped, the service asked for a wait of 5 more seconds."])
        #expect(Self.requestCount(stub, "braveHTML") == 1)
    }

    @Test("HTTP 503 with no Retry-After starts no cooldown")
    func unavailableWithoutRetryAfterStartsNoCooldown() async throws {
        let (_, stub) = try await Self.secondSearch(after: Self.rateLimitReply(status: Self.unavailableStatus))
        #expect(Self.requestCount(stub, "braveHTML") == 2)
    }

    @Test("a Retry-After larger than each Int64 number gives the longest cooldown")
    func hugeRetryAfterGivesTheLongestCooldown() {
        let cooldown = ProviderCooldowns.cooldown(forRetryAfter: Self.hugeRetrySeconds, at: Self.fixedNow)
        #expect(cooldown == ProviderCooldowns.longestCooldown)
    }

    /// The clock of the store is past zero. The end of the cooldown is the
    /// time of the store plus a time that is larger than each `Int64` number
    /// of seconds. Thus the end stops at ``ProviderCooldowns/longestCooldown``.
    @Test("a Retry-After larger than each Int64 number, after the store started, gives a skip and no trap")
    func hugeRetryAfterSaturatesTheEnd() async throws {
        let stub = WebStub(routes: [
            Self.endpoint("braveHTML"): Self.rateLimitReply(retryAfter: Self.hugeRetrySeconds),
            Self.endpoint("duckDuckGoHTML"): Self.hitsReply
        ])
        let clock = ManualClock()
        let chain = try Self.chain(stub, clock: clock)
        try await clock.sleep(for: Self.pastShortEnd)
        _ = await chain.search(WebSearchQuery(text: "swift"))

        let outcome = await chain.search(WebSearchQuery(text: "swift"))

        let (seconds, _) = (ProviderCooldowns.longestCooldown - Self.pastShortEnd).components
        #expect(outcome.hitNotes == ["braveHTML: skipped, the service asked for a wait of \(seconds) more seconds."])
    }

    /// The chain compares the date to its injected date, not to the clock of
    /// the system.
    @Test("HTTP 429 with Retry-After as an HTTP date starts a cooldown to that date")
    func httpDateRetryAfterStartsCooldownToTheDate() async throws {
        let date = Date(timeIntervalSince1970: Self.httpDateEpochSeconds)
        let stub = WebStub(routes: [
            Self.endpoint("braveHTML"): Self.rateLimitReply(retryAfter: Self.httpDate),
            Self.endpoint("duckDuckGoHTML"): Self.hitsReply
        ])
        let chain = try WebSearchChain(
            providers: Self.providers(), fetcher: stub.makeFetcher(), environment: [:], clock: ManualClock(),
            date: { date.addingTimeInterval(-TimeInterval(Self.secondsBeforeHTTPDate)) })
        _ = await chain.search(WebSearchQuery(text: "swift"))

        let outcome = await chain.search(WebSearchQuery(text: "swift"))

        #expect(
            outcome.hitNotes
                == ["braveHTML: skipped, the service asked for a wait of \(Self.secondsBeforeHTTPDate) more seconds."])
    }

    @Test("HTTP 429 with Retry-After: 5 starts a 5 second cooldown, and the provider gets a request after it")
    func cooldownEndsAfterRetryAfter() async throws {
        let stub = WebStub(routes: [
            Self.endpoint("braveHTML"): Self.rateLimitReply(retryAfter: String(Self.shortRetrySeconds)),
            Self.endpoint("duckDuckGoHTML"): Self.hitsReply
        ])
        let clock = ManualClock()
        let chain = try Self.chain(stub, clock: clock)
        _ = await chain.search(WebSearchQuery(text: "swift"))
        try await clock.sleep(for: Self.oneSecondBeforeShortEnd)
        let during = await chain.search(WebSearchQuery(text: "swift"))
        #expect(during.hitNotes == ["braveHTML: skipped, the service asked for a wait of 1 more second."])
        #expect(Self.requestCount(stub, "braveHTML") == 1)
        try await clock.sleep(for: Self.pastShortEnd - Self.oneSecondBeforeShortEnd)
        let after = await chain.search(WebSearchQuery(text: "swift"))
        #expect(after.hitNotes == ["braveHTML: skipped, blocked (HTTP 429)."])
        #expect(Self.requestCount(stub, "braveHTML") == 2)
    }

    @Test("a cooldown skip is a block, thus the correction ends with the step to wait")
    func cooldownSkipGivesWaitStep() async throws {
        let stub = WebStub(routes: [
            Self.endpoint("braveHTML"): Self.rateLimitReply(retryAfter: String(Self.shortRetrySeconds)),
            Self.endpoint("duckDuckGoHTML"): .respond(
                status: WebStub.okStatus, headers: ["Content-Type": "text/plain"],
                body: Data(FakeSearchAdapter.challengeMarker.utf8))
        ])
        let chain = try Self.chain(stub, clock: ManualClock())
        _ = await chain.search(WebSearchQuery(text: "swift"))
        let outcome = await chain.search(WebSearchQuery(text: "swift"))
        let expected = [
            WebSearchChain.correctionLead, "braveHTML: the service asked for a wait of 5 more seconds.",
            "duckDuckGoHTML: blocked by a challenge page.", WebSearchChain.correctionWaitStep
        ].joined(separator: " ")
        #expect(outcome == .correction(expected))
        #expect(Self.requestCount(stub, "braveHTML") == 1)
    }

    // MARK: - The time of a cooldown

    @Test("no Retry-After gives no time")
    func missingRetryAfterGivesNoTime() {
        #expect(ProviderCooldowns.cooldown(forRetryAfter: nil, at: Self.fixedNow) == nil)
    }

    @Test("Retry-After as a number of seconds gives that time")
    func secondsRetryAfterGivesThatTime() {
        let cooldown = ProviderCooldowns.cooldown(forRetryAfter: " \(Self.shortRetrySeconds) ", at: Self.fixedNow)
        #expect(cooldown == .seconds(Self.shortRetrySeconds))
    }

    @Test("Retry-After as an HTTP date gives the time from now to that date")
    func httpDateRetryAfterIsParsed() {
        let date = Date(timeIntervalSince1970: Self.httpDateEpochSeconds)
        let now = date.addingTimeInterval(-TimeInterval(Self.secondsBeforeHTTPDate))
        let cooldown = ProviderCooldowns.cooldown(forRetryAfter: Self.httpDate, at: now)
        #expect(cooldown == .seconds(Self.secondsBeforeHTTPDate))
    }

    @Test("Retry-After as an HTTP date in the past gives no cooldown")
    func pastHTTPDateGivesNoCooldown() {
        let after = Date(timeIntervalSince1970: Self.httpDateEpochSeconds + TimeInterval(Self.secondsBeforeHTTPDate))
        #expect(ProviderCooldowns.cooldown(forRetryAfter: Self.httpDate, at: after) == .zero)
    }

    @Test("a Retry-After of one hour gives one hour")
    func longRetryAfterIsKept() {
        let cooldown = ProviderCooldowns.cooldown(forRetryAfter: String(Self.longRetrySeconds), at: Self.fixedNow)
        #expect(cooldown == .seconds(Self.longRetrySeconds))
    }

    @Test("a Retry-After value that is not a number and not an HTTP date gives no time")
    func unreadableRetryAfterGivesNoTime() {
        #expect(ProviderCooldowns.cooldown(forRetryAfter: "soon", at: Self.fixedNow) == nil)
    }

    /// RFC 9110, section 5.6.7: a recipient MUST accept all three forms of an
    /// HTTP date.
    @Test("Retry-After in each obsolete form of an HTTP date gives the time to that date", arguments: [
        rfc850Date, asctimeDate,
    ])
    func obsoleteHTTPDateIsParsed(_ value: String) {
        let date = Date(timeIntervalSince1970: Self.httpDateEpochSeconds)
        let now = date.addingTimeInterval(-TimeInterval(Self.secondsBeforeHTTPDate))
        #expect(ProviderCooldowns.cooldown(forRetryAfter: value, at: now) == .seconds(Self.secondsBeforeHTTPDate))
    }

    /// RFC 9110, section 5.6.7: a two-digit year that appears to be more than
    /// 50 years in the future is the most recent year in the past with the
    /// same last two digits. The time now is 2026-01-01 00:00:00. `60` is 34
    /// years ahead, thus it stays in this century. `80` is 54 years ahead,
    /// thus it goes to the past century. 01-Jan-76 00:00:00 is exactly 50
    /// years ahead, thus it stays. One second later goes to the past century.
    @Test(
        "an RFC 850 date reads its two-digit year by the 50-year rule",
        arguments: [
            ("Thursday, 01-Jan-60 00:00:00 GMT", year2060EpochSeconds),
            ("Tuesday, 01-Jan-80 00:00:00 GMT", year1980EpochSeconds),
            ("Wednesday, 01-Jan-76 00:00:00 GMT", year2076EpochSeconds),
            ("Friday, 02-Jan-76 00:00:00 GMT", secondDayOf1976EpochSeconds),
            ("Thursday, 01-Jan-76 00:00:01 GMT", firstSecondOf1976EpochSeconds),
        ])
    func twoDigitYearFollowsTheFiftyYearRule(text: String, epochSeconds: TimeInterval) {
        let now = Date(timeIntervalSince1970: Self.year2026EpochSeconds)
        #expect(HTTPDate.date(in: text, now: now) == Date(timeIntervalSince1970: epochSeconds))
    }

    @Test("Retry-After in the asctime form with a day below 10 gives the time to that date")
    func asctimeShortDayIsParsed() {
        let date = Date(timeIntervalSince1970: Self.asctimeShortDayEpochSeconds)
        let now = date.addingTimeInterval(-TimeInterval(Self.secondsBeforeHTTPDate))
        let cooldown = ProviderCooldowns.cooldown(forRetryAfter: Self.asctimeShortDay, at: now)
        #expect(cooldown == .seconds(Self.secondsBeforeHTTPDate))
    }
}
