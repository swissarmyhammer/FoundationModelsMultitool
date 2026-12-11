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
                    isEmptyEnum(value, declaredAs: definition.type, in: schema)
                } ?? false
            }
    }

    /// Tells if a value gives "" for an enum, for a type as a document writes it.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - node: The type node of the definition of the variable.
    ///   - schema: The schema.
    /// - Returns: True when it does.
    private static func isEmptyEnum(_ value: Map, declaredAs node: any Node, in schema: GraphQLSchema) -> Bool {
        if let nonNull = node as? NonNullType {
            return isEmptyEnum(value, declaredAs: nonNull.type, in: schema)
        }
        if let list = node as? ListType {
            return items(of: value).contains { item in isEmptyEnum(item, declaredAs: list.type, in: schema) }
        }
        guard let named = node as? NamedType, let type = schema.getType(name: named.name.value) else {
            return false
        }
        return isEmptyEnum(value, at: type)
    }

    /// Tells if a value gives "" for an enum, for a type of the schema. The value is in the value limit, so this
    /// calls itself only a few times.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - type: The type.
    /// - Returns: True when it does.
    private static func isEmptyEnum(_ value: Map, at type: any GraphQLType) -> Bool {
        if let nonNull = type as? GraphQLNonNull {
            return isEmptyEnum(value, at: nonNull.ofType)
        }
        if let list = type as? GraphQLList {
            return items(of: value).contains { item in isEmptyEnum(item, at: list.ofType) }
        }
        if type is GraphQLEnumType {
            return value == .string("")
        }
        guard let object = type as? GraphQLInputObjectType, let given = value.dictionary,
            let fields = try? object.fields()
        else {
            return false
        }
        return fields.contains { name, field in
            given[name].map { item in isEmptyEnum(item, at: field.type) } ?? false
        }
    }

    /// The items of the value of a list: GraphQL reads a value that is no list as a list of one.
    ///
    /// - Parameter value: The value.
    /// - Returns: The items.
    private static func items(of value: Map) -> [Map] {
        value.array ?? [value]
    }
}
