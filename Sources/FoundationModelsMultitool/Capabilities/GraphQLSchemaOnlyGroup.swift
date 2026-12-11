// The schema-only form of a group of this package (Extras
// `docs/SHARED-SURFACES.md`, "THE SCHEMA-ONLY FORM OF A GROUP"; step 5).
//
// The host composes the one endpoint `sah` from the groups one time at start,
// before a session exists. So each group of this package gives its schema
// with no store: `schemaOnlyGroup()` opens no store, starts no task and reads
// no file. The host binds the store of the group at the call with
// `GraphQLCatalogGroup.with(endpoint:)`.
//
// The live group (`catalogGroup`) and the schema-only group come from one
// source: the static values of the endpoint (``SchemaOnlyGroupSource``). Only
// the endpoint of the group is different.

import FoundationModelsExtras
import GraphQL

/// An endpoint of this package whose group has static values only: its name, its version, its scope, its SDL, its
/// marks and its name hints need no store. Both its live group and its schema-only group come from these values.
protocol SchemaOnlyGroupSource {
    /// The name of the endpoint and of its group.
    static var endpointName: String { get }

    /// The version of the schema of the endpoint.
    static var schemaVersion: String { get }

    /// The scope of the endpoint.
    static var endpointScope: GraphQLEndpointScope { get }

    /// The schema that the process built one time in Swift, which runs the documents of the endpoint, or the error of
    /// that build.
    static var builtGraphQLSchema: Result<GraphQLSchema, any Error> { get }

    /// Gives the marks of the group. They read only static values.
    ///
    /// - Returns: The marks.
    static func describedMarks() -> GraphQLFieldMarks

    /// Gives the name hints of the group with some marks. They read only static values. The default reads the noun
    /// table of the group alone; a group with more tables or verb maps gives its own.
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The hints.
    static func describedNameHints(marks: GraphQLFieldMarks) -> GroupNameHints

    /// Gives the group with some marks, over an endpoint resolver.
    ///
    /// - Parameters:
    ///   - marks: The marks of the group.
    ///   - endpoint: Gives the endpoint of the group for the id of a session, or for `nil`.
    /// - Returns: The group, with no name hint.
    static func group(
        marks: GraphQLFieldMarks, endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint
    ) -> GraphQLCatalogGroup
}

extension SchemaOnlyGroupSource {
    /// The schema that runs the documents of the endpoint (``GraphQLEndpoint/executableSchema``), or `nil` when it did
    /// not build. The live endpoint and the schema-only endpoint give this one schema, so the gate reads each default
    /// as the resolver gets it. A schema from the SDL is not that schema.
    static var runningSchema: GraphQLSchema? {
        try? builtGraphQLSchema.get()
    }

    /// The SDL of ``runningSchema``, or the error of its build.
    static var builtSDL: Result<String, any Error> {
        builtGraphQLSchema.map { schema in printSchema(schema: schema) }
    }

    /// The SDL of the endpoint. When the build of the schema failed, the text is empty, and each call of the live
    /// endpoint throws the error of the build.
    static var schemaText: String {
        switch builtSDL {
        case .success(let sdl):
            sdl
        case .failure:
            ""
        }
    }

    /// Gives the name hints of the group with some marks, from the noun table of the group alone
    /// (``GroupNameHints``).
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The hints.
    static func describedNameHints(marks: GraphQLFieldMarks) -> GroupNameHints {
        GroupNameHints(of: describedGroup(marks: marks))
    }

    /// Gives the group with some marks and with the schema-only endpoint of these values, with no name hint: the
    /// group that the marks and the name hints read.
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The group.
    static func describedGroup(marks: GraphQLFieldMarks) -> GraphQLCatalogGroup {
        let endpoint = SchemaOnlyGraphQLEndpoint(
            name: endpointName, version: schemaVersion, scope: endpointScope, schema: schemaText,
            executableSchema: runningSchema, fieldMarks: marks, nameHints: [:])
        return group(marks: marks, endpoint: { _ in endpoint })
    }

    /// Gives the schema-only form of the group: the same group as the live group, with an endpoint that gives the
    /// SDL and the marks of the group and the name hints of the live endpoint (``GroupNameHints/package``) with no
    /// store, and refuses each call with `STORE_NOT_BOUND`.
    ///
    /// - Returns: The group.
    /// - Throws: The error of the build of the schema.
    static func makeSchemaOnlyGroup() throws -> GraphQLCatalogGroup {
        _ = try builtSDL.get()
        let marks = describedMarks()
        let hints = describedNameHints(marks: marks)
        return hints.applied(to: describedGroup(marks: marks))
            .schemaOnly(version: schemaVersion, executableSchema: runningSchema, endpointNameHints: hints.package)
    }
}

/// An endpoint of this package whose marks are one static value that the process builds one time
/// (``endpointFieldMarks``): `sessions`, `mcpServers`, `git` and `environment`.
protocol StaticallyMarkedGroupSource: SchemaOnlyGroupSource {
    /// The marks of the endpoint and of its group.
    static var endpointFieldMarks: GraphQLFieldMarks { get }
}

extension StaticallyMarkedGroupSource {
    /// Gives the marks of the group: ``endpointFieldMarks``.
    ///
    /// - Returns: The marks.
    static func describedMarks() -> GraphQLFieldMarks {
        endpointFieldMarks
    }
}

extension GraphQLCatalogGroup {
    /// Gives the schema-only form of this group: the same group, with a `SchemaOnlyGraphQLEndpoint` of its name, its
    /// scope, its SDL, its running schema and its marks for each session.
    ///
    /// - Parameters:
    ///   - version: The version of the schema of the endpoint of the group.
    ///   - executableSchema: The schema that runs the documents of the live endpoint, built in Swift, or `nil` for
    ///     none.
    ///   - endpointNameHints: The name hints of the live endpoint, in the names of its own SDL
    ///     (``GroupNameHints/package``). They are not the hints of the group when the group renames its fields.
    /// - Returns: The group, with each other value the same.
    func schemaOnly(
        version: String, executableSchema: GraphQLSchema?, endpointNameHints: [String: String]
    ) -> GraphQLCatalogGroup {
        let endpoint = SchemaOnlyGraphQLEndpoint(
            name: name, version: version, scope: scope, schema: sdl, executableSchema: executableSchema,
            fieldMarks: fieldMarks, nameHints: endpointNameHints)
        return with(endpoint: { _ in endpoint })
    }
}
