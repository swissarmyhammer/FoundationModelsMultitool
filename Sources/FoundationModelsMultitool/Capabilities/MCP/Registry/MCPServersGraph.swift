// `MCPServersGraph` — the `mcpServers` GraphQL endpoint: the MCP servers of
// the host for the clients of the host, one item at a time, over the same
// `MCPServerRegistry` that the `mcpServers` tool changes.
//
// Each client and the agent read and change the servers: there is one kind of
// connection, and a client with a valid token has full access. A secret is a
// `keychain:<name>` reference in a header or an env value: the config names a
// Keychain item and never holds the value.

import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL
import Synchronization

/// The `mcpServers` GraphQL endpoint over one ``MCPServerRegistry``.
public final class MCPServersGraph: GraphQLEndpoint {
    /// The name of the endpoint.
    public static let endpointName = "mcpServers"

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    static let schemaVersion = "4"

    /// The version of the schema (``schemaVersion``).
    public let version = schemaVersion

    /// The mutation that adds a server.
    static let addServerMutation = "addMCPServer"

    /// The mutation that changes a server.
    static let updateServerMutation = "updateMCPServer"

    /// The argument of ``addServerMutation`` and ``updateServerMutation`` that holds the input object.
    static let mutationInputArgument = "input"

    /// The scope: the host has one list of MCP servers.
    static let endpointScope = GraphQLEndpointScope.server

    /// The scope of the endpoint (``endpointScope``).
    public let scope = endpointScope

    /// The registry.
    let registry: MCPServerRegistry

    /// The change log, which the changes of the registry and of the
    /// connections feed. A change names the ids to read again. Its key is the
    /// name of a server (``IDChangeLog``): it keeps the newest change of each
    /// server, and no count.
    private let log: IDChangeLog

    /// The tasks that feed the change log.
    private let feeds: [Task<Void, Never>]

    /// Asks the user to approve an add, or a change of the transport of a server. The first is
    /// ``MCPServersTool/askTheUser``; ``endpoint(of:approve:)`` gives another.
    private let approver = Mutex<MCPServerApprover>(MCPServersTool.askTheUser)

    /// Makes the endpoint of a registry. The endpoint subscribes to the
    /// changes of the registry and of its connections before it returns.
    ///
    /// - Parameter registry: The registry.
    private init(registry: MCPServerRegistry) {
        self.registry = registry
        let changes = registry.changes()
        let connectionChanges = registry.connections.changes()
        let log = IDChangeLog()
        self.log = log
        feeds = [
            Task {
                for await change in changes {
                    await log.append(Self.ids(of: change))
                }
            },
            Task {
                for await name in connectionChanges {
                    await log.append(ChangedIDs(changed: [name]))
                }
            },
        ]
    }

    deinit {
        for feed in feeds {
            feed.cancel()
        }
    }

    /// The ids of a change of the registry: a change means "read again".
    /// A rename removes the old id and changes the new one.
    ///
    /// - Parameter change: The change.
    /// - Returns: The ids.
    static func ids(of change: MCPServerChange) -> ChangedIDs {
        switch change {
        case .added(let entry):
            ChangedIDs(added: [entry.name])
        case .updated(let entry, let previousName) where previousName != entry.name:
            ChangedIDs(changed: [entry.name], removed: [previousName])
        case .updated(let entry, _):
            ChangedIDs(changed: [entry.name])
        case .removed(let entry):
            ChangedIDs(removed: [entry.name])
        }
    }

    /// The one endpoint of a registry, with the approver that its mutations ask from now on. Each call for the same
    /// registry gives the same endpoint while it lives, so each client reads one change log.
    ///
    /// - Parameters:
    ///   - registry: The registry.
    ///   - approve: Asks the user to approve an add, or a change of the command, the args, the env, the url or
    ///     the headers, as the `mcpServers` tool asks.
    /// - Returns: The endpoint.
    public static func endpoint(of registry: MCPServerRegistry, approve: @escaping MCPServerApprover)
        -> MCPServersGraph
    {
        let endpoint = endpoint(of: registry)
        endpoint.approver.withLock { $0 = approve }
        return endpoint
    }

