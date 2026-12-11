// `GraphQLEmptyEnumCheck` — the refusal of the value "" for an enum in the
// variables of a call (card ^pv9dcj6).
//
// GraphQL 4.4.0 ends the process for such a value: `parseValue` of an enum
// asks for the near names of "", and `lexicalDistance` then makes the range
// `1...0`, which traps. Each door runs this check before the engine reads the
// variables.
//
// No other input reaches that range with "". A literal and a default of a
// variable go to `parseLiteral`, which asks with the printed value (`""` with
// its quotes). Each name of a document is a name of the lexer, which has one
// character or more. An unknown key "" of an input object gets no near names.
//
// The check reads the document and the variables only after the name rewrite
// of the door, because the rewrite changes the keys of the variables, and
// splits a JSON text at a list position into its items: the text `[""]` is the
// list with one empty string.
//
// Remove this file when GraphQL guards its `lexicalDistance`.

import FoundationModelsExtras
import GraphQL

/// The check of the value "" for an enum in the variables of a call.
enum GraphQLEmptyEnumCheck {
    /// Tells if the variables of a call give "" for an enum, at any depth.
    ///
    /// - Parameters:
    ///   - query: The document, which is in the limits (``GraphQLDocumentLimits``).
    ///   - variables: The values of the variables, which are in the limits.
    ///   - operationName: The operation to run, or `nil`.
    ///   - rules: The name rules of the door.
    ///   - schema: Gives the schema of the door. It is read only for a call with variables.
    /// - Returns: True when they do, and when the schema does not build (fail closed). False for a document that the
    ///   name rewrite cannot read: the engine does not run it.
    static func givesEmptyEnumValue(
        query: String, variables: [String: Map], operationName: String?, rules: GraphQLNameRules,
        schema: () throws -> GraphQLSchema
    ) -> Bool {
        guard !variables.isEmpty else {
            return false
        }
        guard let schema = try? schema() else {
            return true
        }
        guard
            let rewritten = try? GraphQLDocumentLimits.rewrittenQuery(
                by: DocumentRewriter(for: schema, rules: rules), from: query, variables: variables,
                operationName: operationName),
            let document = try? GraphQLDocumentLimits.parse(trusted: rewritten.text)
        else {
            return false
        }
        return document.definitions.compactMap { definition in definition as? OperationDefinition }
            .flatMap(\.variableDefinitions)
            .contains { definition in
                rewritten.variables[definition.variable.name.value].map { value in
                    GraphQLVariableValues.contains(value, declaredAs: definition.type, in: schema) { leaf, type in
                        type is GraphQLEnumType && leaf == .string("")
                    }
                } ?? false
            }
    }
}
