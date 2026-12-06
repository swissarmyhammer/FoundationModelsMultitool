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
        let nouns = [operation.noun] + otherNouns
        return verbNames(of: operation)
            .flatMap { verb in nouns.map { noun in OperationVerbTool.verbName(for: "\(verb) \(noun)") } }
            .filter { name in !NameMatcher.hasSameWords(name, as: field) }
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
