// `Hashline` — pure, IO-free hashline anchor primitives for line tagging
// and drift-tolerant resolution.
//
// A behavioral port of `../FoundationModelsFileTool/Sources/FileTool/
// Hashline.swift`, except the resolution of an anchor: the sibling follows a
// moved line in a window on its hash alone, and here the text decides (see
// below). The sibling declares the type `public` for its own module surface;
// this package keeps it internal, the same way `PathGuard` and
// `PathCorrective` beside it do.
//
// eventplan.md § "Consolidation of the siblings": the files capability's
// read and edit verbs consume these primitives. `read file` tags content so
// the model can reference specific lines; `edit file` resolves those
// anchors back to lines, follows a line that moved when the `|text` of the
// anchor confirms it, and rejects stale edits (the referenced line's content
// changed, or it moved with no text to confirm it). The verbs
// arrive on the file-verb cards this card blocks; until then the golden
// suite (`HashlineTests`) is the one caller.
//
// The hash, the tags and the parse of an anchor are an algorithm-exact port
// of the Rust `swissarmyhammer-hashline` crate (plus the `md5`-based
// whole-file freshness token from `swissarmyhammer-tools`'
// `shared_utils::whole_file_hash`). They are ported byte-for-byte so anchors
// emitted by the Rust `files` tool parse here, and the reverse also holds —
// one anchor dialect across the ecosystem. Golden vectors generated from the
// Rust crate pin that parity
// (`Tests/FoundationModelsMultitoolTests/FilesGoldens/hashline-golden.json`).
//
// The resolution of an anchor differs from Rust on purpose (card ^442p8ys):
// Rust follows a line that moved up to 50 lines on its hash alone, and here
// the text of the anchor decides, in the whole content. A one-byte hash
// cannot confirm a line. Thus the golden vectors of a line that moved with
// no text expect no line here.

import CryptoKit
import Foundation

/// Pure, IO-free hashline anchor primitives for line tagging and drift-tolerant resolution.
///
/// A *hashline anchor* tags a line of text with its 1-based line number and a
/// short content hash, rendered as `N:HH` (for example `42:a3`). See the file
/// header for the port provenance and the cross-tool dialect contract.
enum Hashline {
    // MARK: Per-line hash

    /// Compute the staleness hash of a single line.
    ///
    /// The line is hashed with leading and trailing *horizontal* whitespace
    /// (spaces and tabs) stripped but interior whitespace preserved, then reduced
    /// `mod 256`. The result is a coarse fingerprint: 256 distinct values are
    /// enough to detect that a line's content changed, not to uniquely identify
    /// it; the line number disambiguates hash collisions.
    ///
    /// Re-indenting a line (changing only leading/trailing horizontal
    /// whitespace) yields the same hash; changing interior content differs.
    ///
    /// - Parameter line: the line text (line terminator excluded).
    /// - Returns: the low byte of the CRC-32 of the trimmed line bytes.
    static func hashLine(_ line: String) -> UInt8 {
        let trimmed = trimHorizontal(line)
        return UInt8(crc32(Array(trimmed.utf8)) & lowByteMask)
    }

    /// The number of hexadecimal digits an anchor's line-content hash occupies.
    ///
    /// The line hash is a single byte, so it renders as (and parses back from)
    /// exactly two hex characters. ``renderHash(_:)`` pads to this width and
    /// ``parseAnchor(_:)`` requires exactly this many hex digits, so the anchor
    /// dialect's hash width is defined in one place.
    private static let hashHexDigits = 2

    /// The radix an anchor's hash digits parse under: hexadecimal.
    private static let hexRadix = 16

    /// Render a hash byte as two lowercase hexadecimal characters.
    ///
    /// For example, `0xa3` renders as `"a3"` and `0x0f` as `"0f"`.
    ///
    /// - Parameter hash: the hash byte to render.
    /// - Returns: two lowercase hexadecimal characters.
    static func renderHash(_ hash: UInt8) -> String {
        String(format: "%0\(hashHexDigits)x", hash)
    }

