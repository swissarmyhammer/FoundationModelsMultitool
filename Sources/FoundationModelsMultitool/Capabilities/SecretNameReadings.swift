// The names that a text that cannot be parsed spells, for the search of a name
// of a field of a secret value (`ModelSecretValueCheck.names`). Such a text is
// often a program, for example a `runCode` snippet, which can write a name in
// other characters: with escapes (`headerSecrets`), or as string literals
// that it joins (`"head" + "erSecrets"`). So the search reads the text as it is
// written, and as such a program reads it. More readings only hide more texts,
// so a reading that a program does not make does no harm.
//
// A name is one GraphQL name, or two words that follow each other
// (`header-secrets`, `env secrets`). Two words are not one name when a `:` or
// an `=` stands between them (`{ env: secrets }`). Two words with a full stop,
// a `;`, a `/` or the end of a line between them are one name only when they
// take a value or give a member (`env.secrets: ...`, `env.secrets["A"]`,
// `env.secrets.push(...)`), or stand alone in quotes (`"env.secrets"`): else
// they are ordinary text (`process.env.SECRET`, `config/env/secrets.yml`,
// `the header. Secrets are...`).

/// The names that a text that cannot be parsed spells.
enum SecretNameReadings {
    /// The base of the digits of a `\u` and a `\x` escape.
    private static let hexRadix = 16

    /// The base of the digits of an octal escape.
    private static let octalRadix = 8

    /// The letters of the escapes that give a space or a control character, which separates two words.
    private static let separatorEscapes: Set<Character> = ["n", "t", "r", "b", "f", "v"]

    /// The signs that give a key its value. No name of two words has one between the words.
    private static let keySigns: Set<Character> = [":", "="]

    /// The signs that end a sentence, a statement or a part of a path. The end of a line does too.
    private static let boundarySigns: Set<Character> = [".", ";", "/"]

    /// The quotes of a string literal.
    private static let quotes: Set<Character> = ["\"", "'", "`"]

    /// One escape, after one or more backslashes: a text in a text doubles them. The pattern is made at each use,
    /// because a `Regex` is not `Sendable`.
    private static var escape: Regex<(Substring, Substring?, Substring?, Substring?, Substring?, Substring?)> {
        /(?s)\\+(?:u\{([0-9A-Fa-f]+)\}|u([0-9A-Fa-f]{4})|x([0-9A-Fa-f]{2})|([0-7]{1,3})|(.))/
    }

    /// A comment of a program: from `/*` to `*/` or to the end of the text, or from `//` to the end of the line. A
    /// comment with no end takes the rest of the text, so the search reads each character one time.
    private static var comment: Regex<Substring> {
        /(?s)\/\*.*?(?:\*\/|$)|\/\/[^\r\n]*/
    }

