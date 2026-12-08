// The SDL text of the composed schema (M3 of the unified namespace; Extras
// SHARED-SURFACES, "The unified namespace", parts 3, 5 and 7):
// - the merged types of the packages;
// - for each group, `<Group>Query` and `<Group>Mutation`, with one field for
//   each standard and extra field, and the arguments, the type and the
//   description of its package root field;
// - the root `Query` and `Mutation`, with one field for each group;
// - the root `Subscription`, with one field for each feed of each group.

import Foundation
import FoundationModelsExtras
import GraphQL

/// The SDL text of the composed schema of some groups.
struct ComposedGraphQLSDL {
    /// The text between two definitions of the SDL.
    private static let definitionSeparator = "\n\n"

    /// The text before each field of a type.
    private static let fieldIndent = "  "

    /// The text of the composed SDL.
    let text: String

    /// Makes the SDL text of the composed schema.
    ///
    /// - Parameters:
    ///   - packages: The package of each group, in the order of the names of the groups.
    ///   - merge: The merged types and directives of the packages.
    /// - Throws: ``GraphQLCompositionError/missingPackageField(group:field:packageField:)`` when a field or a feed
    ///   of a group names a root field that its package does not have.
    init(packages: [GroupPackageSchema], merge: GroupTypeMerge) throws(GraphQLCompositionError) {
        let groupTypes = try packages.map { package throws(GraphQLCompositionError) in try Self.groupTypes(of: package) }
        let feeds = try packages.map { package throws(GraphQLCompositionError) in try Self.feedFields(of: package) }
            .joined()
        let roots = [
            Self.objectType(
                named: OperationType.query.conventionalRootTypeName, description: nil,
                fields: groupTypes.compactMap(\.queryRootField)),
            Self.objectType(
                named: OperationType.mutation.conventionalRootTypeName, description: nil,
                fields: groupTypes.compactMap(\.mutationRootField)),
            Self.objectType(
                named: OperationType.subscription.conventionalRootTypeName, description: nil,
                fields: feeds.sorted { first, second in first.name < second.name }.map(\.text)),
        ]
        let definitions =
            merge.entries.map { entry in GraphQL.print(ast: entry.definition) }
            + groupTypes.flatMap(\.typeDefinitions) + roots.compactMap(\.self)
        text = definitions.joined(separator: Self.definitionSeparator)
    }

    // MARK: - The types of a group

    /// The definitions that one group adds to the composed SDL.
    private struct GroupTypes {
        /// The definitions of `<Group>Query` and `<Group>Mutation`, for each one that has a field.
        let typeDefinitions: [String]

        /// The field of the group in the root `Query`, or `nil` when the group has no query field.
        let queryRootField: String?

        /// The field of the group in the root `Mutation`, or `nil` when the group has no mutation field.
        let mutationRootField: String?
    }

    /// One field of the root `Subscription`.
    private struct FeedField {
        /// The name of the field, for example `notesChanged`.
        let name: String

        /// The SDL text of the field.
        let text: String
    }

    /// Gives the types of a group and its root fields.
    ///
    /// - Parameter package: The package of the group.
    /// - Returns: The types and the root fields.
    /// - Throws: ``GraphQLCompositionError/missingPackageField(group:field:packageField:)`` when a field of the
    ///   group names a root field that the package does not have.
    private static func groupTypes(of package: GroupPackageSchema) throws(GraphQLCompositionError) -> GroupTypes {
        let group = package.group
        let query = objectType(
            named: group.queryTypeName, description: group.descriptions.queryType,
            fields: try fields(group.packageFields(of: .query), of: .query, in: package))
        let mutation = objectType(
            named: group.mutationTypeName, description: group.descriptions.mutationType,
            fields: try fields(group.packageFields(of: .mutation), of: .mutation, in: package))
        let rootField = { (typeName: String) in
            quoted(group.descriptions.field) + "\n" + group.name + ": " + typeName + "!"
        }
        return GroupTypes(
            typeDefinitions: [query, mutation].compactMap(\.self),
            queryRootField: query.map { _ in rootField(group.queryTypeName) },
            mutationRootField: mutation.map { _ in rootField(group.mutationTypeName) })
    }

