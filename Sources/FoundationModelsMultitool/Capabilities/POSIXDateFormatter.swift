// `DateFormatter.makePOSIX(pattern:zone:)` — the one formatter of a fixed
// date pattern.
//
// Some texts have a fixed pattern, for example the text of
// `now` of the group `environment` and an HTTP date of a `Retry-After` header. Such a
// text must not change with the language or the calendar of the user. Thus
// each such formatter has the Gregorian calendar and the `en_US_POSIX` locale.

import Foundation

extension DateFormatter {
    /// The locale whose names and digits never change with the settings of
    /// the user.
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    /// Makes a formatter of a fixed pattern, with the Gregorian calendar and
    /// the `en_US_POSIX` locale, in one time zone.
    ///
    /// - Parameters:
    ///   - pattern: The date pattern.
    ///   - zone: The time zone of the text.
    /// - Returns: The formatter.
    static func makePOSIX(pattern: String, zone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        formatter.calendar = calendar
        formatter.locale = posixLocale
        formatter.timeZone = zone
        formatter.dateFormat = pattern
        return formatter
    }
}
