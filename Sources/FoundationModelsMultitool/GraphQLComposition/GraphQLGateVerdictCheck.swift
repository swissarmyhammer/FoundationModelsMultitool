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
// The check reads the operation that runs, as the engine picks it, and each
// fragment that it spreads one time, so a document whose fragments spread each
// other many times costs no more.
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
        guard rewritten.ties.isEmpty else {
            return nil
        }
        // The engine takes the LAST of two operations or two fragments with one name, and the gate the first.
        guard hasUniqueNames(document) else {
            return .duplicateName
        }
        // A document with an error of the validation does not run, and neither does a call that names no operation
        // of the document: the engine gives its own error.
        guard validate(schema: schema, ast: document).isEmpty,
            let operation = operation(of: document, named: operationName)
        else {
            return nil
        }
        if let limit = GraphQLLiteralCheck.refusal(of: document, on: schema) {
            return limit
        }
        let given = rewritten.variables
        guard let used = try? withDefaults(given, of: operation) else {
            return .gateCannotCheck
        }
        if hostAsksTheGate, let limit = changedForm(of: given, in: operation, on: schema) {
            return limit
        }
        for argument in arguments(of: operation, in: document) {
            guard let read = try? valueFromASTUntyped(valueAST: argument.value, variables: used), encodes(read) else {
                return .gateCannotCheck
            }
            if hostAsksTheGate, (try? valueFromASTUntyped(valueAST: argument.value, variables: given)) != read {
                return .defaultNotSent
            }
        }
        return nil
    }

    /// Gives the operation of a document that runs: the one with the name, or the only one.
    ///
    /// - Parameters:
    ///   - document: The document, whose operations have distinct names.
    ///   - operationName: The name, or `nil`.
    /// - Returns: The operation, or `nil` when the engine runs none.
    static func operation(of document: Document, named operationName: String?) -> OperationDefinition? {
        let operations = document.definitions.compactMap { definition in definition as? OperationDefinition }
        guard let operationName else {
            return operations.count == 1 ? operations.first : nil
        }
        return operations.last { operation in operation.name?.value == operationName }
    }

    /// Gives the values of the variables of a call, with the default of each variable that the call does not give: the
    /// values that the engine uses.
    ///
    /// - Parameters:
    ///   - variables: The values of the variables.
    ///   - operation: The operation that runs.
    /// - Returns: The values with the defaults.
    /// - Throws: The error of a default that cannot be read.
    static func withDefaults(
        _ variables: [String: Map], of operation: OperationDefinition
    ) throws -> [String: Map] {
        try operation.variableDefinitions.reduce(into: variables) { values, definition in
            let name = definition.variable.name.value
            if (values[name] ?? .undefined) == .undefined, let written = definition.defaultValue {
                values[name] = try valueFromASTUntyped(valueAST: written)
            }
        }
    }

    /// Tells if each operation and each fragment of a document has its own name.
    private static func hasUniqueNames(_ document: Document) -> Bool {
        let operations = document.definitions.compactMap { definition in
            (definition as? OperationDefinition)?.name?.value
        }
        let fragments = document.definitions.compactMap { definition in
            (definition as? FragmentDefinition)?.name.value
        }
        return Set(operations).count == operations.count && Set(fragments).count == fragments.count
    }

    /// Gives why the variables of a call have a form that the engine reads as another value than the gate: a number
    /// for a `Boolean` or for an `ID`, or one value for a list.
    private static func changedForm(
        of variables: [String: Map], in operation: OperationDefinition, on schema: GraphQLSchema
    ) -> GraphQLDocumentRefusal.Limit? {
        let gives = { (matches: (Map, (any GraphQLType)?) -> Bool) in
            operation.variableDefinitions.contains { definition in
                variables[definition.variable.name.value].map { value in
                    GraphQLVariableValues.contains(value, declaredAs: definition.type, in: schema, where: matches)
                } ?? false
            }
        }
        let givesNumber = { (scalar: String) in
            gives { value, type in
                guard case .number = value else {
                    return false
                }
                return (type as? GraphQLScalarType)?.name == scalar
            }
        }
        if gives({ _, type in type == nil }) {
            return .singleValueForList
        }
        if givesNumber(GraphQLLiteralCheck.idScalar) {
            return .numberForID
        }
        return givesNumber(booleanScalar) ? .numberForBoolean : nil
    }

    /// Each argument of each field that an operation selects, also through its fragments. Each fragment is read one
    /// time, with no call of this function by itself.
    private static func arguments(of operation: OperationDefinition, in document: Document) -> [Argument] {
        let fragments = Dictionary(
            document.definitions.compactMap { $0 as? FragmentDefinition }.map { ($0.name.value, $0.selectionSet) }
        ) { _, last in last }
        var unread = [operation.selectionSet]
        var spread: Set<String> = []
        var arguments: [Argument] = []
        while let selectionSet = unread.popLast() {
            for selection in selectionSet.selections {
                if let field = selection as? Field {
                    arguments += field.arguments
                    field.selectionSet.map { set in unread.append(set) }
                } else if let inline = selection as? InlineFragment {
                    unread.append(inline.selectionSet)
                } else if let named = selection as? FragmentSpread, spread.insert(named.name.value).inserted,
                    let fragment = fragments[named.name.value]
                {
                    unread.append(fragment)
                }
            }
        }
        return arguments
    }

    /// Tells if the value of an argument encodes as JSON, as the gate encodes it for a check.
    ///
    /// - Parameter value: The value.
    /// - Returns: True when it does, and for no value, which the gate leaves out.
    private static func encodes(_ value: Map) -> Bool {
        value == .undefined || (try? JSONEncoder().encode(value)) != nil
    }
}
