// `CountedNoun` — a count and its noun, in the singular for one thing and in
// the plural for each other count, for a note that tells a count.

/// A count and its noun, as the text of a note gives them.
enum CountedNoun {
    /// The one count that takes the singular noun.
    static let singularCount = 1

    /// The count and the noun that agrees with it.
    ///
    /// - Parameters:
    ///   - count: The count.
    ///   - singular: The noun for ``singularCount`` thing.
    ///   - plural: The noun for each other count.
    /// - Returns: The count, a space and the noun, for example `3 attempts`.
    static func text(_ count: Int, singular: String, plural: String) -> String {
        "\(count) \(count == singularCount ? singular : plural)"
    }
}
