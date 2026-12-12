// The group of a read-only GraphQL endpoint that is a graph or a service with no
// changes: `environment` (Extras `docs/SHARED-SURFACES.md`, "The unified
// namespace", part 4, "The form of a group"; step 3, the first half). The group
// `git` is a graph too, and it has a change feed, so it makes its own group
// (`GitGraph.group(endpoint:)`).
//
// Such a group has no standard field, no change feed and no `cursor`, and
// each root query field of its endpoint is a field of the group with the same
// name. The capability gives the group only, and no tool.

import FoundationModelsExtras

extension GraphQLCatalogGroup {
    /// Makes the group of a read-only endpoint that is a graph or a service
    /// with no changes, from the static values of the endpoint, over an
    /// endpoint resolver.
    ///
    /// The group has the name, the scope and the SDL of the endpoint, the
    /// form ``GraphQLCatalogGroup/Form/graph``, no changes, no feed, and the
    /// generated descriptions. The endpoint gives the group its live
    /// endpoint, or its schema-only endpoint (``SchemaOnlyGroupSource``); a
    /// host maps a `sessionFolder` group to the endpoint of the folder with
    /// ``with(endpoint:)``.
    ///
    /// - Parameters:
    ///   - name: The name of the endpoint and of the group.
    ///   - scope: The scope of the endpoint.
    ///   - sdl: The SDL of the endpoint.
    ///   - queryFields: The root query fields of the endpoint. Each one is a
    ///     field of the group with the same name.
    ///   - endpoint: Gives the endpoint of the group for the id of a session,
    ///     or for `nil`.
    /// - Returns: The group.
    static func readOnlyGraph(
        named name: String, scope: GraphQLEndpointScope, sdl: String, queryFields: [String],
        endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint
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
            endpoint: endpoint)
    }
}

/// A read-only endpoint of this package that is a graph or a service with no changes, whose group has static values
/// only: `environment`. Its group is
/// ``GraphQLCatalogGroup/readOnlyGraph(named:scope:sdl:queryFields:endpoint:)``.
protocol ReadOnlyGraphGroupSource: SchemaOnlyGroupSource {
    /// The root query fields of the endpoint. Each one is a field of the group with the same name.
    static var queryFields: [String] { get }
}

extension ReadOnlyGraphGroupSource {
    /// The group of the endpoint over an endpoint resolver: a graph with no changes.
    ///
    /// - Parameter endpoint: Gives the endpoint of the group for the id of a session, or for `nil`.
    /// - Returns: The group.
    static func group(endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint) -> GraphQLCatalogGroup {
        .readOnlyGraph(
            named: endpointName, scope: endpointScope, sdl: schemaText, queryFields: queryFields, endpoint: endpoint)
    }
}
