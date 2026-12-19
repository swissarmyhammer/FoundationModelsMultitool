// `MCPServerRegistry` — the item API over the MCP servers of the host: list,
// get, add, update, trash, restore and switch one server at a time, with no rewrite
// of the whole list by a client (the user: "C R U D each ... MCP server, not
// rewrite a whole list").
//
// The registry holds no copy of the servers. Each change reads the storage
// of the host, changes one server, checks the rules, and saves. Thus a change
// of another writer between two changes stays. Each change that saves gives
// one `MCPServerChange` to each subscriber of `changes()`, with the server
// after the change, so a client can update one row. A refused change saves
// nothing and gives no change.
//
// The Trash is the settings form of Extras (`docs/SHARED-SURFACES.md`, "The
// Trash", form 2): `TrashList` has the rules, and a storage that adopts
// `TrashStorage` keeps the records. A trash gives the change `removed`, a
// restore gives `added`, and an empty of the Trash gives no change. Through
// the port of the live sessions (`MCPServerConnections`), a trash disconnects
// the server in each running session, as a disable does, and a restore
// connects it again only when the server is on.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Synchronization

/// A change of one field or more of one MCP server. A field that is
/// ``FieldChange/keep`` does not change.
///
/// A `command`, `args` or `env` belongs to the stdio transport, and a `url`
/// or `headers` belongs to the http transport. A `command` changes an http
/// server to a stdio server, and a `url` changes a stdio server to an http
/// server. The other keys of the new transport start empty unless the change
/// gives them.
public struct MCPServerUpdate: Equatable, Sendable {
    /// The change of the name.
    public var name: FieldChange<String>

    /// The change of the stdio command.
    public var command: FieldChange<String>

    /// The change of the stdio arguments.
    public var args: FieldChange<[String]>

    /// The change of the stdio env. A new env replaces the whole env.
    public var env: FieldChange<[String: String]>

    /// The change of the http url.
    public var url: FieldChange<String>

    /// The change of the http headers. New headers replace all headers.
    public var headers: FieldChange<[String: String]>

    /// The change of the switch.
    public var enabled: FieldChange<Bool>

    /// The change of the full list of the tags.
    public var tags: FieldChange<[String]>

    /// The tags to add, after ``tags``.
    public var addTags: [String]

    /// The tags to remove, after ``tags``. A tag in ``addTags`` and in this
    /// list, by its `TagKey`, is refused.
    public var removeTags: [String]

    /// Makes a change.
    ///
    /// - Parameters:
    ///   - name: The change of the name.
    ///   - command: The change of the stdio command.
    ///   - args: The change of the stdio arguments.
    ///   - env: The change of the stdio env.
    ///   - url: The change of the http url.
    ///   - headers: The change of the http headers.
    ///   - enabled: The change of the switch.
    ///   - tags: The change of the full list of the tags.
    ///   - addTags: The tags to add.
    ///   - removeTags: The tags to remove.
    public init(
        name: FieldChange<String> = .keep, command: FieldChange<String> = .keep, args: FieldChange<[String]> = .keep,
        env: FieldChange<[String: String]> = .keep, url: FieldChange<String> = .keep,
        headers: FieldChange<[String: String]> = .keep, enabled: FieldChange<Bool> = .keep,
        tags: FieldChange<[String]> = .keep, addTags: [String] = [], removeTags: [String] = []
    ) {
        self.tags = tags
        self.addTags = addTags
        self.removeTags = removeTags
        self.name = name
        self.command = command
        self.args = args
        self.env = env
        self.url = url
        self.headers = headers
        self.enabled = enabled
    }

    /// True when the change gives a field of the transport — a command, args,
    /// env, url or headers: a change of the program that the host runs, of the
    /// env that it runs it with, of the server that it reaches, or of the
    /// secrets that it sends there.
    public var changesTransport: Bool {
        givesStdioKeys || givesHTTPKeys
    }

    /// True when the change gives a key of the stdio transport.
    private var givesStdioKeys: Bool {
        command.isSet || args.isSet || env.isSet
    }

    /// True when the change gives a key of the http transport.
    private var givesHTTPKeys: Bool {
        url.isSet || headers.isSet
    }

