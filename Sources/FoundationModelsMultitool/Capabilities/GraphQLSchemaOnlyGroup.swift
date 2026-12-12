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

/// An endpoint of this package whose group has static values only: its name, its version, its scope, its SDL and
/// its name hints need no store. Both its live group and its schema-only group come from these values.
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

    /// The name hints of the group, made one time for the process from ``describedNameHints()``: each endpoint and the
    /// schema-only group read this value, and none builds the schema of the hints again.
    static var endpointNameHints: GroupNameHints { get }

    /// Gives the name hints of the group. They read only static values. The default reads the noun table of the group
    /// alone; a group with more tables or verb maps gives its own.
    ///
    /// - Returns: The hints.
    static func describedNameHints() -> GroupNameHints

    /// Gives the group over an endpoint resolver.
    ///
    /// - Parameter endpoint: Gives the endpoint of the group for the id of a session, or for `nil`.
    /// - Returns: The group, with no name hint.
    static func group(endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint) -> GraphQLCatalogGroup
}

extension SchemaOnlyGroupSource {
    /// The SDL of the built schema, or the error of its build.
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

    /// Gives the name hints of the group, from the noun table of the group alone (``GroupNameHints``).
    ///
    /// - Returns: The hints.
    static func describedNameHints() -> GroupNameHints {
        GroupNameHints(of: describedGroup())
    }

    /// Gives the group with the schema-only endpoint of these values, with no name hint: the group that the name
    /// hints read.
    ///
    /// - Returns: The group.
    static func describedGroup() -> GraphQLCatalogGroup {
        let endpoint = SchemaOnlyGraphQLEndpoint(
            name: endpointName, version: schemaVersion, scope: endpointScope, schema: schemaText,
            nameHints: [:])
        return group(endpoint: { _ in endpoint })
    }

    /// Gives the schema-only form of the group: the same group as the live group, with an endpoint that gives the
    /// SDL of the group and the name hints of the live endpoint (``GroupNameHints/package``) with no store, and
    /// refuses each call with `STORE_NOT_BOUND`.
    ///
    /// - Returns: The group.
    /// - Throws: The error of the build of the schema.
    static func makeSchemaOnlyGroup() throws -> GraphQLCatalogGroup {
        _ = try builtSDL.get()
        let hints = endpointNameHints
        return hints.applied(to: describedGroup()).schemaOnly(version: schemaVersion, endpointNameHints: hints.package)
    }
}

extension GraphQLCatalogGroup {
    /// Gives the schema-only form of this group: the same group, with a `SchemaOnlyGraphQLEndpoint` of its name, its
    /// scope and its SDL for each session.
    ///
    /// - Parameters:
    ///   - version: The version of the schema of the endpoint of the group.
    ///   - endpointNameHints: The name hints of the live endpoint, in the names of its own SDL
    ///     (``GroupNameHints/package``). They are not the hints of the group when the group renames its fields.
    /// - Returns: The group, with each other value the same.
    func schemaOnly(version: String, endpointNameHints: [String: String]) -> GraphQLCatalogGroup {
        let endpoint = SchemaOnlyGraphQLEndpoint(
            name: name, version: version, scope: scope, schema: sdl, nameHints: endpointNameHints)
        return with(endpoint: { _ in endpoint })
    }
}
