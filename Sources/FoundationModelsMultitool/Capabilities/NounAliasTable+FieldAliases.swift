// The names of a verb with its noun, in the form of the name of an endpoint
// field, from the one alias table of the noun (TestudoApp D250): for example
// `catFile` for the verb `show` of the noun `file`. Only the tool reads them,
// for the names of its verbs in code mode (`tools.sessions.checkSession`). A
// GraphQL document takes the name of the field alone: GraphQL is strict
// (Extras SHARED-SURFACES, "GraphQL is strict").

import FoundationModelsExtras
import Operations

extension NounAliasTable {
    /// The other names of a tool verb that do the work of an operation: each
    /// verb of the operation with its noun, in the form of a field name, for
    /// example `branchSession` for the operation `fork session`. Only the tool
    /// takes them. A document of the endpoint takes none of them.
    ///
    /// - Parameters:
    ///   - field: The name of the field. It is not in the result.
    ///   - operation: The operation of the tool.
    /// - Returns: The names, in camel case.
    func fieldAliases(of field: String, for operation: any Operations.OperationDefinition.Type) -> [String] {
        fieldAliases(of: field, verb: operation.verb, nouns: [operation.noun])
    }

    /// The other names of a tool verb that do the work of a verb of the
    /// table: each name of the verb with each name of its noun, in the form
    /// of a field name, for example `catFile` for the verb `show` of the noun
    /// `file`. Only the tool takes them. A document of the endpoint takes
    /// none of them.
    ///
    /// A verb alias that holds the noun already, for example `readFile`, is
    /// an alias as it is. A verb alias that is a name of the noun, for
    /// example `command` of the noun `command`, gives no alias: `commandCommand`
    /// is not a name. The result has each name one time.
    ///
    /// - Parameters:
    ///   - field: The name of the field. It is not in the result.
    ///   - verb: The canonical verb, a key of ``verbs``.
    ///   - nouns: The names of the noun, in the number of the field.
    /// - Returns: The aliases, in camel case, in the order of the verb names.
    func fieldAliases(of field: String, verb: String, nouns: [String]) -> [String] {
        let names = ([verb] + (verbs[verb] ?? []))
            .flatMap { name in
                nouns.filter { noun in !NameMatcher.hasSameWordsInEitherNumber(name, as: noun) }
                    .map { noun in Self.fieldName(verb: name, noun: noun) }
            }
            .filter { name in !NameMatcher.hasSameWords(name, as: field) }
        return names.enumerated()
            .filter { index, name in !names[..<index].contains { NameMatcher.hasSameWords($0, as: name) } }
            .map(\.element)
    }

    /// The name of the field of a verb and a noun, for example `catFile`.
    ///
    /// The verb keeps its letters, so `readText` gives `readTextFile`. A verb
    /// that ends with the noun already, for example `readFile`, is the name.
    ///
    /// - Parameters:
    ///   - verb: A name of the verb.
    ///   - noun: A name of the noun.
    /// - Returns: The name in camel case.
    private static func fieldName(verb: String, noun: String) -> String {
        let joined = OperationVerbTool.verbName(for: "\(verb) \(noun)")
        let nounPart = joined.dropFirst(verb.count)
        return verb.hasSuffix(nounPart) ? verb : verb + nounPart
    }
}