    // MARK: Tagging

    /// Annotate each line of `content` with a hashline anchor.
    ///
    /// Each line becomes `N:HH|line`, where `N` is the absolute 1-based line
    /// number (the first line is `startingAtLine`) and `HH` is ``renderHash(_:)``
    /// of ``hashLine(_:)``. Line endings present in `content` (`\n`, `\r\n`,
    /// `\r`, or a mix) are preserved exactly.
    ///
    /// - Parameters:
    ///   - content: the raw file content, terminators intact.
    ///   - startingAtLine: the 1-based line number assigned to the first line.
    /// - Returns: the tagged content as a single string.
    static func tag(lines content: String, startingAtLine: Int) -> String {
        var out = ""
        for (offset, line) in splitLines(content).enumerated() {
            let n = startingAtLine + offset
            out +=
                "\(n)\(anchorLineHashDelimiter)\(renderHash(hashLine(line.text)))\(anchorTextDelimiter)\(line.text)\(line.terminator)"
        }
        return out
    }

    /// The 1-based line number the first line of whole-file tagged content is numbered from.
    private static let firstTaggedLineNumber = 1

    /// Tag `content` with absolute hashline anchors, one entry per physical line.
    ///
    /// Composes ``tag(lines:startingAtLine:)`` from the first line with
    /// ``splitLines(_:)``, returning the per-line tagged text a whole-file
    /// hashline read renders — the single rendering `write file` and `edit file`
    /// both build their result envelopes from, so a chained `edit file` resolves
    /// against identical anchors without an intervening read.
    ///
    /// - Parameter content: the content to tag.
    /// - Returns: the tagged lines, empty for empty content.
    static func taggedLines(of content: String) -> [String] {
        splitLines(tag(lines: content, startingAtLine: firstTaggedLineNumber)).map(\.text)
    }

    // MARK: Whole-file freshness token

