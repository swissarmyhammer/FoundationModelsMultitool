// The enum values of a composed document in another form (forgiving tools).
//
// A model writes an enum value as a quoted string, or in another case:
// `kind: "method"` gave 'Enum "SymbolKind" cannot represent non-enum value:
// "method"' (bench default24b). When the value matches exactly one value of
// the enum with the case, `_` and `-` ignored, the composer writes that value,
// and the response has a warning that names it.

import FoundationModelsExtras
import GraphQL

/// Writes each enum value of a document that matches one value of its enum in another form as that value.
enum EnumValueMatch {
    /// The code of the warning of a document whose enum values were matched.
    static let warningCode = "ENUM_VALUE_MATCHED"

    /// The document with the matched values, and what each one became.
    struct Outcome {
        /// The text of the document.
        let query: String

        /// Each value as the document wrote it, with the value of the enum it became, for example
        /// `"method" → METHOD (SymbolKind)`.
        let matches: [String]

        /// The warning of the response that names each match.
        var warning: ResponseWarning {
            ResponseWarning(
                message: "An enum value was written in another form, so the run used the value of the enum: "
                    + "\(matches.joined(separator: ", ")). Write an enum value as it is, with no quotes.",
                code: warningCode)
        }
    }

    /// Gives the document with each enum value in another form written as the value of its enum.
    ///
    /// - Parameters:
    ///   - query: The text of an admitted document.
    ///   - schema: The schema that the document runs on.
    /// - Returns: The document with the values, or `nil` when no value needs a match or the text does not parse.
    static func matched(_ query: String, schema: GraphQLSchema) -> Outcome? {
        guard let document = try? parse(source: query) else {
            return nil
        }
        var edits: [(start: Int, end: Int, text: String, note: String)] = []
        ArgumentValueWalk.walk(document, schema: schema) { value, type in
            let nullable = (type as? GraphQLNonNull)?.ofType ?? type
            guard let enumType = nullable as? GraphQLEnumType, let location = value.loc else {
                return
            }
            let written: String
            let quoted: Bool
            if let string = value as? StringValue {
                written = string.value
                quoted = true
            } else if let enumValue = value as? EnumValue {
                written = enumValue.value
                quoted = false
            } else {
                return
            }
            if !quoted, enumType.values.contains(where: { $0.name == written }) {
                return
            }
            let candidates = enumType.values.filter { normalized($0.name) == normalized(written) }
            guard candidates.count == 1, let match = candidates.first else {
                return
            }
            let shown = quoted ? "\"\(written)\"" : written
            edits.append(
                (location.start, location.end, match.name, "\(shown) → \(match.name) (\(enumType.name))"))
        }
        guard !edits.isEmpty else {
            return nil
        }
        var bytes = Array(query.utf8)
        for edit in edits.sorted(by: { lhs, rhs in lhs.start > rhs.start }) {
            bytes.replaceSubrange(edit.start..<edit.end, with: Array(edit.text.utf8))
        }
        return Outcome(
            query: String(decoding: bytes, as: UTF8.self),
            matches: edits.sorted { lhs, rhs in lhs.start < rhs.start }.map(\.note))
    }

    /// Gives a name with no case, `_` or `-`.
    private static func normalized(_ name: String) -> String {
        name.lowercased().filter { $0 != "_" && $0 != "-" }
    }
}