    /// The one endpoint of a registry, with the approver that it has. Each call for the same registry gives the
    /// same endpoint while it lives, so each client reads one change log.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The endpoint.
    public static func endpoint(of registry: MCPServerRegistry) -> MCPServersGraph {
        let key = ObjectIdentifier(registry)
        return endpoints.withLock { endpoints in
            endpoints = endpoints.filter { $0.value.endpoint != nil }
            if let endpoint = endpoints[key]?.endpoint {
                return endpoint
            }
            let endpoint = MCPServersGraph(registry: registry)
            endpoints[key] = WeakEndpoint(endpoint: endpoint)
            return endpoint
        }
    }

    /// The SDL of the schema: ``sdl``.
    public var schema: String {
        Self.sdl
    }

    /// The static SDL of the schema. It needs no registry, thus a host reads
    /// it with no store (the group ``catalogGroup``).
    public static var sdl: String {
        schemaText
    }

    /// The schema that the process built one time in Swift (``MCPServersGraphAPI/builtSchema``), or the error of that
    /// build.
    static var builtGraphQLSchema: Result<GraphQLSchema, any Error> {
        MCPServersGraphAPI.builtSchema.map(\.schema)
    }

    /// Runs a query or a mutation.
    ///
    /// A document that the engine cannot read without a crash gets the coded refusal of ``GraphQLDocumentDoor`` from
    /// `respond`. A wrong name gets its correction with the real name of a name hint of the endpoint (``nameHints``).
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation to run.
    ///   - viewer: The client of the call, or `nil` for the agent. Each
    ///     known caller has full access.
    /// - Returns: The JSON response.
    /// - Throws: An error of the engine.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        let hints = nameHints
        return try await api().respond(
            to: query, variables: variables, operationName: operationName, nameHints: hints,
            formattedWith: .sortedKeys, context: context(of: viewer))
    }

    /// Runs a subscription.
    ///
    /// A document that the engine cannot read without a crash gives one response with the coded refusal of
    /// ``GraphQLDocumentDoor``, and the stream ends with no run of the engine.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation to run.
    ///   - viewer: The client that makes the call, or `nil` for the agent.
    /// - Returns: The stream of the JSON responses.
    /// - Throws: An error of the engine.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        let hints = nameHints
        return try await api().subscribe(
            to: query, variables: variables, operationName: operationName, nameHints: hints,
            formattedWith: .sortedKeys, context: context(of: viewer))
    }

    /// The context of one call.
    ///
    /// - Parameter viewer: The client of the call, or `nil` for the agent.
    /// - Returns: The context.
    private func context(of viewer: GraphQLViewer?) -> MCPServersGraphContext {
        MCPServersGraphContext(
            changes: MCPServersToolContext(registry: registry, approve: approver.withLock { $0 }), log: log,
            viewer: viewer)
    }

    /// The engine.
    ///
    /// - Returns: The engine.
    /// - Throws: The error of the schema build.
    private func api() throws -> MCPServersGraphAPI {
        MCPServersGraphAPI(schema: try MCPServersGraphAPI.builtSchema.get())
    }

    /// A weak reference to an endpoint.
    private struct WeakEndpoint {
        /// The endpoint.
        weak var endpoint: MCPServersGraph?
    }

    /// The live endpoint of each registry.
    private static let endpoints = Mutex<[ObjectIdentifier: WeakEndpoint]>([:])
}

// MARK: - Context and resolver

/// The context of one call of the `mcpServers` endpoint.
struct MCPServersGraphContext: GraphQLRunContext {
    /// The warnings of the call.
    let warnings = ResponseWarnings()

    /// The one path of an add and of an edit, which the operations of the `mcpServers` tool take too: the
    /// registry and the approver of the endpoint.
    let changes: MCPServersToolContext

    /// The change log of the endpoint.
    let log: IDChangeLog

    /// The registry.
    var registry: MCPServerRegistry {
        changes.registry
    }

    /// The client of the call, or `nil` for the agent. A change of the agent gives a notice for the person.
    let viewer: GraphQLViewer?

    /// Who makes the changes of the call: the agent with no viewer, and else the person.
    var caller: MCPServerChangeCaller {
        MCPServerChangeCaller(viewer: viewer)
    }

    /// Notes a change of a server for the person (D78 (c)) after it is written. A change of a client, the person's
    /// own change, gives no notice.
    ///
    /// - Parameters:
    ///   - entry: The server after the change, or the server that the change deleted.
    ///   - kind: What the change did.
    func noteChange(of entry: MCPServerEntry, as kind: PersonNotice.Kind) {
        ResolverNotices.noteModelChange(viewer: viewer, entry.personNotice(as: kind))
    }

