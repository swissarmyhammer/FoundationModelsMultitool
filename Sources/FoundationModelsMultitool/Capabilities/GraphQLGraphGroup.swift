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
    /// with no changes.
    ///
    /// The group has the name, the scope, the SDL and the field marks of the
    /// endpoint, the form ``GraphQLCatalogGroup/Form/graph``, no changes, no
    /// feed, and the generated descriptions. The group has no tool, so it
    /// derives no mark: the marks of the endpoint are its marks, for example a
    /// mark with no operation on each root query field and the marks of the
    /// nested fields that give content. For each session, it gives the
    /// endpoint itself: a host maps a `sessionFolder` group to the endpoint of
    /// the folder with ``with(endpoint:)``.
    ///
    /// - Parameters:
    ///   - endpoint: The endpoint.
    ///   - queryFields: The root query fields of the endpoint. Each one is a
    ///     field of the group with the same name.
    /// - Returns: The group.
    static func readOnlyGraph(of endpoint: any GraphQLEndpoint, queryFields: [String]) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: endpoint.name,
            owner: GraphQLCatalogGroup.multitoolOwner,
            scope: endpoint.scope,
            form: .graph,
            hasChanges: false,
            sdl: endpoint.schema,
            standardFields: Fields(),
            extraFields: Fields(query: Dictionary(uniqueKeysWithValues: queryFields.map { field in (field, field) })),
            feeds: [:],
            fieldMarks: endpoint.fieldMarks,
            endpoint: { _ in endpoint })
    }
}
