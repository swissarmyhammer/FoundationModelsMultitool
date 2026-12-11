// A document whose response key has two meanings does not run (card
// ^rcafsch).
//
// Two fields with one response key in one object are one field of the answer.
// The GraphQL specification refuses a document when they are not the same
// field with the same arguments ("Field Selection Merging"), and the engine of
// this package does not check it. The engine then runs the name and the
// arguments of the first node with the selections of each node, but the gate
// checks each node with its own arguments. So `s: session(id: "a") { id }
// s: session(id: "b") { recap }` reads the recap of `a` with a check that saw
// `b`. This file refuses such a document before any check and any group.

import FoundationModelsExtras
import GraphQL

/// The refusal of a document whose response key has two meanings.
struct ResponseKeyConflict: CodedError {
    /// The code of an invalid document, as the GraphQL engine gives it.
    let code = "GRAPHQL_VALIDATION_FAILED"

    /// The response key.
    let responseKey: String

    /// What is wrong, and what the caller can do.
    var message: String {
        "The response key \(responseKey) names two different fields, or one field with two sets of arguments. "
            + "Give each of them an alias of its own."
    }

    /// Finds the first response key of a document that has two meanings, at
    /// each depth and through each fragment.
    ///
    /// - Parameters:
    ///   - document: A document that is valid on `schema`, so no fragment
    ///     spreads itself.
    ///   - schema: The schema of the document.
    /// - Returns: The refusal, or `nil` when each response key has one
    ///   meaning.
    static func first(in document: Document, on schema: GraphQLSchema) -> ResponseKeyConflict? {
        var walk = Walk(schema: schema, fragments: document.fragmentsByName)
        for operation in document.definitions.compactMap({ $0 as? OperationDefinition }) {
            if let key = walk.conflict(in: [operation.selectionSet]) {
                return ResponseKeyConflict(responseKey: key)
            }
        }
        return nil
    }

    /// The walk of the selections of one document.
    private struct Walk {
        /// The schema of the document.
        let schema: GraphQLSchema

        /// The fragments of the document, by name.
        let fragments: [String: FragmentDefinition]

        /// The merged selection sets that the walk read, so that a document that spreads a fragment many times
        /// costs one read for each merge.
        private var read: Set<[ObjectIdentifier]> = []

        /// Makes a walk.
        ///
        /// - Parameters:
        ///   - schema: The schema of the document.
        ///   - fragments: The fragments of the document, by name.
        init(schema: GraphQLSchema, fragments: [String: FragmentDefinition]) {
            self.schema = schema
            self.fragments = fragments
        }

        /// One field of a merged selection set.
        private struct Selected {
            /// The field.
            let field: GraphQL.Field

            /// The type condition of the fragment that holds the field, or `nil`.
            let condition: String?
        }

        /// Finds a response key with two meanings in the selection sets that the engine merges into one.
        ///
        /// - Parameter selectionSets: The selection sets of one field.
        /// - Returns: The response key, or `nil`.
        mutating func conflict(in selectionSets: [SelectionSet]) -> String? {
            guard read.insert(selectionSets.map(ObjectIdentifier.init)).inserted else {
                return nil
            }
            var spread: Set<String> = []
            var keys: [String] = []
            var fields: [String: [Selected]] = [:]
            for selectionSet in selectionSets {
                collect(selectionSet, under: nil, spread: &spread, keys: &keys, into: &fields)
            }
            for key in keys {
                let selected = fields[key] ?? []
                if hasTwoMeanings(selected) {
                    return key
                }
                let below = selected.compactMap(\.field.selectionSet)
                if !below.isEmpty, let inner = conflict(in: below) {
                    return inner
                }
            }
            return nil
        }

        /// Collects the fields of a selection set by their response keys, also in each fragment.
        ///
        /// - Parameters:
        ///   - selectionSet: The selection set.
        ///   - condition: The type condition of the fragment that holds it, or `nil`.
        ///   - spread: The fragments that the merge holds already.
        ///   - keys: The response keys, in the order of the document.
        ///   - fields: The fields of each response key.
        private func collect(
            _ selectionSet: SelectionSet, under condition: String?, spread: inout Set<String>, keys: inout [String],
            into fields: inout [String: [Selected]]
        ) {
            for selection in selectionSet.selections {
                switch selection {
                case let field as GraphQL.Field:
                    let key = field.alias?.value ?? field.name.value
                    if fields[key] == nil {
                        keys.append(key)
                    }
                    fields[key, default: []].append(Selected(field: field, condition: condition))
                case let fragment as InlineFragment:
                    collect(
                        fragment.selectionSet, under: fragment.typeCondition?.name.value ?? condition,
                        spread: &spread, keys: &keys, into: &fields)
                case let named as FragmentSpread:
                    guard spread.insert(named.name.value).inserted, let fragment = fragments[named.name.value] else {
                        continue
                    }
                    collect(
                        fragment.selectionSet, under: fragment.typeCondition.name.value, spread: &spread,
                        keys: &keys, into: &fields)
                default:
                    continue
                }
            }
        }

        /// Tells if two fields of one response key are not the same field with the same arguments. Two fields on
        /// two different object types never meet in one object. The arguments are compared by their bytes: two texts
        /// that Swift calls equal can be two different commands.
        ///
        /// - Parameter selected: The fields of one response key.
        /// - Returns: `true` for two meanings.
        private func hasTwoMeanings(_ selected: [Selected]) -> Bool {
            var meanings: [String: [UInt8]] = [:]
            var shared: Set<[UInt8]> = []
            var all: Set<[UInt8]> = []
            for one in selected {
                let meaning = Self.meaning(of: one.field)
                all.insert(meaning)
                guard let condition = one.condition, schema.getType(name: condition) is GraphQLObjectType else {
                    shared.insert(meaning)
                    continue
                }
                if let other = meanings.updateValue(meaning, forKey: condition), other != meaning {
                    return true
                }
            }
            // A field with no object type can meet each other field.
            return !shared.isEmpty && all.count > 1
        }

        /// The name and the arguments of a field, in one form for each order of the arguments: a name binds an
        /// argument, so the arguments are in the order of the bytes of their names. Each value stays as the caller
        /// wrote it: the order of the fields of an object, the order of a list and the bytes of a text.
        ///
        /// - Parameter field: The field.
        /// - Returns: The bytes of the text.
        private static func meaning(of field: GraphQL.Field) -> [UInt8] {
            let arguments = field.arguments
                .sorted { first, second in first.name.value.utf8.lexicographicallyPrecedes(second.name.value.utf8) }
                .map { GraphQL.print(ast: $0) }
            return Array("\(field.name.value)(\(arguments.joined(separator: ", ")))".utf8)
        }
    }
}
