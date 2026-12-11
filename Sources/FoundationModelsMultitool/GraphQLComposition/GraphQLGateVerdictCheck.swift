// `GraphQLGateVerdictCheck` — a call that the gate cannot judge does not run
// (card ^b3ak3h2).
//
// The pinned Extras gate reads the arguments that the resolver gets, with each
// default of a variable and of the schema applied, and it denies a call that it
// cannot read (`GATE_CANNOT_CHECK`). So this check no longer refuses a call
// whose argument reads the default of a variable that the call does not send:
// the gate gives a check that default. It still refuses what Extras does not
// cover by a test of its own:
// - a call whose variables the gate reads with another form than the engine
//   (a number for a `Boolean` or an `ID`, one value for a list), at a door of
//   a package endpoint, where a host asks the gate with the variables of the
//   caller;
// - a call whose arguments do not encode as JSON.
// Each door runs this check before the engine runs, and the gate pre-pass of
// the composed schema runs it before it asks the gate.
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
    ) -> DocumentLimitRefusal.Limit? {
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
        } catch is FoundationModelsExtras.GraphQLDocumentRefusal {
            // The rewrite of Extras refuses a document past its ceilings, or with a name that selects no one
            // definition: the run and the gate give that refusal, so the engine does not run the document.
            return nil
        } catch {
            return .gateCannotCheck
        }
        guard rewritten.ties.isEmpty else {
            return nil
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
        }
        return nil
    }

    /// Gives the operation of a document that runs: the one with the name, or the only one.
    ///
    /// - Parameters:
    ///   - document: The document, whose operations have distinct names (``GraphQLDefinitionNameCheck``).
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

    /// Gives why the variables of a call have a form that the engine reads as another value than the gate: a number
    /// for a `Boolean` or for an `ID`, or one value for a list.
    private static func changedForm(
        of variables: [String: Map], in operation: OperationDefinition, on schema: GraphQLSchema
    ) -> DocumentLimitRefusal.Limit? {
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
