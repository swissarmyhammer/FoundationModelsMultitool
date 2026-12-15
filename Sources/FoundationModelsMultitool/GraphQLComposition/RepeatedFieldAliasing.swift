// The aliases of repeated fields of a composed document (forgiving tools).
//
// GraphQL merges the fields of one selection set that have one response key.
// Two fields of one name with distinct arguments and no alias cannot merge:
// the specification calls the document invalid (Validation 5.3.2, "Field
// Selection Merging"). The GraphQL engine leaves that rule out
// (`specifiedRules` of GraphQLSwift), so the run kept ONE of the fields and
// dropped the others with no error: a model that asked for two `grep`s got one.
//
// The composer gives each further field an alias in place of a refusal: the
// first set of arguments keeps the name, and each other set gets
// `<name>_2`, `<name>_3`… (a key that the selection set does not have yet).
// The fields with the same arguments keep one key and merge, as GraphQL
// merges them. The response has a warning that names each alias.

import FoundationModelsExtras
import GraphQL

/// Gives an alias to each field of a document that repeats the name of an earlier field of its selection set, with
/// no alias and with other arguments, so that the run gives the data of each field.
enum RepeatedFieldAliasing {
    /// The code of the warning of a document whose fields got aliases.
    static let warningCode = "REPEATED_FIELD_ALIASED"

    /// One alias that the composer gave.
    struct Alias: Equatable {
        /// The alias: the response key of the field in the response.
        let alias: String

        /// The field as the document wrote it, with its arguments, for example `grep(pattern: "b")`.
        let field: String
    }

    /// The document with the aliases, and the aliases.
    struct Outcome {
        /// The text of the document with each alias in front of its field.
        let query: String

        /// The aliases, in the order of the document.
        let aliases: [Alias]

        /// The warning of the response that names each alias, and says how to write the aliases.
        var warning: ResponseWarning {
            let named = aliases.map { alias in "\(alias.alias): \(alias.field)" }.joined(separator: ", ")
            let example = aliases.first.map { alias in alias.field } ?? "field(...)"
            return ResponseWarning(
                message: "Two or more fields of one selection set had one name, other arguments and no alias, so "
                    + "GraphQL could give only one of them. Each further field ran under an alias: \(named). "
                    + "Give each repeated field an alias of its own, for example a: \(example) b: \(example).",
                code: warningCode)
        }
    }

    /// Gives the aliases of the repeated fields of a document.
    ///
    /// The document must be one that ``GraphQLDocumentDoor`` admitted: the door gives a document with no locations,
    /// so this parse reads the text again, with the locations where the aliases go.
    ///
    /// - Parameter query: The text of an admitted document.
    /// - Returns: The document with the aliases, or `nil` when no field needs an alias or the text does not parse.
    static func aliased(_ query: String) -> Outcome? {
        guard let document = try? parse(source: query) else {
            return nil
        }
        var insertions: [(offset: Int, alias: Alias)] = []
        for definition in document.definitions {
            if let operation = definition as? OperationDefinition {
                collect(in: operation.selectionSet, into: &insertions)
            } else if let fragment = definition as? FragmentDefinition {
                collect(in: fragment.selectionSet, into: &insertions)
            }
        }
        guard !insertions.isEmpty else {
            return nil
        }
        var bytes = Array(query.utf8)
        for insertion in insertions.sorted(by: { lhs, rhs in lhs.offset > rhs.offset }) {
            bytes.insert(contentsOf: Array("\(insertion.alias.alias): ".utf8), at: insertion.offset)
        }
        return Outcome(
            query: String(decoding: bytes, as: UTF8.self),
            aliases: insertions.sorted { lhs, rhs in lhs.offset < rhs.offset }.map(\.alias))
    }

    /// Collects the aliases of one selection set, with its inline fragments, and of each selection set under it.
    ///
    /// - Parameters:
    ///   - selectionSet: The selection set.
    ///   - insertions: The aliases so far, each with the UTF-8 offset of its field in the text.
    private static func collect(in selectionSet: SelectionSet, into insertions: inout [(offset: Int, alias: Alias)]) {
        let fields = mergedFields(of: selectionSet)
        var takenKeys = Set(fields.map { field in field.alias?.value ?? field.name.value })
        var keyOfArguments: [String: [String: String]] = [:]
        for field in fields where field.alias == nil {
            let name = field.name.value
            let arguments = argumentsKey(of: field)
            if keyOfArguments[name] == nil {
                keyOfArguments[name] = [arguments: name]
                continue
            }
            if keyOfArguments[name]?[arguments] == nil {
                var number = 2
                while takenKeys.contains("\(name)_\(number)") {
                    number += 1
                }
                let alias = "\(name)_\(number)"
                takenKeys.insert(alias)
                keyOfArguments[name]?[arguments] = alias
            }
            guard let alias = keyOfArguments[name]?[arguments], alias != name, let start = field.loc?.start else {
                continue
            }
            insertions.append((start, Alias(alias: alias, field: text(of: field))))
        }
        for field in fields {
            if let child = field.selectionSet {
                collect(in: child, into: &insertions)
            }
        }
    }

    /// Gives the fields of a selection set that GraphQL merges by response key: its own fields and the fields of
    /// its inline fragments, in the order of the document. A fragment spread gives its fields where its definition
    /// is read.
    ///
    /// - Parameter selectionSet: The selection set.
    /// - Returns: The fields.
    private static func mergedFields(of selectionSet: SelectionSet) -> [Field] {
        selectionSet.selections.flatMap { selection -> [Field] in
            if let field = selection as? Field {
                return [field]
            }
            if let inline = selection as? InlineFragment {
                return mergedFields(of: inline.selectionSet)
            }
            return []
        }
    }

    /// Gives the text of a field with its name and its arguments, for the warning.
    ///
    /// - Parameter field: The field.
    /// - Returns: The text, for example `grep(pattern: "b")`.
    private static func text(of field: Field) -> String {
        guard !field.arguments.isEmpty else {
            return field.name.value
        }
        let arguments = field.arguments.map { argument in "\(argument.name.value): \(print(ast: argument.value))" }
        return "\(field.name.value)(\(arguments.joined(separator: ", ")))"
    }

    /// Gives a key of the arguments of a field that does not depend on their order.
    ///
    /// - Parameter field: The field.
    /// - Returns: The key.
    private static func argumentsKey(of field: Field) -> String {
        field.arguments
            .map { argument in "\(argument.name.value):\(print(ast: argument.value))" }
            .sorted()
            .joined(separator: ",")
    }
}
