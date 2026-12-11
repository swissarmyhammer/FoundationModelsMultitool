// `GraphQLVariableValues` — the one walk of the value of a variable beside its
// type, for the checks that run before the engine reads the variables
// (`GraphQLEmptyEnumCheck`, `GraphQLGateVerdictCheck`).

import GraphQL

/// The walk of the value of a variable beside its type.
enum GraphQLVariableValues {
    /// Tells if a value of a variable holds, at any depth, a value that matches at a place of a named type.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - node: The type node of the definition of the variable.
    ///   - schema: The schema.
    ///   - matches: Tells if a value at a place of a type is one that the caller looks for. The type is `nil` for
    ///     one value at a place of a list.
    /// - Returns: True when it does.
    static func contains(
        _ value: Map, declaredAs node: any Node, in schema: GraphQLSchema,
        where matches: (Map, (any GraphQLType)?) -> Bool
    ) -> Bool {
        if let nonNull = node as? NonNullType {
            return contains(value, declaredAs: nonNull.type, in: schema, where: matches)
        }
        if let list = node as? ListType {
            return isSingle(value) && matches(value, nil)
                || items(of: value).contains { item in
                    contains(item, declaredAs: list.type, in: schema, where: matches)
                }
        }
        guard let named = node as? NamedType, let type = schema.getType(name: named.name.value) else {
            return false
        }
        return contains(value, at: type, where: matches)
    }

    /// Tells if a value holds a value that matches, for a type of the schema. The value is in the value limit, so this
    /// calls itself only a few times.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - type: The type.
    ///   - matches: Tells if a value at a place of a type is one that the caller looks for.
    /// - Returns: True when it does.
    private static func contains(
        _ value: Map, at type: any GraphQLType, where matches: (Map, (any GraphQLType)?) -> Bool
    ) -> Bool {
        if let nonNull = type as? GraphQLNonNull {
            return contains(value, at: nonNull.ofType, where: matches)
        }
        if let list = type as? GraphQLList {
            return isSingle(value) && matches(value, nil)
                || items(of: value).contains { item in contains(item, at: list.ofType, where: matches) }
        }
        guard let object = type as? GraphQLInputObjectType else {
            return matches(value, type)
        }
        guard let given = value.dictionary, let fields = try? object.fields() else {
            return false
        }
        return fields.contains { name, field in
            given[name].map { item in contains(item, at: field.type, where: matches) } ?? false
        }
    }

    /// Tells if a value is one value: no list, no null and a value that is there.
    private static func isSingle(_ value: Map) -> Bool {
        value.array == nil && value != .null && value != .undefined
    }

    /// The items of the value of a list: GraphQL reads a value that is no list as a list of one.
    ///
    /// - Parameter value: The value.
    /// - Returns: The items.
    private static func items(of value: Map) -> [Map] {
        value.array ?? [value]
    }
}
