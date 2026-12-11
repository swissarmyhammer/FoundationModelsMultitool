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
        if let document = try? GraphQLDocumentLimits.parse(query) {
            return hasUnclearName(in: document)
        }
        switch repairedDocument(query) {
        case .document(let document): return hasUnclearName(in: document)
        case .refusedForName: return true
        case .unreadable: return false
        }
    }

    /// Tells if a parsed document has two operations or two fragments of one name, or an operation with no name
    /// beside another one.
    ///
    /// - Parameter document: The document.
    /// - Returns: True when it does.
    private static func hasUnclearName(in document: Document) -> Bool {
        let operations = document.definitions.compactMap { definition in definition as? OperationDefinition }
        let operationNames = operations.compactMap { operation in operation.name?.value }
        let fragmentNames = document.definitions.compactMap { definition in
            (definition as? FragmentDefinition)?.name.value
        }
        let hasUnnamedBesideAnother = operations.count > 1 && operationNames.count < operations.count
        return hasUnnamedBesideAnother || hasRepeat(operationNames) || hasRepeat(fragmentNames)
    }

    /// What the repair of a raw line break gives.
    private enum Repair {
        /// The document, which parses after the repair.
        case document(Document)

        /// The rewrite of Extras refuses the document for a name that selects no one definition
        /// (``FoundationModelsExtras/GraphQLDocumentRefusal``): it reads the repaired text.
        case refusedForName

        /// The text does not parse after the repair: the parser of the door gives its error.
        case unreadable
    }

    /// Parses a document after the repair of each raw line break in a quoted string, which the name rewrite of
    /// Extras does before its parse. Extras gives no public form of the repair alone, thus the rewrite of a schema
    /// with one field does it. The rewrite changes no definition and no name of one. It refuses a document with two
    /// definitions of one name, and that refusal is the answer here.
    ///
    /// - Parameter query: The document.
    /// - Returns: The document, the refusal of the rewrite for a name, or that the text does not parse.
    private static func repairedDocument(_ query: String) -> Repair {
        guard let schema = try? buildSchema(source: "type Query { field: Int }") else {
            return .unreadable
        }
        do {
            let rewritten = try GraphQLDocumentLimits.rewrittenQuery(
                by: DocumentRewriter(for: schema), from: query, variables: [:], operationName: nil)
            return (try? GraphQLDocumentLimits.parse(trusted: rewritten.text)).map(Repair.document) ?? .unreadable
        } catch let refusal as FoundationModelsExtras.GraphQLDocumentRefusal {
            switch refusal {
            case .duplicateOperationName, .duplicateFragmentName, .anonymousOperationNotAlone: return .refusedForName
            default: return .unreadable
            }
        } catch {
            return .unreadable
        }
    }

    /// Tells if a name stands two times in a list.
    private static func hasRepeat(_ names: [String]) -> Bool {
        Set(names).count < names.count
    }
}
