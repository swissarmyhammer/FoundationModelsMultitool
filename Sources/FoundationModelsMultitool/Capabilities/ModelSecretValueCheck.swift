// The check of a secret value from a model at each GraphQL door of this
// package (the user's D100 (d): "No secret value goes through the endpoint or
// the tool: the user types a secret in the Settings scene, and the agent asks
// the user with an elicitation").
//
// Only a viewer of a device of the user gives a secret value. A call with no
// viewer (a model) and a call of a viewer with the trust `.external` (a client
// that is not a device of the user) may not give one.
//
// The resolvers of `addMCPServer` and `updateMCPServer` refuse a secret value
// of such a call. But a document runs other steps before a
// resolver: the gate gives the arguments to each field check of the host, the
// gate refuses a value of a wrong type with an error that shows the value, the
// engine refuses a variable of a wrong type with an error that shows the whole
// value, and the parser refuses a bad document with an error that shows the
// text. So each door runs this check first, on the raw document and the raw
// variables, before the gate, the checks of the host and the engine.
//
// The check reads each input object of the parsed document: in an argument of
// a field, in an argument of a directive, in a default of a variable and in a
// fragment. It also reads the variables at each depth. A field of a secret
// value gives a value when it is not null, not an empty list, and not a
// variable that the call sets to null or to an empty list; a variable that the
// call leaves out gives its default, or no value when it has none. A
// document that does not parse cannot be read, so the check fails closed: such
// a document of a call that may not give a secret value is refused when its text names a field of a secret
// value.
//
// The doors of each package endpoint and of each composed group run the
// check, so an input object of another endpoint with a field of the same name
// is refused too. No other endpoint of this package has such a field.

import Foundation
import FoundationModelsExtras
import GraphQL

/// The check of a secret value from a model, on the raw document and variables of a GraphQL call.
enum ModelSecretValueCheck {
    /// The input fields of this package that take a secret value. Only a person gives them.
    static let fieldNames = MCPServersGraph.secretValueFields

    /// Gives the refusal of a call that gives a secret value and may not give one, or `nil` when the call can go on.
    ///
    /// - Parameters:
    ///   - query: The document, as the caller sent it.
    ///   - variables: The values of the variables, as the caller sent them.
    ///   - viewer: The client of the call, or `nil` for a model.
    /// - Returns: `SECRET_VALUE_REFUSED` for a call that gives a field of a secret value, when its viewer may not
    ///   give one (``mayGiveSecretValue(_:)``); else `nil`.
    static func refusal(query: String, variables: [String: Map], viewer: GraphQLViewer?) -> MCPServersRefusal? {
        guard !mayGiveSecretValue(viewer), givesSecretValue(query: query, variables: variables) else {
            return nil
        }
        return .secretValueRefused
    }

    /// Tells if the client of a call may give a secret value. Only a viewer of a device of the user
    /// (`GraphQLViewer.Trust.userDevice`) may give one. A call with no viewer (a model) and a viewer with the trust
    /// `.external` (a client that is not a device of the user) may not. A trust that this check does not know may
    /// not (fail closed).
    ///
    /// - Parameter viewer: The client of the call, or `nil` for a model.
    /// - Returns: True only for a viewer of a device of the user.
    static func mayGiveSecretValue(_ viewer: GraphQLViewer?) -> Bool {
        viewer?.trust == .userDevice
    }

    /// Tells if a call gives a field of a secret value with a value: in its variables, or in an input object of its
    /// document. A document that does not parse gives one when its text names such a field.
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
        return DocumentScan(document: document, variables: variables).givesSecretValue(document)
    }

    /// Tells if a variable value holds a field of a secret value with a value, at any depth.
    ///
    /// - Parameter value: The variable value.
    /// - Returns: True when it holds such a field.
    private static func variableHoldsSecretValue(_ value: Map) -> Bool {
        switch value {
        case .array(let items):
            items.contains(where: variableHoldsSecretValue)
        case .dictionary(let fields):
            fields.contains { name, field in
                (fieldNames.contains(name) && isGiven(field)) || variableHoldsSecretValue(field)
            }
        case .undefined, .null, .bool, .number, .string:
            false
        }
    }

    /// Tells if a variable value gives a value: it is not null, not left out and not an empty list.
    ///
    /// - Parameter value: The variable value.
    /// - Returns: True when it gives a value.
    fileprivate static func isGiven(_ value: Map) -> Bool {
        switch value {
        case .undefined, .null:
            false
        case .array(let items):
            !items.isEmpty
        case .bool, .number, .string, .dictionary:
            true
        }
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
}

/// The scan of a parsed document for a field of a secret value with a value, with the variables of the call.
private struct DocumentScan {
    /// The values of the variables of the call.
    let variables: [String: Map]

    /// The defaults of each variable of the document, by the name of the variable: one for each operation that
    /// defines the variable with a default. The engine uses the default of the operation that runs for a variable
    /// that the call leaves out, so the scan reads each one.
    let defaults: [String: [any GraphQL.Value]]

