// The closers of a document with unclosed brackets (forgiving tools).
//
// A model often leaves out the last `}` of a long document, most of all a
// mutation with a long text. The parser then says only "Expected Name, found
// <EOF>", which does not say that a brace is missing, so the model cuts its
// text again and again and sends the same short document (bench default3,
// django-13447: 43 parse failures in one session).
//
// When a document does not parse, and adding the closers of its open
// brackets at the end makes it pass the document door, the run takes the
// document with the closers, and the response has a warning that names them. When the closers
// do not mend it, the parse error starts with the count of each bracket in
// plain words. Brackets in a string, a block string or a comment do not count.

import FoundationModelsExtras
import GraphQL

/// Closes the unclosed brackets at the end of a document that does not parse, and names the count of each bracket of
/// a document that the closers do not mend. It reads the text with one linear scan and parses nothing: each parse
/// goes through ``GraphQLDocumentDoor``, which refuses a text that the parser cannot read without a crash.
enum UnclosedBrackets {
    /// The code of the warning of a document that ran with closers added at its end.
    static let warningCode = "UNCLOSED_BRACKETS_CLOSED"

    /// A document with the closers that it was short of.
    struct Mended: Equatable {
        /// The document with the closers at its end.
        let query: String

        /// The closers, in the order of the text, for example `)}}`.
        let closers: String

        /// The count of the empty selection sets `{ }` that the document lost.
        var emptied = 0

        /// The warning of the response that names the closers and the empty selection sets.
        var warning: ResponseWarning {
            var sentences: [String] = []
            if emptied > 0 {
                sentences.append(
                    "The document had \(emptied) empty selection set `{ }`, so the run removed it and the field got "
                        + "its fields. A selection set needs at least one field.")
            }
            if !closers.isEmpty {
                sentences.append(
                    "The document did not close each bracket that it opens, so \(Self.counted(closers)) went at its "
                        + "end and the document ran. Close each bracket that the document opens.")
            }
            return ResponseWarning(
                message: sentences.joined(separator: " "),
                code: closers.isEmpty ? UnclosedBrackets.emptySelectionWarningCode : warningCode)
        }

        /// Gives the count of each closer in words, for example "1 `)` and 2 `}`".
        ///
        /// - Parameter closers: The closers.
        /// - Returns: The words.
        private static func counted(_ closers: String) -> String {
            UnclosedBrackets.pairs.compactMap { pair in
                let count = closers.filter { character in character == pair.close }.count
                return count == 0 ? nil : "\(count) `\(pair.close)`"
            }.joined(separator: " and ")
        }
    }

    /// The brackets of GraphQL: each opener with its closer.
    fileprivate static let pairs: [(open: Character, close: Character)] = [("{", "}"), ("(", ")"), ("[", "]")]

    /// Gives a document with the closers of its open brackets at its end. It does not parse either text: the caller
    /// admits the candidate through ``GraphQLDocumentDoor``, which guards the parser, and takes it only when the
    /// document as sent fails to parse and the candidate passes.
    ///
    /// - Parameter query: The text of the document.
    /// The candidate also leaves out each empty selection set `{ }` (default24b django__django-14855: `{ git {
    /// status { } } }`), so that the field gets its fields from ``MissingSelections``.
    ///
    /// - Returns: The candidate, or `nil` when the document has a closer that does not match its opener, has a
    ///   string with no closing quote, or has no open bracket and no empty selection set.
    static func candidate(_ query: String) -> Mended? {
        let scan = Scan(query)
        guard !scan.mismatched, !scan.unterminatedString, !scan.open.isEmpty || !scan.empties.isEmpty else {
            return nil
        }
        var characters = Array(query)
        for empty in scan.empties.reversed() {
            characters.removeSubrange(empty.open...empty.close)
        }
        let closers = String(scan.open.reversed().compactMap(closer(of:)))
        return Mended(
            query: String(characters) + (scan.endsInComment ? "\n" : "") + closers, closers: closers,
            emptied: scan.empties.count)
    }

    /// The code of the warning of a document whose empty selection sets the run removed.
    static let emptySelectionWarningCode = "EMPTY_SELECTION_REMOVED"