    /// Runs work, with each refusal of the registry as a coded error.
    ///
    /// - Parameter work: The work.
    /// - Returns: The result of the work.
    /// - Throws: The coded error of a refusal, and each other error.
    func coded<Result>(_ work: () async throws -> Result) async throws -> Result {
        do {
            return try await work()
        } catch let error as MCPServerRegistryError {
            throw MCPServersRefusal.coded(error)
        }
    }

    /// The server of an entry, with its connections and its findings.
    ///
    /// - Parameter entry: The entry.
    /// - Returns: The server.
    /// - Throws: An error of the storage.
    func server(_ entry: MCPServerEntry) async throws -> MCPServersGraphServer {
        try await MCPServersGraphServer.servers(of: [entry], in: registry)[0]
    }
}

/// The resolvers of the root fields of the `mcpServers` endpoint.
struct MCPServersGraphResolver: Sendable {
    /// Resolves `Query.mcpServers`: one page of the servers that match the
    /// filter. The filter `is:trashed` gives the records of the Trash.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The page and the filter.
    /// - Returns: The page.
    /// - Throws: `INVALID_CURSOR` or `INVALID_PAGE_SIZE` for a page that is not valid, `INVALID_QUERY`
    ///   for a filter that does not parse, and an error of the storage.
    func mcpServers(
        context: MCPServersGraphContext, arguments: MCPServersGraphListArguments
    ) async throws -> MCPServersGraphPage {
        try await context.coded {
            let page = try MCPServerList.page(
                of: try await context.registry.list(), trashed: try await context.registry.trashed(),
                filter: arguments.filter, limit: arguments.first, cursor: arguments.after)
            return MCPServersGraphPage(
                items: try await MCPServersGraphServer.servers(of: page.items, in: context.registry),
                nextCursor: page.nextCursor, unknownKeys: page.unknownKeys, total: page.total)
        }
    }

