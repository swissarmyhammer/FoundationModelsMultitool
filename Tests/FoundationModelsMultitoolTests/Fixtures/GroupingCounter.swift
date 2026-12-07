import FoundationModelsExtras
import Testing

/// A token counter of a test. Only ``units`` is additive: each other counter puts
/// characters on the two sides of a border into one token, as a tokenizer does.
enum GroupingCounter: Sendable, CustomTestStringConvertible {
    /// One token for each UTF-16 unit.
    case units

    /// One token for each group of so many UTF-16 units.
    case groups(Int)

    /// One token for each group of at most so many characters of one kind: the
    /// letters and the digits, or the others.
    case runs(Int)

    /// One counter of each kind, with more than one size of a group.
    static let all: [GroupingCounter] = [.units, .groups(3), .groups(4), .groups(7), .runs(4), .runs(5)]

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
            return (text.utf16.count + size - 1) / size
        case .runs(let size):
            var tokens = 0
            var length = 0
            var lastIsWord: Bool?
            for unit in text.utf8 {
                let isWord = (48...57).contains(unit) || (65...90).contains(unit) || (97...122).contains(unit)
                if isWord != lastIsWord || length == size {
                    (tokens, length) = (tokens + 1, 0)
                }
                (length, lastIsWord) = (length + 1, isWord)
            }
            return tokens
        }
    }

    /// A budget with this counter.
    ///
    /// - Parameter left: The free tokens.
    /// - Returns: The budget.
    func budget(_ left: Int) -> ModelTextBudget {
        ModelTextBudget(tokensLeft: { left }, countTokens: { count($0) })
    }
}