    /// A string literal, which the capture gives, or a comment (``comment``), so that a `//` or a `/*` in a literal
    /// starts no comment. A literal with no end takes the rest of its line, and a template literal the rest of the
    /// text.
    private static var literalOrComment: Regex<(Substring, Substring?)> {
        #/
        (?s)
        (                                   # A string literal, in each of the three quotes.
              "(?:\\.|[^"\\\r\n])*"?
            | '(?:\\.|[^'\\\r\n])*'?
            | `(?:\\.|[^`\\])*`?
        )
        | /\*.*?(?:\*/|$)                   # A comment with an end sign.
        | //[^\r\n]*                        # A comment to the end of the line.
        /#
    }

    /// A string literal in a place of a template literal: `${"er"}`.
    private static var literalInTemplate: Regex<(Substring, Substring)> {
        /\$\{\s*["'`]([^"'`]*)["'`]\s*\}/
    }

    /// The characters between two string literals that a program joins: the quote that ends the one, `+` or
    /// `.concat(`, and the quote that starts the other.
    private static var literalJoint: Regex<Substring> {
        /["'`]\s*(?:\+|\.\s*concat\s*\()\s*["'`]/
    }

    /// The rest of a text after a name that takes a value or gives a member: quotes, then a `:`, an `=` (also after
    /// an operator, as in `??=`) or an index; or a chain of members, then such an `=`, an index or a call.
    private static var useOfAName: Regex<Substring> {
        #/
          ["'`]* \s*
          (?: (?:\?\?|\|\||&&|[+\-*/|&])? [:=]                  # A value, also with an operator.
            | \[ )                                              # An index.
        | (?:\??\.[A-Za-z0-9_$]+)+ \s*                          # A chain of members, then:
          (?: [\[(]                                             # an index or a call,
            | (?:\?\?|\|\||&&|[+\-*/|&])? = )                   # or a value.
        /#
    }

    /// Each name that a text spells, in each of its readings (``readings(of:)``).
    ///
    /// - Parameter text: The text.
    /// - Returns: The names. A name can occur more than one time.
    static func names(in text: String) -> [String] {
        readings(of: text).flatMap { reading in graphQLNames(in: reading) + namesOfTwoWords(in: reading) }
    }

    /// The readings of a text: as it is written, with each escape decoded, and with the string literals that it joins
    /// as one. The last one is read also with the comments taken out first, in two ways: a text that is no program
    /// can have a quote that starts no literal.
    ///
    /// - Parameter text: The text.
    /// - Returns: The readings.
    private static func readings(of text: String) -> [String] {
        let decoded = decodingEscapes(in: text)
        let programs = [
            decoded,
            decoded.replacing(comment, with: " "),
            decodingEscapes(in: removingCommentsOutsideLiterals(from: text)),
        ]
        return [text, decoded] + programs.map { program in joiningLiterals(in: program) }
    }

    /// Each GraphQL name of a reading: ASCII letters, ASCII digits and `_`.
    ///
    /// - Parameter reading: The reading.
    /// - Returns: The names.
    private static func graphQLNames(in reading: String) -> [String] {
        reading.split { character in !(character == "_" || isWordCharacter(character)) }.map(String.init)
    }

    /// Each two words of a reading that are one name, with a space between them. A word is ASCII letters and ASCII
    /// digits, so a letter of another script ends it, as a space does.
    ///
    /// - Parameter reading: The reading.
    /// - Returns: The names.
    private static func namesOfTwoWords(in reading: String) -> [String] {
        let words = reading.split { character in !isWordCharacter(character) }
        return zip(words, words.dropFirst())
            .filter { first, second in areOneName(first, second, in: reading) }
            .map { first, second in "\(first) \(second)" }
    }

    /// Tells if two words that follow each other in a reading can be one name.
    ///
    /// - Parameters:
    ///   - first: The first word.
    ///   - second: The second word.
    ///   - reading: The reading that holds them.
    /// - Returns: False when a key sign stands between them. With a boundary between them, true only for a name that
    ///   takes a value or gives a member (``useOfAName``), or for the two words alone in quotes. Else true.
    private static func areOneName(_ first: Substring, _ second: Substring, in reading: String) -> Bool {
        let between = reading[first.endIndex..<second.startIndex]
        if between.contains(where: keySigns.contains) {
            return false
        }
        guard between.contains(where: { character in boundarySigns.contains(character) || character.isNewline }) else {
            return true
        }
        let rest = reading[second.endIndex...]
        let isUsed = rest.prefixMatch(of: useOfAName) != nil
        let isQuoted =
            reading[..<first.startIndex].last.map(quotes.contains) == true && rest.first.map(quotes.contains) == true
        return isUsed || isQuoted
    }

    /// Tells if a character is a character of a word: an ASCII letter or an ASCII digit.
    ///
    /// - Parameter character: The character.
    /// - Returns: True when it is one.
    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber)
    }

    /// A text with each escape replaced by the character that it gives. A backslash before the end of a line gives
    /// no character.
    ///
    /// - Parameter text: The text.
    /// - Returns: The decoded text.
    private static func decodingEscapes(in text: String) -> String {
        text.replacing(escape) { match in
            let (written, braced, four, two, octal, single) = match.output
            if let hex = braced ?? four ?? two {
                return character(hex, radix: hexRadix) ?? String(written)
            }
            if let octal {
                return character(octal, radix: octalRadix) ?? String(written)
            }
            guard let next = single?.first, !next.isNewline else {
                return ""
            }
            return separatorEscapes.contains(next) ? " " : String(next)
        }
    }

    /// The character of a code in digits.
    ///
    /// - Parameters:
    ///   - digits: The digits of the code.
    ///   - radix: The base of the digits.
    /// - Returns: The character, or `nil` when the digits give no Unicode scalar.
    private static func character(_ digits: Substring, radix: Int) -> String? {
        UInt32(digits, radix: radix).flatMap(Unicode.Scalar.init).map { scalar in String(Character(scalar)) }
    }

    /// A program with a space in the place of each comment that is in no string literal.
    ///
    /// - Parameter text: The program, as it is written.
    /// - Returns: The program with no comment.
    private static func removingCommentsOutsideLiterals(from text: String) -> String {
        text.replacing(literalOrComment) { match in match.1.map(String.init) ?? " " }
    }

    /// A text with the string literals that it joins as one: in a template literal, with `+` and with `.concat(`.
    ///
    /// - Parameter text: The text.
    /// - Returns: The joined text.
    private static func joiningLiterals(in text: String) -> String {
        text.replacing(literalInTemplate) { match in String(match.1) }.replacing(literalJoint, with: "")
    }
}
