// The walk of the argument values of a composed document, each with the input
// type that its position expects. `EnumValueMatch` and `VariableIDType` read
// it (forgiving tools). `PageSizeArgument` reads its fields.

import GraphQL

/// Visits each argument value of the operations and fragments of a document, with the input type of its position:
/// the argument of a field, an item of a list, a field of an input object.
enum ArgumentValueWalk {
    /// Visits the argument values of a document.
    ///
    /// - Parameters:
    ///   - document: The document, parsed with its locations.
    ///   - schema: The schema that the document runs on.
    ///   - visit: Called with each value and the type of its position, outer values before inner ones.
    static func walk(
        _ document: Document, schema: GraphQLSchema, visit: (any Value, any GraphQLInputType) -> Void
    ) {
        walk(document, schema: schema, visitField: { _, _ in }, visit: visit)
    }

    /// Visits each field of a document that the schema defines, with its definition.
    ///
    /// - Parameters:
    ///   - document: The document, parsed with its locations.
    ///   - schema: The schema that the document runs on.
    ///   - visitField: Called with each field and its definition, outer fields before inner ones.
    static func walkFields(
        _ document: Document, schema: GraphQLSchema, visitField: (Field, GraphQLField) -> Void
    ) {
        walk(document, schema: schema, visitField: visitField, visit: { _, _ in })
    }

    /// Visits the fields and the argument values of a document.
    private static func walk(
        _ document: Document, schema: GraphQLSchema, visitField: (Field, GraphQLField) -> Void,
        visit: (any Value, any GraphQLInputType) -> Void
    ) {
        for definition in document.definitions {
            if let operation = definition as? OperationDefinition {
                let root: GraphQLNamedType? =
                    switch operation.operation {
                    case .query: schema.queryType
                    case .mutation: schema.mutationType
                    case .subscription: schema.subscriptionType
                    }
                if let root {
                    walk(operation.selectionSet, of: root, schema: schema, visitField: visitField, visit: visit)
                }
            } else if let fragment = definition as? FragmentDefinition,
                let type = schema.getType(name: fragment.typeCondition.name.value)
            {
                walk(fragment.selectionSet, of: type, schema: schema, visitField: visitField, visit: visit)
            }
        }
    }

    /// Visits the argument values of one selection set of a type, and of each selection set under it.
    private static func walk(
        _ selectionSet: SelectionSet, of type: GraphQLNamedType, schema: GraphQLSchema,
        visitField: (Field, GraphQLField) -> Void, visit: (any Value, any GraphQLInputType) -> Void
    ) {
        for selection in selectionSet.selections {
            if let inline = selection as? InlineFragment {
                let condition = inline.typeCondition.flatMap { named in schema.getType(name: named.name.value) }
                walk(inline.selectionSet, of: condition ?? type, schema: schema, visitField: visitField, visit: visit)
                continue
            }
            guard let field = selection as? Field, let definition = MissingSelections.fields(of: type)?[field.name.value]
            else {
                continue
            }
            visitField(field, definition)
            for argument in field.arguments {
                if let argumentType = definition.args[argument.name.value]?.type {
                    walk(argument.value, as: argumentType, visit: visit)
                }
            }
            if let child = field.selectionSet, let childType = getNamedType(type: definition.type) {
                walk(child, of: childType, schema: schema, visitField: visitField, visit: visit)
            }
        }
    }

    /// Visits one value of a position, and the values inside a list or an input object.
    private static func walk(
        _ value: any Value, as type: any GraphQLInputType, visit: (any Value, any GraphQLInputType) -> Void
    ) {
        visit(value, type)
        let nullable = (type as? GraphQLNonNull)?.ofType as? any GraphQLInputType ?? type
        if let list = nullable as? GraphQLList, let itemType = list.ofType as? any GraphQLInputType {
            if let values = value as? ListValue {
                for item in values.values {
                    walk(item, as: itemType, visit: visit)
                }
            }
            return
        }
        if let input = nullable as? GraphQLInputObjectType, let object = value as? ObjectValue,
            let fields = try? input.fields()
        {
            for field in object.fields {
                if let fieldType = fields[field.name.value]?.type {
                    walk(field.value, as: fieldType, visit: visit)
                }
            }
        }
    }
}
