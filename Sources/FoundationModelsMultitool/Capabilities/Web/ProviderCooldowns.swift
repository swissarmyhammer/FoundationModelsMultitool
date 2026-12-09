// `ProviderCooldowns` — the cooldown of a search provider after HTTP 429 or
// 503 (web.md § "Fallback").
//
// A provider that sends HTTP 429 (RFC 6585, section 4) or 503 (RFC 9110,
// section 15.6.4) with a `Retry-After` header gets a cooldown. During the
// cooldown, the chain sends no request to that provider, thus the chain does
// not make the block of the provider longer. The time of the cooldown is the
// time of the header, as the service gives it (RFC 9110, section 10.2.3).
// There is no maximum: the service knows when it accepts a request again.
//
// **No time, no cooldown.** A response with no `Retry-After`, or with a value
// that is not a number and not an HTTP date, gives no time. Then the provider
// is skipped only in the search that got the response, and the next search
// asks it again. A default time would be a number with no source. The one
// place of this rule is `cooldown(forRetryAfter:at:)`.
//
// The store lives as long as its `WebSearchChain`, thus as long as the
// `WebContext` that holds the chain. The store reads the time from an
// injected clock, thus a test moves the time with no real wait. It reads the
// date now from an injected source too. It compares an HTTP date of a
// `Retry-After` field to that date.

import Foundation
import Synchronization

/// The cooldowns of the search providers, by the name of the provider.
///
/// A reference type guarded by a `Mutex`, not an actor: each operation is a
/// short read and write of one dictionary, with no suspension point, and each
/// copy of the `Sendable` chain struct must share one store.
final class ProviderCooldowns: Sendable {
    /// The largest `Duration.seconds(Int64)`: the cooldown of a `Retry-After`
    /// time that is longer. The provider then waits for the life of the
    /// store. The end of a cooldown also stops here. Thus the skip note can
    /// always show the seconds that are left as an `Int64`.
    static let longestCooldown = Duration.seconds(Int64.max)

    /// The time since the store was made, read from the clock of the store.
    private let elapsed: @Sendable () -> Duration

    /// The date now, which a `Retry-After` HTTP date is compared to.
    private let date: @Sendable () -> Date

    /// The end of each cooldown, as the time since the store was made, by
    /// the name of the provider.
    private let ends = Mutex<[String: Duration]>([:])

    /// Makes a store with no cooldown.
    ///
    /// - Parameters:
    ///   - clock: The clock that gives the time of each cooldown.
    ///   - date: The date now, which a `Retry-After` HTTP date is compared
    ///     to.
    init(clock: some Clock<Duration>, date: @escaping @Sendable () -> Date) {
        let start = clock.now
        elapsed = { start.duration(to: clock.now) }
        self.date = date
    }

    /// The time that is left in the cooldown of a provider.
    ///
    /// - Parameter name: The name of the provider.
    /// - Returns: The time that is left, or `nil` when the provider has no
    ///   cooldown or its cooldown ended.
    func remainingCooldown(of name: String) -> Duration? {
        let now = elapsed()
        return ends.withLock { ends in
            guard let end = ends[name] else { return nil }
            guard end > now else {
                ends[name] = nil
                return nil
            }
            return end - now
        }
    }

    /// Starts the cooldown of a provider that sent HTTP 429 or 503, when the
    /// response gives a time. A new cooldown replaces the cooldown that the
    /// provider had. A response with no time starts no cooldown — see the
    /// header of this file.
    ///
    /// - Parameters:
    ///   - name: The name of the provider.
    ///   - retryAfter: The `Retry-After` header of the response, or `nil`
    ///     when the response has none.
    func startCooldown(of name: String, retryAfter: String?) {
        guard let delay = Self.cooldown(forRetryAfter: retryAfter, at: date()) else { return }
        let now = elapsed()
        let end = delay > Self.longestCooldown - now ? Self.longestCooldown : now + delay
        ends.withLock { $0[name] = end }
    }

