import FoundationModelsExtras
import Testing

/// A token counter of a test. Only ``units`` is additive: each other counter puts
/// characters on the two sides of a border into one token, as a tokenizer does.
enum GroupingCounter: Sendable, CustomTestStringConvertible {
    /// One token for each UTF-16 unit.
    case units

    /// One token for each group of so many UTF-16 units.
    case groups(Int)

    /// One token for each group of so many UTF-8 bytes.
    case bytes(Int)

    /// One token for each group of so many characters.
    case characters(Int)

    /// One token for each group of at most so many characters of one kind: the
    /// letters and the digits, or the others.
    case runs(Int)

    /// The characters of a token of English text, as a usual estimate. The
    /// other sizes are the ones near it, and a size that has no common divisor
    /// with them.
    static let usualSize = 4

    /// A group that is smaller than ``usualSize``.
    static let smallSize = usualSize - 1

    /// A group that is larger than ``usualSize``.
    static let largeSize = usualSize + 1

    /// A group that is larger than a short word.
    static let wordSize = smallSize + usualSize

    /// One counter of each kind, with more than one size of a group.
    static let all: [GroupingCounter] = [
        .units, .groups(smallSize), .groups(usualSize), .groups(wordSize), .runs(usualSize), .runs(largeSize),
        .bytes(usualSize), .characters(usualSize),
    ]

    /// Tells if a byte is a letter or a digit of ASCII.
    ///
    /// The function compares the byte with the bounds. It calls no generic
    /// function: a debug build looks up the type of each generic call, and a
    /// count of a long text calls this function for each byte. Many tests at
    /// the same time then wait on the type lookups of the runtime.
    ///
    /// - Parameter unit: The byte.
    /// - Returns: `true` for a letter or a digit.
    private static func isWord(_ unit: UInt8) -> Bool {
        (unit >= UInt8(ascii: "0") && unit <= UInt8(ascii: "9"))
            || (unit >= UInt8(ascii: "A") && unit <= UInt8(ascii: "Z"))
            || (unit >= UInt8(ascii: "a") && unit <= UInt8(ascii: "z"))
    }

    var testDescription: String { "\(self)" }

    /// Counts the tokens of a text.
    ///
    /// - Parameter text: The text.
    /// - Returns: The tokens.
    func count(_ text: String) -> Int {
        switch self {
        case .units:
            return text.utf16.count
        case .groups(let size):
            return Self.groups(of: size, in: text.utf16.count)
        case .bytes(let size):
            return Self.groups(of: size, in: text.utf8.count)
        case .characters(let size):
            return Self.groups(of: size, in: text.count)
        case .runs(let size):
            var tokens = 0
            var length = 0
            var lastIsWord: Bool?
            for unit in text.utf8 {
                let isWord = Self.isWord(unit)
                if isWord != lastIsWord || length == size {
                    (tokens, length) = (tokens + 1, 0)
                }
                (length, lastIsWord) = (length + 1, isWord)
            }
            return tokens
        }
    }

    /// The number of groups in a length. The last group can be smaller.
    private static func groups(of size: Int, in length: Int) -> Int {
        (length + size - 1) / size
    }

    /// A budget with this counter.
    ///
    /// - Parameter left: The free tokens.
    /// - Returns: The budget.
    func budget(_ left: Int) -> ModelTextBudget {
        ModelTextBudget(tokensLeft: { left }, countTokens: { count($0) })
    }
}