    /// Resolves `Query.mcpServer(id:)`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The id of the server.
    /// - Returns: The server, or `nil` when no server has the id.
    /// - Throws: An error of the storage.
    func mcpServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphIDArguments
    ) async throws -> MCPServersGraphServer? {
        try await context.coded {
            guard let entry = try await context.registry.server(named: arguments.id) else {
                return nil
            }
            return try await context.server(entry)
        }
    }

    /// Resolves `Query.searchMCPServers`: one page of a search.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The query, the filter and the page.
    /// - Returns: The page.
    /// - Throws: `INVALID_QUERY`, `INVALID_CURSOR` or `INVALID_PAGE_SIZE` for a search that is not
    ///   valid, and an error of the storage.
    func searchMCPServers(
        context: MCPServersGraphContext, arguments: MCPServersGraphSearchArguments
    ) async throws -> MCPServersGraphSearchPage {
        try await context.coded {
            let page = try await MCPServerSearch.page(
                in: context.registry, query: arguments.query, filter: arguments.filter, limit: arguments.first,
                cursor: arguments.after)
            let servers = try await MCPServersGraphServer.servers(of: page.items, in: context.registry)
            return MCPServersGraphSearchPage(
                rows: page.rows, items: servers.map { MCPServersGraphSearchItem(item: $0, snippets: []) },
                nextCursor: page.nextCursor, unknownKeys: page.unknownKeys, total: page.total)
        }
    }

    /// Resolves `Query.diagnostics`: the findings of the stored servers.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The findings.
    /// - Throws: An error of the storage.
    func diagnostics(context: MCPServersGraphContext, arguments _: NoArguments) async throws -> [CatalogDiagnostic] {
        try await context.coded { try await context.registry.diagnostics() }
    }

    /// Resolves `Query.cursor`: the cursor of the newest change.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The cursor.
    func cursor(context: MCPServersGraphContext, arguments _: NoArguments) async -> String {
        await context.log.cursor
    }

    /// Resolves `Mutation.addMCPServer`. An add of the agent (no viewer) waits for the user to approve the server,
    /// as `add mcp server` does; an add of a client is the person's own change and asks nothing.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The new server.
    /// - Throws: A coded refusal of the registry, `MCP_SERVER_CHANGE_DECLINED` when the user declines, and an
    ///   error of the storage.
    func addMCPServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphMutationArguments<MCPServersGraphAddInput>
    ) async throws -> MCPServersGraphServer {
        try await context.coded {
            let entry = try await context.changes.add(try arguments.input.entry(), by: context.caller)
            context.noteChange(of: entry, as: .added)
            return try await context.server(entry)
        }
    }

    /// Resolves `Mutation.updateMCPServer`. `enabled` true on a server that
    /// is on writes nothing, and starts a new connect where the connection
    /// faulted or disconnected. `enabled` false disconnects the server in each
    /// live session that has it. A change of the agent (no viewer) of the command, the args, the env, the url or
    /// the headers asks the user first, as `edit mcp server` does; a change of a client is the person's own change and asks nothing.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The server after the change.
    /// - Throws: A coded refusal of the registry, `MCP_SERVER_CHANGE_DECLINED` when the user declines, and an
    ///   error of the storage.
    func updateMCPServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphMutationArguments<MCPServersGraphUpdateInput>
    ) async throws -> MCPServersGraphServer {
        try await context.coded {
            let input = arguments.input
            let entry = try await context.changes.edit(named: input.id, with: input.update, by: context.caller).entry
            context.noteChange(of: entry, as: input.noticeKind)
            return try await context.server(entry)
        }
    }

    /// Resolves `Mutation.trashMCPServer`, at the time of the clock of the
    /// registry. The server is disconnected in each live session that has it.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The server in the Trash, with its `trashID` and its
    ///   `trashedAt`.
    /// - Throws: `NOT_FOUND` for an unknown id, `MCP_SERVERS_UNAVAILABLE` for
    ///   a host with no Trash, and an error of the storage.
    func trashMCPServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphMutationArguments<MCPServersGraphTrashInput>
    ) async throws -> MCPServersGraphServer? {
        try await context.coded {
            let record = try await context.registry.trash(
                named: arguments.input.id.text, at: context.registry.now())
            context.noteChange(of: record.item, as: .movedToTrash)
            return MCPServersGraphServer(record.item, trash: record)
        }
    }

    /// Resolves `Mutation.restoreMCPServer`. A server that is on starts a
    /// new connect in each live session where it is disconnected.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The live server.
    /// - Throws: `NOT_FOUND` when no record fits, `MCP_SERVER_EXISTS` when a
    ///   live server has the id, `MCP_SERVERS_UNAVAILABLE` for a host with no
    ///   Trash, and an error of the storage.
    func restoreMCPServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphMutationArguments<MCPServersGraphRestoreInput>
    ) async throws -> MCPServersGraphServer? {
        try await context.coded {
            let input = arguments.input
            let entry = try await context.registry.restore(named: input.id.text, trashID: input.trashID?.text)
            context.noteChange(of: entry, as: .putBack)
            return try await context.server(entry)
        }
    }

    /// Resolves `Mutation.emptyTrash`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input. The input `{}` deletes each record.
    /// - Returns: The count and the trash ids of the deleted records.
    /// - Throws: `NOT_FOUND` for an id that selects no record, and an error of
    ///   the storage.
    func emptyTrash(
        context: MCPServersGraphContext, arguments: MCPServersGraphMutationArguments<MCPServersGraphEmptyTrashInput>
    ) async throws -> MCPServersGraphEmptyTrashPayload? {
        try await context.coded {
            let deleted = try await context.registry.emptyTrash(ids: arguments.input.ids?.map(\.text))
            for record in deleted {
                context.noteChange(of: record.item, as: .deletedForGood)
            }
            return MCPServersGraphEmptyTrashPayload(deleted)
        }
    }

    /// Resolves `Subscription.changes`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The cursor.
    /// - Returns: The changes after the cursor.
    func changes(
        context: MCPServersGraphContext, arguments: MCPServersGraphChangesArguments
    ) async -> IDChangeLog.Changes {
        await context.log.changes(after: arguments.after)
    }
}

extension MCPServerEntry {
    /// The noun of a server in the text of a notice for the person.
    static let noticeNoun = "MCP server"

    /// The notice for the person (D78 (c)) of a model's change of this server. The `mcpServers` endpoint and the
    /// `mcpServers` tool give the same notice.
    ///
    /// - Parameter kind: What the change did.
    /// - Returns: The notice, with the name of the server as its id and its name.
    func personNotice(as kind: PersonNotice.Kind) -> PersonNotice {
        PersonNotice(noun: Self.noticeNoun, itemID: name, itemName: name, kind: kind)
    }
}
