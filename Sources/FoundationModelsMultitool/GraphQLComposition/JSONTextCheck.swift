// The one check of a JSON text of a model or of a client, before any reader
// reads it (cards ^pv9dcj6 and ^k8265b2).
//
// It refuses a text that is over a limit (`GraphQLDocumentLimits`: the depth,
// and no zero byte), and a text with an object that gives one key two times.
// Each decoder of JSON here keeps the FIRST of the two values, but a log or a
// rule of a host reads the text, and sees both: a text such as
// `{"headerSecrets":null,"headerSecrets":"…"}` showed the redaction no secret
// value. So a text of arguments goes through this check before it is read, and
// the reader fails closed: the redaction hides the whole text, and a door
// refuses it.
//
// A limit: FoundationModels decodes the arguments of a direct call of a model
// before the tool runs, and `GraphQLArguments` of Extras decodes a `variables`
// text of such a call and drops the text. So the `graphql` tool does not refuse
// a direct call for a duplicate key. Each reader in this package then reads the
// same decoded value, and the redaction of the text of the call hides it.
//
// This moves to FoundationModelsExtras; it is removed here then.

import Foundation
import FoundationModelsExtras

/// The refusal of a JSON text that no reader may read (``JSONTextCheck``). Its text holds no part of the JSON.
///
/// This moves to FoundationModelsExtras; it is removed here then.
public enum JSONTextRefusal: CodedError, Equatable, Sendable {
    /// The text is too deep to read, or it holds a zero byte.
    case overLimit

    /// An object of the text gives one key two times, or has a key that does not decode, so that no reader can tell
    /// if it is another key.
    case duplicateKey

    /// The code: `DOCUMENT_LIMIT`, or `DUPLICATE_KEY`.
    public var code: String {
        switch self {
        case .overLimit: GraphQLDocumentRefusal.limitCode
        case .duplicateKey: "DUPLICATE_KEY"
        }
    }

    /// Why the text is not read.
    public var message: String {
        switch self {
        case .overLimit: "The JSON text was not read: it is too deep, or it holds a zero byte."
        case .duplicateKey: "The JSON text was not read: an object in it gives one key two times, or a bad key."
        }
    }

    /// What the caller can do.
    public var correction: String? {
        switch self {
        case .overLimit: "Send JSON text with less nesting and with no zero byte."
        case .duplicateKey: "Give each key of an object one time, as a valid string, then send the call again."
        }
    }
}

/// The one check of a JSON text of a model or of a client, before any reader reads it.
///
/// This moves to FoundationModelsExtras; it is removed here then.
public enum JSONTextCheck {
    /// Checks a JSON text: its arrays and objects are at most 30 levels deep, it holds no zero byte, and no object
    /// in it gives a key two times, at any depth. Two keys are the same key when they decode to the same string, also
    /// when one is written with an escape (`"a"` and `"\u0061"`). It reads the text one time, does not call itself,
    /// and parses nothing but the keys. A key that does not decode, for example a lone surrogate, gives
    /// ``JSONTextRefusal/duplicateKey``. It does not tell if the text is JSON.
    ///
    /// This moves to FoundationModelsExtras; it is removed here then.
    ///
    /// - Parameter text: The text, which can have a Markdown code fence around it.
    /// - Returns: The refusal, or `nil` for a text that a reader may read.
    public static func refusal(ofJSONText text: String) -> JSONTextRefusal? {
        refusal(ofJSONText: text, levels: GraphQLDocumentLimits.mostJSONDepth)
    }

    /// Checks a JSON text as ``refusal(ofJSONText:)``, with another limit of the depth.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - levels: The most levels.
    /// - Returns: The refusal, or `nil`.
    static func refusal(ofJSONText text: String, levels: Int) -> JSONTextRefusal? {
        // The scan of the depth refuses a zero byte too.
        guard GraphQLDocumentLimits.isWithin(json: text, levels: levels) else {
            return .overLimit
        }
        return repeatsAKey(text) ? .duplicateKey : nil
    }