    /// `entry` with this change.
    ///
    /// - Parameter entry: The server before the change.
    /// - Returns: The server after the change.
    /// - Throws: `TagEditError` (`INVALID_TAGS`) of `CatalogTags.edit` for a
    ///   tag in ``addTags`` and in ``removeTags`` by its `TagKey`, or an empty
    ///   tag in ``tags``, ``addTags`` or ``removeTags``;
    ///   ``MCPServerRegistryError/conflictingTransport(server:)`` when the
    ///   change gives keys of two transports, or keys of the other transport
    ///   with no command or url to change to it.
    func applied(to entry: MCPServerEntry) throws -> MCPServerEntry {
        let tagEdit = try CatalogTags.edit(add: addTags, remove: removeTags)
        let stdioKeys = givesStdioKeys
        let httpKeys = givesHTTPKeys
        guard !(stdioKeys && httpKeys) else {
            throw MCPServerRegistryError.conflictingTransport(server: entry.name)
        }
        var changed = entry
        changed.name = name.resolved(keeping: entry.name)
        changed.enabled = enabled.resolved(keeping: entry.enabled)
        // The tags change on the entry that the update loaded, so two callers do not lose a change.
        let fullTags = try tags.map(MCPServerEntry.checkedTags).resolved(keeping: entry.tags)
        changed.tags = MCPServerEntry.normalized(tagEdit.applied(to: fullTags))
        switch entry.transport {
        case .stdio(let oldCommand, let oldArgs, let oldEnv):
            if httpKeys {
                guard case .set(let url) = url else {
                    throw MCPServerRegistryError.conflictingTransport(server: entry.name)
                }
                changed.transport = .http(url: url, headers: headers.resolved(keeping: [:]))
            } else {
                changed.transport = .stdio(
                    command: command.resolved(keeping: oldCommand), args: args.resolved(keeping: oldArgs),
                    env: env.resolved(keeping: oldEnv))
            }
        case .http(let oldURL, let oldHeaders):
            if stdioKeys {
                guard case .set(let command) = command else {
                    throw MCPServerRegistryError.conflictingTransport(server: entry.name)
                }
                changed.transport = .stdio(
                    command: command, args: args.resolved(keeping: []), env: env.resolved(keeping: [:]))
            } else {
                changed.transport = .http(
                    url: url.resolved(keeping: oldURL), headers: headers.resolved(keeping: oldHeaders))
            }
        }
        return changed
    }
}

/// One change of the MCP servers. Each case carries the server, so a client
/// updates one row with no new read.
public enum MCPServerChange: Equatable, Sendable {
    /// A new server, or a server that a restore put back from the Trash.
    case added(MCPServerEntry)

    /// A changed server: its fields after the change, and its name before
    /// the change, which differs after a rename.
    case updated(MCPServerEntry, previousName: String)

    /// A server that went to the Trash, as it was before the trash.
    case removed(MCPServerEntry)

    /// The server of the change.
    public var entry: MCPServerEntry {
        switch self {
        case .added(let entry), .updated(let entry, _), .removed(let entry): entry
        }
    }
}

