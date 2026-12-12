// The entry of one group of the one GraphQL endpoint `sah` in the endpoint
// list of the host (card 01M9BDR3H9VS8RSRT0CRZVW336). The wire form is the
// form of `SAH.GraphQL.Group` of FoundationModelsACP:
// `{"name": "skills", "scope": "sessionFolder", "owner": "FoundationModelsSkills", "version": "3"}`.
// Multitool does not depend on FoundationModelsACP, so the host maps each
// entry to that type, or encodes this type as it is.

import FoundationModelsExtras

/// One group of the endpoint `sah`, as the endpoint list of the host gives it: the name, the scope, the owner and the
/// version of the group.
///
/// ``ComposedGraphQLEndpoint/wireGroups`` gives one entry for each group, sorted by ``name``. The JSON of an entry has
/// the keys `name`, `scope`, `owner` and `version`, each with a text value; the scope is the raw value of
/// `GraphQLEndpointScope`, for example `sessionFolder`.
public struct ComposedGraphQLWireGroup: Codable, Hashable, Sendable {
    /// The name of the group: the root field of the group in the composed schema, for example `skills`.
    public let name: String

    /// The scope of the endpoint of the package of the group.
    public let scope: GraphQLEndpointScope

    /// The Swift package that gives the group, for example `FoundationModelsSkills` (`GraphQLCatalogGroup.owner`).
    /// The empty text states no owner.
    public let owner: String

    /// The version of the endpoint of the package of the group, for example `3`.
    public let version: String

    /// Makes the entry of one group.
    ///
    /// - Parameters:
    ///   - name: The name of the group.
    ///   - scope: The scope of the endpoint of the package of the group.
    ///   - owner: The Swift package that gives the group.
    ///   - version: The version of the endpoint of the package of the group.
    public init(name: String, scope: GraphQLEndpointScope, owner: String, version: String) {
        self.name = name
        self.scope = scope
        self.owner = owner
        self.version = version
    }
}
