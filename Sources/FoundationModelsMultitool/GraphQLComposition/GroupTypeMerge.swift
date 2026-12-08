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

        /// The group that gave the definition first.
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

    /// Merges the types and the directives of some packages.
    ///
    /// - Parameters:
    ///   - packages: The packages, in the order of the names of their groups.
    ///   - reservedNames: The group that owns each type name of a group.
    /// - Throws: ``GraphQLCompositionError/typeClash(type:groups:)`` when two definitions of one name are different,
    ///   or when a package type has a reserved name.
    init(packages: [GroupPackageSchema], reservedNames: [String: String]) throws(GraphQLCompositionError) {
        self.reservedNames = reservedNames
        for package in packages {
            for definition in package.namedTypeDefinitions {
                try add(definition, named: definition.name.value, shape: Self.shape(of: definition), from: package)
            }
            for directive in package.directiveDefinitions {
                try add(
                    directive, named: Self.directiveKeyPrefix + directive.name.value,
                    shape: Self.shape(of: directive), from: package)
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
    ///   - package: The package of the definition.
    /// - Throws: ``GraphQLCompositionError/typeClash(type:groups:)`` when the name is reserved, or when the
    ///   definition of the name is different.
    private mutating func add(
        _ definition: any Node, named name: String, shape: String, from package: GroupPackageSchema
    ) throws(GraphQLCompositionError) {
        let group = package.group.name
        if let owner = reservedNames[name] {
            throw .typeClash(type: name, groups: [owner, group].sorted())
        }
        guard let index = indexes[name] else {
            indexes[name] = entries.count
            entries.append(Entry(definition: definition, group: group, shape: shape))
            return
        }
        let existing = entries[index]
        guard existing.shape == shape else {
            throw .typeClash(type: name, groups: [existing.group, group])
        }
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
            return "type \(name) \(names(of: object.interfaces)) \(text(of: object.directives)) "
                + sorted(object.fields.map(shape(of:)))
        case let interface as InterfaceTypeDefinition:
            return "interface \(name) \(names(of: interface.interfaces)) \(text(of: interface.directives)) "
                + sorted(interface.fields.map(shape(of:)))
        case let union as UnionTypeDefinition:
            return "union \(name) \(text(of: union.directives)) \(names(of: union.types))"
        case let enumeration as EnumTypeDefinition:
            return "enum \(name) \(text(of: enumeration.directives)) "
                + sorted(enumeration.values.map { value in value.name.value + text(of: value.directives) })
        case let input as InputObjectTypeDefinition:
            return "input \(name) \(text(of: input.directives)) " + sorted(input.fields.map(shape(of:)))
        case let scalar as ScalarTypeDefinition:
            return "scalar \(name) \(text(of: scalar.directives))"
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
            + text(of: field.directives)
    }

    /// Gives the form of an argument or an input field with no description:
    /// its name, its type, its default value and its directives.
    ///
    /// - Parameter value: The argument or the input field.
    /// - Returns: The form.
    private static func shape(of value: InputValueDefinition) -> String {
        value.name.value + ": " + GraphQL.print(ast: value.type) + (value.defaultValue.map { " = " + GraphQL.print(ast: $0) } ?? "")
            + text(of: value.directives)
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

    /// Gives some applied directives in one text, in their order.
    ///
    /// - Parameter directives: The directives.
    /// - Returns: The text.
    private static func text(of directives: [Directive]) -> String {
        directives.map { directive in " " + GraphQL.print(ast: directive) }.joined()
    }
}
