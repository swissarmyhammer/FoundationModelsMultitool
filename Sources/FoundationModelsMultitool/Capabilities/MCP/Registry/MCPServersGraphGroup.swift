// The group `mcpServers` of the unified GraphQL namespace of a host (Extras
// `docs/SHARED-SURFACES.md`, "The unified namespace", parts 3 to 5).
//
// Each field of the group delegates to a root field of the `mcpServers`
// endpoint, thus the endpoint, its resolvers and its goldens do not change.
//
// Only a person on a device of the user gives a secret value, in
// `headerSecrets` and `envSecrets` (`SecretArgumentPaths`): each door refuses
// a value there from a model or an `.external` viewer with
// `SECRET_VALUE_REFUSED`. The check has a limit that we accept: a token in a
// plain `env` value, in `url` or in `args` is not guarded, because no rule can
// tell a token from a plain value by how it looks. Such a value is then only a
// value that the model had already. The answers of the `mcpServers` tool name
// each env variable and each header and do not show a value. A GraphQL read
// of `env` shows a plain value as it is; `headers` and each secret show only
// the `keychain:` reference.

import FoundationModelsExtras

extension MCPServersGraph: StaticallyMarkedGroupSource {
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

    /// The operations of the fields of the group, by the name of the field in
    /// the group. The catalog contract writes the noun as `mcpServer`, and
    /// the tool writes it as `mcp server` (``MCPServerNames/server``). `update`
    /// does the work of `edit`, `enable`, `disable`, `tag` and `untag mcp
    /// server`: its input changes the fields, the switch and the tags. Extras
    /// gives the standard selections of `update` with these op strings. With
    /// `id` (the name of the server, an identity key), `update` with only
    /// `addTags` is `tag mcp server`, with only `removeTags` it is `untag mcp
    /// server`, and with only `enabled` it is `enable mcp server` or `disable
    /// mcp server` by the value. Each other input, for example a new url,
    /// command, env or headers, or a mix of these fields, gets the whole set
    /// (fail closed).
    static let markOperations: [String: [String]] = [
        GraphQLCatalogGroup.Standard.list: [ListMCPServers.opString],
        GraphQLCatalogGroup.Standard.show: [ShowMCPServer.opString],
        GraphQLCatalogGroup.Standard.search: [SearchMCPServers.opString],
        GraphQLCatalogGroup.Standard.diagnostics: [ListMCPServerDiagnostics.opString],
        GraphQLCatalogGroup.Standard.add: [AddMCPServer.opString],
        GraphQLCatalogGroup.Standard.update: [
            EditMCPServer.opString, EnableMCPServer.opString, DisableMCPServer.opString, TagMCPServer.opString,
            UntagMCPServer.opString,
        ],
        GraphQLCatalogGroup.Standard.trash: [TrashMCPServer.opString],
        GraphQLCatalogGroup.Standard.restore: [RestoreMCPServer.opString],
        GraphQLCatalogGroup.Standard.emptyTrash: [EmptyMCPServersTrash.opString],
    ]

    /// The fields that read under the name of an operation and are not its
    /// field, each with that operation, by the coordinate of the field: the
    /// findings below a server are the findings of `list diagnostics`, and the
    /// feed gives the ids that `list mcp servers` gives.
    static let otherReadOperations: [String: [String]] = [
        "MCPServer.diagnostics": [ListMCPServerDiagnostics.opString],
        "Subscription.changes": [ListMCPServers.opString],
    ]

    /// The root fields of the endpoint that give no data, each as
    /// `Type.field`: the cursor of the newest change. Each one gets a mark
    /// with no operation.
    static let readFields = ["Query.cursor"]

