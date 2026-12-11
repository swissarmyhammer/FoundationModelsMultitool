// `GraphQLGateVerdictCheck` — a call that the gate cannot judge does not run
// (card ^b3ak3h2).
//
// `GraphQLGate.check` of the pinned Extras gives no denial, and so lets the
// call run:
// - when the schema of the endpoint does not build;
// - when the reader of the root fields throws, for example for an integer that
//   no `Int` holds.
// It also gives a check the arguments `{}` when they do not encode as JSON,
// for example for a list with a variable that has no value, so a rule that
// reads an argument does not match.
//
// So this package does not rely on that answer: each door runs this check
// before the engine runs, and the gate pre-pass of the composed schema runs it
// before it asks the gate.
//
// A document that no engine runs (it does not parse, it has a tie of names, or
// it does not have the operation) passes here, so that the engine gives its own
// error.
//
// Remove this file when the Extras gate fails closed in each of these cases.

import Foundation
import FoundationModelsExtras
import GraphQL

/// The check that the gate can judge a call.
enum GraphQLGateVerdictCheck {
    /// Gives why a call must not run: a value that the validation of the engine does not report, or arguments that the
    /// gate cannot read.
    ///
    /// - Parameters:
    ///   - query: The document, which is in the limits (``GraphQLDocumentLimits``).
    ///   - variables: The values of the variables, which are in the limits.
    ///   - operationName: The operation to run, or `nil`.
    ///   - rules: The name rules of the door.
    ///   - schema: Gives the schema of the door.
    /// - Returns: The cause, or `nil` when the gate can judge the call, or no engine runs it.
    static func refusal(
        query: String, variables: [String: Map], operationName: String?, rules: GraphQLNameRules,
        schema: () throws -> GraphQLSchema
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
        guard rewritten.ties.isEmpty else {
            return nil
        }
        // A document with an error of the validation does not run, and the engine gives that error.
        if validate(schema: schema, ast: document).isEmpty, !GraphQLLiteralCheck.passes(document, on: schema) {
            return .uncheckedValue
        }
        do {
            let fields = try GraphQLRootFields.select(
                query: query, variables: withDefaults(variables, of: document, named: operationName),
                operationName: operationName, schema: schema, rules: rules)
            let canRead = fields.allSatisfy { field in
                encodes(field.arguments) && field.nestedFields.allSatisfy { nested in encodes(nested.arguments) }
            }
            return canRead ? nil : .gateCannotCheck
        } catch is GraphQLRootFields.CannotRun {
            return nil
        } catch {
            return .gateCannotCheck
        }
    }

    /// Gives the values of the variables of a call, with the default of each variable that the call does not give: the
    /// values that the engine uses. So a list with such a variable can be read here.
    ///
    /// - Parameters:
    ///   - variables: The values of the variables.
    ///   - document: The document.
    ///   - operationName: The operation to run, or `nil` when the document has one operation.
    /// - Returns: The values with the defaults.
    /// - Throws: The error of a default that cannot be read.
    private static func withDefaults(
        _ variables: [String: Map], of document: Document, named operationName: String?
    ) throws -> [String: Map] {
        let operations = document.definitions.compactMap { definition in definition as? OperationDefinition }
        let selected = operations.filter { operation in
            operationName == nil || operation.name?.value == operationName
        }
        return try selected.flatMap(\.variableDefinitions).reduce(into: variables) { values, definition in
            let name = definition.variable.name.value
            if values[name] == nil, let written = definition.defaultValue {
                values[name] = try valueFromASTUntyped(valueAST: written)
            }
        }
    }

    /// Tells if the arguments of a field encode as JSON, as the gate encodes them for a check.
    ///
    /// - Parameter arguments: The arguments.
    /// - Returns: True when they do.
    private static func encodes(_ arguments: [String: Map]) -> Bool {
        // The gate leaves out an argument with no value.
        let given = arguments.filter { _, value in value != .undefined }
        return (try? JSONEncoder().encode(given)) != nil
    }
}
