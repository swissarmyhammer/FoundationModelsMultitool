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
// The rule also refuses three forms that the engine reads as another value
// than the gate gives a check: a number for an `ID`, one value where a list
// goes, and a variable inside the literal of a custom scalar. The first two
// are valid GraphQL, and their refusal is INTERIM: it goes when this package
// takes a gate of Extras that gives a rule the value that the engine reads.
//
// Remove this file when GraphQL corrects its rule, and the gate of Extras
// reads each of these forms as the engine does.

import GraphQL

/// The check of the values and of the directive arguments of a document, with no early end.
enum GraphQLLiteralCheck {
    /// What a rule of this check finds. The raw value is the message of its error.
    private enum Finding: String, CaseIterable {
        case numberForID, singleValueForList, variableInScalarLiteral, uncheckedValue

        /// Why the document does not run.
        var limit: GraphQLDocumentRefusal.Limit {
            switch self {
            case .numberForID: .numberForID
            case .singleValueForList: .singleValueForList
            case .variableInScalarLiteral: .variableInScalarLiteral
            case .uncheckedValue: .uncheckedValue
            }
        }
    }

    /// The name of the scalar of an id.
    static let idScalar = "ID"

    /// Gives why the values of a document do not pass: each value must have the type of its place in the form that
    /// the gate reads, and each directive must get only arguments that it takes.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - schema: The schema.
    /// - Returns: The cause of the first value that does not pass, or `nil` when each one passes.
    static func refusal(of document: Document, on schema: GraphQLSchema) -> GraphQLDocumentRefusal.Limit? {
        validate(schema: schema, ast: document, rules: [values, directiveArguments]).first.map { error in
            Finding(rawValue: error.message)?.limit ?? .uncheckedValue
        }
    }

    /// The rule of the values: `ValuesOfCorrectTypeRule` of the engine, which goes on after each value.
    @Sendable
    private static func values(context: ValidationContext) -> Visitor {
        var variables: [String: VariableDefinition] = [:]
        return Visitor(enter: { node, _, _, _, _ in
            if isSingleValueForList(node, in: context) {
                report(.singleValueForList, to: context)
                return .skip
            }
            switch node {
            case is OperationDefinition:
                variables = [:]
            case let definition as VariableDefinition:
                variables[definition.variable.name.value] = definition
            case let list as ListValue:
                guard let place = context.parentInputType, !(nullable(place) is GraphQLList) else {
                    return .continue
                }
                checkScalarLiteral(list, in: context)
                return .skip
            case let object as ObjectValue:
                guard let type = getNamedType(type: context.inputType) as? GraphQLInputObjectType else {
                    checkScalarLiteral(object, in: context)
                    return .skip
                }
                checkFields(of: object, as: type, variables: variables, in: context)
            case is ObjectField:
                if context.inputType == nil,
                    getNamedType(type: context.parentInputType) is GraphQLInputObjectType
                {
                    report(.uncheckedValue, to: context)
                }
            case is NullValue:
                if context.inputType is GraphQLNonNull {
                    report(.uncheckedValue, to: context)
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
                report(.uncheckedValue, to: context)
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
            report(.uncheckedValue, to: context)
            return
        }
        let given = Set(object.fields.map(\.name.value))
        let isMissing = fields.contains { name, field in
            field.type is GraphQLNonNull && field.defaultValue == nil && !given.contains(name)
        }
        if isMissing {
            report(.uncheckedValue, to: context)
        }
        if type.isOneOf, object.fields.count != 1 || canBeNull(object.fields.first?.value, variables: variables) {
            report(.uncheckedValue, to: context)
        }
    }

    /// Tells if a node is one value at a place of a list: no list, no null and no variable.
    private static func isSingleValueForList(_ node: any Node, in context: ValidationContext) -> Bool {
        guard node is any Value, !(node is ListValue), !(node is NullValue), !(node is Variable),
            let place = context.inputType
        else {
            return false
        }
        return nullable(place) is GraphQLList
    }

    /// Checks a list or an object that stands at a place of a scalar. It can hold no variable: the engine reads such
    /// a literal with no variables.
    private static func checkScalarLiteral(_ value: any Value, in context: ValidationContext) {
        if context.inputType != nil, holdsVariable(value) {
            report(.variableInScalarLiteral, to: context)
        }
        checkLeaf(value, in: context)
    }

    /// Tells if a value is a variable or holds one. A value is in the value limit, so this calls itself only a few
    /// times.
    private static func holdsVariable(_ value: any Value) -> Bool {
        if let list = value as? ListValue {
            return list.values.contains(where: holdsVariable)
        }
        if let object = value as? ObjectValue {
            return object.fields.contains { field in holdsVariable(field.value) }
        }
        return value is Variable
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
        if value is IntValue, getNamedType(type: place)?.name == idScalar {
            report(.numberForID, to: context)
            return
        }
        guard let leaf = getNamedType(type: place) as? any GraphQLLeafType,
            let parsed = try? leaf.parseLiteral(valueAST: value), parsed != .undefined
        else {
            report(.uncheckedValue, to: context)
            return
        }
    }

    /// Reports one finding.
    ///
    /// - Parameters:
    ///   - finding: What the rule found.
    ///   - context: The context of the validation.
    private static func report(_ finding: Finding, to context: ValidationContext) {
        context.report(error: GraphQLError(message: finding.rawValue))
    }
}
