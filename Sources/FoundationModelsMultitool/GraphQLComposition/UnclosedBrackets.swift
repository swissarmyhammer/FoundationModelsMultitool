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

        /// The warning of the response that names the closers.
        var warning: ResponseWarning {
            ResponseWarning(
                message: "The document did not close each bracket that it opens, so \(Self.counted(closers)) "
                    + "went at its end and the document ran. Close each bracket that the document opens.",
                code: warningCode)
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
    /// - Returns: The candidate, or `nil` when the document has a closer that does not match its opener, has a
    ///   string with no closing quote, or has no open bracket.
    static func candidate(_ query: String) -> Mended? {
        let scan = Scan(query)
        guard !scan.mismatched, !scan.unterminatedString, !scan.open.isEmpty else {
            return nil
        }
        let closers = String(scan.open.reversed().compactMap(closer(of:)))
        return Mended(query: query + (scan.endsInComment ? "\n" : "") + closers, closers: closers)
    }

    /// Gives the count of each bracket that the document does not balance, in plain words, with what to do.
    ///
    /// - Parameter query: The text of the document.
    /// - Returns: The words, for example "The document opens 4 `{` and closes 3: add 1 `}` at the end.", or `nil`
    ///   when each bracket balances and each string closes.
    static func hint(_ query: String) -> String? {
        let scan = Scan(query)
        var sentences: [String] = []
        if scan.unterminatedString {
            sentences.append("A string of the document has no closing quote.")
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
            while index < characters.count {
                let character = characters[index]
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
                    opens[character, default: 0] += 1
                    open.append(character)
                } else if let pair = UnclosedBrackets.pairs.first(where: { pair in pair.close == character }) {
                    closes[character, default: 0] += 1
                    if open.last == pair.open {
                        open.removeLast()
                    } else {
                        mismatched = true
                    }
                }
                index += 1
            }
        }
    }
}
