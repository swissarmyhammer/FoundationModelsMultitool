// `LineRange` — the range of lines of one read, from `start` to `end`, which
// `read shell`, `tools.shell.getLines` and `read file` share.
//
// The three reads take the same two parameters, with the same texts and the
// same rule for a range that reads nothing. Thus the model reads one rule on
// each surface. A range is one read: it is not a page, and it has no cursor.

/// The texts and the check of a line range of one read.
enum LineRange {
    /// The number of the first line. A read counts the lines from it.
    static let firstLineNumber = 1

    /// The `@Guide` text of `start`: the first line number of a read.
    static let startText = "The first line number to read. Omit it to read from the first line."

    /// The `@Guide` text of `end`: the last line number of a read.
    static let endText = "The last line number to read. Omit it to read to the last line."

    /// Why a `start...end` range reads nothing, or `nil` when the range is
    /// readable.
    ///
    /// - Parameters:
    ///   - start: The first line number the read asks for.
    ///   - end: The last line number the read asks for, or `nil` for no upper
    ///     bound.
    /// - Returns: The repair, or `nil`.
    static func repair(start: Int, end: Int?) -> String? {
        if start < firstLineNumber {
            return "A read counts the lines from \(firstLineNumber), thus a start of \(start) reads nothing. "
                + "Ask for a start of \(firstLineNumber) or more."
        }
        if let end, end < start {
            return "The end \(end) stands before the start \(start), thus the range reads nothing. "
                + "Ask for an end of \(start) or more."
        }
        return nil
    }
}
