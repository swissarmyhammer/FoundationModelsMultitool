// The names that a text that cannot be parsed spells, for the search of a name
// of a field of a secret value (`ModelSecretValueCheck.names`). Such a text is
// often a program, for example a `runCode` snippet, which can write a name in
// other characters: with escapes (`headerSecrets`), or as string literals
// that it joins (`"head" + "erSecrets"`). So the search reads the text as it is
// written, and as such a program reads it. More readings only hide more texts,
// so a reading that a program does not make does no harm.
//
// A name is one GraphQL name, or two words that follow each other, with any
// characters between them (`header-secrets`, `env secrets`, `env.secrets`).
// The doors of this line rewrite names, so ordinary text with such a pair is a
// name too (`process.env.SECRET`).

/// The names that a text that cannot be parsed spells.
enum SecretNameReadings {
    /// The base of the digits of a `\u` and a `\x` escape.
    private static let hexRadix = 16

    /// The base of the digits of an octal escape.
    private static let octalRadix = 8

    /// The letters of the escapes that give a space or a control character, which separates two words.
    private static let separatorEscapes: Set<Character> = ["n", "t", "r", "b", "f", "v"]

    /// One escape, after one or more backslashes: a text in a text doubles them. The pattern is made at each use,
    /// because a `Regex` is not `Sendable`.
    private static var escape: Regex<(Substring, Substring?, Substring?, Substring?, Substring?, Substring?)> {
        /(?s)\\+(?:u\{([0-9A-Fa-f]+)\}|u([0-9A-Fa-f]{4})|x([0-9A-Fa-f]{2})|([0-7]{1,3})|(.))/
    }

    /// A comment of a program: from `/*` to `*/` or to the end of the text, or from `//` to the end of the line,
    /// which a line separator of Unicode ends too. A comment with no end takes the rest of the text, so the search
    /// reads each character one time.
    private static var comment: Regex<Substring> {
        /(?s)\/\*.*?(?:\*\/|$)|\/\/.*?(?=\R|$)/
    }

    /// A comment of a program from `/*` to `*/` or to the end of the text.
    private static var blockComment: Regex<Substring> {
        /(?s)\/\*.*?(?:\*\/|$)/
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
        | //.*?(?=\R|$)                     # A comment to the end of the line.
        /#
    }

    /// A string literal in a place of a template literal: `${"er"}`.
    private static var literalInTemplate: Regex<(Substring, Substring)> {
        /\$\{\s*["'`]([^"'`]*)["'`]\s*\}/
    }

    /// A call of `.concat(` whose arguments have no parentheses.
    private static var concatCall: Regex<Substring> {
        /\.\s*concat\s*\([^()]*\)/
    }

    /// The `)` of a call after which a `.concat(` comes, in a chain of calls.
    private static var endOfAChainedCall: Regex<Substring> {
        /\)(?=\s*\.\s*concat\s*\()/
    }

    /// The characters between two string literals that are arguments of one call.
    private static var argumentJoint: Regex<Substring> {
        /["'`]\s*,\s*["'`]/
    }

    /// The characters between two string literals that a program joins: the quote that ends the one, `+` or
    /// `.concat(`, and the quote that starts the other.
    private static var literalJoint: Regex<Substring> {
        /["'`]\s*(?:\+|\.\s*concat\s*\()\s*["'`]/
    }

    /// Tells if a text spells a name that a test accepts, in one of its readings (``readings(of:)``). The test gets
    /// each name one time, also when more than one reading spells it.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - isName: The test of a name: one GraphQL name, or two words with a space between them.
    /// - Returns: True when it spells such a name.
    static func text(_ text: String, spellsANameThat isName: (String) -> Bool) -> Bool {
        Set(readings(of: text).flatMap(names)).contains(where: isName)
    }

    /// The readings of a text: as it is written, with each escape decoded, and with the string literals that it joins
    /// as one, by its operators (``joiningLiterals(in:)``) and also by its calls (``joiningCalls(in:)``). The joined
    /// ones are read also with the comments taken out first, in three ways: a text that is no program
    /// can have a quote that starts no literal, and a program can have a quote in a regular expression before a `//`
    /// in a literal, so one way takes out the `/*` comments only.
    ///
    /// - Parameter text: The text.
    /// - Returns: The readings.
    private static func readings(of text: String) -> [String] {
        let decoded = decodingEscapes(in: text)
        let programs = [
            decoded,
            decoded.replacing(comment, with: " "),
            decoded.replacing(blockComment, with: " "),
            decodingEscapes(in: removingCommentsOutsideLiterals(from: text)),
        ]
        return [text, decoded] + programs.map { program in joiningLiterals(in: program) }
            + programs.map { program in joiningCalls(in: program) }
    }

    /// The names of a reading: each GraphQL name (ASCII letters, ASCII digits and `_`), and each two words that
    /// follow each other. A word is letters and digits of any script, and also ASCII letters and ASCII digits only,
    /// so that a name that follows a letter of another script is read too.
    ///
    /// - Parameter reading: The reading.
    /// - Returns: The names.
    private static func names(in reading: String) -> [String] {
        let graphQLNames = reading.split { character in !(character == "_" || isASCIIWordCharacter(character)) }
        return graphQLNames.map(String.init)
            + wordPairs(in: reading, of: isWordCharacter)
            + wordPairs(in: reading, of: isASCIIWordCharacter)
    }

    /// Each two words of a reading that follow each other, with a space between them.
    ///
    /// - Parameters:
    ///   - reading: The reading.
    ///   - isOfAWord: Tells if a character is a character of a word.
    /// - Returns: The pairs.
    private static func wordPairs(in reading: String, of isOfAWord: (Character) -> Bool) -> [String] {
        let words = reading.split { character in !isOfAWord(character) }
        return zip(words, words.dropFirst()).map { first, second in "\(first) \(second)" }
    }

    /// Tells if a character is a letter or a digit, of any script.
    ///
    /// - Parameter character: The character.
    /// - Returns: True when it is one.
    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    /// Tells if a character is an ASCII letter or an ASCII digit.
    ///
    /// - Parameter character: The character.
    /// - Returns: True when it is one.
    private static func isASCIIWordCharacter(_ character: Character) -> Bool {
        character.isASCII && isWordCharacter(character)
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

    /// A text with the string literals that its calls of `.concat(` join as one: more than one argument of a call,
    /// and a chain of calls. It is a reading of its own, because the join of two arguments can also hide a name that
    /// one argument holds.
    ///
    /// - Parameter text: The text.
    /// - Returns: The joined text.
    private static func joiningCalls(in text: String) -> String {
        let arguments = text.replacing(concatCall) { match in
            String(match.output).replacing(argumentJoint, with: "")
        }
        return joiningLiterals(in: arguments.replacing(endOfAChainedCall, with: ""))
    }
}
