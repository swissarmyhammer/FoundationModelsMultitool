// The check of a secret value from a model at each GraphQL door of this
// package (the user's D100 (d): "No secret value goes through the endpoint or
// the tool: the user types a secret in the Settings scene, and the agent asks
// the user with an elicitation").
//
// The resolvers of `addMCPServer` and `updateMCPServer` refuse a secret value
// of a call with no viewer. But a document runs other steps before a
// resolver: the gate gives the arguments to each field check of the host, the
// engine refuses a variable of a wrong type with an error that shows the whole
// value, and the parser refuses a bad document with an error that shows the
// text. So each door runs this check first, on the raw document and the raw
// variables, before the gate, the checks of the host and the engine. The
// check reads the input-object fields of the parsed document, also in a
// default of a variable and in a fragment, and the fields of the variables. A
// document that does not parse cannot be read, so the check fails closed: such
// a document of a model is refused when its text names a field of a secret
// value.

import Foundation
import FoundationModelsExtras
import GraphQL

/// The check of a secret value from a model, on the raw document and variables of a GraphQL call.
enum ModelSecretValueCheck {
    /// The input fields of this package that take a secret value. Only a person gives them.
    static let fieldNames = MCPServersGraph.secretValueFields

    /// Gives the refusal of a call of a model that gives a secret value, or `nil` when the call can go on.
    ///
    /// - Parameters:
    ///   - query: The document, as the caller sent it.
    ///   - variables: The values of the variables, as the caller sent them.
    ///   - viewer: The client of the call, or `nil` for a model.
    /// - Returns: `SECRET_VALUE_REFUSED` for a call with no viewer that gives a field of a secret value; else `nil`.
    static func refusal(query: String, variables: [String: Map], viewer: GraphQLViewer?) -> MCPServersRefusal? {
        guard viewer == nil, givesSecretValue(query: query, variables: variables) else {
            return nil
        }
        return .secretValueRefused
    }

    /// Tells if a call gives a field of a secret value with a value that is not null: in its variables, or in an
    /// input object of its document. A document that does not parse gives one when its text names such a field.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    /// - Returns: True when the call gives such a field.
    private static func givesSecretValue(query: String, variables: [String: Map]) -> Bool {
        if variables.values.contains(where: variableHoldsSecretValue) {
            return true
        }
        guard let document = try? parse(source: query) else {
            return names(query)
        }
        return document.definitions.contains(where: definitionGivesSecretValue)
    }

    /// Tells if a definition of a document gives a field of a secret value: in a default of a variable or in an
    /// argument of a selection.
    ///
    /// - Parameter definition: The definition.
    /// - Returns: True when it gives such a field.
    private static func definitionGivesSecretValue(_ definition: any GraphQL.Definition) -> Bool {
        if let operation = definition as? OperationDefinition {
            return operation.variableDefinitions.contains { variable in
                variable.defaultValue.map(valueHoldsSecretValue) ?? false
            } || selectionsGiveSecretValue(operation.selectionSet)
        }
        if let fragment = definition as? FragmentDefinition {
            return selectionsGiveSecretValue(fragment.selectionSet)
        }
        return false
    }

    /// Tells if a selection set gives a field of a secret value in an argument, at any depth.
    ///
    /// - Parameter selectionSet: The selection set.
    /// - Returns: True when it gives such a field.
    private static func selectionsGiveSecretValue(_ selectionSet: SelectionSet) -> Bool {
        selectionSet.selections.contains { selection in
            if let field = selection as? GraphQL.Field {
                return field.arguments.contains { argument in valueHoldsSecretValue(argument.value) }
                    || (field.selectionSet.map(selectionsGiveSecretValue) ?? false)
            }
            if let fragment = selection as? InlineFragment {
                return selectionsGiveSecretValue(fragment.selectionSet)
            }
            return false
        }
    }

    /// Tells if a value of a document holds a field of a secret value with a value that is not null, at any depth.
    ///
    /// - Parameter value: The value.
    /// - Returns: True when it holds such a field.
    private static func valueHoldsSecretValue(_ value: any GraphQL.Value) -> Bool {
        if let object = value as? ObjectValue {
            return object.fields.contains { field in
                (fieldNames.contains(field.name.value) && !(field.value is NullValue))
                    || valueHoldsSecretValue(field.value)
            }
        }
        if let list = value as? ListValue {
            return list.values.contains(where: valueHoldsSecretValue)
        }
        return false
    }

    /// Tells if a document names a field of a secret value as a GraphQL name: a match with no name character before
    /// or after it. The check reads a document that does not parse in this way.
    ///
    /// - Parameter query: The document.
    /// - Returns: True when the document names such a field.
    private static func names(_ query: String) -> Bool {
        fieldNames.contains { name in
            query.ranges(of: name).contains { range in
                !isNameCharacter(before: range.lowerBound, in: query)
                    && !isNameCharacter(at: range.upperBound, in: query)
            }
        }
    }

    /// Tells if the character before an index is a character of a GraphQL name.
    ///
    /// - Parameters:
    ///   - index: The index.
    ///   - text: The text.
    /// - Returns: False at the start of the text.
    private static func isNameCharacter(before index: String.Index, in text: String) -> Bool {
        index > text.startIndex && isNameCharacter(at: text.index(before: index), in: text)
    }

    /// Tells if the character at an index is a character of a GraphQL name: a letter, a digit or `_`.
    ///
    /// - Parameters:
    ///   - index: The index.
    ///   - text: The text.
    /// - Returns: False at the end of the text.
    private static func isNameCharacter(at index: String.Index, in text: String) -> Bool {
        guard index < text.endIndex else {
            return false
        }
        let character = text[index]
        return character == "_" || (character.isASCII && (character.isLetter || character.isNumber))
    }

    /// Tells if a variable value holds a field of a secret value with a value that is not null, at any depth.
    ///
    /// - Parameter value: The variable value.
    /// - Returns: True when it holds such a field.
    private static func variableHoldsSecretValue(_ value: Map) -> Bool {
        switch value {
        case .array(let items):
            items.contains(where: variableHoldsSecretValue)
        case .dictionary(let fields):
            fields.contains { name, field in
                (fieldNames.contains(name) && !field.isNull && !field.isUndefined) || variableHoldsSecretValue(field)
            }
        case .undefined, .null, .bool, .number, .string:
            false
        }
    }
}
