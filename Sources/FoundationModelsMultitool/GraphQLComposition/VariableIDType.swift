// The String and ID variables of a composed document (forgiving tools).
//
// A model declares `$task: String!` and passes it where the schema expects
// `ID!`: 'Variable "$task" of type "String!" used in position expecting ID!'
// (bench default24b, kanban). An ID is sent as a string, so the two are the
// same text. When each position of a variable expects ID and the variable is
// a String (or the reverse), the composer declares the variable with the type
// of its positions, and the response has a warning that names it.

import FoundationModelsExtras
import GraphQL

/// Declares a String variable that each of its positions reads as an ID as an ID variable, and the reverse.
enum VariableIDType {
    /// The code of the warning of a document whose variable types changed.
    static let warningCode = "VARIABLE_TYPE_MATCHED"

    /// The names of the two scalar types that hold the same text.
    private static let stringName = "String"
    private static let idName = "ID"

    /// The document with the changed declarations, and each change.
    struct Outcome {
        /// The text of the document.
        let query: String

        /// Each change, for example `$task: String → ID`.
        let changes: [String]

        /// The warning of the response that names each change.
        var warning: ResponseWarning {
            ResponseWarning(
                message: "A variable had the type String where the schema expects ID, or the reverse, so the run "
                    + "declared it with the type of its positions: \(changes.joined(separator: ", ")). "
                    + "Declare each variable with the type of the argument that reads it.",
                code: warningCode)
        }
    }

    /// Gives the document with each String or ID variable declared with the type of its positions.
    ///
    /// - Parameters:
    ///   - query: The text of an admitted document.
    ///   - schema: The schema that the document runs on.
    /// - Returns: The document, or `nil` when no declaration needs a change or the text does not parse.
    static func matched(_ query: String, schema: GraphQLSchema) -> Outcome? {
        guard let document = try? parse(source: query) else {
            return nil
        }
        var expected: [String: Set<String>] = [:]
        ArgumentValueWalk.walk(document, schema: schema) { value, type in
            guard let variable = value as? Variable else {
                return
            }
            let name = getNamedType(type: type)?.name ?? ""
            expected[variable.name.value, default: []].insert(name)
        }
        var edits: [(start: Int, end: Int, text: String, note: String)] = []
        for case let operation as OperationDefinition in document.definitions {
            for definition in operation.variableDefinitions {
                let name = definition.variable.name.value
                guard let declared = namedType(of: definition.type), let location = declared.name.loc,
                    let positions = expected[name], positions.count == 1, let wanted = positions.first,
                    Set([declared.name.value, wanted]) == Set([stringName, idName])
                else {
                    continue
                }
                edits.append((location.start, location.end, wanted, "$\(name): \(declared.name.value) → \(wanted)"))
            }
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
            changes: edits.sorted { lhs, rhs in lhs.start < rhs.start }.map(\.note))
    }

    /// Gives the named type of a declared type that is a name or a name that is not null: a list is left out.
    private static func namedType(of type: any GraphQL.`Type`) -> NamedType? {
        if let named = type as? NamedType {
            return named
        }
        if let nonNull = type as? NonNullType {
            return nonNull.type as? NamedType
        }
        return nil
    }
}
