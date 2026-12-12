// `FileLines` — pure, IO-free line model and freshness token of the files
// capability.
//
// The files verbs read, search, edit and patch a file by its physical
// lines. This one type is the single place that splits text into lines (with
// each terminator kept, so a join of the lines gives the text back byte for
// byte) and that computes the whole-file freshness token. `read file`, `edit
// file`, `search files` (the grep engine), the patch parser and the atomic
// writer all take their lines from here, thus no two verbs disagree about
// where a line ends.
//
// The line scan and the freshness token are a port of the `split_lines` and
// of the `md5`-based `shared_utils::whole_file_hash` of the Rust
// `swissarmyhammer-tools` `files` tool. The lines carry no hash and no tag: a
// line is its number and its text.

import CryptoKit
import Foundation

/// Pure, IO-free line model and freshness token of the files capability.
enum FileLines {

    // MARK: Whole-file freshness token

    /// Compute the whole-file freshness token as the lowercase-hex MD5 digest of the full file bytes.
    ///
    /// This is the `hash` the `read file` tool surfaces and the write /
    /// edit guards re-derive from on-disk bytes to detect whole-file staleness.
    /// MD5 is used purely for change detection (not security), mirroring the Rust
    /// `whole_file_hash` (`format!("{:x}", md5::compute(bytes))`).
    ///
    /// - Parameter bytes: the full on-disk file bytes.
    /// - Returns: a 32-character lowercase hex string.
    static func wholeFileHash(bytes: Data) -> String {
        Insecure.MD5.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Line splitting

    /// A single line of content paired with its original terminator.
    ///
    /// The ``text`` excludes the terminator; the ``terminator`` is the sequence
    /// that followed it (`\n`, `\r\n`, `\r`, or `""` for a final unterminated
    /// line). Splitting and then concatenating `text + terminator` over every
    /// line reproduces the original content exactly.
    struct Line {
        /// The line text, excluding its terminator.
        let text: String

        /// The line's original terminator, or `""` for a final unterminated line.
        let terminator: String
    }

    /// Split `content` into physical lines, preserving each line's original terminator.
    ///
    /// Mirrors the Rust `split_lines`: scans over Unicode scalars (not
    /// graphemes, so `\r\n` is treated as two scalars — a bare `\r` and a `\n` —
    /// exactly as the Rust byte scan does, rather than as a single grapheme
    /// cluster). Empty content yields no lines; content ending in a terminator
    /// yields no phantom trailing empty line. This is the single line model the
    /// line numbers of `read file` and of the edit corrections count against.
    ///
    /// - Parameter content: the text to split into physical lines.
    /// - Returns: the physical lines in order, each paired with its original
    ///   terminator; empty for empty content.
    static func splitLines(_ content: String) -> [Line] {
        var result: [Line] = []
        let scalars = content.unicodeScalars
        let end = scalars.endIndex
        var i = scalars.startIndex
        var lineStart = i

        func text(upTo index: String.UnicodeScalarView.Index) -> String {
            String(String.UnicodeScalarView(scalars[lineStart..<index]))
        }

        while i < end {
            guard let terminator = Self.lineTerminator(in: scalars, at: i, end: end) else {
                i = scalars.index(after: i)
                continue
            }
            result.append(Line(text: text(upTo: i), terminator: terminator))
            i = scalars.index(i, offsetBy: terminator.unicodeScalars.count)
            lineStart = i
        }
        if lineStart < end {
            result.append(Line(text: text(upTo: end), terminator: ""))
        }
        return result
    }

    /// The line terminator beginning at `index`, or `nil` when ordinary text sits there.
    ///
    /// Recognizes the three terminators the line model preserves — `\n`, `\r\n`,
    /// and a lone `\r` — with `\r\n` taking precedence over the bare `\r` so a
    /// CRLF is never split into two lines. Isolating that decision here reduces
    /// ``splitLines(_:)``'s loop to a flat "terminator or not" fork instead of
    /// an if / else-if chain with a third case nested inside it.
    ///
    /// - Parameters:
    ///   - scalars: the content's Unicode scalars.
    ///   - index: the position to test; must be within `scalars`.
    ///   - end: the scalars' end index.
    /// - Returns: the terminator sequence found at `index`, or `nil` when the
    ///   scalar there is ordinary text. The returned string's scalar count is
    ///   exactly how far a scan advances past it.
    private static func lineTerminator(
        in scalars: String.UnicodeScalarView,
        at index: String.UnicodeScalarView.Index,
        end: String.UnicodeScalarView.Index
    ) -> String? {
        switch scalars[index] {
        case "\n":
            return "\n"
        case "\r":
            let next = scalars.index(after: index)
            return next < end && scalars[next] == "\n" ? "\r\n" : "\r"
        default:
            return nil
        }
    }
}
