// `MCPServersGraph` — the `mcpServers` GraphQL endpoint: the MCP servers of
// the host for the clients of the host, one item at a time, over the same
// `MCPServerRegistry` that the `mcpServers` tool changes.
//
// A device of the user and the agent read and change the servers. An external
// client reads none (`UNTRUSTED_CLIENT`), because an env value, an argument or
// a url can hold a token, and each mutation refuses it with
// `EXTERNAL_CLIENT_READ_ONLY`, as each catalog mutation does. A secret value
// of a mutation goes only to the Keychain port of the registry, and each
// response shows only the `keychain:` reference.

import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL
import Synchronization

/// The `mcpServers` GraphQL endpoint over one ``MCPServerRegistry``.
public final class MCPServersGraph: GraphQLEndpoint {
    /// The name of the endpoint.
    public static let endpointName = "mcpServers"

    /// The most changes that the change log keeps.
    static let changeLogCapacity = 256

    /// The name rules: the aliases of ``MCPServerNames``, which the
    /// `mcpServers` tool reads too.
    static let rules = GraphQLNameRules(nouns: MCPServerNames.tables)

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    public let version = "2"

    /// The scope: the host has one list of MCP servers.
    public let scope = GraphQLEndpointScope.server

    /// The registry.
    let registry: MCPServerRegistry

    /// The change log, which the changes of the registry and of the
    /// connections feed. A change names the ids to read again.
    private let log: ChangeLog<ChangedIDs>

    /// The tasks that feed the change log.
    private let feeds: [Task<Void, Never>]

