// `MCPServerRegistry` — the item API over the MCP servers of the host: list,
// get, add, update, remove and switch one server at a time, with no rewrite
// of the whole list by a client (the user: "C R U D each ... MCP server, not
// rewrite a whole list").
//
// The registry holds no copy of the servers. Each change reads the storage
// of the host, changes one server, checks the rules, and saves. Thus a change
// of another writer between two changes stays. Each change that saves gives
// one `MCPServerChange` to each subscriber of `changes()`, with the server
// after the change, so a client can update one row. A refused change saves
// nothing and gives no change.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Synchronization

/// A change of one field or more of one MCP server. A field that is `nil`
/// does not change.
///
/// A `command`, `args` or `env` belongs to the stdio transport, and a `url`
/// or `headers` belongs to the http transport. A `command` changes an http
/// server to a stdio server, and a `url` changes a stdio server to an http
/// server. The other keys of the new transport start empty unless the change
/// gives them.
public struct MCPServerUpdate: Equatable, Sendable {
    /// The new name, or `nil`.
    public var name: String?

    /// The new stdio command, or `nil`.
    public var command: String?

    /// The new stdio arguments, or `nil`.
    public var args: [String]?

    /// The new stdio env, or `nil`. It replaces the whole env.
    public var env: [String: String]?

    /// The new http url, or `nil`.
    public var url: String?

    /// The new http headers, or `nil`. They replace all headers.
    public var headers: [String: String]?

    /// The new switch, or `nil`.
    public var enabled: Bool?

    /// The full list of the new tags, or `nil` to keep the tags.
    public var tags: [String]?

    /// The tags to add, after ``tags``, or `nil`.
    public var addTags: [String]?

    /// The tags to remove, after ``tags``, or `nil`. A tag in ``addTags`` and
    /// in this list is refused.
    public var removeTags: [String]?

    /// Makes a change.
    ///
    /// - Parameters:
    ///   - name: The new name.
    ///   - command: The new stdio command.
    ///   - args: The new stdio arguments.
    ///   - env: The new stdio env.
    ///   - url: The new http url.
    ///   - headers: The new http headers.
    ///   - enabled: The new switch.
    ///   - tags: The full list of the new tags.
    ///   - addTags: The tags to add.
    ///   - removeTags: The tags to remove.
    public init(
        name: String? = nil, command: String? = nil, args: [String]? = nil, env: [String: String]? = nil,
        url: String? = nil, headers: [String: String]? = nil, enabled: Bool? = nil, tags: [String]? = nil,
        addTags: [String]? = nil, removeTags: [String]? = nil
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

    /// True when the change gives a command, args or url: a change that
    /// makes the host run another program or reach another server.
    public var changesWhatRuns: Bool {
        command != nil || args != nil || url != nil
    }

    /// `entry` with this change.
    ///
    /// - Parameter entry: The server before the change.
    /// - Returns: The server after the change.
    /// - Throws: ``MCPServerRegistryError/conflictingTransport(server:)``
    ///   when the change gives keys of two transports, or keys of the other
    ///   transport with no command or url to change to it;
    ///   ``MCPServerRegistryError/tagsInBothLists(server:tags:)`` for a tag
    ///   in ``addTags`` and in ``removeTags``.
    func applied(to entry: MCPServerEntry) throws(MCPServerRegistryError) -> MCPServerEntry {
        let both = Set(addTags ?? []).intersection(removeTags ?? [])
        guard both.isEmpty else {
            throw .tagsInBothLists(server: entry.name, tags: both.sorted())
        }
        let stdioKeys = command != nil || args != nil || env != nil
        let httpKeys = url != nil || headers != nil
        guard !(stdioKeys && httpKeys) else {
            throw .conflictingTransport(server: entry.name)
        }
        var changed = entry
        changed.name = name ?? entry.name
        changed.enabled = enabled ?? entry.enabled
        // The tags change on the entry that the update loaded, so two callers do not lose a change.
        let removed = Set(removeTags ?? [])
        changed.tags = MCPServerEntry.normalized(
            ((tags ?? entry.tags) + (addTags ?? [])).filter { !removed.contains($0) })
        switch entry.transport {
        case .stdio(let oldCommand, let oldArgs, let oldEnv):
            if httpKeys {
                guard let url else {
                    throw .conflictingTransport(server: entry.name)
                }
                changed.transport = .http(url: url, headers: headers ?? [:])
            } else {
                changed.transport = .stdio(
                    command: command ?? oldCommand, args: args ?? oldArgs, env: env ?? oldEnv)
            }
        case .http(let oldURL, let oldHeaders):
            if stdioKeys {
                guard let command else {
                    throw .conflictingTransport(server: entry.name)
                }
                changed.transport = .stdio(command: command, args: args ?? [], env: env ?? [:])
            } else {
                changed.transport = .http(url: url ?? oldURL, headers: headers ?? oldHeaders)
            }
        }
        return changed
    }
}

/// One change of the MCP servers. Each case carries the server, so a client
/// updates one row with no new read.
public enum MCPServerChange: Equatable, Sendable {
    /// A new server.
    case added(MCPServerEntry)

