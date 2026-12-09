// The group `mcpServers` of the unified GraphQL namespace of a host (Extras
// `docs/SHARED-SURFACES.md`, "The unified namespace", parts 3 to 5).
//
// Each field of the group delegates to a root field of the `mcpServers`
// endpoint, thus the endpoint, its resolvers and its goldens do not change.

import FoundationModelsExtras

extension MCPServersGraph {
    /// The columns of the catalog noun `mcpServer`.
    static let catalogColumns: Set<GraphQLCatalogColumn> = [.enabled, .diagnostics, .search, .tags, .trash]

    /// The root fields of the endpoint that write the noun as `MCPServer`, by
    /// the name of the field in the catalog contract, which writes it as
    /// `McpServer` (``MCPServerNames/server``).
    static let catalogEndpointFields = [
        "searchMcpServers": "searchMCPServers", "addMcpServer": "addMCPServer", "updateMcpServer": "updateMCPServer",
        "trashMcpServer": "trashMCPServer", "restoreMcpServer": "restoreMCPServer",
    ]

    /// The Swift package that gives the group: this package. The wire list of
    /// the groups of a host and the doctor rows read it.
    static let groupOwner = "FoundationModelsMultitool"

    /// The group of this endpoint, of the form `catalog`.
    ///
    /// The standard fields come from the noun table ``MCPServerNames/server``
    /// and the columns: `list`, `show`, `search`, `diagnostics`, `cursor`,
    /// `add`, `update`, `trash`, `restore` and `emptyTrash`. A server has no `enable` and no
    /// `disable` field: `update(input: { id, enabled })` turns it on and off.
    /// The feed is `mcpServersChanged`. The texts of the group are the
    /// generated texts. The host gives the registry of the endpoint, and the
    /// SDL of the group is the static ``sdl``. The group gives this endpoint
    /// for each session, because the host has one list of servers.
    public var catalogGroup: GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: Self.endpointName,
            owner: Self.groupOwner,
            noun: MCPServerNames.server,
            scope: scope,
            sdl: Self.sdl,
            standardFields: GraphQLCatalogGroup.standardFields(
                of: MCPServerNames.server, columns: Self.catalogColumns, endpointFields: Self.catalogEndpointFields),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: Self.endpointName),
            fieldMarks: fieldMarks,
            endpoint: { [self] _ in self })
    }
}