    /// Gives the fields of the root `Subscription` for the feeds of a group.
    ///
    /// - Parameter package: The package of the group.
    /// - Returns: One field for each feed.
    /// - Throws: ``GraphQLCompositionError/missingPackageField(group:field:packageField:)`` when a feed names a
    ///   subscription that the package does not have.
    private static func feedFields(of package: GroupPackageSchema) throws(GraphQLCompositionError) -> [FeedField] {
        try package.group.packageFields(of: .subscription).map { feed, packageField throws(GraphQLCompositionError) in
            let definition = try package.rootField(named: packageField, of: .subscription, forGroupField: feed)
            return FeedField(name: feed, text: fieldText(of: definition, named: feed))
        }
    }

    /// Gives the SDL text of each field of a group type, in the order of the names in the group.
    ///
    /// - Parameters:
    ///   - routes: The package root field of each field of the group.
    ///   - operation: The root type of the package fields.
    ///   - package: The package of the group.
    /// - Returns: The text of each field.
    /// - Throws: ``GraphQLCompositionError/missingPackageField(group:field:packageField:)`` when the package has no
    ///   such root field.
    private static func fields(
        _ routes: [String: String], of operation: OperationType, in package: GroupPackageSchema
    ) throws(GraphQLCompositionError) -> [String] {
        try routes.sorted { first, second in first.key < second.key }
            .map { name, packageField throws(GraphQLCompositionError) in
                fieldText(
                    of: try package.rootField(named: packageField, of: operation, forGroupField: name), named: name)
            }
    }

    // MARK: - Text

    /// Gives the SDL text of a field definition of a package under another name, with its description, its
    /// arguments, its type and its directives.
    ///
    /// - Parameters:
    ///   - definition: The field definition of the package.
    ///   - name: The name of the field in the composed schema.
    /// - Returns: The text.
    private static func fieldText(of definition: FieldDefinition, named name: String) -> String {
        let description = definition.description.map { description in GraphQL.print(ast: description) + "\n" }
        let arguments = definition.arguments.map { argument in GraphQL.print(ast: argument) }
        let argumentText = arguments.isEmpty ? "" : "(" + arguments.joined(separator: ", ") + ")"
        let directives = definition.directives.map { directive in " " + GraphQL.print(ast: directive) }
        return (description ?? "") + name + argumentText + ": " + GraphQL.print(ast: definition.type)
            + directives.joined()
    }

    /// Gives the SDL text of an object type, or `nil` when it has no field.
    ///
    /// - Parameters:
    ///   - name: The name of the type.
    ///   - description: The description of the type, or `nil`.
    ///   - fields: The SDL text of each field.
    /// - Returns: The text, or `nil` for a type with no field, which GraphQL does not allow.
    private static func objectType(named name: String, description: String?, fields: [String]) -> String? {
        guard !fields.isEmpty else {
            return nil
        }
        let body = fields.map { field in fieldIndent + field }.joined(separator: "\n")
        return (description.map { description in quoted(description) + "\n" } ?? "") + "type \(name) {\n\(body)\n}"
    }

    /// The escape sequence of each character that a GraphQL string value cannot hold as it is.
    private static let escapes: [Unicode.Scalar: String] = [
        "\"": "\\\"", "\\": "\\\\", "\n": "\\n", "\r": "\\r", "\t": "\\t",
    ]

    /// The first Unicode scalar value that a GraphQL string value can hold with no escape sequence: the space.
    private static let firstPrintableScalar: UInt32 = 0x20

    /// The format of the `\u` escape sequence of a character below ``firstPrintableScalar``.
    private static let unicodeEscapeFormat = "\\u%04X"

    /// Gives a text as a GraphQL string value: between `"` and `"`, with an escape sequence for each `"`, each `\`
    /// and each character below U+0020.
    ///
    /// - Parameter text: The text.
    /// - Returns: The string value.
    static func quoted(_ text: String) -> String {
        let escaped = text.unicodeScalars.map { scalar in
            escapes[scalar]
                ?? (scalar.value < firstPrintableScalar
                    ? String(format: unicodeEscapeFormat, scalar.value) : String(scalar))
        }
        return "\"" + escaped.joined() + "\""
    }
}
