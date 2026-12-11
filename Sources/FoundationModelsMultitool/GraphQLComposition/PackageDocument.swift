// The package document of one group selection or of one feed (M3 of the
// unified namespace; the half of Multitool, section 2, "The run").
//
// A group selection becomes ONE document on the endpoint of its package:
// - each field of the group becomes `<response key>: <package field>(...)`,
//   with its arguments, its directives and its selection;
// - a fragment on the group type moves onto the package root type;
// - a fragment on a package type goes in as it is;
// - the document declares and gets ONLY the variables that it reads.
//
// The composed run completes the data of the package again on the composed
// schema. A value of an interface or a union type then needs its object type,
// so the document asks `__typename` in each selection of such a type, under an
// alias that no response key of the composed document has (a user document
// can use `__typename` itself as the alias of another field).

import FoundationModelsExtras
import GraphQL

/// One document on the endpoint of a package, with the values of the
/// variables that it reads.
struct PackageDocument: Sendable {
    /// The name of the meta field that gives the object type of a value.
    static let typenameField = "__typename"

    /// The first choice of the alias of the `__typename` that a package document asks.
    static let typenameAliasBase = "__composedTypename"

    /// The text that the alias of `__typename` gets after it, one more time for each response key that has it.
    private static let typenameAliasSuffix = "_"

    /// Gives the alias of the `__typename` that the package documents of a composed document ask: the first of
    /// ``typenameAliasBase``, then the same name with more `_` after it, that is no response key of the document.
    ///
    /// - Parameter document: The composed document.
    /// - Returns: The alias.
    static func typenameAlias(avoidingKeysOf document: Document) -> String {
        let selectionSets = document.definitions.compactMap { definition -> SelectionSet? in
            (definition as? OperationDefinition)?.selectionSet ?? (definition as? FragmentDefinition)?.selectionSet
        }
        let keys = Set(selectionSets.flatMap(responseKeys(of:)))
        return sequence(first: typenameAliasBase) { alias in alias + typenameAliasSuffix }
            .first { alias in !keys.contains(alias) } ?? typenameAliasBase
    }

    /// Gives each response key of a selection set, at all depths, also in its inline fragments.
    ///
    /// - Parameter selectionSet: The selection set.
    /// - Returns: The response keys.
    private static func responseKeys(of selectionSet: SelectionSet) -> [String] {
        selectionSet.selections.flatMap { selection -> [String] in
            switch selection {
            case let field as Field:
                [field.alias?.value ?? field.name.value] + (field.selectionSet.map(responseKeys(of:)) ?? [])
            case let fragment as InlineFragment: responseKeys(of: fragment.selectionSet)
            default: []
            }
        }
    }

    /// The text of the document.
    let text: String

    /// The values of the variables that the document reads.
    let variables: [String: Map]

    /// The field of the group of each root field of the document, by its response key, for example `trash` for
    /// `gone: trashNote(...)`. A feed document has none.
    let groupFields: [String: String]
}

/// Writes the package document of one group selection or of one feed.
struct PackageDocumentWriter {
    /// The composed schema, for the types of the selections.
    let schema: GraphQLSchema

    /// The fragment definitions of the composed document, by name.
    let fragments: [String: FragmentDefinition]

    /// The alias of the `__typename` that each selection of an interface or a union type asks, so that the composed
    /// run can complete the data again, or `nil` to ask none: a feed gives the data of the package as it is.
    let typenameAlias: String?

    // MARK: - The documents

    /// Writes the document of one group selection.
    ///
    /// - Parameters:
    ///   - fieldNodes: The nodes of the root field of the group in the composed document.
    ///   - group: The group.
    ///   - packageRootTypeName: The name of the root type of the package document. A fragment on the group type
    ///     moves onto it.
    ///   - operation: The operation of the composed document.
    ///   - variables: The values of the variables of the composed document.
    /// - Returns: The document, or `nil` when the selection has no field of the package, for example only
    ///   `__typename`.
    /// - Throws: An error of the GraphQL engine when the written text does not parse.
    func groupDocument(
        of fieldNodes: [Field], in group: GraphQLCatalogGroup, packageRootTypeName: String,
        operation: OperationDefinition, variables: [String: Map]
    ) throws -> PackageDocument? {
        var writing = Writing(writer: self)
        let groupSelection = GroupSelection(
            fields: group.packageFields(of: operation.operation),
            groupTypeName: group.typeName(of: operation.operation),
            packageRootTypeName: packageRootTypeName)
        let selections = fieldNodes.compactMap(\.selectionSet).flatMap(\.selections)
            .compactMap { selection in writing.groupSelectionText(of: selection, in: groupSelection) }
        guard !selections.isEmpty else {
            return nil
        }
        return try writing.document(
            operation: operation, body: Self.setText(selections), variables: variables)
    }