    /// The marks of each endpoint and of its group (``marks(of:tool:)``). The
    /// marks read only the static declarations of the operations of the
    /// `mcpServers` tool and the static shape of the group, so they are the
    /// same for each registry, and the process builds them one time, over an
    /// empty registry in memory. The build makes the operation tool of the
    /// `mcpServers` tool over that registry
    /// (``MCPServersTool/makeOperationTool(context:)``), and no endpoint, so
    /// it starts no change feed. ``MCPServersTool/makeOperationTool(context:)``
    /// and ``describedGroup(marks:)`` must never read ``endpointFieldMarks``
    /// or ``fieldMarks``: a read during this build enters the build again and
    /// stops the process. The marks
    /// approve no change: they run no operation.
    static let endpointFieldMarks: GraphQLFieldMarks = {
        let tool = GraphQLToolFieldMarks.describingTool {
            try MCPServersTool.makeOperationTool(
                context: MCPServersToolContext(
                    registry: MCPServerRegistry(storage: InMemoryMCPServerStorage()), approve: { _ in false }))
        }
        return marks(of: describedGroup(marks: .none), tool: tool)
    }()

    /// The marks of the endpoint and of its group: the marks that the group
    /// derives from the operations of the `mcpServers` tool
    /// (`GraphQLCatalogGroup.derivedFieldMarks(tool:operations:selections:personOnly:parentOnly:)`,
    /// with ``markOperations`` and the standard selections of Extras), and the
    /// marks of ``otherReadOperations`` and ``readFields``.
    ///
    /// - Parameters:
    ///   - group: The group of the endpoint with no marks.
    ///   - tool: The operation tool of the `mcpServers` tool.
    /// - Returns: The marks.
    static func marks(of group: GraphQLCatalogGroup, tool: any OperationDescribing) -> GraphQLFieldMarks {
        let derived = GraphQLToolFieldMarks.derivedMarks(of: group, tool: tool, operations: markOperations)
        let roots = derived.merging(GraphQLToolFieldMarks.readMarks(of: readFields)) { group, _ in group }
        return GraphQLFieldMarks(GraphQLToolFieldMarks.addingReads(otherReadOperations, tool: tool, to: roots))
    }

    /// The group of this endpoint, with the marks of the endpoint
    /// (``fieldMarks``) and the name hints of ``groupNameHints``.
    public var catalogGroup: GraphQLCatalogGroup {
        groupNameHints.applied(to: group(marks: fieldMarks))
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

    /// The schema of the endpoint, which the gate at its door checks each document against: the schema that the
    /// process built one time (``MCPServersGraphAPI/builtSchema``), so the gate builds no schema for a call.
    static let gateSchema = GraphQLGateSchema.package(named: endpointName, built: MCPServersGraphAPI.builtSchema)

    /// The name hints of the group and of each endpoint, from the noun
    /// table of the `mcpServers` tool (``GroupNameHints``). They read only
    /// the static SDL, marks and table, so they are the same for each
    /// registry, and the process makes them one time, as
    /// ``endpointFieldMarks``.
    static let endpointNameHints = describedNameHints(marks: endpointFieldMarks)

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

    /// The group of this endpoint, with some marks. The group gives this
    /// endpoint for each session, because the host has one list of servers.
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The group.
    func group(marks: GraphQLFieldMarks) -> GraphQLCatalogGroup {
        Self.group(marks: marks, endpoint: { [self] _ in self })
    }

    /// The group `mcpServers`, of the form `catalog`, with some marks, over an
    /// endpoint resolver.
    ///
    /// The standard fields come from the noun table ``MCPServerNames/server``
    /// and the columns: `list`, `show`, `search`, `diagnostics`, `cursor`,
    /// `add`, `update`, `trash`, `restore` and `emptyTrash`. A server has no `enable` and no
    /// `disable` field: `update(input: { id, enabled })` turns it on and off.
    /// The feed is `mcpServersChanged`. The texts of the group are the
    /// generated texts. The SDL of the group is the static ``sdl``.
    ///
    /// - Parameters:
    ///   - marks: The marks of the group.
    ///   - endpoint: Gives the endpoint of the group for the id of a session,
    ///     or for `nil`.
    /// - Returns: The group.
    static func group(
        marks: GraphQLFieldMarks, endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint
    ) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: endpointName,
            owner: groupOwner,
            noun: MCPServerNames.server,
            scope: endpointScope,
            sdl: sdl,
            standardFields: GraphQLCatalogGroup.standardFields(
                of: MCPServerNames.server, columns: catalogColumns, endpointFields: catalogEndpointFields),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: endpointName),
            fieldMarks: marks,
            endpoint: endpoint)
    }
}
