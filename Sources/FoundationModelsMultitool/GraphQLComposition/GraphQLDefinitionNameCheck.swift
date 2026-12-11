// `GraphQLDefinitionNameCheck` — a document in which a name selects no one
// definition does not run (card ^b3ak3h2).
//
// The validation of GraphQL 4.4.0 keys its dictionaries by a definition, which
// has a structural `==` and a hash of its identity. So equal operations, for
// example ten times `query M { a }`, end the process. Two definitions are
// equal only when they have one name, or both have none.
//
// FoundationModelsExtras refuses such a document at its own doors. This
// package still needs its own check: the composed doors run the engine
// themselves, and a tool of a host with no endpoint can run it too. Extras
// gives no public form of its check.

import GraphQL

/// The check that each name of a document selects one definition.
enum GraphQLDefinitionNameCheck {
    /// Tells if a document has two operations or two fragments of one name, or an operation with no name beside
    /// another one.
    ///
    /// - Parameter query: The document, which is in the limits (``GraphQLDocumentLimits``).
    /// - Returns: True when it does. False for a text that does not parse: the parser of the door gives its error.
    static func hasUnclearName(query: String) -> Bool {
        guard let document = try? GraphQLDocumentLimits.parse(query) else {
            return false
        }
        let operations = document.definitions.compactMap { definition in definition as? OperationDefinition }
        let operationNames = operations.compactMap { operation in operation.name?.value }
        let fragmentNames = document.definitions.compactMap { definition in
            (definition as? FragmentDefinition)?.name.value
        }
        let hasUnnamedBesideAnother = operations.count > 1 && operationNames.count < operations.count
        return hasUnnamedBesideAnother || hasRepeat(operationNames) || hasRepeat(fragmentNames)
    }

    /// Tells if a name stands two times in a list.
    private static func hasRepeat(_ names: [String]) -> Bool {
        Set(names).count < names.count
    }
}