    /// The bytes of a number of a JSON text.
    private static let numberBytes = Set("+-.eE0123456789".utf8)

    /// Tells if each number of a JSON text of the variables of a GraphQL call fits
    /// (``GraphQLDocumentLimits/numberFits(_:)``): it reads the numbers outside the strings, and parses nothing else.
    ///
    /// - Parameter text: The text.
    /// - Returns: True when each number fits.
    static func numbersFit(inJSONText text: String) -> Bool {
        let bytes = Array(text.utf8)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == UInt8(ascii: "\"") {
                index = endOfString(in: bytes, from: index)
            } else if byte == UInt8(ascii: "-") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) {
                let number = bytes[index...].prefix { next in numberBytes.contains(next) }
                guard GraphQLDocumentLimits.numberFits(String(decoding: number, as: UTF8.self)) else {
                    return false
                }
                index = number.endIndex
            } else {
                index += 1
            }
        }
        return true
    }

    /// Tells if an object of a JSON text gives one key two times. A key is a string in an object that a `:` follows,
    /// but not a string after a `?`: that is a string of a program, between `?` and `:`. Each other byte before a
    /// string leaves it a key, so that a text that a loose decoder reads is not missed. A key that does not decode
    /// counts as given two times (fail closed).
    ///
    /// - Parameter text: The text.
    /// - Returns: True when an object gives a key two times.
    private static func repeatsAKey(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        // The keys of each open object, the innermost last. A list has `nil`.
        var open: [Set<String>?] = []
        // The last byte before the place that is not white space or a control byte.
        var previous: UInt8 = 0
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            switch byte {
            case UInt8(ascii: "{"):
                open.append([])
            case UInt8(ascii: "["):
                open.append(nil)
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                _ = open.popLast()
            case UInt8(ascii: "\""):
                let end = endOfString(in: bytes, from: index)
                if let innermost = open.indices.last, open[innermost] != nil, previous != UInt8(ascii: "?"),
                    isColon(next: end, in: bytes)
                {
                    guard let key = string(of: bytes[index..<end]), open[innermost]?.insert(key).inserted == true
                    else {
                        return true
                    }
                }
                previous = byte
                index = end
                continue
            default:
                break
            }
            if byte > UInt8(ascii: " ") {
                previous = byte
            }
            index += 1
        }
        return false
    }

    /// The place after a string of a JSON text.
    ///
    /// - Parameters:
    ///   - bytes: The text, as UTF-8.
    ///   - start: The place of the quote that opens the string.
    /// - Returns: The place after the quote that closes it, or the end of the text when no quote closes it.
    private static func endOfString(in bytes: [UInt8], from start: Int) -> Int {
        var index = start + 1
        var isEscaped = false
        while index < bytes.count {
            if !isEscaped, bytes[index] == UInt8(ascii: "\"") {
                return index + 1
            }
            isEscaped = !isEscaped && bytes[index] == UInt8(ascii: "\\")
            index += 1
        }
        return index
    }

    /// Tells if the next byte of a JSON text that is not white space or a control byte is a `:`.
    ///
    /// - Parameters:
    ///   - start: The place of the first byte to read.
    ///   - bytes: The text, as UTF-8.
    /// - Returns: True when it is.
    private static func isColon(next start: Int, in bytes: [UInt8]) -> Bool {
        bytes[start...].first { byte in byte > UInt8(ascii: " ") } == UInt8(ascii: ":")
    }

    /// The string that a JSON string literal holds.
    ///
    /// - Parameter literal: The literal, with its quotes, as UTF-8.
    /// - Returns: The string, or `nil` when the literal does not decode.
    private static func string(of literal: ArraySlice<UInt8>) -> String? {
        guard literal.contains(UInt8(ascii: "\\")) else {
            return String(decoding: literal.dropFirst().dropLast(), as: UTF8.self)
        }
        return try? JSONDecoder().decode(String.self, from: Data(literal))
    }
}
