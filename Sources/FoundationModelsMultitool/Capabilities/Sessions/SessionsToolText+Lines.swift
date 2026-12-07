// The text rules of the answers of the `sessions` tool: no text of another
// party can make a line or a field of an answer.
//
// A model reads an answer line by line, and a line field by field. A title, a
// tag, an author, a folder, a part of a transcript or an error of a host could
// thus look like the next session, message or turn, or like a message number
// or an entry id. Such a text goes into an answer in one of two ways only:
//
// - A value in a line is a JSON string. `SessionsToolLine` has this form for
//   each `String` of its interpolation, so that a value that a later change
//   adds also has it. `word:` gives the bare text when each character of it is
//   in a small safe set, else the JSON string. `own:` is only for a text that
//   the source of this package writes.
// - `fenced(_:label:)` makes a block that keeps the line breaks of the text, in
//   a fence that the text cannot close.
//
// The fields that this package makes come before the text of another party,
// where this is possible.

import Foundation
import FoundationModelsExtras
import ULID

/// A line of an answer, or a part of one. The literal text stays as written,
/// and each `String` of the interpolation is a JSON string.
struct SessionsToolLine: ExpressibleByStringInterpolation, Sendable, Equatable {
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

        /// Adds a text of another party as a JSON string.
        ///
        /// - Parameter foreign: The text.
        mutating func appendInterpolation(_ foreign: String) {
            text += SessionsToolText.quoted(foreign)
        }

        /// Adds a text of another party that is one word in most answers: an
        /// id, a short name or a path. It has no quotation marks when each
        /// character of it is safe.
        ///
        /// - Parameter foreign: The text.
        mutating func appendInterpolation(word foreign: String) {
            text += SessionsToolText.isSafeWord(foreign) ? foreign : SessionsToolText.quoted(foreign)
        }

        /// Adds the description of an error of a host as a JSON string.
        ///
        /// - Parameter error: The error.
        mutating func appendInterpolation(error: any Error) {
            text += SessionsToolText.quoted("\(error)")
        }

        /// Adds a part of a line.
        ///
        /// - Parameter line: The part.
        mutating func appendInterpolation(_ line: SessionsToolLine) {
            text += line.text
        }

        /// Adds a number.
        ///
        /// - Parameter number: The number.
        mutating func appendInterpolation(_ number: Int) {
            text += String(number)
        }

        /// Adds the id of a session.
        ///
        /// - Parameter id: The id.
        mutating func appendInterpolation(_ id: ULID) {
            text += id.ulidString
        }

        /// Adds the id of a message.
        ///
        /// - Parameter id: The id.
        mutating func appendInterpolation(_ id: MailID) {
            text += "\(id)"
        }

        /// Adds a date.
        ///
        /// - Parameter date: The date.
        mutating func appendInterpolation(_ date: Date) {
            text += date.formatted(.iso8601)
        }

        /// Adds a text that the source of this package writes, with no change.
        ///
        /// - Parameter own: The text. It has no text of another party.
        mutating func appendInterpolation(own: String) {
            text += own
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

    /// Makes a line from its text.
    ///
    /// - Parameter text: The text, which follows the rules already.
    fileprivate init(text: String) {
        self.text = text
    }
}

extension Sequence<SessionsToolLine> {
    /// The parts as one part.
    ///
    /// - Parameter separator: The text between two parts.
    /// - Returns: The part.
    func joined(separator: String) -> SessionsToolLine {
        SessionsToolLine(text: map(\.text).joined(separator: separator))
    }
}

extension SessionsToolText {
    /// The fewest backticks of a fence.
    private static let minimumFenceLength = 3

    /// The backtick.
    private static let backtick: Unicode.Scalar = "`"

    /// The backtick, and each scalar that the normalization NFKC makes a
    /// backtick.
    static let backtickForms: Set<Unicode.Scalar> = [backtick, "\u{1FEF}", "\u{FF40}"]

    /// The quotation mark and the backslash, and each scalar that the
    /// normalization NFKC makes a text with one of them.
    static let quoteForms: Set<Unicode.Scalar> = ["\"", "\\", "\u{FE68}", "\u{FF02}", "\u{FF3C}"]

    /// The characters of a word with no quotation marks, with the ASCII
    /// letters and digits. The set has no space, no comma, no bracket and no
    /// quotation mark, so a word cannot have a second field in it.
    private static let safeWordMarks: Set<Unicode.Scalar> = ["-", "_", ".", ":", "/", "@", "+", "~"]

    /// A line of an answer.
    ///
    /// - Parameter line: The line.
    /// - Returns: The text of the line.
    static func singleLine(_ line: SessionsToolLine) -> String {
        line.text
    }

    /// A text as a JSON string. The result has no line break and no control
    /// character, and only its last character ends the string.
    ///
    /// - Parameter text: The text.
    /// - Returns: The JSON string, with its quotation marks.
    static func quoted(_ text: String) -> String {
        var result = "\""
        for (index, scalar) in text.unicodeScalars.enumerated() {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case _ where needsEscape(scalar) || (index == 0 && scalar.properties.isGraphemeExtend):
                result += String(scalar).utf16.map { String(format: "\\u%04X", $0) }.joined()
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    /// Whether a text can stand in a line with no quotation marks.
    ///
    /// - Parameter text: The text.
    /// - Returns: True when the text is not empty and each character of it is
    ///   safe.
    static func isSafeWord(_ text: String) -> Bool {
        !text.isEmpty
            && text.unicodeScalars.allSatisfy { scalar in
                scalar.isASCII && (scalar.properties.isAlphabetic || scalar.properties.numericType != nil)
                    || safeWordMarks.contains(scalar)
            }
    }

    /// A text that has something to show.
    ///
    /// - Parameter text: The text, or `nil`.
    /// - Returns: The text, or `nil` when it has only space and line breaks.
    static func visible(_ text: String?) -> String? {
        text.flatMap { text in
            text.unicodeScalars.allSatisfy { $0.properties.isWhitespace || isLineBreak($0) } ? nil : text
        }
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

    /// A fence that is longer than the number of all backticks of each line of
    /// `text`, and at least ``minimumFenceLength`` long.
    ///
    /// The count does not look for runs. Thus it is not important which
    /// characters a reader does not see, or removes: no line can become a run
    /// as long as the fence. Only the line feed ends a line here, because a
    /// reader can remove each other control character.
    ///
    /// - Parameter text: The fenced text.
    /// - Returns: The fence.
    static func fence(around text: String) -> String {
        let lineCounts = text.unicodeScalars.split(separator: "\n").map { line in
            line.count(where: backtickForms.contains)
        }
        return String(repeating: "`", count: max(minimumFenceLength, (lineCounts.max() ?? 0) + 1))
    }

    /// Whether a JSON string has the code of a scalar in place of the scalar.
    ///
    /// - Parameter scalar: The scalar.
    /// - Returns: True for a control character, a line break, and a scalar that
    ///   a normalization makes a quotation mark or a backslash.
    private static func needsEscape(_ scalar: Unicode.Scalar) -> Bool {
        isLineBreak(scalar) || quoteForms.contains(scalar)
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
}