    /// The time of a cooldown for a `Retry-After` header.
    ///
    /// The header is a number of seconds (`120`) or an HTTP date (RFC 9110,
    /// section 10.2.3). RFC 9110, section 5.6.7: a recipient MUST accept all
    /// three forms of an HTTP date — the IMF-fixdate
    /// (`Sun, 06 Nov 1994 08:49:37 GMT`), the obsolete RFC 850 form
    /// (`Sunday, 06-Nov-94 08:49:37 GMT`), and the obsolete form of `asctime()`
    /// (`Sun Nov  6 08:49:37 1994`).
    ///
    /// - Parameters:
    ///   - retryAfter: The header, or `nil` when the response has none.
    ///   - now: The time of the response, which an HTTP date is compared to.
    /// - Returns: The time of the header, with no maximum. A date in the past
    ///   gives zero. A number that is larger than each `Int64` gives
    ///   ``longestCooldown``. No header gives `nil`. A header that is not a
    ///   number and not an HTTP date also gives `nil`. This is the one place
    ///   of the rule "no time, no cooldown" (see the header of this file).
    static func cooldown(forRetryAfter retryAfter: String?, at now: Date) -> Duration? {
        guard let text = retryAfter?.trimmingCharacters(in: .whitespaces) else { return nil }
        return seconds(in: text)
            ?? HTTPDate.date(in: text, now: now).map { .seconds(max($0.timeIntervalSince(now), 0)) }
    }

    /// Reads a `Retry-After` value that is a number of seconds.
    ///
    /// - Parameter text: The value, with no whitespace at the start or the
    ///   end.
    /// - Returns: The time, ``longestCooldown`` for a number that is larger
    ///   than each `Int64`, or `nil` when the value is not a whole number of
    ///   zero or more.
    private static func seconds(in text: String) -> Duration? {
        guard !text.isEmpty, text.allSatisfy(\.isASCIIDigit) else { return nil }
        return Int64(text).map { .seconds($0) } ?? longestCooldown
    }
}

/// The three forms of an HTTP date of RFC 9110, section 5.6.7.
enum HTTPDate {
    /// The pattern of the IMF-fixdate: `Sun, 06 Nov 1994 08:49:37 GMT`.
    private static let imfFixdatePattern = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"

    /// The pattern of the obsolete RFC 850 form: `Sunday, 06-Nov-94 08:49:37 GMT`.
    private static let rfc850Pattern = "EEEE, dd-MMM-yy HH:mm:ss 'GMT'"

    /// The pattern of the obsolete form of `asctime()`, after each run of
    /// spaces became one space: `Sun Nov 6 08:49:37 1994`.
    private static let asctimePattern = "EEE MMM d HH:mm:ss yyyy"

    /// RFC 9110, section 5.6.7: a two-digit year that appears to be more than
    /// 50 years in the future is the most recent year in the past with the
    /// same last two digits.
    private static let twoDigitYearFutureLimit = 50

    /// The number of years in a century: the span of the years that two
    /// digits can name.
    private static let yearsInACentury = 100

    /// Reads an HTTP date in one of its three forms.
    ///
    /// - Parameters:
    ///   - text: The value, with no whitespace at the start or the end.
    ///   - now: The time that a two-digit year is read near.
    /// - Returns: The date, or `nil` when the value is in no form.
    static func date(in text: String, now: Date) -> Date? {
        let oneSpace = text.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        for pattern in [imfFixdatePattern, rfc850Pattern, asctimePattern] {
            if let date = makeFormatter(pattern, now: now).date(from: oneSpace) {
                return date
            }
        }
        return nil
    }

    /// Makes a strict formatter of one pattern in GMT. GMT is the zone of each
    /// HTTP date (RFC 9110, section 5.6.7). The formatter reads the English
    /// names of the days and the months.
    ///
    /// - Parameters:
    ///   - pattern: The pattern.
    ///   - now: The time that a two-digit year is read near.
    /// - Returns: The formatter.
    private static func makeFormatter(_ pattern: String, now: Date) -> DateFormatter {
        let formatter = DateFormatter.makePOSIX(pattern: pattern, zone: .gmt)
        formatter.isLenient = false
        // The formatter puts a two-digit year in the 100 years after this
        // start. The rule moves only a date that is MORE than 50 years ahead.
        // Thus the start is one second after the time 50 years ago. A date
        // that is exactly 50 years ahead stays in the future.
        let fiftyYearsAgo = formatter.calendar.date(
            byAdding: .year, value: twoDigitYearFutureLimit - yearsInACentury, to: now)
        formatter.twoDigitStartDate = fiftyYearsAgo.flatMap {
            formatter.calendar.date(byAdding: .second, value: 1, to: $0)
        }
        return formatter
    }
}

private extension Character {
    /// `true` for the ASCII digits `0` to `9`.
    var isASCIIDigit: Bool {
        isASCII && isWholeNumber
    }
}
