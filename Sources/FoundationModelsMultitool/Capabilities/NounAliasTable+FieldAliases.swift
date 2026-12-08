// The endpoint names of the operations of a noun, from the one alias table of
// the noun (TestudoApp D250). A package writes a verb alias one time, for the
// tool, and the endpoint takes the same alias in the name of its field.

import FoundationModelsExtras
import Operations

extension NounAliasTable {
    /// The verb of an operation and each alias of that verb, in the order
    /// of the table.
    ///
    /// - Parameter operation: An operation of the tool. The module name tells
    ///   the type from the `OperationDefinition` of GraphQL.
    /// - Returns: The verb, then its aliases.
    func verbNames(of operation: any Operations.OperationDefinition.Type) -> [String] {
        [operation.verb] + (verbs[operation.verb] ?? [])
    }

    /// The aliases of the endpoint field that does the work of an operation:
    /// each verb of the operation with each name of its noun, for example
    /// `forkSession` and `branchSession` for the operation `fork session`.
    ///
    /// - Parameters:
    ///   - field: The name of the field. It is not in the result.
    ///   - operation: The operation of the tool.
    ///   - otherNouns: The other names of the noun, in the number of the noun
    ///     of the operation. The default has none.
    /// - Returns: The aliases, in camel case.
    func fieldAliases(
        of field: String, for operation: any Operations.OperationDefinition.Type, otherNouns: [String] = []
    ) -> [String] {
        fieldAliases(of: field, verb: operation.verb, nouns: [operation.noun] + otherNouns)
    }

    /// The aliases of the endpoint field that does the work of a verb of
    /// the table: each name of the verb with each name of its noun, for
    /// example `catFile` for the verb `show` of the noun `file`.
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

    /// The aliases that only one operation has, for the arguments and the
    /// input fields of the endpoint field that does its work.
    ///
    /// An alias in ``parameters`` applies to each operation of the noun. An
    /// alias that only one operation has is on that operation
    /// (`@OperationParam(aliases:)`), so that it does not change which
    /// operation a call with no `op` runs. The endpoint reads it from there.
    ///
    /// - Parameters:
    ///   - operation: The operation of the tool.
    ///   - renaming: The name in the endpoint of each parameter that has a
    ///     different name there. The default has none.
    /// - Returns: The aliases, by the name in the endpoint.
    static func argumentAliases(
        of operation: any Operations.OperationDefinition.Type, renaming: [String: String] = [:]
    ) -> [String: [String]] {
        let aliases = operation.parameterMetadata.filter { !$0.aliases.isEmpty }.map { parameter in
            let field = renaming[parameter.name] ?? parameter.name
            return (field, ([parameter.name] + parameter.aliases).filter { $0 != field })
        }
        return Dictionary(uniqueKeysWithValues: aliases)
    }
}
