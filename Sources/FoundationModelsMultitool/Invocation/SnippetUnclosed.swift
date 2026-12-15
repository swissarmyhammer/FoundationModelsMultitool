// `SnippetUnclosed` — what a `runCode` snippet that ends inside a construct
// left open, in words the model can act on ("Postel's rule").
//
// default24b django__django-14017 and django__django-14534 (three times): a
// model opened a template string with a backtick and closed it with a double
// quote, `{ command: `cd ... && git diff --stat" });`. The engine said only
// "Unexpected EOF (line 1)", the line where the string opens, and the whole
// snippet was lost. The hint names the construct, where it opens and how its
// text ends. The repair (`templateCloserCandidates`) turns a quote at the end
// of a line of the string, before a tail of closers, into the backtick, and
// `SnippetRepair` runs it only when it is the one candidate that parses.

import Foundation

/// The construct that a snippet leaves open at its end.
enum SnippetUnclosed {
    /// The kind of a construct that a snippet opens.
    enum Kind: Equatable {
        /// A bracket: `(`, `[` or `{`.
        case bracket(Character)
        /// A template string, which a backtick opens.
        case template
        /// The `${` of a template string.
        case interpolation
        /// A string that a quote opens: `"` or `'`.
        case string(Character)
        /// A block comment, which `/*` opens.
        case comment
    }

    /// One construct that a snippet opens, and where.
    struct Open: Equatable {
        /// The kind of the construct.
        let kind: Kind
        /// The index of its first character in the characters of the snippet.
        let index: Int
        /// The line of its first character, from 1.
        let line: Int
        /// The column of its first character, from 1.
        let column: Int
    }

    /// The most characters of the end of a template string that the hint shows.
    private static let excerptLength = 40

    /// The words that a regular expression literal can come after.
    private static let regexKeywords: Set<String> = ["return", "typeof", "case", "do", "else", "in", "of", "yield"]

    /// The characters that a regular expression literal can come after.
    private static let regexPrecursors: Set<Character> = Set("(,=:[!&|?{};+-*%<>~^")

    /// Gives the words that name the construct that a snippet leaves open, or `nil` when each construct closes.
    ///
    /// - Parameter code: The snippet.
    /// - Returns: The hint, for example "The template string that opens with ` at line 1, column 43 is never
    ///   closed. ..."
    static func hint(for code: String) -> String? {
        let characters = Array(code)
        guard let open = unclosed(in: characters) else {
            return nil
        }
        let place = "at line \(open.line), column \(open.column)"
        switch open.kind {
        case .template:
            let text = String(characters[(open.index + 1)...])
            let tail = String(text.suffix(excerptLength)).replacingOccurrences(of: "\n", with: "\\n")
            return "The template string that opens with ` \(place) is never closed. Its text ends with "
                + "`\(tail)`. Close it with a backtick (`), not with a quote."
        case .interpolation:
            return "The ${ \(place) in a template string is never closed. Close it with }."
        case .string(let quote):
            return "The string that opens with \(quote) \(place) is not closed on its line. Close it with \(quote), "
                + "or use a template string (`) for text of more than one line."
        case .comment:
            return "The comment that opens with /* \(place) is never closed. Close it with */."
        case .bracket(let bracket):
            return "The `\(bracket)` \(place) is never closed. Close it with `\(closer(of: bracket))`."
        }
    }

    /// Gives the repairs of a snippet that ends inside one template string: each quote of the string that ends its
    /// line before only closers (`)`, `]`, `}`, `;`, `,`) becomes the backtick that closes the string.
    /// `SnippetRepair` keeps a candidate only when it is the one that parses.
    ///
    /// - Parameter code: The snippet.
    /// - Returns: The candidates.
    static func templateCloserCandidates(_ code: String) -> [SnippetRepair.Candidate] {
        var characters = Array(code)
        guard let open = unclosed(in: characters), open.kind == .template else {
            return []
        }
        let tailCharacters: Set<Character> = [")", "]", "}", ";", ",", " ", "\t", "\r"]
        var candidates: [SnippetRepair.Candidate] = []
        var line = open.line
        for index in (open.index + 1)..<characters.count {
            let character = characters[index]
            if character == "\n" {
                line += 1
                continue
            }
            guard character == "\"" || character == "'" else {
                continue
            }
            let rest = characters[(index + 1)...].prefix { $0 != "\n" }
            guard rest.allSatisfy(tailCharacters.contains) else {
                continue
            }
            characters[index] = "`"
            candidates.append(
                SnippetRepair.Candidate(
                    code: String(characters),
                    note: "changed the '\(character)' that closes the template string to '`' on line \(line)"))
            characters[index] = character
        }
        return candidates
    }

