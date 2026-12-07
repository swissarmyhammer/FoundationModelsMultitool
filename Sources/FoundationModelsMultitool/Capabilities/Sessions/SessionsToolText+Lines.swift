// The line rule of the answers of the `sessions` tool: no text of another
// party can make a line of an answer.
//
// A model reads an answer line by line. A title, a tag, an author, a folder, a
// part of a transcript or an error of a host with a line break in it could
// thus look like the next session, message or turn. Such a text goes into an
// answer in one of two ways only:
//
// - `singleLine(_:)` makes a line. It puts each value of its interpolation on
//   one line, so that a value that a later change adds also follows the rule.
// - `fenced(_:label:)` makes a block that keeps the line breaks of the text,
//   in a fence that the text cannot close.

import Foundation

/// A line of an answer. The literal text stays as written, and each value of
/// the interpolation goes on one line (``SessionsToolText/oneLine(_:)``).
struct SessionsToolLine: ExpressibleByStringInterpolation {
    /// The interpolation of a line.
    struct StringInterpolation: StringInterpolationProtocol {
        /// The text of the line.
        fileprivate var text = ""

        /// Makes an empty interpolation.
        ///
        /// - Parameters:
        ///   - literalCapacity: The size of the literal text.
        ///   - interpolationCount: The number of values.
        init(literalCapacity: Int, interpolationCount: Int) {
            text.reserveCapacity(literalCapacity)
        }

        /// Adds a part that the source of this package writes.
        ///
        /// - Parameter literal: The part.
        mutating func appendLiteral(_ literal: String) {
            text += literal
        }

        /// Adds a value on one line.
        ///
        /// - Parameter value: The value.
        mutating func appendInterpolation(_ value: some Any) {
            text += SessionsToolText.oneLine("\(value)") ?? ""
        }
    }

    /// The text of the line.
    let text: String

    /// Makes a line with no value.
    ///
    /// - Parameter value: The text.
    init(stringLiteral value: String) {
        text = value
    }

    /// Makes a line from its parts.
    ///
    /// - Parameter stringInterpolation: The parts.
    init(stringInterpolation: StringInterpolation) {
        text = stringInterpolation.text
    }
}

extension SessionsToolText {
    /// The fewest backticks of a fence.
    private static let minimumFenceLength = 3

    /// The backtick, and the character that a normalization of the text makes
    /// a backtick.
    private static let fenceScalars: Set<Unicode.Scalar> = ["`", "\u{1FEF}"]

    /// A line of an answer, with each value of its interpolation on one line.
    ///
    /// - Parameter line: The line.
    /// - Returns: The text of the line.
    static func singleLine(_ line: SessionsToolLine) -> String {
        line.text
    }

    /// A text on one line: one space replaces each run of line breaks.
    ///
    /// - Parameter text: The text.
    /// - Returns: The line, or `nil` when the text has nothing else than line
    ///   breaks.
    static func oneLine(_ text: String) -> String? {
        let parts = text.unicodeScalars.split(whereSeparator: isLineBreak)
        return parts.isEmpty ? nil : parts.map(String.init).joined(separator: " ")
    }

    /// Whether a text has a line break, so that it needs a fence.
    ///
    /// - Parameter text: The text.
    /// - Returns: True when a reader can see more than one line.
    static func hasLineBreak(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isLineBreak)
    }

    /// A block with a text in a fence.
    ///
    /// - Parameters:
    ///   - text: The text, which does not change.
    ///   - label: The label after the first fence. The default is none.
    /// - Returns: The block.
    static func fenced(_ text: String, label: String = "") -> String {
        let marker = fence(around: text)
        return "\(marker)\(label)\n\(text)\n\(marker)"
    }

    /// A fence of backticks longer than each run of backticks in `text`, and
    /// at least ``minimumFenceLength`` long.
    ///
    /// The count reads Unicode scalars, because a backtick and a joined scalar
    /// after it are one `Character` that is not equal to a backtick. A scalar
    /// that a reader does not see, or that joins the character before it, does
    /// not end a run.
    ///
    /// - Parameter text: The fenced text.
    /// - Returns: The fence.
    static func fence(around text: String) -> String {
        var run = 0
        var longestRun = 0
        for scalar in text.unicodeScalars {
            if fenceScalars.contains(scalar) {
                run += 1
                longestRun = max(longestRun, run)
            } else if !isJoined(scalar) {
                run = 0
            }
        }
        return String(repeating: "`", count: max(minimumFenceLength, longestRun + 1))
    }

    /// Whether a scalar can end a line.
    ///
    /// This is each control character, the line separator and the paragraph
    /// separator. Swift, Unicode and a model do not agree on the characters
    /// that end a line, and this set holds all of them.
    ///
    /// - Parameter scalar: The scalar.
    /// - Returns: True for a line break.
    private static func isLineBreak(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator: true
        default: false
        }
    }

    /// Whether a scalar is not visible, or is a part of the character before
    /// it.
    ///
    /// - Parameter scalar: The scalar.
    /// - Returns: True for such a scalar.
    private static func isJoined(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isDefaultIgnorableCodePoint || scalar.properties.isGraphemeExtend
            || scalar.properties.generalCategory == .format
    }
}
