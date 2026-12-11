// `MCPServersGraph` — the `mcpServers` GraphQL endpoint: the MCP servers of
// the host for the clients of the host, one item at a time, over the same
// `MCPServerRegistry` that the `mcpServers` tool changes.
//
// Each client and the agent read and change the servers: there is one kind of
// connection, and a client with a valid token has full access. Only a person
// on a device of the user (a viewer with the trust `.userDevice`) gives a
// secret value: a call with no viewer (a model) or with an `.external` viewer
// that gives one gets `SECRET_VALUE_REFUSED` (the user's D100 (d)). A secret
// value of a mutation goes only to the Keychain port of the registry, and each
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

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    static let schemaVersion = "3"

    /// The version of the schema (``schemaVersion``).
    public let version = schemaVersion

    /// The input field of the secret header values of `addMCPServer` and `updateMCPServer`.
    static let headerSecretsField = "headerSecrets"

    /// The input field of the secret env values of `addMCPServer` and `updateMCPServer`.
    static let envSecretsField = "envSecrets"

    /// The input fields that take a secret value. Only a person gives them: each door refuses them from a model
    /// (``ModelSecretValueCheck``).
    static let secretValueFields: Set = [headerSecretsField, envSecretsField]

    /// The mutation that adds a server. Its input takes the fields of a secret value.
    static let addServerMutation = "addMCPServer"

    /// The mutation that changes a server. Its input takes the fields of a secret value.
    static let updateServerMutation = "updateMCPServer"

    /// The argument of ``addServerMutation`` and ``updateServerMutation`` that holds the input object.
    static let mutationInputArgument = "input"

    /// The mutations whose input takes the fields of a secret value (``secretValueFields``). The paths of
    /// ``SecretArgumentPaths`` come from these names.
    static let secretValueMutations = [addServerMutation, updateServerMutation]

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

    /// The marks of the fields: the marks of the group `mcpServers`
    /// (``endpointFieldMarks``). The gate reads them, and the group gives the
    /// same.
    public var fieldMarks: GraphQLFieldMarks {
        Self.endpointFieldMarks
    }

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

    /// The schema that runs the documents, so that the gate reads each default as the resolver gets it.
    public var executableSchema: GraphQLSchema? {
        try? MCPServersGraphAPI.builtSchema.get().schema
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

    /// The SDL of the schema that the process built one time (``MCPServersGraphAPI/builtSchema``), or the error of
    /// that build.
    static var builtSDL: Result<String, any Error> {
        GraphQLCatalogGroup.sdl(of: MCPServersGraphAPI.builtSchema)
    }

    /// Runs a query or a mutation.
    ///
    /// The gate runs at the door for each call, and its denial is final
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:gateSchema:)``):
    /// a mutation of a call with no viewer and no `ToolContext` has no known
    /// origin, and gives `UNKNOWN_CALLER`; a document that does not parse,
    /// does not validate or cannot run never reaches the engine. A wrong
    /// name gets its correction with the real name of a name hint of the
    /// endpoint (``nameHints``).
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
        return try await gatedRun(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: hints,
            gateSchema: Self.gateSchema
        ) {
            try await api().respond(
                to: query, variables: variables, operationName: operationName, nameHints: hints,
                formattedWith: .sortedKeys, context: context(of: viewer))
        }
    }

    /// Runs a subscription.
    ///
    /// The gate runs at the door first, and its denial is final
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:gateSchema:)``):
    /// a denied document gives one response with the denial, and the stream
    /// ends with no run of the engine.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation to run.
    ///   - viewer: The client that makes the call, or `nil` for the agent. The
    ///     gate at the door reads it.
    /// - Returns: The stream of the JSON responses.
    /// - Throws: An error of the engine.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        let hints = nameHints
        return try await gatedFeed(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: hints,
            gateSchema: Self.gateSchema
        ) {
            try await api().subscribe(
                to: query, variables: variables, operationName: operationName, nameHints: hints,
                formattedWith: .sortedKeys, context: context(of: viewer))
        }
    }

    /// The context of one call.
    ///
    /// - Parameter viewer: The client of the call, or `nil` for the agent.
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
    let log: IDChangeLog

    /// The client of the call, or `nil` for the agent. A change of the agent gives a notice for the person.
    let viewer: GraphQLViewer?

    /// Notes a change of a server for the person (D78 (c)) after it is written. A change of a client, the person's
    /// own change, gives no notice.
    ///
    /// - Parameters:
    ///   - entry: The server after the change, or the server that the change deleted.
    ///   - kind: What the change did.
    func noteChange(of entry: MCPServerEntry, as kind: PersonNotice.Kind) {
        ResolverNotices.noteModelChange(viewer: viewer, entry.personNotice(as: kind))
    }

    /// Refuses the secret values of a call that may not give one (the user's D100 (d)): a call with no viewer, that
    /// is, of a model, and a call of a viewer with the trust `.external`
    /// (``ModelSecretValueCheck/mayGiveSecretValue(_:)``). A person on a device of the user gives a secret value in
    /// the Settings scene of the app. A model names the secret in the `mcpServers`
    /// tool, and the user gives the value, or it gives the `keychain:` reference of a stored secret. The check comes
    /// before each other step of the mutation, so the value goes to no Keychain item, no stored server, no notice
    /// and no error text.
    ///
    /// - Parameter secrets: The secret value of each key of the input.
    /// - Throws: ``MCPServersRefusal/secretValueRefused`` for a call that may not give a secret value and gives one.
    func refuseSecretValuesOfAnUntrustedCall(_ secrets: [MCPSecretKey: String]) throws(MCPServersRefusal) {
        guard ModelSecretValueCheck.mayGiveSecretValue(viewer) || secrets.isEmpty else {
            throw .secretValueRefused
        }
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
    /// - Throws: The error of the cursor of the log.
    func cursor(context: MCPServersGraphContext, arguments _: NoArguments) async throws -> String {
        try await context.log.cursor(for: .trusted)
    }

    /// Resolves `Mutation.addMCPServer`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The new server.
    /// - Throws: `SECRET_VALUE_REFUSED` for a secret value of a call with no
    ///   viewer or an `.external` viewer, a coded refusal of the registry, and an error of the
    ///   storage.
    func addMCPServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphMutationArguments<MCPServersGraphAddInput>
    ) async throws -> MCPServersGraphServer {
        try await context.coded {
            let input = arguments.input
            let secrets = mcpServersGraphSecrets(headers: input.headerSecrets, env: input.envSecrets)
            try context.refuseSecretValuesOfAnUntrustedCall(secrets)
            let entry = try await context.registry.add(try input.entry(), secrets: secrets)
            context.noteChange(of: entry, as: .added)
            return try await context.server(entry)
        }
    }

    /// Resolves `Mutation.updateMCPServer`. `enabled` true on a server that
    /// is on writes nothing, and starts a new connect where the connection
    /// faulted or disconnected. `enabled` false disconnects the server in each
    /// live session that has it.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input.
    /// - Returns: The server after the change.
    /// - Throws: `SECRET_VALUE_REFUSED` for a secret value of a call with no
    ///   viewer or an `.external` viewer, a coded refusal of the registry, and an error of the
    ///   storage.
    func updateMCPServer(
        context: MCPServersGraphContext, arguments: MCPServersGraphMutationArguments<MCPServersGraphUpdateInput>
    ) async throws -> MCPServersGraphServer {
        try await context.coded {
            let input = arguments.input
            let secrets = mcpServersGraphSecrets(headers: input.headerSecrets, env: input.envSecrets)
            try context.refuseSecretValuesOfAnUntrustedCall(secrets)
            let entry = try await context.registry.update(named: input.id, with: input.update, secrets: secrets)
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
        await context.log.changes(after: arguments.after, for: .trusted)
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