    /// Makes the scan of a document.
    ///
    /// - Parameters:
    ///   - document: The document, whose defaults of the variables the scan reads.
    ///   - variables: The values of the variables of the call.
    init(document: Document, variables: [String: Map]) {
        self.variables = variables
        let definitions = document.definitions.compactMap { definition in definition as? OperationDefinition }
            .flatMap(\.variableDefinitions)
        defaults = Dictionary(
            grouping: definitions.compactMap { definition in
                definition.defaultValue.map { value in (name: definition.variable.name.value, value: value) }
            },
            by: { pair in pair.name }
        ).mapValues { pairs in pairs.map { pair in pair.value } }
    }

    /// Tells if a document gives a field of a secret value with a value.
    ///
    /// - Parameter document: The document.
    /// - Returns: True when it gives such a field.
    func givesSecretValue(_ document: Document) -> Bool {
        document.definitions.contains { definition in definitionGivesSecretValue(definition) }
    }

    /// Tells if a definition gives a field of a secret value: in a default of a variable, in a directive or in a
    /// selection.
    ///
    /// - Parameter definition: The definition.
    /// - Returns: True when it gives such a field.
    private func definitionGivesSecretValue(_ definition: any GraphQL.Definition) -> Bool {
        if let operation = definition as? OperationDefinition {
            return operation.variableDefinitions.contains { variable in
                (variable.defaultValue.map(valueHoldsSecretValue) ?? false)
                    || directivesGiveSecretValue(variable.directives)
            } || directivesGiveSecretValue(operation.directives) || selectionsGiveSecretValue(operation.selectionSet)
        }
        if let fragment = definition as? FragmentDefinition {
            return directivesGiveSecretValue(fragment.directives) || selectionsGiveSecretValue(fragment.selectionSet)
        }
        return false
    }

    /// Tells if a selection set gives a field of a secret value in an argument of a field or of a directive, at any
    /// depth.
    ///
    /// - Parameter selectionSet: The selection set.
    /// - Returns: True when it gives such a field.
    private func selectionsGiveSecretValue(_ selectionSet: SelectionSet) -> Bool {
        selectionSet.selections.contains { selection in
            if let field = selection as? GraphQL.Field {
                return argumentsGiveSecretValue(field.arguments) || directivesGiveSecretValue(field.directives)
                    || (field.selectionSet.map(selectionsGiveSecretValue) ?? false)
            }
            if let fragment = selection as? InlineFragment {
                return directivesGiveSecretValue(fragment.directives)
                    || selectionsGiveSecretValue(fragment.selectionSet)
            }
            if let spread = selection as? FragmentSpread {
                return directivesGiveSecretValue(spread.directives)
            }
            return false
        }
    }

    /// Tells if the arguments of directives give a field of a secret value.
    ///
    /// - Parameter directives: The directives.
    /// - Returns: True when one gives such a field.
    private func directivesGiveSecretValue(_ directives: [GraphQL.Directive]) -> Bool {
        directives.contains { directive in argumentsGiveSecretValue(directive.arguments) }
    }

    /// Tells if arguments give a field of a secret value.
    ///
    /// - Parameter arguments: The arguments.
    /// - Returns: True when one gives such a field.
    private func argumentsGiveSecretValue(_ arguments: [GraphQL.Argument]) -> Bool {
        arguments.contains { argument in valueHoldsSecretValue(argument.value) }
    }

    /// Tells if a value of a document holds a field of a secret value with a value, at any depth.
    ///
    /// - Parameter value: The value.
    /// - Returns: True when it holds such a field.
    private func valueHoldsSecretValue(_ value: any GraphQL.Value) -> Bool {
        if let object = value as? ObjectValue {
            return object.fields.contains { field in
                (ModelSecretValueCheck.fieldNames.contains(field.name.value) && isGiven(field.value))
                    || valueHoldsSecretValue(field.value)
            }
        }
        if let list = value as? ListValue {
            return list.values.contains { item in valueHoldsSecretValue(item) }
        }
        return false
    }

    /// Tells if the value of a field of a secret value gives a value: it is not null, not an empty list, and not a
    /// variable that the call sets to null or to an empty list. A variable that the call leaves out gives its
    /// defaults, and gives no value when it has no default.
    ///
    /// - Parameter value: The value of the field.
    /// - Returns: True when it gives a value.
    private func isGiven(_ value: any GraphQL.Value) -> Bool {
        if value is NullValue {
            return false
        }
        if let list = value as? ListValue {
            return !list.values.isEmpty
        }
        if let variable = value as? GraphQL.Variable {
            let name = variable.name.value
            guard let given = variables[name], !given.isUndefined else {
                return defaults[name, default: []].contains { value in isGiven(value) }
            }
            return ModelSecretValueCheck.isGiven(given)
        }
        return true
    }
}
