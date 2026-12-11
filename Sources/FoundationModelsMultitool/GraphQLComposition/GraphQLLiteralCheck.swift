// `GraphQLLiteralCheck` — the check of the values and of the directive
// arguments that the validation of GraphQL 4.4.0 does not report (card
// ^b3ak3h2).
//
// `ValuesOfCorrectTypeRule` gives `.break`, not `.skip`, at a list that stands
// where no list goes and at an object that stands where no input object goes.
// The rule then checks NOTHING after that place. Such a place can be valid: an
// object for a custom scalar, and an object for an argument that a directive
// does not have, which no rule of the engine reports on a fragment. So a
// document with one of these can carry each wrong value after it, and it
// still runs.
//
// This file has the same rule with `.skip`, and a rule that refuses an
// argument that a directive does not take.
//
// Remove this file when GraphQL corrects its rule.

import GraphQL

/// The check of the values and of the directive arguments of a document, with no early end.
enum GraphQLLiteralCheck {
    /// Tells if each value of a document has the type of its place, and each directive gets only arguments that it
    /// takes.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - schema: The schema.
    /// - Returns: True when it does.
    static func passes(_ document: Document, on schema: GraphQLSchema) -> Bool {
        validate(schema: schema, ast: document, rules: [values, directiveArguments]).isEmpty
    }

    /// The rule of the values: `ValuesOfCorrectTypeRule` of the engine, which goes on after each value.
    @Sendable
    private static func values(context: ValidationContext) -> Visitor {
        var variables: [String: VariableDefinition] = [:]
        return Visitor(enter: { node, _, _, _, _ in
            switch node {
            case is OperationDefinition:
                variables = [:]
            case let definition as VariableDefinition:
                variables[definition.variable.name.value] = definition
            case let list as ListValue:
                guard let place = context.parentInputType, !(nullable(place) is GraphQLList) else {
                    return .continue
                }
                checkLeaf(list, in: context)
                return .skip
            case let object as ObjectValue:
                guard let type = getNamedType(type: context.inputType) as? GraphQLInputObjectType else {
                    checkLeaf(object, in: context)
                    return .skip
                }
                checkFields(of: object, as: type, variables: variables, in: context)
            case is ObjectField:
                if context.inputType == nil,
                    getNamedType(type: context.parentInputType) is GraphQLInputObjectType
                {
                    report("An input object has a field that its type does not have.", to: context)
                }
            case is NullValue:
                if context.inputType is GraphQLNonNull {
                    report("A value is null where its type is not null.", to: context)
                }
            case let value as EnumValue:
                checkLeaf(value, in: context)
            case let value as IntValue:
                checkLeaf(value, in: context)
            case let value as FloatValue:
                checkLeaf(value, in: context)
            case let value as StringValue:
                checkLeaf(value, in: context)
            case let value as BooleanValue:
                checkLeaf(value, in: context)
            default:
                break
            }
            return .continue
        })
    }

    /// The rule of the directive arguments: each argument of a directive of the schema is one that it takes.
    @Sendable
    private static func directiveArguments(context: ValidationContext) -> Visitor {
        let taken = Dictionary(
            context.schema.directives.map { directive in (directive.name, Set(directive.args.map(\.name))) }
        ) { first, _ in first }
        return Visitor(enter: { node, _, _, _, _ in
            if let directive = node as? Directive, let names = taken[directive.name.value],
                !directive.arguments.allSatisfy({ argument in names.contains(argument.name.value) })
            {
                report("A directive has an argument that it does not take.", to: context)
            }
            return .continue
        })
    }

    /// Gives a type with no non-null around it.
    ///
    /// - Parameter type: The type.
    /// - Returns: The type that the non-null wraps, or the type.
    private static func nullable(_ type: any GraphQLInputType) -> any GraphQLType {
        (type as? GraphQLNonNull)?.ofType ?? type
    }

    /// Checks that an input object gives each required field, and for a OneOf type exactly one field that cannot be
    /// null.
    ///
    /// - Parameters:
    ///   - object: The object.
    ///   - type: The type of its place.
    ///   - variables: The definitions of the variables of the operation, by name.
    ///   - context: The context of the validation.
    private static func checkFields(
        of object: ObjectValue, as type: GraphQLInputObjectType, variables: [String: VariableDefinition],
        in context: ValidationContext
    ) {
        guard let fields = try? type.fields() else {
            report("The fields of an input type cannot be read.", to: context)
            return
        }
        let given = Set(object.fields.map(\.name.value))
        let isMissing = fields.contains { name, field in
            field.type is GraphQLNonNull && field.defaultValue == nil && !given.contains(name)
        }
        if isMissing {
            report("An input object does not give a required field.", to: context)
        }
        if type.isOneOf, object.fields.count != 1 || canBeNull(object.fields.first?.value, variables: variables) {
            report("A OneOf input object does not give exactly one value.", to: context)
        }
    }

    /// Tells if a value can be null: a null, or a variable whose type is not non-null.
    private static func canBeNull(_ value: (any Value)?, variables: [String: VariableDefinition]) -> Bool {
        if let variable = value as? Variable {
            return variables[variable.name.value].map { definition in !(definition.type is NonNullType) } ?? false
        }
        return value is NullValue
    }

    /// Checks a value at a place that takes a scalar or an enum, or that takes no such value. A value at a place with
    /// no type is not checked: another rule reports the argument or the field that has no type.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - context: The context of the validation.
    private static func checkLeaf(_ value: any Value, in context: ValidationContext) {
        guard let place = context.inputType else {
            return
        }
        guard let leaf = getNamedType(type: place) as? any GraphQLLeafType,
            let parsed = try? leaf.parseLiteral(valueAST: value), parsed != .undefined
        else {
            report("A value does not have the type of its place.", to: context)
            return
        }
    }

    /// Reports one error.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - context: The context of the validation.
    private static func report(_ message: String, to context: ValidationContext) {
        context.report(error: GraphQLError(message: message))
    }
}
