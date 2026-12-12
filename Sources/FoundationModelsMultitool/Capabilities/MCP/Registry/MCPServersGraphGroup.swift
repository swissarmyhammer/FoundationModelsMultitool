// The group `mcpServers` of the unified GraphQL namespace of a host (Extras
// `docs/SHARED-SURFACES.md`, "The unified namespace", parts 3 to 5).
//
// Each field of the group delegates to a root field of the `mcpServers`
// endpoint, thus the endpoint, its resolvers and its goldens do not change.
//
// A secret value goes in `headerSecrets` and `envSecrets`, and only to the
// Keychain: the answers of the `mcpServers` tool name each env variable and
// each header and do not show a value. A GraphQL read of `env` shows a plain
// value as it is; `headers` and each secret show only the `keychain:`
// reference.

import FoundationModelsExtras

extension MCPServersGraph: SchemaOnlyGroupSource {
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

    /// The group of this endpoint, with the name hints of ``groupNameHints``.
    public var catalogGroup: GraphQLCatalogGroup {
        groupNameHints.applied(to: group())
    }

    /// The name hints of the group and of this endpoint alone
    /// (``endpointNameHints``).
    var groupNameHints: GroupNameHints {
        Self.endpointNameHints
    }

    /// The name hints of this endpoint alone (``GroupNameHints/package``): a door in front of the endpoint gives them
    /// in its correction of a wrong name.
    public var nameHints: [String: String] {
        groupNameHints.package
    }

    /// The name hints of the group and of each endpoint, from the noun
    /// table of the `mcpServers` tool (``GroupNameHints``). They read only
    /// the static SDL and table, so they are the same for each registry, and
    /// the process makes them one time.
    static let endpointNameHints = describedNameHints()

    /// The schema-only form of the group `mcpServers`: the same group as
    /// ``catalogGroup``, with an endpoint that refuses each call with
    /// `STORE_NOT_BOUND`. It reads no list of servers, makes no connection
    /// and starts no change feed. The host binds the endpoint of its registry
    /// at the call with `with(endpoint:)`.
    ///
    /// - Returns: The group.
    /// - Throws: The error of the build of the schema.
    public static func schemaOnlyGroup() throws -> GraphQLCatalogGroup {
        try makeSchemaOnlyGroup()
    }

    /// The group of this endpoint. The group gives this endpoint for each
    /// session, because the host has one list of servers.
    ///
    /// - Returns: The group.
    func group() -> GraphQLCatalogGroup {
        Self.group(endpoint: { [self] _ in self })
    }

    /// The group `mcpServers`, of the form `catalog`, over an endpoint
    /// resolver.
    ///
    /// The standard fields come from the noun table ``MCPServerNames/server``
    /// and the columns: `list`, `show`, `search`, `diagnostics`, `cursor`,
    /// `add`, `update`, `trash`, `restore` and `emptyTrash`. A server has no `enable` and no
    /// `disable` field: `update(input: { id, enabled })` turns it on and off.
    /// The feed is `mcpServersChanged`. The texts of the group are the
    /// generated texts. The SDL of the group is the static ``sdl``.
    ///
    /// - Parameter endpoint: Gives the endpoint of the group for the id of a
    ///   session, or for `nil`.
    /// - Returns: The group.
    static func group(endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: endpointName,
            owner: groupOwner,
            noun: MCPServerNames.server,
            scope: endpointScope,
            sdl: sdl,
            standardFields: GraphQLCatalogGroup.standardFields(
                of: MCPServerNames.server, columns: catalogColumns, endpointFields: catalogEndpointFields),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: endpointName),
            fieldMarks: .none,
            endpoint: endpoint)
    }
}