    /// Writes the document of one feed: its one root field under the name of the composed field.
    ///
    /// - Parameters:
    ///   - field: The root field of the composed subscription.
    ///   - packageField: The root field of `Subscription` of the package.
    ///   - operation: The operation of the composed document.
    ///   - variables: The values of the variables of the composed document.
    /// - Returns: The document.
    /// - Throws: An error of the GraphQL engine when the written text does not parse.
    func feedDocument(
        of field: Field, packageField: String, operation: OperationDefinition, variables: [String: Map]
    ) throws -> PackageDocument {
        var writing = Writing(writer: self)
        let text = writing.fieldText(
            of: field, named: packageField, parentType: schema.subscriptionType, keepsResponseKey: true)
        return try writing.document(operation: operation, body: Self.setText([text]), variables: variables)
    }

    /// Gives the text of a selection set from the texts of its selections.
    ///
    /// - Parameter selections: The texts of the selections.
    /// - Returns: The text, for example `{ id title }`.
    fileprivate static func setText(_ selections: [String]) -> String {
        "{ " + selections.joined(separator: " ") + " }"
    }
}

// MARK: - One writing

/// The fields of one group, and the names of its type and of the root type of its package.
private struct GroupSelection {
    /// The package root field of each field of the group.
    let fields: [String: String]

    /// The name of the group type, for example `NotesQuery`.
    let groupTypeName: String?

    /// The name of the root type of the package document, for example `Query`.
    let packageRootTypeName: String
}

/// The state of the writing of one document: the fragments that it spreads, in the order of the first spread.
private struct Writing {
    /// The writer.
    let writer: PackageDocumentWriter

    /// The text of each fragment definition that the document holds, in the order of the first spread.
    private var fragmentTexts: [String] = []

    /// The names of the fragments that the document holds.
    private var writtenFragments: Set<String> = []

    /// The names of the fragments on a group type that ask nothing of the package. A spread of one is not walked
    /// again, so that fragments that spread each other many times cost one walk of each.
    private var emptyFragments: Set<String> = []

    /// The field of the group of each root field of the document, by its response key.
    private var groupFields: [String: String] = [:]

    /// Makes a writing.
    ///
    /// - Parameter writer: The writer.
    init(writer: PackageDocumentWriter) {
        self.writer = writer
    }

    /// Gives the whole document: the operation with the variables that it reads, and the fragments.
    ///
    /// - Parameters:
    ///   - operation: The operation of the composed document.
    ///   - body: The text of the selection set of the operation.
    ///   - variables: The values of the variables of the composed document.
    /// - Returns: The document.
    /// - Throws: An error of the GraphQL engine when the written text does not parse.
    func document(operation: OperationDefinition, body: String, variables: [String: Map]) throws -> PackageDocument {
        let keyword = operation.operation.rawValue
        let fragments = fragmentTexts.map { fragment in " " + fragment }.joined()
        let parsed = try GraphQLDocumentLimits.parse(trusted: keyword + " " + body + fragments)
        let readNames = Set(
            parsed.definitions.compactMap { definition in definition as? OperationDefinition }
                .flatMap { readOperation in VariableReads.variables(readBy: readOperation, in: parsed) }
                .map(\.name.value))
        let definitions = operation.variableDefinitions
            .filter { definition in readNames.contains(definition.variable.name.value) }
            .map { definition in GraphQL.print(ast: definition) }
        let declaration = definitions.isEmpty ? "" : " (" + definitions.joined(separator: ", ") + ")"
        return PackageDocument(
            text: keyword + declaration + " " + body + fragments,
            variables: variables.filter { name, _ in readNames.contains(name) }, groupFields: groupFields)
    }

    // MARK: Group selections

    /// Gives the text of one selection of a group selection, or `nil` when it asks nothing of the package.
    ///
    /// - Parameters:
    ///   - selection: The selection: a field of the group, or a fragment on the group type.
    ///   - group: The fields and the type names of the group.
    /// - Returns: The text, or `nil`.
    mutating func groupSelectionText(of selection: any Selection, in group: GroupSelection) -> String? {
        switch selection {
        case let field as Field:
            guard let packageField = group.fields[field.name.value] else {
                return nil
            }
            let groupType = group.groupTypeName.flatMap { name in writer.schema.getType(name: name) }
            groupFields[field.alias?.value ?? field.name.value] = field.name.value
            return fieldText(of: field, named: packageField, parentType: groupType, keepsResponseKey: true)
        case let fragment as InlineFragment:
            return groupSetText(of: fragment.selectionSet, in: group).map { set in
                "... on \(group.packageRootTypeName)" + fragment.directives.printedText
                    + " " + set
            }
        case let spread as FragmentSpread:
            return groupSpreadText(of: spread, in: group)
        default:
            return nil
        }
    }

    /// Gives the text of a fragment spread in a group selection, and adds its definition on the package root type.
    ///
    /// - Parameters:
    ///   - spread: The spread of a fragment on the group type.
    ///   - group: The fields and the type names of the group.
    /// - Returns: The text, or `nil` when the fragment asks nothing of the package.
    private mutating func groupSpreadText(of spread: FragmentSpread, in group: GroupSelection) -> String? {
        let name = spread.name.value
        guard let fragment = writer.fragments[name], !emptyFragments.contains(name) else {
            return nil
        }
        if !writtenFragments.contains(name) {
            guard let set = groupSetText(of: fragment.selectionSet, in: group) else {
                emptyFragments.insert(name)
                return nil
            }
            writtenFragments.insert(name)
            fragmentTexts.append(
                "fragment \(name) on \(group.packageRootTypeName)"
                    + fragment.directives.printedText + " " + set)
        }
        return "..." + name + spread.directives.printedText
    }

