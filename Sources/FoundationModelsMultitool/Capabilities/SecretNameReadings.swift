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
// a `;` or the end of a line between them are one name only as a key
// (`env.secrets: ...`) or alone in quotes (`"env.secrets"`): else they are
// ordinary text (`process.env.SECRET`, `the header. Secrets are...`).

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
    private static let boundarySigns: Set<Character> = [".", ";"]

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
        /(?s)\/\*.*?(?:\*\/|$)|\/\/[^\n]*/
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

    /// The rest of a text after a key: quotes, then a `:` or an `=`.
    private static var keySignAfterAKey: Regex<Substring> {
        /["'`]*\s*[:=]/
    }

    /// Each name that a text spells, in each of its readings: as it is written, with each escape decoded, with the
    /// string literals that it joins as one, and so with its comments taken out first.
    ///
    /// - Parameter text: The text.
    /// - Returns: The names. A name can occur more than one time.
    static func names(in text: String) -> [String] {
        let decoded = decodingEscapes(in: text)
        let readings = [text, decoded, joiningLiterals(in: decoded), joiningLiterals(in: removingComments(from: decoded))]
        return readings.flatMap { reading in graphQLNames(in: reading) + namesOfTwoWords(in: reading) }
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
    /// - Returns: False when a key sign stands between them. With a boundary between them, true only for a key or
    ///   for the two words alone in quotes. Else true.
    private static func areOneName(_ first: Substring, _ second: Substring, in reading: String) -> Bool {
        let between = reading[first.endIndex..<second.startIndex]
        if between.contains(where: keySigns.contains) {
            return false
        }
        guard between.contains(where: { character in boundarySigns.contains(character) || character.isNewline }) else {
            return true
        }
        let rest = reading[second.endIndex...]
        let isKey = rest.prefixMatch(of: keySignAfterAKey) != nil
        let isQuoted =
            reading[..<first.startIndex].last.map(quotes.contains) == true && rest.first.map(quotes.contains) == true
        return isKey || isQuoted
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

    /// A text with a space in the place of each comment.
    ///
    /// - Parameter text: The text.
    /// - Returns: The text with no comment.
    private static func removingComments(from text: String) -> String {
        text.replacing(comment, with: " ")
    }

    /// A text with the string literals that it joins as one: in a template literal, with `+` and with `.concat(`.
    ///
    /// - Parameter text: The text.
    /// - Returns: The joined text.
    private static func joiningLiterals(in text: String) -> String {
        text.replacing(literalInTemplate) { match in String(match.1) }.replacing(literalJoint, with: "")
    }
}
