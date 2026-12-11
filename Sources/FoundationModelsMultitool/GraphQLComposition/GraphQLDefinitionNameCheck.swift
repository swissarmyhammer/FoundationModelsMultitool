// `GraphQLDefinitionNameCheck` — a document in which a name selects no one
// definition does not run (card ^b3ak3h2).
//
// The validation of GraphQL 4.4.0 keys its dictionaries by a definition, which
// has a structural `==` and a hash of its identity. So equal operations, for
// example `{a}{a}`, can end the process. Two definitions are equal only when
// they have one name, or both have none. The engine also runs the LAST of two
// definitions of one name, and the gate reads the first.
//
// The pinned FoundationModelsExtras does not refuse such a document, thus each
// door of this package does, before the engine validates it. A host that calls
// a `GraphQLTool` of Extras over its own endpoint, with no step of this package
// inside, gets no check from here.

import FoundationModelsExtras
import GraphQL

/// The check that each name of a document selects one definition.
enum GraphQLDefinitionNameCheck {
    /// Tells if a document has two operations or two fragments of one name, or an operation with no name beside
    /// another one.
    ///
    /// - Parameter query: The document, which is in the limits (``GraphQLDocumentLimits``).
    /// - Returns: True when it does. False for a text that does not parse, also after the repair of a raw line break:
    ///   the parser of the door gives its error.
    static func hasUnclearName(query: String) -> Bool {
        guard let document = (try? GraphQLDocumentLimits.parse(query)) ?? repairedDocument(query) else {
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

    /// Parses a document after the repair of each raw line break in a quoted string, which the name rewrite of
    /// Extras does before its parse. Extras gives no public form of the repair alone, thus the rewrite of a schema
    /// with one field does it. The rewrite changes no definition and no name of one.
    ///
    /// - Parameter query: The document.
    /// - Returns: The document, or `nil` for a text that does not parse after the repair.
    private static func repairedDocument(_ query: String) -> Document? {
        guard let schema = try? buildSchema(source: "type Query { field: Int }"),
            let rewritten = try? GraphQLDocumentLimits.rewrittenQuery(
                by: DocumentRewriter(for: schema), from: query, variables: [:], operationName: nil)
        else {
            return nil
        }
        return try? GraphQLDocumentLimits.parse(trusted: rewritten.text)
    }

    /// Tells if a name stands two times in a list.
    private static func hasRepeat(_ names: [String]) -> Bool {
        Set(names).count < names.count
    }
}