    /// Gives the count of each bracket that the document does not balance, in plain words, with what to do.
    ///
    /// - Parameter query: The text of the document.
    /// - Returns: The words, for example "The document opens 4 `{` and closes 3: add 1 `}` at the end.", or `nil`
    ///   when each bracket balances, each string closes, and no selection set is empty.
    static func hint(_ query: String) -> String? {
        let scan = Scan(query)
        var sentences: [String] = []
        if scan.unterminatedString {
            sentences.append("A string of the document has no closing quote.")
        }
        for empty in scan.empties {
            sentences.append(
                "The selection set `{ }` at line \(empty.line), column \(empty.column) is empty: a selection set "
                    + "needs at least one field.")
        }
        for pair in pairs {
            let opens = scan.opens[pair.open, default: 0]
            let closes = scan.closes[pair.close, default: 0]
            guard opens != closes else {
                continue
            }
            let counts = "The document opens \(opens) `\(pair.open)` and closes \(closes)"
            if closes > opens {
                sentences.append("\(counts): remove \(closes - opens) `\(pair.close)`.")
            } else if !scan.mismatched, !scan.unterminatedString {
                sentences.append("\(counts): add \(opens - closes) `\(pair.close)` at the end.")
            } else {
                sentences.append("\(counts).")
            }
        }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// Gives the coded parse error of a document that does not parse and does not balance its brackets: the words
    /// of ``hint(_:)`` and then the message of the parser.
    ///
    /// - Parameters:
    ///   - message: The message of the parse error.
    ///   - query: The text of the document.
    /// - Returns: The error with the code `GRAPHQL_PARSE_FAILED`, or `nil` when each bracket balances.
    static func parseFailure(message: String, of query: String) -> GraphQLError? {
        hint(query).map { hint in GraphQLError(message: "\(hint) \(message)").codedAsParseFailure() }
    }

    /// Gives the closer of an opener.
    ///
    /// - Parameter opener: The opener.
    /// - Returns: The closer, or `nil` for a character that is not an opener.
    private static func closer(of opener: Character) -> Character? {
        pairs.first { pair in pair.open == opener }?.close
    }

    /// The brackets of a document outside its strings, block strings and comments.
    private struct Scan {
        /// The count of each opener.
        private(set) var opens: [Character: Int] = [:]

        /// The count of each closer.
        private(set) var closes: [Character: Int] = [:]

        /// The openers that no closer closed yet, outermost first.
        private(set) var open: [Character] = []

        /// Tells if a closer did not match the opener before it, or came with no opener.
        private(set) var mismatched = false

        /// Tells if a string or a block string has no closing quote.
        private(set) var unterminatedString = false

        /// Tells if the text ends in a comment, so that a closer after it needs a new line.
        private(set) var endsInComment = false

        /// Each empty selection set `{ }` outside an argument, by the character offsets of its brackets and the
        /// 1-based line and column of its `{`, in the order of the text. An empty input object `{}` inside `(` or
        /// `[` is no selection set.
        private(set) var empties: [(open: Int, close: Int, line: Int, column: Int)] = []

        /// The offset of each opener of ``open``, and whether something came inside it.
        private var openers: [(offset: Int, hasContent: Bool)] = []

        /// Scans a document.
        ///
        /// - Parameter text: The text of the document.
        init(_ text: String) {
            let characters = Array(text)
            var index = 0
            func starts(_ literal: String, at position: Int) -> Bool {
                let literal = Array(literal)
                return position + literal.count <= characters.count
                    && Array(characters[position..<position + literal.count]) == literal
            }
            func markContent() {
                if !openers.isEmpty {
                    openers[openers.count - 1].hasContent = true
                }
            }
            while index < characters.count {
                let character = characters[index]
                if character == "\"" {
                    markContent()
                }
                if starts("\"\"\"", at: index) {
                    index += 3
                    while index < characters.count, !starts("\"\"\"", at: index) {
                        index += starts("\\\"\"\"", at: index) ? 4 : 1
                    }
                    unterminatedString = unterminatedString || index >= characters.count
                    index += 3
                    continue
                }
                if character == "\"" {
                    index += 1
                    while index < characters.count, characters[index] != "\"" {
                        index += characters[index] == "\\" ? 2 : 1
                    }
                    unterminatedString = unterminatedString || index >= characters.count
                    index += 1
                    continue
                }
                if character == "#" {
                    while index < characters.count, !characters[index].isNewline {
                        index += 1
                    }
                    endsInComment = index >= characters.count
                    continue
                }
                if UnclosedBrackets.closer(of: character) != nil {
                    markContent()
                    opens[character, default: 0] += 1
                    open.append(character)
                    openers.append((index, false))
                } else if let pair = UnclosedBrackets.pairs.first(where: { pair in pair.close == character }) {
                    closes[character, default: 0] += 1
                    if open.last == pair.open {
                        open.removeLast()
                        let opener = openers.removeLast()
                        if pair.open == "{", !opener.hasContent, !open.contains("("), !open.contains("[") {
                            let before = characters[..<opener.offset]
                            let line = before.filter(\.isNewline).count + 1
                            let column = opener.offset - (before.lastIndex(where: \.isNewline).map { $0 + 1 } ?? 0) + 1
                            empties.append((opener.offset, index, line, column))
                        }
                    } else {
                        mismatched = true
                    }
                } else if !character.isWhitespace, character != "," {
                    markContent()
                }
                index += 1
            }
        }
    }
}