    /// Compute the whole-file freshness token as the lowercase-hex MD5 digest of the full file bytes.
    ///
    /// This is the `#hash:` token the `read file` tool surfaces and the write /
    /// edit guards re-derive from on-disk bytes to detect whole-file staleness.
    /// MD5 is used purely for change detection (not security), mirroring the Rust
    /// `whole_file_hash` (`format!("{:x}", md5::compute(bytes))`).
    ///
    /// - Parameter bytes: the full on-disk file bytes.
    /// - Returns: a 32-character lowercase hex string.
    static func wholeFileHash(bytes: Data) -> String {
        Insecure.MD5.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Anchor parsing

    /// The delimiter separating an anchor's `N:HH` head from its optional `|text` suffix.
    ///
    /// Shared by ``tag(lines:startingAtLine:)``, ``parseAnchor(_:)``, and
    /// ``resolveAnchor(_:in:)`` so the dialect is defined in one place.
    private static let anchorTextDelimiter: Character = "|"

    /// The delimiter separating an anchor's line number from its content hash in the `N:HH` head.
    ///
    /// Shared by ``tag(lines:startingAtLine:)`` and ``parseAnchor(_:)`` so the
    /// dialect is defined in one place.
    private static let anchorLineHashDelimiter: Character = ":"

    /// Parse a hashline anchor in the `N:HH` format.
    ///
    /// Returns the 1-based line number and hash. An optional `|text` suffix is
    /// tolerated and ignored here (the caller uses the text for verification or
    /// fallback; see ``resolveAnchor(_:in:)``).
    ///
    /// - Parameter anchorString: the anchor to parse, in the dialect `N:HH` with
    ///   an optional `|text` suffix.
    /// - Returns: the 1-based `line` number and `hash` byte, or `nil` for
    ///   anything that is not a well-formed anchor: the line must parse as a Rust
    ///   `usize` (an optional single leading `+` then a non-empty run of ASCII
    ///   decimal digits — `-` and whitespace rejected) and the hash must be
    ///   exactly two hex digits.
    static func parseAnchor(_ anchorString: String) -> (line: Int, hash: UInt8)? {
        // Strip an optional `|text` suffix; the text is ignored here.
        let anchor: Substring =
            anchorString.firstIndex(of: anchorTextDelimiter).map { anchorString[anchorString.startIndex..<$0] }
            ?? Substring(anchorString)
        guard let colon = anchor.firstIndex(of: anchorLineHashDelimiter) else { return nil }
        let number = anchor[anchor.startIndex..<colon]
        let hex = anchor[anchor.index(after: colon)...]
        guard !number.isEmpty, hex.count == hashHexDigits else { return nil }
        // Match Rust `usize::from_str`: allow one optional leading `+`, then a
        // non-empty ASCII digit run. `-`, whitespace, and non-digits are rejected.
        var digits = number
        if digits.first == "+" { digits = digits.dropFirst() }
        guard !digits.isEmpty,
            digits.allSatisfy({ $0.isASCII && ("0"..."9").contains($0) }),
            let line = Int(digits)
        else { return nil }
        guard let hash = UInt8(hex, radix: hexRadix) else { return nil }
        return (line, hash)
    }

    // MARK: Anchor resolution

    /// Resolve a hashline anchor string against `content`, tolerating drift that its text confirms.
    ///
    /// Returns the **1-based** line number whose content hashes to the anchor's
    /// hash, or `nil` when the anchor is stale/unresolvable.
    ///
    /// The `anchor` carries the dialect `N:HH` with an optional `|text` suffix;
    /// the suffix (when present) confirms a line that moved — see
    /// ``resolveAnchorIn(_:line:hash:text:)`` for the exact rule. A caller that
    /// gets `nil` should fall through to literal interpretation rather than
    /// misapply.
    ///
    /// - Parameters:
    ///   - anchor: the hashline anchor, in the dialect `N:HH` with an optional
    ///     `|text` suffix.
    ///   - content: the text to resolve the anchor against.
    /// - Returns: the **1-based** line number the anchor resolves to, or `nil`
    ///   when the anchor is malformed, stale, or unresolvable.
    static func resolveAnchor(_ anchor: String, in content: String) -> Int? {
        guard let (line, hash) = parseAnchor(anchor) else { return nil }
        let text: String? = anchor.firstIndex(of: anchorTextDelimiter).map {
            String(anchor[anchor.index(after: $0)...])
        }
        return resolveAnchorIn(content, line: line, hash: hash, text: text)
    }

    /// Resolve a hashline anchor to a **1-based** line number, tolerating drift that its text confirms.
    ///
    /// Returns the line number whose content hashes to `hash`.
    ///
    /// The text decides, and no window of lines does (card ^442p8ys). The hash
    /// is one byte, so it cannot confirm a line by itself: near the exact
    /// line, a line of other text has the same hash about one time in 256 for
    /// each line that a search reads. Thus:
    ///
    /// 1. When `text` is present, the nearest line of the whole content whose
    ///    hash is `hash` and whose trimmed text equals the trimmed `text`
    ///    resolves. The search expands symmetrically outward from `line`
    ///    (`0, +1, -1, +2, -2, …`), so the exact line comes first.
    /// 2. Else the exact 1-based `line`, when its content hashes to `hash`.
    /// 3. Else the anchor is stale, and the answer is `nil`: the caller reads
    ///    the content again. A match on the hash alone away from the exact
    ///    line is never used, so an anchor with no text that moved is stale.
    ///
    /// `line == 0` (or any non-positive line) is treated as "no exact candidate"
    /// and the search proceeds from the first line. Performs no IO.
    ///
    /// - Parameters:
    ///   - content: the text to resolve the anchor against.
    ///   - line: the anchor's 1-based line number; `0` or negative means "no
    ///     exact candidate".
    ///   - hash: the content hash a candidate line must match.
    ///   - text: the optional `|text` suffix that confirms a line that moved;
    ///     `nil` when the anchor carried no text.
    /// - Returns: the **1-based** line number the anchor resolves to, or `nil`
    ///   when it is stale.
    static func resolveAnchorIn(_ content: String, line: Int, hash: UInt8, text: String?) -> Int? {
        let lines = splitLines(content).map(\.text)
        return resolveIndex(lines, line: line, hash: hash, text: text).map { $0 + 1 }
    }

    /// Resolve a hashline anchor to a **0-based** index into `lines`.
    ///
    /// `lines` holds the per-line texts of the content (terminators excluded).
    /// Shared core for the resolution entry points; the rule is the one of
    /// ``resolveAnchorIn(_:line:hash:text:)``.
    private static func resolveIndex(_ lines: [String], line: Int, hash: UInt8, text: String?) -> Int? {
        // The exact line as a 0-based index; `line <= 0` -> no exact candidate.
        let exact: Int? = line >= 1 && line <= lines.count ? line - 1 : nil
        if let text {
            let wanted = trimHorizontal(text)
            let confirmed = nearestIndex(from: line >= 1 ? line - 1 : 0, count: lines.count) { index in
                hashLine(lines[index]) == hash && trimHorizontal(lines[index]) == wanted
            }
            if let confirmed { return confirmed }
        }
        return exact.flatMap { hashLine(lines[$0]) == hash ? $0 : nil }
    }

    /// The first index of a range of lines that `matches`, nearest to `center` first.
    ///
    /// The order is `center, center + 1, center - 1, center + 2, …`, and it
    /// reads each index in `0..<count` at most one time. The search reads the
    /// indices one at a time, and it stops at the first match.
    ///
    /// A `center` past the last index starts from the last index, and a
    /// negative `center` starts from the first: the nearest-first order of
    /// the range is the same. Thus a line number of a model, which can be any
    /// number up to `Int.max`, never makes the search allocate or overflow.
    ///
    /// - Parameters:
    ///   - center: the 0-based index to start from.
    ///   - count: the number of lines.
    ///   - matches: tells if an index is the one to find.
    /// - Returns: the nearest index that matches, or `nil` when none does.
    private static func nearestIndex(from center: Int, count: Int, where matches: (Int) -> Bool) -> Int? {
        guard count > 0 else { return nil }
        let start = min(max(center, 0), count - 1)
        let farthest = max(start, count - 1 - start)
        for delta in 0...farthest {
            for index in delta == 0 ? [start] : [start + delta, start - delta]
            where (0..<count).contains(index) && matches(index) {
                return index
            }
        }
        return nil
    }

    // MARK: Tagged blocks

    /// One line of a tagged block: the anchor it carried and the line text that anchor tagged.
    ///
    /// A block entry is one `N:HH|text` line of ``parseBlock(_:)``'s input, held
    /// apart so a caller can resolve the whole block against content
    /// (``resolveBlock(_:in:)``) or recover the untagged text the block describes
    /// (``untaggedText(of:)``).
    struct BlockEntry: Equatable, Sendable {
        /// The anchor's 1-based line number.
        let line: Int

        /// The anchor's line-content hash.
        let hash: UInt8

        /// The line text the anchor tagged, terminator excluded.
        let text: String
    }

    /// The smallest number of lines a tagged block holds.
    ///
    /// One tagged line is an ordinary anchor, which ``parseAnchor(_:)`` already
    /// covers, thus a block starts at two lines.
    private static let minimumBlockLineCount = 2

    /// Parse a run of tagged lines as one multi-line block.
    ///
    /// A *block* is what a caller pastes back after it copies several tagged lines
    /// out of a read: every physical line carries its own `N:HH|text` prefix and
    /// the line numbers ascend one at a time. Such a paste describes a span of
    /// consecutive lines, not one anchor, thus the caller must resolve it as a
    /// span. ``parseAnchor(_:)`` cannot do that job: it reads only the first
    /// prefix and mistakes every line after it for that one anchor's text.
    ///
    /// The rule is deliberately strict — two lines or more, a well-formed prefix
    /// on every one of them, and line numbers that ascend by exactly one — so that
    /// ordinary text which merely holds a line shaped like an anchor is never
    /// mistaken for a block.
    ///
    /// - Parameter text: the candidate block, terminators intact.
    /// - Returns: the entries in order, or `nil` when `text` is not a block.
    static func parseBlock(_ text: String) -> [BlockEntry]? {
        let lines = splitLines(text).map(\.text)
        guard lines.count >= minimumBlockLineCount else { return nil }
        var entries: [BlockEntry] = []
        for line in lines {
            guard let entry = blockEntry(of: line) else { return nil }
            if let previous = entries.last, entry.line != previous.line + 1 { return nil }
            entries.append(entry)
        }
        return entries
    }

    /// Split one tagged line at its prefix: the anchor it carries and the text after `N:HH|`.
    ///
    /// The single reading of one `N:HH|text` line, shared by ``parseBlock(_:)``
    /// and by any caller that removes the prefixes a read pasted back into text.
    /// Unlike ``parseAnchor(_:)``, the `|` delimiter is required: a bare `N:HH`
    /// tags no text.
    ///
    /// - Parameter line: one physical line, terminator excluded.
    /// - Returns: the entry, or `nil` when the line carries no well-formed `N:HH|` prefix.
    static func blockEntry(of line: String) -> BlockEntry? {
        guard let delimiter = line.firstIndex(of: anchorTextDelimiter),
            let anchor = parseAnchor(line)
        else { return nil }
        return BlockEntry(line: anchor.line, hash: anchor.hash, text: String(line[line.index(after: delimiter)...]))
    }

    /// The untagged text a block describes: each entry's line text, joined by a line feed.
    ///
    /// The join is always a line feed, because a block carries no record of the
    /// content's own line endings. A caller that searches for this text literally
    /// therefore misses a CRLF file, and falls through to a
    /// whitespace-normalized comparison that does not.
    ///
    /// - Parameter entries: the block entries, in order.
    /// - Returns: the entries' texts joined by a line feed, with no trailing terminator.
    static func untaggedText(of entries: [BlockEntry]) -> String {
        entries.map(\.text).joined(separator: "\n")
    }

    /// Resolve a tagged block to the **1-based** line range it covers, tolerating drift that its text confirms.
    ///
    /// The rule is the one of ``resolveAnchorIn(_:line:hash:text:)``, for the
    /// whole block. Each entry of a block carries its text, so:
    ///
    /// 1. The nearest position of the whole content where **every** entry
    ///    has its hash and its trimmed text on the consecutive line under it
    ///    resolves. The search expands symmetrically outward from the first
    ///    entry's line (`0, +1, -1, +2, -2, …`).
    /// 2. Else the exact position, when every entry hashes to the line under
    ///    it.
    /// 3. Else the block is stale: the result is `nil`, and the caller falls
    ///    back to interpreting the block's ``untaggedText(of:)``.
    ///
    /// Requiring the whole block to agree, rather than only its first line,
    /// keeps a block whose first line is common (an empty line, a closing
    /// brace) from landing on the wrong span. Performs no IO.
    ///
    /// - Parameters:
    ///   - entries: the block entries, in order.
    ///   - content: the text to resolve the block against.
    /// - Returns: the **1-based** closed line range the block covers, or `nil` when
    ///   it is stale.
    static func resolveBlock(_ entries: [BlockEntry], in content: String) -> ClosedRange<Int>? {
        guard let first = entries.first else { return nil }
        let lines = splitLines(content).map(\.text)

        func blockMatches(_ start: Int, confirmingText: Bool) -> Bool {
            // `start` can be the line number of a model, up to `Int.max`: the
            // compare subtracts, so it cannot overflow.
            guard start >= 0, start < lines.count, entries.count <= lines.count - start else { return false }
            return entries.enumerated().allSatisfy { offset, entry in
                let line = lines[start + offset]
                return hashLine(line) == entry.hash
                    && (!confirmingText || trimHorizontal(line) == trimHorizontal(entry.text))
            }
        }

        // The first entry's line as a 0-based index; a non-positive line number
        // has no exact candidate and the search starts from the first line.
        let center = first.line >= 1 ? first.line - 1 : 0
        let start =
            nearestIndex(from: center, count: lines.count) { blockMatches($0, confirmingText: true) }
            ?? (first.line >= 1 && blockMatches(center, confirmingText: false) ? center : nil)
        return start.map { ($0 + 1)...($0 + entries.count) }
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
    /// hashline anchors emitted by ``tag(lines:startingAtLine:)`` are numbered
    /// against, so windowing callers split with the same rule the anchors use.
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

    // MARK: Internals

    /// Trim leading and trailing horizontal whitespace (spaces and tabs), preserving interior content.
    ///
    /// Mirrors Rust's
    /// `trim_matches([' ', '\t'])`, which trims per *scalar* (`char`), not per
    /// grapheme cluster — so a leading space immediately followed by a combining
    /// mark trims the space and keeps the bare mark. Scanning scalars keeps this
    /// consistent with ``splitLines(_:)``'s character model.
    private static func trimHorizontal<S: StringProtocol>(_ s: S) -> String {
        var scalars = Substring(s).unicodeScalars
        while let first = scalars.first, first == " " || first == "\t" { scalars = scalars.dropFirst() }
        while let last = scalars.last, last == " " || last == "\t" { scalars = scalars.dropLast() }
        var out = ""
        out.unicodeScalars.append(contentsOf: scalars)
        return out
    }

    /// The number of bits in one byte, the width the CRC-32 table is indexed by.
    private static let bitsPerByte = 8

    /// The number of entries in the CRC-32 lookup table: one per distinct byte value.
    private static let crc32TableSize = 1 << bitsPerByte

    /// The mask selecting the low byte of a CRC-32 register.
    private static let lowByteMask: UInt32 = 0xff

    /// The reflected IEEE CRC-32 generator polynomial.
    private static let crc32Polynomial: UInt32 = 0xEDB8_8320

    /// The IEEE CRC-32 register initialization and final-XOR value.
    ///
    /// The reflected CRC-32 (`crc32fast`) both seeds the register with and XORs
    /// the final result against this value.
    private static let crc32XOROut: UInt32 = 0xFFFF_FFFF

    /// The precomputed IEEE CRC-32 lookup table.
    ///
    /// Standard reflected CRC-32 (polynomial ``crc32Polynomial``, init/xorout
    /// ``crc32XOROut``) — the algorithm `crc32fast` implements, so
    /// ``hashLine(_:)`` matches the Rust crate bit-for-bit.
    private static let crc32Table: [UInt32] = (0..<crc32TableSize).map { index in
        var c = UInt32(index)
        for _ in 0..<bitsPerByte {
            c = (c & 1) != 0 ? (crc32Polynomial ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    /// The reflected IEEE CRC-32 of a byte sequence, table-driven one byte at a time.
    ///
    /// - Parameter bytes: the bytes to checksum.
    /// - Returns: the CRC-32 of `bytes`.
    private static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc = crc32XOROut
        for byte in bytes {
            let index = Int((crc ^ UInt32(byte)) & lowByteMask)
            crc = crc32Table[index] ^ (crc >> bitsPerByte)
        }
        return crc ^ crc32XOROut
    }
}