    /// Gives the closer of a bracket.
    private static func closer(of bracket: Character) -> Character {
        switch bracket {
        case "(": ")"
        case "[": "]"
        default: "}"
        }
    }

    /// Scans a snippet and gives the innermost construct that it leaves open.
    ///
    /// A backtick, a quote or a bracket in a string, a comment or a regular expression literal does not count. A
    /// string that a quote opens ends at the end of its line.
    ///
    /// - Parameter characters: The characters of the snippet.
    /// - Returns: The construct, or `nil` when each construct closes.
    static func unclosed(in characters: [Character]) -> Open? {
        var stack: [Open] = []
        var index = 0
        var line = 1
        var column = 1
        var previous: Character?
        var word = ""
        func advance() {
            if characters[index] == "\n" {
                line += 1
                column = 1
            } else {
                column += 1
            }
            index += 1
        }
        func at(_ offset: Int) -> Character? {
            index + offset < characters.count ? characters[index + offset] : nil
        }
        while index < characters.count {
            let character = characters[index]
            if stack.last?.kind == .template {
                if character == "\\" {
                    advance()
                    if index < characters.count { advance() }
                } else if character == "`" {
                    stack.removeLast()
                    previous = "`"
                    advance()
                } else if character == "$", at(1) == "{" {
                    stack.append(Open(kind: .interpolation, index: index, line: line, column: column))
                    advance()
                    advance()
                    previous = "{"
                } else {
                    advance()
                }
                continue
            }
            if character == "/", at(1) == "/" {
                while index < characters.count, characters[index] != "\n" { advance() }
                continue
            }
            if character == "/", at(1) == "*" {
                let opened = Open(kind: .comment, index: index, line: line, column: column)
                advance()
                advance()
                while index < characters.count, !(characters[index] == "*" && at(1) == "/") { advance() }
                guard index < characters.count else { return opened }
                advance()
                advance()
                continue
            }
            if character == "\"" || character == "'" {
                let opened = Open(kind: .string(character), index: index, line: line, column: column)
                advance()
                while index < characters.count, characters[index] != character {
                    if characters[index] == "\n" { return opened }
                    if characters[index] == "\\" { advance() }
                    if index < characters.count { advance() }
                }
                guard index < characters.count else { return opened }
                advance()
                previous = character
                word = ""
                continue
            }
            if character == "/", previous.map(regexPrecursors.contains) ?? true || regexKeywords.contains(word) {
                var end = index + 1
                var inClass = false
                while end < characters.count, characters[end] != "\n" {
                    let next = characters[end]
                    if next == "\\" {
                        end += 2
                        continue
                    }
                    if next == "[" { inClass = true }
                    if next == "]" { inClass = false }
                    if next == "/", !inClass { break }
                    end += 1
                }
                if end < characters.count, characters[end] == "/" {
                    while index <= end { advance() }
                    previous = "/"
                    word = ""
                    continue
                }
            }
            switch character {
            case "`":
                stack.append(Open(kind: .template, index: index, line: line, column: column))
            case "(", "[", "{":
                stack.append(Open(kind: .bracket(character), index: index, line: line, column: column))
            case ")", "]", "}":
                if let top = stack.last {
                    if top.kind == .interpolation, character == "}" {
                        stack.removeLast()
                    } else if case .bracket(let bracket) = top.kind, closer(of: bracket) == character {
                        stack.removeLast()
                    }
                }
            default:
                break
            }
            if character.isLetter || character.isNumber || character == "_" || character == "$" {
                word = (previous.map { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" } ?? false)
                    ? word + String(character) : String(character)
            } else if !character.isWhitespace {
                word = ""
            }
            if !character.isWhitespace {
                previous = character
            }
            advance()
        }
        return stack.last
    }
}
