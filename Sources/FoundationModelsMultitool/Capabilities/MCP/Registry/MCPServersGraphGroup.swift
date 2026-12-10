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

    /// The root fields of the endpoint that read and run no operation of the
    /// tool, each as `Type.field`: the cursor of the newest change. Each one
    /// gets a mark with no operation.
    static let readFields = ["Query.cursor"]

    /// The marks of each endpoint and of its group (``marks(of:tool:)``). The
    /// marks read only the static declarations of the operations of the
    /// `mcpServers` tool and the static shape of the group, so they are the
    /// same for each registry, and the process builds them one time, over an
    /// empty registry in memory. The build makes one endpoint and one tool
    /// over that registry, and then releases them. `MCPServersTool.init` and
    /// `MCPServersGraph.init` must never read ``fieldMarks``: a read during
    /// this build enters the build again and stops the process. The marks
    /// approve no change: they run no operation.
    static let endpointFieldMarks: GraphQLFieldMarks = {
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage())
        let tool = GraphQLToolFieldMarks.describingTool {
            try MCPServersTool(registry: registry, approve: { _ in false })
        }
        return marks(of: endpoint(of: registry).group(marks: .none), tool: tool)
    }()

    /// The marks of the endpoint and of its group: the marks that the group
    /// derives from the operations of the `mcpServers` tool
    /// (`GraphQLCatalogGroup.derivedFieldMarks(tool:operations:selections:personOnly:parentOnly:)`,
    /// with ``markOperations`` and the standard selections of Extras), and the
    /// marks of ``readFields``.
    ///
    /// - Parameters:
    ///   - group: The group of the endpoint with no marks.
    ///   - tool: The operation tool of the `mcpServers` tool.
    /// - Returns: The marks.
    static func marks(of group: GraphQLCatalogGroup, tool: any OperationDescribing) -> GraphQLFieldMarks {
        let derived = GraphQLToolFieldMarks.derivedMarks(of: group, tool: tool, operations: markOperations)
        return GraphQLFieldMarks(derived.merging(GraphQLToolFieldMarks.readMarks(of: readFields)) { group, _ in group })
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

    /// The schema of the endpoint that the gate at its door checks each document against (``endpointGateSchema``).
    var gateSchema: GraphQLGateSchema {
        Self.endpointGateSchema
    }

    /// The schema of each endpoint, built one time (`GraphQLGateSchema(endpoint:)`), so the gate builds no schema
    /// for a call. The SDL of the endpoint is static, the same for each registry, so the process builds it one time,
    /// over an empty registry in memory, as ``endpointNameHints``.
    static let endpointGateSchema = GraphQLGateSchema(
        endpoint: endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage())))

    /// The name hints of the group and of each endpoint, from the noun
    /// table of the `mcpServers` tool (``GroupNameHints``). They read only
    /// the static SDL, marks and table, so they are the same for each
    /// registry, and the process makes them one time, over an empty registry
    /// in memory, as ``endpointFieldMarks``.
    static let endpointNameHints = GroupNameHints(
        of: endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage())).group(marks: endpointFieldMarks))

    /// The group of this endpoint, of the form `catalog`, with some marks.
    ///
    /// The standard fields come from the noun table ``MCPServerNames/server``
    /// and the columns: `list`, `show`, `search`, `diagnostics`, `cursor`,
    /// `add`, `update`, `trash`, `restore` and `emptyTrash`. A server has no `enable` and no
    /// `disable` field: `update(input: { id, enabled })` turns it on and off.
    /// The feed is `mcpServersChanged`. The texts of the group are the
    /// generated texts. The host gives the registry of the endpoint, and the
    /// SDL of the group is the static ``sdl``. The group gives this endpoint
    /// for each session, because the host has one list of servers.
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The group.
    func group(marks: GraphQLFieldMarks) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: Self.endpointName,
            owner: Self.groupOwner,
            noun: MCPServerNames.server,
            scope: scope,
            sdl: Self.sdl,
            standardFields: GraphQLCatalogGroup.standardFields(
                of: MCPServerNames.server, columns: Self.catalogColumns, endpointFields: Self.catalogEndpointFields),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: Self.endpointName),
            fieldMarks: marks,
            endpoint: { [self] _ in self })
    }
}