    /// A changed server: its fields after the change, and its name before
    /// the change, which differs after a rename.
    case updated(MCPServerEntry, previousName: String)

    /// A removed server, as it was before the remove.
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
    public static let nameRule =
        "A name has 1 to 64 characters: lower-case letters, digits, - and _. The first character is a letter."

    /// The most characters of a name.
    static let maximumNameLength = 64

    /// The storage of the host.
    private let storage: any MCPServerStorage

    /// The names that the host keeps for its own tools.
    private let reservedNames: Set<String>

    /// The Keychain port of the host, or `nil` when the host gave none.
    let secrets: (any MCPServerSecrets)?

    /// The live connections of the servers in the sessions of the host.
    nonisolated let connections: any MCPServerConnections

    /// True when the host can start the program of a stdio server: false in
    /// the `sandboxed` mode of the tools, where no program starts.
    private let canRunPrograms: Bool

    /// The subscribers of ``changes()``.
    private let subscribers = Mutex<[UUID: AsyncStream<MCPServerChange>.Continuation]>([:])

    /// The one searcher of the servers (`MCPServerSearch`). It is kept, and each search
    /// (``searchPage(query:filter:first:after:)``) first updates it to the stored servers; an
    /// update with no changed server does nothing.
    private let searcher = MetadataSearcher<MCPServerMetadata>(items: [], mode: .retrieval)

    /// Makes a registry over the storage of a host.
    ///
    /// - Parameters:
    ///   - storage: The storage.
    ///   - reservedNames: The names that the host keeps for its own tools,
    ///     for example `files` and `shell`. A server cannot have one.
    ///   - secrets: The Keychain port of the host, for a change that gives
    ///     a secret value. With no port, such a change is refused.
    ///   - connections: The live connections of the servers in the sessions
    ///     of the host. The default has no live session.
    ///   - canRunPrograms: True when the host can start the program of a
    ///     stdio server. Give false in the `sandboxed` mode: each stdio server
    ///     then has the diagnostic `STDIO_UNAVAILABLE`. The default is true.
    public init(
        storage: any MCPServerStorage, reservedNames: Set<String> = [], secrets: (any MCPServerSecrets)? = nil,
        connections: any MCPServerConnections = NoMCPServerConnections(), canRunPrograms: Bool = true
    ) {
        self.canRunPrograms = canRunPrograms
        self.storage = storage
        self.reservedNames = reservedNames
        self.secrets = secrets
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
    ///   `INVALID_PAGE_SIZE`) and an error of the storage.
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
        try await oneAtATime { try await self.addNow(entry) }
    }

    /// The work of ``add(_:)``, which ``oneAtATime(_:)`` runs.
    ///
    /// - Parameter entry: The server.
    /// - Returns: The server.
    /// - Throws: What ``add(_:)`` throws.
    private func addNow(_ entry: MCPServerEntry) async throws -> MCPServerEntry {
        var servers = try await validate(entry)
        servers.append(entry)
        try await storage.saveServers(servers)
        publish(.added(entry))
        return entry
    }

    /// Changes the given fields of one server, in its place.
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - update: The change.
    /// - Returns: The server after the change.
    /// - Throws: ``MCPServerRegistryError`` for an unknown server, a change
    ///   that breaks a rule, or a new name that another server has; and each
    ///   error of the storage.
    @discardableResult
    public func update(named name: String, with update: MCPServerUpdate) async throws -> MCPServerEntry {
        try await self.update(named: name, with: update, references: [:])
    }

