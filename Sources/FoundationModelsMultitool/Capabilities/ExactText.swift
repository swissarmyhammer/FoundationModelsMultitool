// The compare of the texts of a caller by their bytes (card ^1g46jpr).
//
// `==` of a `String`, a `Set<String>`, a `[String: X]` dictionary and
// `hasPrefix` call two canonically equivalent texts equal: U+037E and `;`, the
// Kelvin sign U+212A and `K`, an e acute in one scalar and in two. The shell,
// git, a file system, an MCP server and a rule of a host can compare the
// bytes. So a check that compares as Swift does can decide about one text while
// the other one runs, and a de-duplication can keep one of two different
// things. Each such compare of this package uses the bytes.
//
// This can move to FoundationModelsExtras; it is removed here then.

extension StringProtocol {
    /// True when each byte of the text is an ASCII byte. Such a text is equal for Swift only to the same bytes, or to
    /// a text that is not ASCII, for example the Kelvin sign for `K`.
    var isASCIIText: Bool {
        utf8.allSatisfy(UTF8.isASCII)
    }

    /// Tells if two texts have the same UTF-8 bytes.
    ///
    /// - Parameter other: The other text.
    /// - Returns: True when each byte is the same. `==` is also true for two canonically equivalent texts.
    func hasSameBytes(as other: some StringProtocol) -> Bool {
        utf8.elementsEqual(other.utf8)
    }
}

extension Sequence where Element == String {
    /// Tells if one of the texts has the bytes of `text`. `contains(_:)` is also true for a text that is only
    /// canonically equivalent to it.
    ///
    /// - Parameter text: The text.
    /// - Returns: True when one has its bytes.
    func containsBytes(of text: String) -> Bool {
        contains { element in element.hasSameBytes(as: text) }
    }

    /// Each text one time, by its bytes, in the order of the first one. A `Set<String>` keeps one of two texts that
    /// are only canonically equivalent.
    ///
    /// - Returns: The texts.
    func uniquedByBytes() -> [String] {
        var seen = Set<[UInt8]>()
        return filter { element in seen.insert(Array(element.utf8)).inserted }
    }
}

extension Dictionary where Key == String {
    /// The value of the key with the bytes of `key`, or `nil`. `self[key]` also gives the value of a key that is only
    /// canonically equivalent to `key`.
    subscript(exactly key: String) -> Value? {
        guard let index = index(forKey: key), self[index].key.hasSameBytes(as: key) else {
            return nil
        }
        return self[index].value
    }
}

extension Set where Element == String {
    /// Tells if the set holds a text that Swift calls equal to `text` and whose bytes are not the bytes of `text`.
    ///
    /// - Parameter text: The text.
    /// - Returns: True when it holds such a look-alike.
    func holdsLookalike(of text: String) -> Bool {
        firstIndex(of: text).map { index in !self[index].hasSameBytes(as: text) } ?? false
    }
}
