// The group of a read-only GraphQL endpoint that is a graph or a service:
// `git` and `environment` (Extras `docs/SHARED-SURFACES.md`, "The unified
// namespace", part 4, "The form of a group"; step 3, the first half).
//
// Such a group has no standard field, no change feed and no `cursor`, and
// each root query field of its endpoint is a field of the group with the same
// name. The capability gives the group only: its `graphQLEndpoints` stay as
// they are, so a host serves no new endpoint.

import FoundationModelsExtras

extension GraphQLCatalogGroup {
    /// Makes the group of a read-only endpoint that is a graph or a service
    /// with no changes, from the static values of the endpoint, over an
    /// endpoint resolver.
    ///
    /// The group has the name, the scope, the SDL and the field marks of the
    /// endpoint, the form ``GraphQLCatalogGroup/Form/graph``, no changes, no
    /// feed, and the generated descriptions. The group has no tool, so it
    /// derives no mark: the marks of the endpoint are its marks, for example a
    /// mark with no operation on each root query field and the marks of the
    /// nested fields that give content. The endpoint gives the group its live
    /// endpoint, or its schema-only endpoint (``SchemaOnlyGroupSource``); a
    /// host maps a `sessionFolder` group to the endpoint of the folder with
    /// ``with(endpoint:)``.
    ///
    /// - Parameters:
    ///   - name: The name of the endpoint and of the group.
    ///   - scope: The scope of the endpoint.
    ///   - sdl: The SDL of the endpoint.
    ///   - marks: The marks of the endpoint.
    ///   - queryFields: The root query fields of the endpoint. Each one is a
    ///     field of the group with the same name.
    ///   - endpoint: Gives the endpoint of the group for the id of a session,
    ///     or for `nil`.
    /// - Returns: The group.
    static func readOnlyGraph(
        named name: String, scope: GraphQLEndpointScope, sdl: String, marks: GraphQLFieldMarks,
        queryFields: [String], endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint
    ) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: name,
            owner: GraphQLCatalogGroup.multitoolOwner,
            scope: scope,
            form: .graph,
            hasChanges: false,
            sdl: sdl,
            standardFields: Fields(),
            extraFields: Fields(query: Dictionary(uniqueKeysWithValues: queryFields.map { field in (field, field) })),
            feeds: [:],
            fieldMarks: marks,
            endpoint: endpoint)
    }
}

/// A read-only endpoint of this package that is a graph or a service with no changes, whose group has static values
/// only: `git` and `environment`. Its group is
/// ``GraphQLCatalogGroup/readOnlyGraph(named:scope:sdl:marks:queryFields:endpoint:)``.
protocol ReadOnlyGraphGroupSource: SchemaOnlyGroupSource {
    /// The marks of the endpoint.
    static var endpointFieldMarks: GraphQLFieldMarks { get }

    /// The root query fields of the endpoint. Each one is a field of the group with the same name.
    static var queryFields: [String] { get }
}

extension ReadOnlyGraphGroupSource {
    /// The marks of the group: ``endpointFieldMarks``.
    ///
    /// - Returns: The marks.
    static func describedMarks() -> GraphQLFieldMarks {
        endpointFieldMarks
    }

    /// The name hints of the group with some marks: the long names of the read of each field (``GroupNameHints``).
    /// They read only static values.
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The hints.
    static func describedNameHints(marks: GraphQLFieldMarks) -> GroupNameHints {
        GroupNameHints(of: describedGroup(marks: marks))
    }

    /// The group of the endpoint, with some marks, over an endpoint resolver: a graph with no changes.
    ///
    /// - Parameters:
    ///   - marks: The marks of the group.
    ///   - endpoint: Gives the endpoint of the group for the id of a session, or for `nil`.
    /// - Returns: The group.
    static func group(
        marks: GraphQLFieldMarks, endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint
    ) -> GraphQLCatalogGroup {
        .readOnlyGraph(
            named: endpointName, scope: endpointScope, sdl: schemaText, marks: marks, queryFields: queryFields,
            endpoint: endpoint)
    }
}
