// The merge of the named types and the directives of the packages into the
// one namespace of the composed schema (M3 of the unified namespace; the
// half of Multitool, section 2, "Type merge").
//
// Two equal definitions of one name merge into one. Two different
// definitions are refused with `typeClash(type:groups:)`, with no prefix, so
// a type name never depends on the order of the mounts.

import GraphQL

/// The definitions of the named types and the directives of the packages,
/// one for each name.
struct GroupTypeMerge {
    /// One definition of the merge, with the group that gave it first.
    struct Entry {
        /// The definition, as the package wrote it, with its description.
        let definition: any Node

        /// The group that gave the definition first, or the root field of a shared type that no package gave.
        let group: String

        /// The form of the definition with no description, which two equal
        /// definitions share.
        let shape: String
    }

    /// The text before the name of a directive in a key of the merge, so
    /// that a directive and a type of one name are two keys.
    private static let directiveKeyPrefix = "@"

    /// The definitions, in the order that the packages gave them.
    private(set) var entries: [Entry] = []

    /// The index in ``entries`` of each name.
    private var indexes: [String: Int] = [:]

    /// The group that owns each name that no package type can have: each
    /// query type and mutation type of a group.
    private let reservedNames: [String: String]

    /// The names of the root types of the composed schema, which no type of a
    /// package that is not a root type of the package can have.
    private let rootNames: Set<String>

    /// Merges the types and the directives of some packages.
    ///
    /// - Parameters:
    ///   - packages: The packages, in the order of the names of their groups.
    ///   - reservedNames: The group that owns each type name of a group.
    ///   - rootNames: The names of the root types of the composed schema.
    /// - Throws: ``GraphQLCompositionError/typeClash(type:groups:)`` when two definitions of one name are different,
    ///   or when a package type has the type name of another group, and
    ///   ``GraphQLCompositionError/reservedTypeName(type:group:)`` when a package type has the type name of its own
    ///   group or the name of a root type of the composed schema.
    init(
        packages: [GroupPackageSchema], reservedNames: [String: String], rootNames: Set<String>
    ) throws(GraphQLCompositionError) {
        self.reservedNames = reservedNames
        self.rootNames = rootNames
        for package in packages {
            for definition in package.namedTypeDefinitions {
                try add(
                    definition, named: definition.name.value, shape: Self.shape(of: definition),
                    from: package.group.name)
            }
            for directive in package.directiveDefinitions {
                try add(
                    directive, named: Self.directiveKeyPrefix + directive.name.value,
                    shape: Self.shape(of: directive), from: package.group.name)
            }
        }
    }

    /// Adds the types that a root field of the composed schema needs, after the types of the packages: each one
    /// merges with the equal type of a package, as the types of two packages merge.
    ///
    /// - Parameters:
    ///   - definitions: The definitions, for example the types of the unified search.
    ///   - rootField: The root field that needs the types, for example `search`.
    /// - Throws: ``GraphQLCompositionError/sharedTypeClash(type:group:rootField:)`` when a package gives a different
    ///   definition of one of the names.
    mutating func add(shared definitions: [any TypeDefinition], for rootField: String) throws(GraphQLCompositionError) {
        for definition in definitions {
            let name = definition.name.value
            if let existing = merge(definition, named: name, shape: Self.shape(of: definition), from: rootField) {
                throw .sharedTypeClash(type: name, group: existing.group, rootField: rootField)
            }
        }
    }

    /// Adds one definition, or merges it with the equal definition of the
    /// same name.
    ///
    /// - Parameters:
    ///   - definition: The definition.
    ///   - name: The key of the definition: the type name, or `@` and the directive name.
    ///   - shape: The form of the definition with no description.
    ///   - group: The name of the group of the definition.
    /// - Throws: ``GraphQLCompositionError/typeClash(type:groups:)`` when the name is reserved, or when the
    ///   definition of the name is different.
    private mutating func add(
        _ definition: any Node, named name: String, shape: String, from group: String
    ) throws(GraphQLCompositionError) {
        if rootNames.contains(name) {
            throw .reservedTypeName(type: name, group: group)
        }
        if let owner = reservedNames[name] {
            throw owner == group
                ? .reservedTypeName(type: name, group: group) : .typeClash(type: name, groups: [owner, group].sorted())
        }
        if let existing = merge(definition, named: name, shape: shape, from: group) {
            throw .typeClash(type: name, groups: [existing.group, group])
        }
    }