    /// Changes the given fields of one server, then sets a reference for
    /// each secret key, and saves.
    ///
    /// A change that gives the server as it is writes nothing and gives no
    /// change. A change with `enabled` true of a server that is on starts a
    /// new connect in each live session where the connection is faulted or
    /// disconnected (``MCPServerConnections/reconnect(_:)``).
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - update: The change.
    ///   - references: The reference of each secret key.
    /// - Returns: The server after the change.
    /// - Throws: ``MCPServerRegistryError`` for a refusal, and each error of
    ///   the storage.
    func update(
        named name: String, with update: MCPServerUpdate, references: [MCPSecretKey: String]
    ) async throws -> MCPServerEntry {
        try await oneAtATime { try await self.updateNow(named: name, with: update, references: references) }
    }

    /// The work of ``update(named:with:references:)``, which
    /// ``oneAtATime(_:)`` runs.
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - update: The change.
    ///   - references: The reference of each secret key.
    /// - Returns: The server after the change.
    /// - Throws: What ``update(named:with:references:)`` throws.
    private func updateNow(
        named name: String, with update: MCPServerUpdate, references: [MCPSecretKey: String]
    ) async throws -> MCPServerEntry {
        var servers = try await storage.loadServers()
        let index = try Self.index(of: name, in: servers)
        let old = servers[index]
        let changed = try update.applied(to: old).setting(references: references)
        try check(changed, replacing: name, in: servers)
        if changed != old {
            servers[index] = changed
            try await storage.saveServers(servers)
            publish(.updated(changed, previousName: name))
        }
        if update.enabled == true, old.enabled {
            await connections.reconnect(changed.name)
        }
        return changed
    }

    /// Adds tags to one server. A tag that the server has stays one time.
    ///
    /// - Parameters:
    ///   - tags: The tags to add.
    ///   - name: The name of the server.
    /// - Returns: The server after the change.
    /// - Throws: ``MCPServerRegistryError/unknownServer(_:)``, and each error
    ///   of the storage.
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
    /// - Throws: ``MCPServerRegistryError/unknownServer(_:)``, and each error
    ///   of the storage.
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

    /// The server `name` after `update`, checked, with no save.
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - update: The change.
    /// - Returns: The server after the change.
    /// - Throws: ``MCPServerRegistryError`` for a refusal, and each error of
    ///   the storage.
    func changed(named name: String, with update: MCPServerUpdate) async throws -> MCPServerEntry {
        let servers = try await storage.loadServers()
        let changed = try update.applied(to: servers[try Self.index(of: name, in: servers)])
        try check(changed, replacing: name, in: servers)
        return changed
    }

    /// Checks a new server against the rules and the stored servers, with
    /// no save.
    ///
    /// - Parameter entry: The server.
    /// - Returns: The stored servers.
    /// - Throws: ``MCPServerRegistryError`` for a refusal, and each error of
    ///   the storage.
    @discardableResult
    func validate(_ entry: MCPServerEntry) async throws -> [MCPServerEntry] {
        try check(entry)
        let servers = try await storage.loadServers()
        guard !servers.contains(where: { $0.name == entry.name }) else {
            throw MCPServerRegistryError.duplicateName(entry.name)
        }
        return servers
    }

    /// Removes one server.
    ///
    /// - Parameter name: The name of the server.
    /// - Returns: The removed server.
    /// - Throws: ``MCPServerRegistryError/unknownServer(_:)``, and each error
    ///   of the storage.
    @discardableResult
    public func remove(named name: String) async throws -> MCPServerEntry {
        try await oneAtATime { try await self.removeNow(named: name) }
    }

    /// The work of ``remove(named:)``, which ``oneAtATime(_:)`` runs.
    ///
    /// - Parameter name: The name of the server.
    /// - Returns: The removed server.
    /// - Throws: What ``remove(named:)`` throws.
    private func removeNow(named name: String) async throws -> MCPServerEntry {
        var servers = try await storage.loadServers()
        let removed = servers.remove(at: try Self.index(of: name, in: servers))
        try await storage.saveServers(servers)
        publish(.removed(removed))
        return removed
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
        try await update(named: name, with: MCPServerUpdate(enabled: enabled))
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
        if entry.name != name, servers.contains(where: { $0.name == entry.name }) {
            throw .duplicateName(entry.name)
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
            if let key = headers.keys.sorted().first(where: { !MCPSecretKey.isReference(headers[$0] ?? "") }) {
                throw .literalSecret(server: entry.name, key: .header(key))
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
        guard let first = name.unicodeScalars.first, name.unicodeScalars.count <= maximumNameLength,
            letters.contains(first)
        else {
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
