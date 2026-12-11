// `GraphQLGateVerdictCheck` — a call that the gate cannot judge does not run
// (card ^b3ak3h2).
//
// `GraphQLGate.check` of the pinned Extras gives no denial, and so lets the
// call run:
// - when the schema of the endpoint does not build;
// - when the reader of an argument throws, for example for an integer that no
//   `Int` holds.
// It also gives a check the arguments `{}` when they do not encode as JSON,
// for example for a list with a variable that has no value, so a rule that
// reads an argument does not match. And it reads the variables as the caller
// gave them: it does not see the default of a variable, and it sees a number
// where the engine reads a `Boolean`.
//
// So this package does not rely on that answer: each door runs this check
// before the engine runs, and the gate pre-pass of the composed schema runs it
// before it asks the gate. At a door of a package endpoint, a host asks the
// gate itself with the variables of the caller, so the check also refuses a
// call whose variables the gate reads with another value than the engine. The
// composed endpoint asks the gate with the values that its engine read, with
// each default.
//
// The check reads each field of the document one time. It does not follow a
// fragment spread, so a document whose fragments spread each other many times
// costs no more.
//
// A document that no engine runs (it does not parse, it has a tie of names, or
// it does not validate) passes here, so that the engine gives its own error.
//
// Remove this file when the Extras gate fails closed in each of these cases.

import Foundation
import FoundationModelsExtras
import GraphQL

/// The check that the gate can judge a call.
enum GraphQLGateVerdictCheck {
    /// The name of the scalar of a truth value.
    private static let booleanScalar = "Boolean"

    /// Gives why a call must not run: a value that the validation of the engine does not report, or arguments that the
    /// gate cannot read.
    ///
    /// - Parameters:
    ///   - query: The document, which is in the limits (``GraphQLDocumentLimits``).
    ///   - variables: The values of the variables, which are in the limits.
    ///   - operationName: The operation to run, or `nil`.
    ///   - rules: The name rules of the door.
    ///   - hostAsksTheGate: True at a door where a host asks the gate with the variables of the caller, before the
    ///     engine reads them.
    ///   - schema: Gives the schema of the door.
    /// - Returns: The cause, or `nil` when the gate can judge the call, or no engine runs it.
    static func refusal(
        query: String, variables: [String: Map], operationName: String?, rules: GraphQLNameRules,
        hostAsksTheGate: Bool, schema: () throws -> GraphQLSchema
    ) -> GraphQLDocumentRefusal.Limit? {
        guard let schema = try? schema() else {
            return .gateCannotCheck
        }
        let rewritten: RewrittenDocument
        let document: Document
        do {
            rewritten = try GraphQLDocumentLimits.rewrittenQuery(
                by: DocumentRewriter(for: schema, rules: rules), from: query, variables: variables,
                operationName: operationName)
            document = try GraphQLDocumentLimits.parse(trusted: rewritten.text)
        } catch is GraphQLError {
            return nil
        } catch {
            return .gateCannotCheck
        }
        guard rewritten.ties.isEmpty, validate(schema: schema, ast: document).isEmpty else {
            return nil
        }
        guard GraphQLLiteralCheck.passes(document, on: schema) else {
            return .uncheckedValue
        }
        let given = rewritten.variables
        guard let used = try? withDefaults(given, of: document, named: operationName) else {
            return .gateCannotCheck
        }
        if hostAsksTheGate, givesNumberForBoolean(given, of: document, in: schema) {
            return .gateCannotCheck
        }
        let canRead = arguments(of: document).allSatisfy { argument in
            guard let read = try? valueFromASTUntyped(valueAST: argument.value, variables: used), encodes(read) else {
                return false
            }
            return !hostAsksTheGate
                || (try? valueFromASTUntyped(valueAST: argument.value, variables: given)) == read
        }
        return canRead ? nil : .gateCannotCheck
    }

    /// Gives the values of the variables of a call, with the default of each variable that the call does not give: the
    /// values that the engine uses.
    ///
    /// - Parameters:
    ///   - variables: The values of the variables.
    ///   - document: The document.
    ///   - operationName: The operation to run, or `nil` when the document has one operation.
    /// - Returns: The values with the defaults.
    /// - Throws: The error of a default that cannot be read.
    static func withDefaults(
        _ variables: [String: Map], of document: Document, named operationName: String?
    ) throws -> [String: Map] {
        try definitions(of: document, named: operationName).reduce(into: variables) { values, definition in
            let name = definition.variable.name.value
            if (values[name] ?? .undefined) == .undefined, let written = definition.defaultValue {
                values[name] = try valueFromASTUntyped(valueAST: written)
            }
        }
    }

    /// The definitions of the variables of the operations of a document with a name, or of each operation for `nil`.
    private static func definitions(of document: Document, named operationName: String?) -> [VariableDefinition] {
        document.definitions.compactMap { definition in definition as? OperationDefinition }
            .filter { operation in operationName == nil || operation.name?.value == operationName }
            .flatMap(\.variableDefinitions)
    }

    /// Tells if the variables give a number where the type has a `Boolean`: the engine reads it as a truth value, and
    /// the gate reads the number.
    private static func givesNumberForBoolean(
        _ variables: [String: Map], of document: Document, in schema: GraphQLSchema
    ) -> Bool {
        definitions(of: document, named: nil).contains { definition in
            variables[definition.variable.name.value].map { value in
                GraphQLVariableValues.contains(value, declaredAs: definition.type, in: schema) { leaf, type in
                    guard case .number = leaf else {
                        return false
                    }
                    return (type as? GraphQLScalarType)?.name == booleanScalar
                }
            } ?? false
        }
    }

    /// Each argument of each field of a document: of its operations and of its fragments.
    private static func arguments(of document: Document) -> [Argument] {
        document.definitions.flatMap { definition -> [Argument] in
            let selectionSet =
                (definition as? OperationDefinition)?.selectionSet
                ?? (definition as? FragmentDefinition)?.selectionSet
            return selectionSet.map(arguments(in:)) ?? []
        }
    }

    /// Each argument of each field of a selection set and of each set that it holds. A selection set is in the depth
    /// limit, so this calls itself only a few times.
    private static func arguments(in selectionSet: SelectionSet) -> [Argument] {
        selectionSet.selections.flatMap { selection -> [Argument] in
            if let field = selection as? Field {
                return field.arguments + (field.selectionSet.map(arguments(in:)) ?? [])
            }
            return (selection as? InlineFragment).map { fragment in arguments(in: fragment.selectionSet) } ?? []
        }
    }

    /// Tells if the value of an argument encodes as JSON, as the gate encodes it for a check.
    ///
    /// - Parameter value: The value.
    /// - Returns: True when it does, and for no value, which the gate leaves out.
    private static func encodes(_ value: Map) -> Bool {
        value == .undefined || (try? JSONEncoder().encode(value)) != nil
    }
}