    /// Adds one definition when its name is new, or finds the definition of its name.
    ///
    /// - Parameters:
    ///   - definition: The definition.
    ///   - name: The key of the definition.
    ///   - shape: The form of the definition with no description.
    ///   - source: The group or the root field of the definition.
    /// - Returns: The entry of the name when its definition is different, so that the caller gives its clash; `nil`
    ///   when the definition is new or equal.
    private mutating func merge(
        _ definition: any Node, named name: String, shape: String, from source: String
    ) -> Entry? {
        guard let index = indexes[name] else {
            indexes[name] = entries.count
            entries.append(Entry(definition: definition, group: source, shape: shape))
            return nil
        }
        return entries[index].shape == shape ? nil : entries[index]
    }

    // MARK: - The shape of a definition

    /// Gives the form of a type definition with no description: its kind, its
    /// name, its directives, and its fields, arguments, interfaces, members or
    /// values, each in the order of their names.
    ///
    /// - Parameter definition: The definition.
    /// - Returns: The form.
    static func shape(of definition: any TypeDefinition) -> String {
        let name = definition.name.value
        switch definition {
        case let object as ObjectTypeDefinition:
            return "type \(name) \(names(of: object.interfaces)) \(object.directives.printedText) "
                + sorted(object.fields.map(shape(of:)))
        case let interface as InterfaceTypeDefinition:
            return "interface \(name) \(names(of: interface.interfaces)) \(interface.directives.printedText) "
                + sorted(interface.fields.map(shape(of:)))
        case let union as UnionTypeDefinition:
            return "union \(name) \(union.directives.printedText) \(names(of: union.types))"
        case let enumeration as EnumTypeDefinition:
            return "enum \(name) \(enumeration.directives.printedText) "
                + sorted(enumeration.values.map { value in value.name.value + value.directives.printedText })
        case let input as InputObjectTypeDefinition:
            return "input \(name) \(input.directives.printedText) " + sorted(input.fields.map(shape(of:)))
        case let scalar as ScalarTypeDefinition:
            return "scalar \(name) \(scalar.directives.printedText)"
        default:
            return GraphQL.print(ast: definition)
        }
    }

    /// Gives the form of a directive definition with no description.
    ///
    /// - Parameter directive: The definition.
    /// - Returns: The form.
    static func shape(of directive: DirectiveDefinition) -> String {
        "directive \(directive.name.value) \(directive.repeatable) " + sorted(directive.arguments.map(shape(of:)))
            + sorted(directive.locations.map(\.value))
    }

    /// Gives the form of a field definition with no description: its name,
    /// its arguments in the order of their names, its type and its
    /// directives.
    ///
    /// - Parameter field: The field.
    /// - Returns: The form.
    private static func shape(of field: FieldDefinition) -> String {
        field.name.value + sorted(field.arguments.map(shape(of:))) + ": " + GraphQL.print(ast: field.type)
            + field.directives.printedText
    }

    /// Gives the form of an argument or an input field with no description:
    /// its name, its type, its default value and its directives.
    ///
    /// - Parameter value: The argument or the input field.
    /// - Returns: The form.
    private static func shape(of value: InputValueDefinition) -> String {
        let defaultValue = value.defaultValue.map { defaultValue in " = " + GraphQL.print(ast: defaultValue) }
        return value.name.value + ": " + GraphQL.print(ast: value.type) + (defaultValue ?? "")
            + value.directives.printedText
    }

    /// Gives some texts in the order of the text, in one text.
    ///
    /// - Parameter texts: The texts.
    /// - Returns: The sorted texts between `{` and `}`, with `,` between two texts.
    private static func sorted(_ texts: [String]) -> String {
        "{" + texts.sorted().joined(separator: ",") + "}"
    }

    /// Gives the sorted names of some named types in one text.
    ///
    /// - Parameter types: The named types, for example the interfaces of a type.
    /// - Returns: The text.
    private static func names(of types: [NamedType]) -> String {
        sorted(types.map(\.name.value))
    }
}