    /// Makes the endpoint of a registry. The endpoint subscribes to the
    /// changes of the registry and of its connections before it returns.
    ///
    /// - Parameter registry: The registry.
    private init(registry: MCPServerRegistry) {
        self.registry = registry
        let changes = registry.changes()
        let connectionChanges = registry.connections.changes()
        let log = ChangeLog<ChangedIDs>(capacity: Self.changeLogCapacity)
        self.log = log
        feeds = [
            Task {
                for await change in changes {
                    _ = await log.append(Self.ids(of: change))
                }
            },
            Task {
                for await name in connectionChanges {
                    _ = await log.append(ChangedIDs(changed: [name]))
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

    /// The one endpoint of a registry. Each call for the same registry gives
    /// the same endpoint while it lives, so each client reads one change log.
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
        switch MCPServersGraphAPI.builtSchema {
        case .success(let built): printSchema(schema: built.schema)
        case .failure: ""
        }
    }

    /// Runs a query or a mutation.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation to run.
    ///   - viewer: The client of the call, or `nil` for the agent.
    /// - Returns: The JSON response.
    /// - Throws: An error of the engine.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        try await api().respond(
            to: query, variables: variables, operationName: operationName, rules: Self.rules,
            formattedWith: .sortedKeys, context: context(of: viewer))
    }

    /// Runs a subscription.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation to run.
    ///   - viewer: The client of the call, or `nil` for the agent.
    /// - Returns: The stream of the JSON responses.
    /// - Throws: An error of the engine.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await api().subscribe(
            to: query, variables: variables, operationName: operationName, rules: Self.rules,
            formattedWith: .sortedKeys, context: context(of: viewer))
    }

    /// The context of one call.
    ///
    /// - Parameter viewer: The client of the call.
    /// - Returns: The context.
    private func context(of viewer: GraphQLViewer?) -> MCPServersGraphContext {
        MCPServersGraphContext(registry: registry, log: log, viewer: viewer)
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

    /// The registry.
    let registry: MCPServerRegistry

    /// The change log of the endpoint.
    let log: ChangeLog<ChangedIDs>

    /// The client of the call, or `nil` for the agent.
    let viewer: GraphQLViewer?

    /// Checks that the client of the call may read the servers.
    ///
    /// - Throws: ``MCPServersRefusal`` with `UNTRUSTED_CLIENT` for an
    ///   external client.
    func requireTrusted() throws {
        guard viewer?.trust != .external else {
            throw MCPServersRefusal(kind: .untrustedClient, message: MCPServersRefusal.untrustedText)
        }
    }

    /// Runs the work of a read, with each refusal of the registry and of a
    /// page as a coded error.
    ///
    /// - Parameter work: The work.
    /// - Returns: The result of the work.
    /// - Throws: `UNTRUSTED_CLIENT` for an external client, the coded error of
    ///   a refusal, and each other error.
    func trusted<Result>(_ work: () async throws -> Result) async throws -> Result {
        try requireTrusted()
        return try await coded(work)
    }

    /// Runs the work of a mutation, with each refusal of the registry as a
    /// coded error.
    ///
    /// - Parameter work: The work.
    /// - Returns: The result of the work.
    /// - Throws: `EXTERNAL_CLIENT_READ_ONLY` for an external client, before
    ///   the input is read; the coded error of a refusal, and each other error.
    func mutation<Result>(_ work: () async throws -> Result) async throws -> Result {
        try GraphQLViewer.requireMutationAccess(for: viewer)
        return try await coded(work)
    }

    /// Runs work, with each refusal of the registry as a coded error.
    ///
    /// - Parameter work: The work.
    /// - Returns: The result of the work.
    /// - Throws: The coded error of a refusal, and each other error.
    private func coded<Result>(_ work: () async throws -> Result) async throws -> Result {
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
    /// filter.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The page and the filter.
    /// - Returns: The page.
    /// - Throws: `UNTRUSTED_CLIENT` for an external client, `INVALID_CURSOR`
    ///   or `INVALID_PAGE_SIZE` for a page that is not valid, `INVALID_QUERY`
    ///   for a filter that does not parse, and an error of the storage.
    func mcpServers(
        context: MCPServersGraphContext, arguments: MCPServersGraphListArguments
    ) async throws -> MCPServersGraphPage {
        try await context.trusted {
            let page = try MCPServerList.page(
                of: try await context.registry.list(), filter: arguments.filter, limit: arguments.first,
                cursor: arguments.after)
            return MCPServersGraphPage(
                items: try await MCPServersGraphServer.servers(of: page.items, in: context.registry),
                nextCursor: page.nextCursor, unknownKeys: page.unknownKeys)
        }
    }

    /// Resolves `Query.mcpServer(id:)`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The id of the server.
    /// - Returns: The server, or `nil` when no server has the id.
    /// - Throws: `UNTRUSTED_CLIENT` for an external client, and an error of
    ///   the storage.
    func mcpServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphIDArguments
    ) async throws -> MCPServersGraphServer? {
        try await context.trusted {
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
    ///   - arguments: The query and the page.
    /// - Returns: The page.
    /// - Throws: `UNTRUSTED_CLIENT` for an external client, `INVALID_QUERY`,
    ///   `INVALID_CURSOR` or `INVALID_PAGE_SIZE` for a search that is not
    ///   valid, and an error of the storage.
    func searchMCPServers(
        context: MCPServersGraphContext, arguments: MCPServersGraphSearchArguments
    ) async throws -> MCPServersGraphSearchPage {
        try await context.trusted {
            let page = try await MCPServerSearch.page(
                of: try await context.registry.list(), query: arguments.query, limit: arguments.first,
                cursor: arguments.after)
            let servers = try await MCPServersGraphServer.servers(of: page.items, in: context.registry)
            return MCPServersGraphSearchPage(
                items: servers.map { MCPServersGraphSearchItem(item: $0, snippets: []) },
                nextCursor: page.nextCursor, unknownKeys: page.unknownKeys)
        }
    }

    /// Resolves `Query.diagnostics`: the findings of the stored servers.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The findings.
    /// - Throws: `UNTRUSTED_CLIENT` for an external client, and an error of
    ///   the storage.
    func diagnostics(context: MCPServersGraphContext, arguments _: NoArguments) async throws -> [CatalogDiagnostic] {
        try await context.trusted { try await context.registry.diagnostics() }
    }

    /// Resolves `Query.cursor`: the cursor of the newest change.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The cursor.
    /// - Throws: `UNTRUSTED_CLIENT` for an external client.
    func cursor(context: MCPServersGraphContext, arguments _: NoArguments) async throws -> String {
        try context.requireTrusted()
        return await context.log.cursor
    }

    /// Resolves `Mutation.addMCPServer`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The new server.
    /// - Throws: `EXTERNAL_CLIENT_READ_ONLY` for an external client, a coded
    ///   refusal of the registry, and an error of the storage.
    func addMCPServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphMutationArguments<MCPServersGraphAddInput>
    ) async throws -> MCPServersGraphServer {
        try await context.mutation {
            let input = arguments.input
            let secrets = mcpServersGraphSecrets(headers: input.headerSecrets, env: input.envSecrets)
            return try await context.server(try await context.registry.add(try input.entry(), secrets: secrets))
        }
    }

    /// Resolves `Mutation.updateMCPServer`. `enabled` true on a server that
    /// is on writes nothing, and starts a new connect where the connection
    /// faulted or disconnected.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The server after the change.
    /// - Throws: `EXTERNAL_CLIENT_READ_ONLY` for an external client, a coded
    ///   refusal of the registry, and an error of the storage.
    func updateMCPServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphMutationArguments<MCPServersGraphUpdateInput>
    ) async throws -> MCPServersGraphServer {
        try await context.mutation {
            let input = arguments.input
            let secrets = mcpServersGraphSecrets(headers: input.headerSecrets, env: input.envSecrets)
            return try await context.server(
                try await context.registry.update(named: input.id, with: input.update, secrets: secrets))
        }
    }

    /// Resolves `Mutation.removeMCPServer`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The id, and no item after the remove.
    /// - Throws: `EXTERNAL_CLIENT_READ_ONLY` for an external client, `NOT_FOUND`
    ///   for an unknown id, and an error of the storage.
    func removeMCPServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphMutationArguments<MCPServersGraphRemoveInput>
    ) async throws -> MCPServersGraphRemovePayload {
        try await context.mutation {
            MCPServersGraphRemovePayload(id: try await context.registry.remove(named: arguments.input.id).name)
        }
    }

    /// Resolves `Subscription.changes`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The cursor.
    /// - Returns: The changes after the cursor.
    /// - Throws: `UNTRUSTED_CLIENT` for an external client.
    func changes(
        context: MCPServersGraphContext, arguments: MCPServersGraphChangesArguments
    ) async throws -> ChangeLog<ChangedIDs>.Changes {
        try context.requireTrusted()
        return await context.log.changes(after: arguments.after)
    }
}
