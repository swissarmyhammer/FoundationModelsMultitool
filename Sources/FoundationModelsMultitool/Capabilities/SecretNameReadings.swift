// The readings of a text that cannot be parsed, for the search of a name of a
// field of a secret value (`ModelSecretValueCheck.names`). Such a text is
// often a program, for example a `runCode` snippet, which can write a name in
// other characters: with escapes (`headerSecrets`), or as string literals
// that it joins (`"head" + "erSecrets"`). The search reads the text as it is
// written, and as such a program reads it. More readings only hide more texts,
// so a reading that a program does not make does no harm.

/// The readings of a text that cannot be parsed.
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

    /// A string literal in a place of a template literal: `${"er"}`.
    private static var literalInTemplate: Regex<(Substring, Substring)> {
        /\$\{\s*["'`]([^"'`]*)["'`]\s*\}/
    }

    /// The characters between two string literals that a program joins: the quote that ends the one, `+` or
    /// `.concat(`, and the quote that starts the other.
    private static var literalJoint: Regex<Substring> {
        /["'`]\s*(?:\+|\.\s*concat\s*\()\s*["'`]/
    }

    /// The readings of a text: as it is written, with each escape decoded, and then with the string literals that it
    /// joins as one.
    ///
    /// - Parameter text: The text.
    /// - Returns: The readings.
    static func readings(of text: String) -> [String] {
        let decoded = decodingEscapes(in: text)
        return [text, decoded, joiningLiterals(in: decoded)]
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

    /// A text with the string literals that it joins as one: in a template literal, with `+` and with `.concat(`.
    ///
    /// - Parameter text: The text.
    /// - Returns: The joined text.
    private static func joiningLiterals(in text: String) -> String {
        text.replacing(literalInTemplate) { match in String(match.1) }.replacing(literalJoint, with: "")
    }
}