/// The MCP servers of a host, changed one at a time.
public actor MCPServerRegistry {
    /// The rule of a server name, for the text of a refusal.
    ///
    /// The rule has no length: the MCP schema gives none for the name of a
    /// server (`Implementation.name`), and the name is the noun of its tools,
    /// `tools.<name>`, which has no length either.
    public static let nameRule =
        "A name has 1 or more characters: lower-case letters, digits, - and _. The first character is a letter."

    /// The storage of the host.
    private let storage: any MCPServerStorage

    /// The names that the host keeps for its own tools.
    private let reservedNames: Set<String>

    /// The live connections of the servers in the sessions of the host.
    nonisolated let connections: any MCPServerConnections

    /// True when the host gave a port of live sessions, so that a switch
    /// changes the sessions that run now; false for
    /// ``NoMCPServerConnections``.
    nonisolated var hasLiveSessions: Bool {
        !(connections is NoMCPServerConnections)
    }

    /// True when the port of the host connects a server with its new
    /// settings after an edit (``MCPServerConnections/connectsWithNewSettings``).
    nonisolated var connectsWithNewSettings: Bool {
        connections.connectsWithNewSettings
    }

    /// True when the host can start the program of a stdio server: false in
    /// the `sandboxed` mode of the tools, where no program starts.
    private let canRunPrograms: Bool

    /// Gives the time of a trash. The host reads its clock here, and a test
    /// gives a fixed time.
    nonisolated let now: @Sendable () -> Date

    /// The subscribers of ``changes()``.
    private let subscribers = Mutex<[UUID: AsyncStream<MCPServerChange>.Continuation]>([:])

    /// The one searcher of the servers (`MCPServerSearch`). It is kept, and each search
    /// (``searchPage(query:filter:first:after:)``) first updates it to the stored servers; an
    /// update with no changed server does nothing.
    ///
    /// The servers have a Trash, so the searcher has the noun of the list
    /// operation (`nouns:`). A search that asks for the Trash gets
    /// `INVALID_QUERY` with the corrective of FoundationModelsExtras
    /// (`Trash.searchCorrective(nouns:)`). The corrective tells the caller to
    /// use `list mcp servers` with `is:trashed`.
    private let searcher = MetadataSearcher<MCPServerMetadata>(
        items: [], mode: .retrieval, nouns: ListMCPServers.noun)

    /// Makes a registry over the storage of a host.
    ///
    /// - Parameters:
    ///   - storage: The storage.
    ///   - reservedNames: The names that the host keeps for its own tools,
    ///     for example `files` and `shell`. A server cannot have one.
    ///   - connections: The live connections of the servers in the sessions
    ///     of the host. The default has no live session.
    ///   - canRunPrograms: True when the host can start the program of a
    ///     stdio server. Give false in the `sandboxed` mode: each stdio server
    ///     then has the diagnostic `STDIO_UNAVAILABLE`. The default is true.
    ///   - now: Gives the time of a trash of the tool and of the endpoint.
    ///     The default reads the clock of the system.
    public init(
        storage: any MCPServerStorage, reservedNames: Set<String> = [],
        connections: any MCPServerConnections = NoMCPServerConnections(), canRunPrograms: Bool = true,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.now = now
        self.canRunPrograms = canRunPrograms
        self.storage = storage
        self.reservedNames = reservedNames
        self.connections = connections
    }

    // MARK: - Read

    /// The servers, in their stored order.
    ///
    /// - Returns: The servers.
    /// - Throws: An error of the storage.
    public func list() async throws -> [MCPServerEntry] {
        try await storage.loadServers()
    }

    /// The server with the name.
    ///
    /// - Parameter name: The name.
    /// - Returns: The server, or `nil` when no server has the name.
    /// - Throws: An error of the storage.
    public func server(named name: String) async throws -> MCPServerEntry? {
        try await storage.loadServers().first { $0.name == name }
    }

    // MARK: - Search

    /// One page of a search of the stored servers, with the one searcher.
    ///
    /// The searches run one at a time: each one reads the list, updates the
    /// searcher to it and searches, so a search never uses an older list than
    /// a search before it. A change of the list does not wait for a search.
    ///
    /// - Parameters:
    ///   - query: The query.
    ///   - filter: A query that only tests, or `nil` for none.
    ///   - first: The most servers, or `nil` for the size of `ListPaging`.
    ///   - after: The cursor of the page before, or `nil`.
    /// - Returns: The page of the registry search.
    /// - Throws: The errors of `MetadataSearcher.searchPage` (`INVALID_CURSOR`,
    ///   `INVALID_PAGE_SIZE`, and `INVALID_QUERY` with the Trash corrective for
    ///   a query or a filter that asks for the Trash) and an error of the
    ///   storage.
    func searchPage(
        query: FoundationModelsMetadataRegistry.SearchQuery, filter: FoundationModelsMetadataRegistry.SearchQuery?,
        first: Int?, after: String?
    ) async throws -> Page<SearchHit<MCPServerMetadata>> {
        try await oneAtATime(in: .search) {
            let servers = try await self.list()
            await self.searcher.update(items: servers.map(MCPServerMetadata.init))
            return try await self.searcher.searchPage(
                query: query, filter: filter, first: first, after: after, list: PageList(MCPServerSearch.name),
                snippet: nil)
        }
    }

    // MARK: - Change

    /// The last change of the stored list, which the next change waits for.
    private var lastChange: Task<Void, Never>?

    /// The last search, which the next search waits for.
    private var lastSearch: Task<Void, Never>?

    /// A chain of work that runs one at a time.
    private enum Chain {
        /// The changes of the stored list.
        case change

        /// The searches: each one reads the list, updates the searcher and searches.
        case search
    }

    /// Runs one change of the stored list after the change before it ends.
    ///
    /// A change loads the list, changes it and saves it, with an `await` at
    /// each step, and an actor runs another call at each `await`. Thus two
    /// changes that run at the same time can each save their own copy, and
    /// one change is lost. This function puts the changes in a chain.
    ///
    /// The searches have a chain of their own for the same reason: a search
    /// reads the list, updates the one searcher and searches, with an `await`
    /// at each step, so two searches at the same time could update the
    /// searcher in the wrong order. A change does not wait for a search.
    ///
    /// - Parameters:
    ///   - chain: The chain of the work. The default is the changes.
    ///   - work: The work.
    /// - Returns: What `work` gives.
    /// - Throws: What `work` throws. A cancel of the caller cancels its
    ///   work when the work did not start yet.
    private func oneAtATime<Value: Sendable>(
        in chain: Chain = .change, _ work: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let previous = chain == .change ? lastChange : lastSearch
        let current = Task {
            await previous?.value
            try Task.checkCancellation()
            return try await work()
        }
        let tail = Task { _ = try? await current.value }
        switch chain {
        case .change: lastChange = tail
        case .search: lastSearch = tail
        }
        return try await withTaskCancellationHandler {
            try await current.value
        } onCancel: {
            current.cancel()
        }
    }

    /// Adds a server after the other servers.
    ///
    /// - Parameter entry: The server.
    /// - Returns: The server.
    /// - Throws: ``MCPServerRegistryError`` for a server that breaks a rule
    ///   or that has the name of another server, and each error of the
    ///   storage.
    @discardableResult
    public func add(_ entry: MCPServerEntry) async throws -> MCPServerEntry {
        try check(entry)
        return try await oneAtATime { try await self.addNow(entry) }
    }

    /// Adds a server after the other servers, when `approval` lets it. The rules and the name are checked before
    /// `approval`, so a server that the registry refuses asks nothing. `approval` runs out of the chain of the
    /// changes: another change does not wait for it. The save checks the name again, against the list as it is
    /// then, because another writer can add a server with the name while `approval` runs.
    ///
    /// - Parameters:
    ///   - entry: The server.
    ///   - approval: Throws when the add must not happen.
    /// - Returns: The server.
    /// - Throws: What ``add(_:)`` throws, and what `approval` throws.
    func add(
        _ entry: MCPServerEntry, after approval: @Sendable (MCPServerEntry) async throws -> Void
    ) async throws -> MCPServerEntry {
        try check(entry)
        try Self.refuseTakenName(of: entry, in: try await storage.loadServers())
        try await approval(entry)
        return try await oneAtATime { try await self.addNow(entry) }
    }

    /// The work of ``add(_:)``, which ``oneAtATime(_:)`` runs, for a server whose rules are checked: the name is
    /// checked against the stored list.
    ///
    /// - Parameter entry: The server.
    /// - Returns: The server.
    /// - Throws: What ``add(_:)`` throws.
    private func addNow(_ entry: MCPServerEntry) async throws -> MCPServerEntry {
        var servers = try await storage.loadServers()
        try Self.refuseTakenName(of: entry, in: servers)
        servers.append(entry)
        try await storage.saveServers(servers)
        publish(.added(entry))
        return entry
    }

    /// Changes the given fields of one server, in its place.
    ///
    /// A change that gives the server as it is writes nothing and gives no
    /// change. A change with `enabled` true starts a new connect in each live
    /// session where the connection is faulted or disconnected
    /// (``MCPServerConnections/reconnect(_:)``), also for a server that is
    /// on. A change with `enabled` false disconnects the server in each live
    /// session that has it, and returns when each connection is closed
    /// (``MCPServerConnections/disconnect(_:refusing:)``). A change of the
    /// transport gives the new settings to each live session first
    /// (``MCPServerConnections/edit(_:to:)``). The live sessions know the
    /// server by the name that it had before the change.
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - update: The change.
    /// - Returns: The server after the change.
    /// - Throws: ``MCPServerRegistryError`` for an unknown server, a change
    ///   that breaks a rule, or a new name that another server has;
    ///   `TagEditError` (`INVALID_TAGS`) for a tag change that is not valid;
    ///   and each error of the storage.
    @discardableResult
    public func update(named name: String, with update: MCPServerUpdate) async throws -> MCPServerEntry {
        try await edit(named: name, with: update).entry
    }

    /// The result of one change: the server after it, and whether the
    /// change gave the live sessions new settings.
    struct Edit: Sendable {
        /// The server after the change.
        let entry: MCPServerEntry

        /// True when the change gave the server a new transport, so the
        /// registry called ``MCPServerConnections/edit(_:to:)``.
        let givesNewSettings: Bool
    }

    /// Changes one server as ``update(named:with:)`` does, and also tells if
    /// the change gave the server new settings.
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - update: The change.
    /// - Returns: The server after the change, and whether it has new
    ///   settings.
    /// - Throws: What ``update(named:with:)`` throws.
    func edit(named name: String, with update: MCPServerUpdate) async throws -> Edit {
        try await oneAtATime {
            let servers = try await self.storage.loadServers()
            return try await self.save(update, at: try Self.index(of: name, in: servers), of: servers)
        }
    }

    /// Changes one server as ``edit(named:with:)`` does, when `approval` lets it. The server after the change is
    /// built and checked before `approval`, so a change that the registry refuses asks nothing, and `approval`
    /// gets that server. `approval` runs out of the chain of the changes: another change does not wait for it.
    /// The save, in the chain, checks that the stored server is still the server that the change was built from:
    /// when another writer changed or removed it while `approval` ran, the save refuses, so the saved server is
    /// always the server that `approval` let.
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - update: The change.
    ///   - approval: Gets the server after the change, and throws when the change must not happen.
    /// - Returns: The server after the change, and whether it has new settings.
    /// - Throws: What ``update(named:with:)`` throws, what `approval` throws, and
    ///   ``MCPServerRegistryError/changedWhileDeciding(_:)`` when the stored server changed during `approval`.
    func edit(
        named name: String, with update: MCPServerUpdate,
        after approval: @Sendable (MCPServerEntry) async throws -> Void
    ) async throws -> Edit {
        let servers = try await storage.loadServers()
        let stored = servers[try Self.index(of: name, in: servers)]
        let changed = try update.applied(to: stored)
        try check(changed, replacing: name, in: servers)
        try await approval(changed)
        return try await oneAtATime {
            let current = try await self.storage.loadServers()
            guard let index = current.firstIndex(where: { $0.name == name }), current[index] == stored else {
                throw MCPServerRegistryError.changedWhileDeciding(name)
            }
            return try await self.save(update, at: index, of: current)
        }
    }

    /// The save of one change, which ``oneAtATime(_:)`` runs: the change of the server at `index` of the stored
    /// list, checked, saved and given to the live sessions.
    ///
    /// - Parameters:
    ///   - update: The change.
    ///   - index: The index of the server in `servers`.
    ///   - servers: The stored servers, as the chain loaded them.
    /// - Returns: The server after the change, and whether it has new
    ///   settings.
    /// - Throws: What ``update(named:with:)`` throws.
    private func save(_ update: MCPServerUpdate, at index: Int, of servers: [MCPServerEntry]) async throws -> Edit {
        var servers = servers
        let old = servers[index]
        let name = old.name
        let changed = try update.applied(to: old)
        try check(changed, replacing: name, in: servers)
        if changed != old {
            servers[index] = changed
            try await storage.saveServers(servers)
            publish(.updated(changed, previousName: name))
        }
        let givesNewSettings = changed.transport != old.transport
        if givesNewSettings {
            await connections.edit(name, to: changed)
        }
        switch update.enabled {
        case .set(true):
            await connections.reconnect(name)
        case .set(false):
            await connections.disconnect(name, refusing: MCPServerDisabledRefusal(server: changed.name))
        case .keep:
            break
        }
        return Edit(entry: changed, givesNewSettings: givesNewSettings)
    }

    /// Adds tags to one server. A tag that the server has stays one time.
    ///
    /// - Parameters:
    ///   - tags: The tags to add.
    ///   - name: The name of the server.
    /// - Returns: The server after the change.
    /// - Throws: ``MCPServerRegistryError/unknownServer(_:)``, `TagEditError`
    ///   (`INVALID_TAGS`) for an empty tag, and each error of the storage.
    @discardableResult
    public func tag(_ tags: [String], named name: String) async throws -> MCPServerEntry {
        try await update(named: name, with: MCPServerUpdate(addTags: tags))
    }

    /// Removes the named tags from one server. A tag that the server does
    /// not have changes nothing.
    ///
    /// - Parameters:
    ///   - tags: The tags to remove.
    ///   - name: The name of the server.
    /// - Returns: The server after the change.
    /// - Throws: ``MCPServerRegistryError/unknownServer(_:)``, `TagEditError`
    ///   (`INVALID_TAGS`) for an empty tag, and each error of the storage.
    @discardableResult
    public func untag(_ tags: [String], named name: String) async throws -> MCPServerEntry {
        try await update(named: name, with: MCPServerUpdate(removeTags: tags))
    }

    // MARK: - Diagnostics

    /// The findings of the stored servers: each rule that a server breaks.
    /// A person can edit the settings file by hand, so a stored server can
    /// break a rule that a change of the registry checks.
    ///
    /// - Returns: The findings, in the stored order of the servers.
    /// - Throws: An error of the storage.
    public func diagnostics() async throws -> [CatalogDiagnostic] {
        let undecodable = try await storage.undecodableEntries().map(MCPServerFinding.undecodable)
        let findings = try await storage.loadServers().flatMap { entry in
            [ruleFinding(of: entry), stdioFinding(of: entry)].compactMap(\.self)
        }
        return undecodable + findings
    }

    /// The finding of the first rule that a stored server breaks.
    ///
    /// - Parameter entry: The server.
    /// - Returns: The diagnostic, or `nil` when the server breaks no rule.
    private func ruleFinding(of entry: MCPServerEntry) -> CatalogDiagnostic? {
        do {
            try check(entry)
            return nil
        } catch {
            return MCPServerFinding(error).diagnostic(of: entry.name)
        }
    }

    /// The finding of a stdio server in a host that cannot start a program.
    ///
    /// - Parameter entry: The server.
    /// - Returns: The diagnostic, or `nil` when the host can start the
    ///   program or the server has a url.
    private func stdioFinding(of entry: MCPServerEntry) -> CatalogDiagnostic? {
        guard !canRunPrograms, case .stdio = entry.transport else {
            return nil
        }
        return MCPServerFinding.stdioUnavailable(entry.name)
    }

    // MARK: - Connections

    /// The live connections of one server, one for each live session that
    /// has it.
    ///
    /// - Parameter name: The name of the server.
    /// - Returns: The connections.
    public nonisolated func connections(of name: String) async -> [MCPServerConnection] {
        await connections.connections(of: name)
    }

    /// Refuses a new server whose name a stored server has.
    ///
    /// - Parameters:
    ///   - entry: The new server.
    ///   - servers: The stored servers.
    /// - Throws: ``MCPServerRegistryError/duplicateName(_:)``.
    private static func refuseTakenName(
        of entry: MCPServerEntry, in servers: [MCPServerEntry]
    ) throws(MCPServerRegistryError) {
        guard !servers.contains(where: { $0.name == entry.name }) else {
            throw .duplicateName(entry.name)
        }
    }

    // MARK: - The Trash

    /// The storage as a Trash, or `nil` when the storage of the host does not
    /// adopt `TrashStorage`.
    private var trashStorage: (any TrashStorage<MCPServerEntry>)? {
        storage as? any TrashStorage<MCPServerEntry>
    }

    /// The records of the Trash, the newest first (`Trash.isNewer(_:than:)`).
    ///
    /// - Returns: The records. A storage with no Trash gives none.
    /// - Throws: An error of the storage.
    public func trashed() async throws -> [TrashedItem<MCPServerEntry>] {
        guard let trashStorage else {
            return []
        }
        return try await trashStorage.loadTrash().sorted { Trash.isNewer($0.trashID, than: $1.trashID) }
    }

    /// Moves one live server to the Trash. Nothing is deleted: each trash
    /// makes a new record with its own trash id, also for a name that is in
    /// the Trash already. The live list and the Trash change in one write.
    ///
    /// Then the server is disconnected in each live session that has it, as
    /// for a disable, and the call returns when each connection is closed
    /// (``MCPServerConnections/trash(_:trashID:refusing:)``). A later call of
    /// one of its tools is refused with
    /// ``MCPServerDisabledRefusal/trashedCode``, and no new connect connects
    /// it again until a restore of this record.
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - date: The time of the trash. The host gives it, so a test needs no
    ///     clock.
    /// - Returns: The new record.
    /// - Throws: ``MCPServerRegistryError/noTrash`` for a storage with no
    ///   Trash, ``MCPServerRegistryError/unknownServer(_:)`` when no live
    ///   server has the name, and each error of the storage. Nothing changes
    ///   when the call throws.
    @discardableResult
    public func trash(named name: String, at date: Date) async throws -> TrashedItem<MCPServerEntry> {
        let trashStorage = try requireTrash()
        return try await oneAtATime {
            var list = try await self.trashList(in: trashStorage)
            let record: TrashedItem<MCPServerEntry>
            do throws(TrashError) {
                record = try list.trash(id: name, at: date)
            } catch {
                throw Self.registryError(of: error, missing: MCPServerRegistryError.unknownServer)
            }
            try await trashStorage.save(live: list.live, trash: list.records)
            await self.publish(.removed(record.item))
            await self.connections.trash(
                record.item.name, trashID: record.trashID,
                refusing: MCPServerDisabledRefusal(server: record.item.name, cause: .trashed))
            return record
        }
    }

    /// Puts one server back from the Trash, at its old index, clamped to the
    /// end of the live list.
    ///
    /// Then the live sessions get back the servers that the trash of this
    /// record disconnected (``MCPServerConnections/restore(_:trashID:enabled:)``):
    /// a server that is on starts a new connect, and a server that is off
    /// stays disconnected, and a later call of one of its tools is refused
    /// with ``MCPServerDisabledRefusal/disabledCode``. A server whose settings
    /// an edit took away, on or off, gets no connect, and a call of one of
    /// its tools is refused with ``MCPServerDisabledRefusal/editedCode``. A
    /// server that the trash of another record disconnected does not change.
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - trashID: The record to put back, or `nil` for the newest record of
    ///     the name.
    /// - Returns: The server in the live list.
    /// - Throws: ``MCPServerRegistryError/noTrash`` for a storage with no
    ///   Trash, ``MCPServerRegistryError/liveNameTaken(_:)`` when a live
    ///   server has the name, ``MCPServerRegistryError/notInTrash(_:)`` when no
    ///   record fits, another ``MCPServerRegistryError`` for a server that
    ///   breaks a rule of the registry now (for example a name that the host
    ///   keeps), and each error of the storage. Nothing changes when the call
    ///   throws.
    @discardableResult
    public func restore(named name: String, trashID: String? = nil) async throws -> MCPServerEntry {
        let trashStorage = try requireTrash()
        try Self.requireASCII([name, trashID].compactMap { $0 })
        return try await oneAtATime {
            var list = try await self.trashList(in: trashStorage)
            let records = list.records
            let entry: MCPServerEntry
            do throws(TrashError) {
                entry = try list.restore(id: name, trashID: trashID)
            } catch {
                throw Self.registryError(of: error, missing: MCPServerRegistryError.notInTrash)
            }
            // A restore is an add: the rules of the host can have changed since the trash.
            try await self.check(entry)
            try await trashStorage.save(live: list.live, trash: list.records)
            await self.publish(.added(entry))
            if let restored = Self.removedRecord(from: records, in: list) {
                await self.connections.restore(entry.name, trashID: restored.trashID, enabled: entry.enabled)
            }
            return entry
        }
    }

    /// The record that a restore took out of the Trash: the one record of
    /// the Trash before the restore that the Trash after it does not have.
    ///
    /// - Parameters:
    ///   - records: The records of the Trash before the restore.
    ///   - list: The lists after the restore.
    /// - Returns: The record, or `nil` when no record left.
    private static func removedRecord(
        from records: [TrashedItem<MCPServerEntry>], in list: TrashList<MCPServerEntry>
    ) -> TrashedItem<MCPServerEntry>? {
        let kept = Set(list.records.map(\.trashID))
        return records.first { !kept.contains($0.trashID) }
    }

    /// Deletes records of the Trash for good. It is the only call that
    /// deletes a server for good. The live list does not change, so the
    /// subscribers get no change. The live sessions do not change either: the
    /// trash disconnected each server of a record already, and only a restore
    /// connects one again.
    ///
    /// - Parameter ids: Names and trash ids: a name selects each record of
    ///   that server, and a trash id selects one record. `nil` selects each
    ///   record.
    /// - Returns: The deleted records, the newest first.
    /// - Throws: ``MCPServerRegistryError/noTrash`` for a storage with no
    ///   Trash, ``MCPServerRegistryError/notInTrash(_:)`` for an id that
    ///   selects no record, and each error of the storage. Nothing changes
    ///   when the call throws.
    @discardableResult
    public func emptyTrash(ids: [String]? = nil) async throws -> [TrashedItem<MCPServerEntry>] {
        let trashStorage = try requireTrash()
        try Self.requireASCII(ids ?? [])
        return try await oneAtATime {
            var list = try await self.trashList(in: trashStorage)
            let deleted: [TrashedItem<MCPServerEntry>]
            do throws(TrashError) {
                deleted = try list.empty(ids: ids)
            } catch {
                throw Self.registryError(of: error, missing: MCPServerRegistryError.notInTrash)
            }
            if !deleted.isEmpty {
                try await trashStorage.save(live: nil, trash: list.records)
            }
            return deleted.sorted { Trash.isNewer($0.trashID, than: $1.trashID) }
        }
    }

    /// Refuses an id of the Trash that is not ASCII. Each name and each trash
    /// id is ASCII, and `TrashList` compares ids as Swift does, so the Kelvin
    /// sign would select the record of a `K` that a rule of the host did not
    /// see.
    ///
    /// - Parameter ids: The names and trash ids of a call.
    /// - Throws: ``MCPServerRegistryError/notInTrash(_:)`` for the first id
    ///   that is not ASCII.
    private static func requireASCII(_ ids: [String]) throws(MCPServerRegistryError) {
        if let id = ids.first(where: { !$0.isASCIIText }) {
            throw .notInTrash(id)
        }
    }

    /// The storage as a Trash.
    ///
    /// - Returns: The storage.
    /// - Throws: ``MCPServerRegistryError/noTrash`` for a storage with no
    ///   Trash.
    private func requireTrash() throws(MCPServerRegistryError) -> any TrashStorage<MCPServerEntry> {
        guard let trashStorage else {
            throw .noTrash
        }
        return trashStorage
    }

    /// The live list and the Trash of the storage, with the rules of
    /// `TrashList`.
    ///
    /// - Parameter trashStorage: The storage, as a Trash.
    /// - Returns: The lists.
    /// - Throws: An error of the storage.
    private func trashList(
        in trashStorage: any TrashStorage<MCPServerEntry>
    ) async throws -> TrashList<MCPServerEntry> {
        TrashList(live: try await storage.loadServers(), records: try await trashStorage.loadTrash(), id: { $0.name })
    }

    /// The error of the registry for an error of `TrashList`.
    ///
    /// - Parameters:
    ///   - error: The error of `TrashList`.
    ///   - missing: The error for an id that `TrashList` did not find.
    /// - Returns: ``MCPServerRegistryError/liveNameTaken(_:)`` for a live
    ///   name, the error of `missing` for an id that is not found, and the
    ///   error itself for each other case.
    private static func registryError(
        of error: TrashError, missing: (String) -> MCPServerRegistryError
    ) -> any Error {
        switch error {
        case .exists(let name): MCPServerRegistryError.liveNameTaken(name)
        case .notFound(let id): missing(id)
        case .readOnlyLayer, .io: error
        }
    }

    /// Turns one server on or off.
    ///
    /// - Parameters:
    ///   - enabled: True to turn it on.
    ///   - name: The name of the server.
    /// - Returns: The server after the change.
    /// - Throws: ``MCPServerRegistryError/unknownServer(_:)``, and each error
    ///   of the storage.
    @discardableResult
    public func setEnabled(_ enabled: Bool, named name: String) async throws -> MCPServerEntry {
        try await update(named: name, with: MCPServerUpdate(enabled: .set(enabled)))
    }

    // MARK: - Changes

    /// A new stream of the changes after this call. The stream ends when the
    /// subscriber stops it. The call is not isolated, so the subscriber gets
    /// each change that starts after the call returns.
    ///
    /// - Returns: The stream.
    public nonisolated func changes() -> AsyncStream<MCPServerChange> {
        let (stream, continuation) = AsyncStream.makeStream(of: MCPServerChange.self)
        let id = UUID()
        subscribers.withLock { $0[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            _ = self?.subscribers.withLock { $0.removeValue(forKey: id) }
        }
        return stream
    }

    /// Gives a change to each subscriber.
    ///
    /// - Parameter change: The change.
    private func publish(_ change: MCPServerChange) {
        for continuation in subscribers.withLock({ Array($0.values) }) {
            continuation.yield(change)
        }
    }

    // MARK: - Rules

    /// Checks a changed server against the rules and the other servers.
    ///
    /// - Parameters:
    ///   - entry: The server after the change.
    ///   - name: The name of the server before the change.
    ///   - servers: The stored servers.
    /// - Throws: ``MCPServerRegistryError`` for a refusal.
    private func check(
        _ entry: MCPServerEntry, replacing name: String, in servers: [MCPServerEntry]
    ) throws(MCPServerRegistryError) {
        try check(entry)
        if entry.name != name {
            try Self.refuseTakenName(of: entry, in: servers)
        }
    }

    /// The index of the server with the name.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - servers: The servers.
    /// - Returns: The index.
    /// - Throws: ``MCPServerRegistryError/unknownServer(_:)``.
    private static func index(of name: String, in servers: [MCPServerEntry]) throws(MCPServerRegistryError) -> Int {
        guard let index = servers.firstIndex(where: { $0.name == name }) else {
            throw .unknownServer(name)
        }
        return index
    }

    /// Checks each rule of a server.
    ///
    /// - Parameter entry: The server.
    /// - Throws: ``MCPServerRegistryError`` for the first rule that the
    ///   server breaks.
    private func check(_ entry: MCPServerEntry) throws(MCPServerRegistryError) {
        guard Self.isValidName(entry.name) else {
            throw .invalidName(entry.name)
        }
        guard !reservedNames.contains(entry.name) else {
            throw .reservedName(entry.name)
        }
        switch entry.transport {
        case .stdio(let command, _, _):
            guard command.hasPrefix("/") else {
                throw .relativeCommand(server: entry.name, command: command)
            }
        case .http(let url, let headers):
            guard Self.isWebURL(url) else {
                throw .invalidURL(server: entry.name, url: url)
            }
            if let header = headers.keys.sorted().first(where: { !MCPKeychainReference.isReference(headers[$0] ?? "") }) {
                throw .literalSecret(server: entry.name, header: header)
            }
        }
    }

    /// Tells if a name obeys ``nameRule``.
    ///
    /// - Parameter name: The name.
    /// - Returns: True for a valid name.
    static func isValidName(_ name: String) -> Bool {
        let letters: ClosedRange<Unicode.Scalar> = "a"..."z"
        let digits: ClosedRange<Unicode.Scalar> = "0"..."9"
        guard let first = name.unicodeScalars.first, letters.contains(first) else {
            return false
        }
        return name.unicodeScalars.allSatisfy { letters.contains($0) || digits.contains($0) || $0 == "-" || $0 == "_" }
    }

    /// Tells if a text is an http or https url with a host.
    ///
    /// - Parameter text: The text.
    /// - Returns: True for a web url.
    static func isWebURL(_ text: String) -> Bool {
        guard let components = URLComponents(string: text), let scheme = components.scheme?.lowercased(),
            let host = components.host, !host.isEmpty
        else {
            return false
        }
        return scheme == "http" || scheme == "https"
    }
}