    /// Gives the text of a selection set of a group selection, or `nil` when it asks nothing of the package.
    ///
    /// - Parameters:
    ///   - selectionSet: The selection set.
    ///   - group: The fields and the type names of the group.
    /// - Returns: The text, or `nil`.
    private mutating func groupSetText(of selectionSet: SelectionSet, in group: GroupSelection) -> String? {
        let selections = selectionSet.selections.compactMap { selection in
            groupSelectionText(of: selection, in: group)
        }
        return selections.isEmpty ? nil : PackageDocumentWriter.setText(selections)
    }

    // MARK: Package selections

    /// Gives the text of a field under another name, with its arguments, its directives and its selection.
    ///
    /// - Parameters:
    ///   - field: The field of the composed document.
    ///   - name: The name of the field in the package document.
    ///   - parentType: The type that holds the field in the composed schema, or `nil` when it is not known.
    ///   - keepsResponseKey: Tells if the text gives the response key of the composed field as an alias.
    /// - Returns: The text, for example `list: notes(first: 1) { items { id } }`.
    mutating func fieldText(
        of field: Field, named name: String, parentType: (any GraphQLNamedType)?, keepsResponseKey: Bool
    ) -> String {
        let responseKey = field.alias?.value ?? field.name.value
        let alias = keepsResponseKey ? responseKey + ": " : field.alias.map { alias in alias.value + ": " } ?? ""
        let fieldType = parentType.flatMap { parent in Self.type(of: field.name.value, in: parent) }
        let selection = field.selectionSet.map { set in " " + setText(of: set, type: fieldType) } ?? ""
        return alias + name + field.arguments.printedArgumentList
            + field.directives.printedText + selection
    }

    /// Gives the text of a selection set of a package type, with `__typename` first when the type is an
    /// interface or a union and the writer asks it.
    ///
    /// - Parameters:
    ///   - selectionSet: The selection set.
    ///   - type: The type of the selection set in the composed schema, or `nil` when it is not known.
    /// - Returns: The text.
    private mutating func setText(of selectionSet: SelectionSet, type: (any GraphQLNamedType)?) -> String {
        let isAbstract = type is GraphQLInterfaceType || type is GraphQLUnionType
        let typename = (isAbstract ? writer.typenameAlias : nil)
            .map { alias in [alias + ": " + PackageDocument.typenameField] } ?? []
        return PackageDocumentWriter.setText(
            typename + selectionSet.selections.map { selection in selectionText(of: selection, type: type) })
    }

    /// Gives the text of one selection of a package type.
    ///
    /// - Parameters:
    ///   - selection: The selection.
    ///   - type: The type that holds the selection in the composed schema, or `nil` when it is not known.
    /// - Returns: The text.
    private mutating func selectionText(of selection: any Selection, type: (any GraphQLNamedType)?) -> String {
        switch selection {
        case let field as Field:
            return fieldText(of: field, named: field.name.value, parentType: type, keepsResponseKey: false)
        case let fragment as InlineFragment:
            let conditionType = fragment.typeCondition.flatMap { condition in
                writer.schema.getType(name: condition.name.value)
            }
            return "..." + (fragment.typeCondition.map { condition in " on " + condition.name.value } ?? "")
                + fragment.directives.printedText + " "
                + setText(of: fragment.selectionSet, type: conditionType ?? type)
        case let spread as FragmentSpread:
            addPackageFragment(named: spread.name.value)
            return "..." + spread.name.value + spread.directives.printedText
        default:
            return GraphQL.print(ast: selection)
        }
    }

    /// Adds the definition of a fragment on a package type, with the fragments that it spreads.
    ///
    /// - Parameter name: The name of the fragment.
    private mutating func addPackageFragment(named name: String) {
        guard let fragment = writer.fragments[name], writtenFragments.insert(name).inserted else {
            return
        }
        let condition = fragment.typeCondition.name.value
        let set = setText(of: fragment.selectionSet, type: writer.schema.getType(name: condition))
        fragmentTexts.append(
            "fragment \(name) on \(condition)" + fragment.directives.printedText + " " + set)
    }

    /// Gives the named type of a field of a type of the composed schema.
    ///
    /// - Parameters:
    ///   - field: The name of the field.
    ///   - type: The object type or the interface type that holds the field.
    /// - Returns: The named type of the field, or `nil` when the type has no such field.
    private static func type(of field: String, in type: any GraphQLNamedType) -> (any GraphQLNamedType)? {
        let fields: GraphQLFieldMap? =
            switch type {
            case let object as GraphQLObjectType: try? object.fields()
            case let interface as GraphQLInterfaceType: try? interface.fields()
            default: nil
            }
        return getNamedType(type: fields?[field]?.type)
    }
}
