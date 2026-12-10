// `MCPServerEditReconnectTests` — an edit of the transport or of a secret of
// an MCP server gives its new settings to each running session (card
// 01M9EG6B0X20X9Q957B7F9XN34).
//
// Each case attaches one connected server to the live port of the sessions
// (`MCPSessionConnections`), with the transport factory maker of a host, and
// edits the server through the registry over that port. The rule:
//
// - An edit of a server that is off gives the session its new settings, and
//   a later enable connects it with them: the new address, the new header,
//   the new program.
// - An edit of a server that is on connects it again with the new settings.
// - After an edit, no live object holds the old secret: not the old
//   factory, not the old transport.
// - A port with no maker cannot connect with the new settings: an edit
//   closes the connection, and the port forgets the old settings.
//
// No case reads a clock or waits for a time. A case waits for an event: a
// change of the port, or the release of an object that holds the old secret.
// Each wait ends on a cancel of the case, so a missing event fails the case
// by its name. Each change requires its saved result before a case waits for
// its event.

import Foundation
import FoundationModels
import FoundationModelsExtras
import MCP
import MCPTestServer
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for the new settings of an edited MCP server in the
/// running sessions.
@Suite("MCPServerEditReconnectTests", .timeLimit(.minutes(1)))
struct MCPServerEditReconnectTests {
    // MARK: - Fixtures

    /// The name of the server of each case.
    private static let serverName = MCPServerDisableTests.serverName

    /// The header that carries the secret of the http server.
    private static let headerName = "Authorization"

    /// The key of the secret of the http server.
    private static let secretKey = MCPSecretKey.header(headerName)

    /// The address of the http server before the edit.
    private static let oldAddress = "https://old.example/mcp"

    /// The address of the http server after the edit.
    private static let newAddress = "https://new.example/mcp"

    /// The secret of the http server before the edit.
    private static let oldSecret = "old-secret-of-the-server"

    /// The secret of the http server after the edit.
    private static let newSecret = MCPSecretFixtures.newSecret

    /// The http headers of each entry: the secret header, as a reference.
    private static var headers: [String: String] {
        [headerName: secretKey.keychainReference(server: serverName)]
    }

    /// The http server before the edit.
    private static var oldHTTPEntry: MCPServerEntry {
        MCPServerEntry(name: serverName, transport: .http(url: oldAddress, headers: headers))
    }

    /// The transport of the http server after the edit.
    private static var newHTTPTransport: MCPServerEntry.Transport {
        .http(url: newAddress, headers: headers)
    }

    /// The code of the refusal of a call after an edit on a port with no
    /// maker.
    private static let editedCode = "MCP_SERVER_EDITED"

    /// The name of the server that a case attaches to another session after
    /// a change, so that its name on the changes of the port marks the end of
    /// the names of the change.
    private static let sentinelName = "sentinel"

    /// The arguments of the program of the stdio server before the edit.
    private static let oldArgs = [ServerMode.flagName, ServerMode.echo.rawValue]

    /// The arguments of the program of the stdio server after the edit.
    private static let newArgs = [ServerMode.flagName, ServerMode.loopback.rawValue]

    /// The stdio server before the edit.
    ///
    /// - Returns: The entry.
    /// - Throws: When the test server program is not found.
    private static func oldStdioEntry() throws -> MCPServerEntry {
        MCPServerEntry(
            name: serverName,
            transport: .stdio(command: try TestServerLocator.executableURL().path, args: oldArgs, env: [:]))
    }

    /// The error of a factory that a maker of a case made for an entry of
    /// another transport.
    struct WrongTransport: Error {}

    /// A Keychain with the old secret of the http server.
    ///
    /// - Returns: The Keychain.
    private static func keychainWithTheOldSecret() -> MCPSecretFixtures.RecordingSecrets {
        let keychain = MCPSecretFixtures.RecordingSecrets()
        keychain.stored.withLock { $0[secretKey.keychainItemName(server: serverName)] = oldSecret }
        return keychain
    }

    /// The stdio transport of the server of the disable tests, with the new
    /// arguments.
    private static var newDisableGroundTransport: MCPServerEntry.Transport {
        .stdio(command: "/bin/\(serverName)", args: newArgs, env: [:])
    }

    /// The values of the headers of an http entry, as a host resolves them
    /// when it makes the factory: each reference reads its value in the
    /// Keychain now.
    ///
    /// - Parameters:
    ///   - headers: The headers of the entry.
    ///   - keychain: The Keychain of the case.
    /// - Returns: The value of each header that has one.
    private static func values(
        of headers: [String: String], in keychain: MCPSecretFixtures.RecordingSecrets
    ) -> [String: String] {
        headers.compactMapValues { value in
            guard MCPSecretKey.isReference(value) else {
                return value
            }
            let item = String(value.dropFirst(MCPSecretKey.keychainPrefix.count))
            return keychain.stored.withLock { $0[item] }
        }
    }

    /// One request that an http host got: the address of the host and the
    /// value of the secret header.
    struct Arrival: Hashable, Sendable {
        /// The address of the host.
        let address: String

        /// The value of the secret header, or `nil` for none.
        let secret: String?
    }

    /// The http hosts of a case, and the transport factory maker of the
    /// port: each address is its own host, which records each request that
    /// it gets.
    final class Hosts: Sendable {
        /// The Keychain of the case, with the old secret.
        let keychain = MCPServerEditReconnectTests.keychainWithTheOldSecret()

        /// Each request that a host got, in order.
        private let arrivals = Mutex<[Arrival]>([])

        /// Keeps each scripted server alive.
        private let holder = ScriptedServerHolder()

        /// The count of requests so far.
        var count: Int {
            arrivals.withLock { $0.count }
        }

        /// The requests after the first `mark` requests.
        ///
        /// - Parameter mark: The count of requests to skip.
        /// - Returns: The distinct requests.
        func arrivals(after mark: Int) -> Set<Arrival> {
            arrivals.withLock { Set($0.dropFirst(mark)) }
        }

        /// Makes the factory of an http entry, as a host does: it reads the
        /// value of each header now. Each connect of the factory reaches a
        /// new host at the address of the entry, with the echo tool.
        ///
        /// - Parameter entry: The entry.
        /// - Returns: The factory.
        func factory(of entry: MCPServerEntry) -> TransportFactory {
            guard case .http(let address, let headers) = entry.transport else {
                return { throw WrongTransport() }
            }
            let values = MCPServerEditReconnectTests.values(of: headers, in: keychain)
            return { [self] in
                let scripted = await holder.makeEchoServer()
                let loopback = LoopbackHTTPServer(serving: scripted, didReceive: { [self] request in
                    record(Arrival(address: address, secret: request.header(MCPServerEditReconnectTests.headerName)))
                })
                return try await MCPTestSupport.clientTransport(over: loopback, headers: values)
            }
        }

        /// Records one request.
        ///
        /// - Parameter arrival: The request.
        private func record(_ arrival: Arrival) {
            arrivals.withLock { $0.append(arrival) }
        }
    }

    /// The programs of a case, and the transport factory maker of the port:
    /// each stdio entry is its own program.
    final class Programs: Sendable {
        /// Each program that a factory of this maker can start.
        private let processes = Mutex<[StdioServerProcess]>([])

        /// Makes the factory of a stdio entry: the factory starts the program
        /// of the entry, with its arguments and its env.
        ///
        /// - Parameter entry: The entry.
        /// - Returns: The factory.
        func factory(of entry: MCPServerEntry) -> TransportFactory {
            guard case .stdio(let command, let args, let env) = entry.transport else {
                return { throw WrongTransport() }
            }
            do {
                let process = try StdioServerProcess(
                    command: command, args: args,
                    env: env.sorted { $0.key < $1.key }.map {
                        StdioServerProcess.EnvVariable(name: $0.key, value: $0.value)
                    },
                    name: entry.name, registry: ProcessRegistry())
                processes.withLock { $0.append(process) }
                return process.respawn
            } catch {
                return { throw error }
            }
        }

        /// Ends each program.
        func shutdown() async {
            for process in processes.withLock({ $0 }) {
                await process.shutdown()
            }
        }
    }

    /// The secret of an http entry as one object, which the factory of the
    /// entry holds. Its deinit opens ``released``: then no object holds it.
    final class HeldSecret: Sendable {
        /// The value of the secret.
        let value: String

        /// The gate that opens at the deinit.
        let released = TestGate()

        /// Makes the secret.
        ///
        /// - Parameter value: The value of the secret.
        init(value: String) {
            self.value = value
        }

        deinit {
            released.open()
        }
    }

    /// The gates of the old secret of a case: one for the factory of the
    /// entry and one for each transport that the factory made.
    struct SecretGates: Sendable {
        /// Opens when no factory holds the secret.
        let factory: TestGate

        /// Opens when no transport of the factory holds the secret.
        let transport: TestGate
    }

    /// A transport factory maker whose factories hold the secret of their
    /// entry, as an object of a host holds a resolved secret. Each connect
    /// reaches a new in-memory server with the echo tool, through a
    /// transport that holds the secret too.
    final class SecretHoldingFactories: Sendable {
        /// The Keychain of the case, with the old secret.
        let keychain = MCPServerEditReconnectTests.keychainWithTheOldSecret()

        /// The gates of the secret of each entry, by the transport of the
        /// entry.
        private let gates = Mutex<[MCPServerEntry.Transport: SecretGates]>([:])

        /// Keeps each scripted server alive.
        private let holder = ScriptedServerHolder()

        /// The gates of the secret of an entry with `transport`, or `nil`
        /// when no factory of such an entry was made.
        ///
        /// - Parameter transport: The transport of the entry.
        /// - Returns: The gates.
        func gates(of transport: MCPServerEntry.Transport) -> SecretGates? {
            gates.withLock { $0[transport] }
        }

        /// Makes the factory of an http entry, which holds its secret.
        ///
        /// - Parameter entry: The entry.
        /// - Returns: The factory.
        func factory(of entry: MCPServerEntry) -> TransportFactory {
            guard case .http(_, let headers) = entry.transport else {
                return { throw WrongTransport() }
            }
            let secret = HeldSecret(
                value: MCPServerEditReconnectTests.values(of: headers, in: keychain)[
                    MCPServerEditReconnectTests.headerName] ?? "")
            let transportReleased = TestGate()
            gates.withLock { $0[entry.transport] = SecretGates(factory: secret.released, transport: transportReleased) }
            return { [holder] in
                let scripted = await holder.makeEchoServer()
                return MCPServerTrashDisconnectTests.SecretHoldingTransport(
                    wrapping: try await scripted.startOnInMemoryPair(), secret: secret.value,
                    released: transportReleased)
            }
        }
    }

    /// The transport factory maker of a case that records each entry that
    /// it gets. Each factory connects a new in-memory server with the echo
    /// tool.
    final class RecordingMaker: Sendable {
        /// Each entry that the maker got, in order.
        private let entries = Mutex<[MCPServerEntry]>([])

        /// Keeps each scripted server alive.
        private let holder = ScriptedServerHolder()

        /// The count of entries so far.
        var count: Int {
            entries.withLock { $0.count }
        }

        /// Records the entry and makes its factory.
        ///
        /// - Parameter entry: The entry.
        /// - Returns: The factory.
        func factory(of entry: MCPServerEntry) -> TransportFactory {
            entries.withLock { $0.append(entry) }
            return { [holder] in
                let scripted = await holder.makeEchoServer()
                return try await scripted.startOnInMemoryPair()
            }
        }
    }

    /// A client transport whose `disconnect()` waits: it opens ``reached``,
    /// and closes the wrapped transport only after ``release`` opens. A
    /// cancel of the case ends the wait.
    actor HeldDisconnectTransport: WrappingTransport {
        /// The transport every operation delegates to.
        let wrapped: any Transport

        /// The receive stream of ``wrapped``, cached by the connect.
        var wrappedReceiveStream: AsyncThrowingStream<Data, Swift.Error>?

        /// Opens when a disconnect starts.
        nonisolated let reached: TestGate

        /// The disconnect waits until this gate opens.
        nonisolated let release: TestGate

        /// The logger of this double — a no-op.
        nonisolated let logger = HeldDisconnectTransport.noOpLogger(label: "mcp.transport.held-disconnect")

        /// Makes a wrapper around `wrapped`.
        ///
        /// - Parameters:
        ///   - wrapped: The transport to delegate to.
        ///   - reached: Opens when a disconnect starts.
        ///   - release: The disconnect waits until this gate opens.
        init(wrapping wrapped: any Transport, reached: TestGate, release: TestGate) {
            self.wrapped = wrapped
            self.reached = reached
            self.release = release
        }

        /// Delegates the connect to the wrapped transport.
        ///
        /// - Throws: What the `connect()` of the wrapped transport throws.
        func connect() async throws {
            try await connectWrapped()
        }

        /// Opens ``reached``, waits for ``release`` or a cancel, and then
        /// closes the wrapped transport.
        func disconnect() async {
            reached.open()
            try? await release.wait()
            await wrapped.disconnect()
        }
    }

    /// The names that `changes` gives before the name of the sentinel. The
    /// wait ends on a cancel of the case too.
    ///
    /// - Parameter changes: The changes of the port.
    /// - Returns: The names, in order.
    private static func namesBeforeTheSentinel(on changes: AsyncStream<String>) async -> [String] {
        var names: [String] = []
        for await name in changes {
            guard name != sentinelName else {
                break
            }
            names.append(name)
        }
        return names
    }

    /// Waits until no factory and no transport holds the secret of `gates`.
    /// The deinit of the factory and of the transport opens each gate. An
    /// object that an object still holds never opens it, and the time limit
    /// of the suite cancels the wait.
    ///
    /// - Parameter gates: The gates of the secret.
    /// - Throws: `CancellationError` at a cancel of the case.
    private static func waitForTheRelease(of gates: SecretGates) async throws {
        try await gates.factory.wait()
        try await gates.transport.wait()
    }

    /// A way to store a new value of the secret of the name of the server of
    /// a case, while a trash keeps the server of the case out of its session.
    enum NewSecretPath: CaseIterable, Sendable {
        /// An add of a new server of the name, with the secret.
        case add

        /// An add of a new server of the name, then an edit of its secret.
        case edit

        /// `add mcp server` of the model, which asks the user for the secret.
        case toolAdd

        /// A rename of another server to the name, with the secret.
        case rename

        /// The name of another server of the case.
        private static let otherName = "other"

        /// Stores the new secret on this path, and requires the saved server.
        ///
        /// - Parameter ground: The pieces of the case.
        /// - Throws: An error of the registry or the tool, or a failed
        ///   requirement.
        func storeANewSecret(in ground: Ground) async throws {
            let name = MCPServerEditReconnectTests.serverName
            let newSecrets = [MCPServerEditReconnectTests.secretKey: MCPServerEditReconnectTests.newSecret]
            let entry = MCPServerEditReconnectTests.oldHTTPEntry
            switch self {
            case .add:
                try #require(try await ground.registry.add(entry, secrets: newSecrets) == entry)
            case .edit:
                try #require(try await ground.registry.add(entry) == entry)
                try await ground.edit(MCPServerUpdate(), secrets: newSecrets, saving: entry.transport)
            case .toolAdd:
                let tool = try MCPServersTool(registry: ground.registry) { _ in true }
                let headerName = MCPServerEditReconnectTests.headerName
                let answer = try await tool.call(
                    arguments: SessionsToolFixtures.payload(
                        "add mcp server",
                        [("name", name), ("url", MCPServerEditReconnectTests.oldAddress),
                         ("secretHeaderNames", [headerName])]))
                try #require(answer.hasPrefix("Added MCP server"), "answer: \(answer)")
            case .rename:
                let other = MCPServerEntry(
                    name: Self.otherName, transport: .http(url: MCPServerEditReconnectTests.oldAddress, headers: [:]))
                try #require(try await ground.registry.add(other) == other)
                let renamed = try await ground.registry.update(
                    named: Self.otherName, with: MCPServerUpdate(name: name), secrets: newSecrets)
                try #require(renamed.name == name)
            }
        }
    }

    /// Moves the live server of the name to the Trash, and puts the record
    /// `first` back.
    ///
    /// - Parameters:
    ///   - first: The record of the trash of the server of the case.
    ///   - ground: The pieces of the case.
    /// - Throws: An error of the registry, or a failed requirement.
    private static func restore(_ first: TrashedItem<MCPServerEntry>, in ground: Ground) async throws {
        let second = try await ground.trash()
        try #require(second.trashID != first.trashID)
        let restored = try await ground.registry.restore(named: serverName, trashID: first.trashID)
        try #require(restored.enabled == first.item.enabled)
    }

    /// A Keychain port that holds each store: the store opens ``reached``,
    /// and stores the value only after ``release`` opens. A cancel of the
    /// case ends the wait, and the store then throws.
    final class HeldSecrets: MCPServerSecrets {
        /// The port that keeps each value.
        let kept = MCPServerEditReconnectTests.keychainWithTheOldSecret()

        /// Opens when a store starts.
        let reached = TestGate()

        /// Each store waits until this gate opens.
        let release = TestGate()

        /// Opens ``reached``, waits for ``release``, and stores the value.
        func store(_ value: String, server: String, key: MCPSecretKey) async throws -> String {
            reached.open()
            try await release.wait()
            return try await kept.store(value, server: server, key: key)
        }

        /// Gives the answer of ``kept``.
        func request(server: String, key: MCPSecretKey) async throws -> String? {
            try await kept.request(server: server, key: key)
        }
    }

    /// The arguments of an edit that renames the server and asks for two
    /// secret headers.
    private static var renameWithTwoSecrets: GeneratedContent {
        SessionsToolFixtures.payload(
            "edit mcp server",
            [("name", serverName), ("newName", "renamed"), ("secretHeaderNames", [headerName, "X-Other"])])
    }

    /// The tool over a storage, with a Keychain port that gives the first
    /// secret and declines each later one, and an approver that approves.
    ///
    /// - Parameter storage: The storage.
    /// - Returns: The tool.
    /// - Throws: An error of the tool.
    private static func toolGivingOneSecret(over storage: some MCPServerStorage) throws -> MCPServersTool {
        let secrets = MCPSecretFixtures.OneAnswerSecrets(keeping: MCPSecretFixtures.RecordingSecrets())
        return try MCPServersTool(registry: MCPServerRegistry(storage: storage, secrets: secrets)) { _ in true }
    }

    /// A storage of servers whose saves fail while a case wants them to.
    final class SwitchableStorage: MCPServerStorage {
        /// The error of a save that fails.
        struct SaveFailed: Error {}

        /// The storage that keeps the servers.
        private let kept: InMemoryMCPServerStorage

        /// True while each save fails.
        let savesFail = Mutex(false)

        /// Makes the storage.
        ///
        /// - Parameter servers: The first servers.
        init(_ servers: [MCPServerEntry]) {
            kept = InMemoryMCPServerStorage(servers)
        }

        /// Gives the kept servers.
        func loadServers() async throws -> [MCPServerEntry] {
            try await kept.loadServers()
        }

        /// Throws ``SaveFailed`` while ``savesFail`` is true, and else saves.
        func saveServers(_ servers: [MCPServerEntry]) async throws {
            guard !savesFail.withLock({ $0 }) else {
                throw SaveFailed()
            }
            try await kept.saveServers(servers)
        }
    }

    /// A port of live sessions that records the entry of each edit, and
    /// holds the first edit: it opens ``reached``, and returns only after
    /// ``release`` opens. A cancel of the case ends the wait.
    final class HeldEditConnections: MCPServerConnections {
        /// Opens when the first edit starts.
        let reached = TestGate()

        /// The first edit waits until this gate opens.
        let release = TestGate()

        /// The entry of each edit, in the order of their ends.
        private let entries = Mutex<[MCPServerEntry]>([])

        /// The count of edits that started.
        private let started = Mutex(0)

        /// The entry of the last edit that ended.
        var lastEntry: MCPServerEntry? {
            entries.withLock { $0.last }
        }

        /// True: the port stands for a port with a maker.
        var connectsWithNewSettings: Bool {
            true
        }

        /// Gives no connection.
        func connections(of server: String) async -> [MCPServerConnection] {
            []
        }

        /// Gives a stream that ends at once.
        func changes() -> AsyncStream<String> {
            AsyncStream { $0.finish() }
        }

        /// Does nothing.
        func reconnect(_ server: String) async {}

        /// Does nothing.
        func disconnect(_ server: String, refusing refusal: MCPServerDisabledRefusal) async {}

        /// Does nothing.
        func trash(_ server: String, trashID: String, refusing refusal: MCPServerDisabledRefusal) async {}

        /// Does nothing.
        func restore(_ server: String, trashID: String, enabled: Bool) async {}

        /// Does nothing.
        func secretsChanged(of server: String) async {}

        /// Holds the first edit, and records the entry of each edit at its
        /// end.
        func edit(_ server: String, to entry: MCPServerEntry) async {
            let isFirst = started.withLock { count in
                defer { count += 1 }
                return count == 0
            }
            if isFirst {
                reached.open()
                try? await release.wait()
            }
            entries.withLock { $0.append(entry) }
        }
    }

    /// A Keychain port whose each store and each request fails.
    struct FailingSecrets: MCPServerSecrets {
        /// The default error of each call.
        struct CallFailed: Error {}

        /// The error of each call. The default is ``CallFailed``.
        var error: any Error = CallFailed()

        /// Throws ``error``.
        func store(_ value: String, server: String, key: MCPSecretKey) async throws -> String {
            throw error
        }

        /// Throws ``error``.
        func request(server: String, key: MCPSecretKey) async throws -> String? {
            throw error
        }
    }

    /// Gives the server of the disable tests the new arguments, and requires
    /// the saved transport.
    ///
    /// - Parameter ground: The pieces of the case.
    /// - Throws: An error of the registry, or the failed requirement.
    private static func editArgs(of ground: MCPServerDisableTests.Ground) async throws {
        let edited = try await ground.registry.update(named: serverName, with: MCPServerUpdate(args: newArgs))
        try #require(edited.transport == newDisableGroundTransport)
    }

    /// The pieces of one case: a server connected with the factory of its
    /// entry, the live port with the server attached to one session and the
    /// maker of the host, and the registry over that port.
    struct Ground {
        /// The connected server.
        let server: MCPServer

        /// The live port of the sessions.
        let sessions: MCPSessionConnections

        /// The registry over ``sessions``.
        let registry: MCPServerRegistry

        /// The session that has the server.
        let session = ULID()

        /// Connects a server with the factory of `entry`, attaches it to one
        /// session of a new port, and makes a registry over the port that
        /// stores `entry`.
        ///
        /// - Parameters:
        ///   - entry: The server.
        ///   - keychain: The Keychain of the case.
        ///   - transports: The transport factory maker of the host.
        ///   - makesTransports: True to give `transports` to the port; false
        ///     for a port with no maker. The default is true.
        ///   - hooks: The hooks of each task of a new connect of the port.
        ///     The default does nothing.
        ///   - first: The factory of the first connect, or `nil` for the
        ///     factory that `transports` makes for `entry`. The default is
        ///     `nil`.
        ///   - storage: The storage of the registry, or `nil` for a new
        ///     storage with `entry`. The default is `nil`.
        /// - Throws: What the connect throws.
        init(
            entry: MCPServerEntry, keychain: MCPSecretFixtures.RecordingSecrets,
            transports: @escaping MCPSessionConnections.TransportFactoryMaker, makesTransports: Bool = true,
            hooks: MCPSessionConnections.ReconnectTaskHooks = MCPSessionConnections.ReconnectTaskHooks(),
            connectingVia first: TransportFactory? = nil, storage: (any MCPServerStorage)? = nil
        ) async throws {
            server = MCPTestSupport.makeServer(name: entry.name)
            try await server.connect(via: first ?? transports(entry), backoffPolicy: .default)
            sessions = MCPSessionConnections(
                logger: MCPSessionConnections.defaultLogger, hooks: hooks,
                transports: makesTransports ? transports : nil)
            sessions.attach([server], to: session)
            registry = MCPServerRegistry(
                storage: storage ?? InMemoryMCPServerStorage([entry]), secrets: keychain, connections: sessions)
        }

        /// Turns the server off, and requires the saved switch.
        ///
        /// - Throws: An error of the registry, or the failed requirement.
        func turnOff() async throws {
            let saved = try await registry.setEnabled(false, named: MCPServerEditReconnectTests.serverName)
            try #require(!saved.enabled)
        }

        /// Turns the server on, and requires the saved switch.
        ///
        /// - Throws: An error of the registry, or the failed requirement.
        func turnOn() async throws {
            let saved = try await registry.setEnabled(true, named: MCPServerEditReconnectTests.serverName)
            try #require(saved.enabled)
        }

        /// Edits the server, and requires the saved transport.
        ///
        /// - Parameters:
        ///   - update: The change.
        ///   - secrets: The new value of each secret.
        ///   - transport: The transport that the change saves.
        /// - Throws: An error of the registry, or the failed requirement.
        func edit(
            _ update: MCPServerUpdate, secrets: [MCPSecretKey: String] = [:],
            saving transport: MCPServerEntry.Transport
        ) async throws {
            let saved = try await registry.update(
                named: MCPServerEditReconnectTests.serverName, with: update, secrets: secrets)
            try #require(saved.transport == transport)
        }

        /// Moves the server of the name to the Trash, and requires the record.
        ///
        /// - Returns: The record.
        /// - Throws: An error of the registry, or the failed requirement.
        @discardableResult
        func trash() async throws -> TrashedItem<MCPServerEntry> {
            let record = try await registry.trash(
                named: MCPServerEditReconnectTests.serverName, at: MCPServerTrashDisconnectTests.trashTime)
            try #require(record.item.name == MCPServerEditReconnectTests.serverName)
            return record
        }

        /// Gives the http server the new address and the new secret.
        ///
        /// - Throws: An error of the registry, or the failed requirement.
        func editAddressAndSecret() async throws {
            try await edit(
                MCPServerUpdate(url: MCPServerEditReconnectTests.newAddress),
                secrets: [MCPServerEditReconnectTests.secretKey: MCPServerEditReconnectTests.newSecret],
                saving: MCPServerEditReconnectTests.newHTTPTransport)
        }

        /// The answer of one call of the echo verb of the server.
        ///
        /// - Returns: The answer.
        /// - Throws: What the call throws.
        func callEcho() async throws -> String {
            let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: server)
            return try await verb.call(arguments: MCPServerDisableTests.echoArguments)
        }

        /// The states of the connections of the server, one for each session.
        var states: [MCPServerState] {
            get async {
                await registry.connections(of: MCPServerEditReconnectTests.serverName).map(\.state)
            }
        }

        /// Waits until `condition` holds: it reads the condition again at
        /// each change of the port. A cancel of the case ends the wait.
        ///
        /// - Parameters:
        ///   - changes: The changes of the port, from before the change of
        ///     the case.
        ///   - condition: The condition.
        func wait(on changes: AsyncStream<String>, until condition: () async -> Bool) async {
            var iterator = changes.makeAsyncIterator()
            while await !condition(), await iterator.next() != nil {}
        }
    }

    /// An edit of the server, after a disable when `whileOff` is true and
    /// with an enable after it.
    ///
    /// - Parameters:
    ///   - ground: The pieces of the case.
    ///   - whileOff: True to edit the server while it is off.
    ///   - edit: The edit.
    /// - Throws: An error of the registry, or a failed requirement.
    private static func edit(
        _ ground: Ground, whileOff: Bool, _ edit: () async throws -> Void
    ) async throws {
        if whileOff {
            try await ground.turnOff()
        }
        try await edit()
        if whileOff {
            try await ground.turnOn()
        }
    }

    // MARK: - The new settings

    @Test(
        "after an edit of the address and the secret of an http server, its connection uses the new ones",
        arguments: [true, false])
    func theConnectionUsesTheNewAddressAndSecret(whileOff: Bool) async throws {
        let hosts = Hosts()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: hosts.keychain, transports: { hosts.factory(of: $0) })
        let newArrival = Arrival(address: Self.newAddress, secret: Self.newSecret)
        try await MCPTestSupport.withConnection(of: ground.server) {
            let mark = hosts.count
            let changes = ground.sessions.changes()

            try await Self.edit(ground, whileOff: whileOff) { try await ground.editAddressAndSecret() }
            await ground.wait(on: changes) {
                let ready = await ground.states == [.ready]
                return ready && hosts.arrivals(after: mark).contains(newArrival)
            }
            let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: ground.server)
            let callMark = hosts.count
            _ = try await verb.call(arguments: MCPServerDisableTests.echoArguments)

            #expect(hosts.arrivals(after: callMark) == [newArrival])
        }
    }

    @Test(
        "after an edit of the arguments of a stdio server, its connection runs the new program",
        arguments: [true, false])
    func theConnectionRunsTheNewProgram(whileOff: Bool) async throws {
        let programs = Programs()
        let ground = try await Ground(
            entry: try Self.oldStdioEntry(), keychain: MCPSecretFixtures.RecordingSecrets(),
            transports: { programs.factory(of: $0) })
        let newTransport = MCPServerEntry.Transport.stdio(
            command: try TestServerLocator.executableURL().path, args: Self.newArgs, env: [:])
        try await ensuring({ await programs.shutdown() }) {
            try await MCPTestSupport.withConnection(of: ground.server) {
                let changes = ground.sessions.changes()

                try await Self.edit(ground, whileOff: whileOff) {
                    try await ground.edit(MCPServerUpdate(args: Self.newArgs), saving: newTransport)
                }
                await ground.wait(on: changes) {
                    let ready = await ground.states == [.ready]
                    let hasNewTool = await ground.server.tool(named: ScriptedServer.elicitEchoToolName) != nil
                    return ready && hasNewTool
                }

                #expect(await ground.server.tool(named: ScriptedServer.elicitEchoToolName) != nil)
            }
        }
    }

    // MARK: - The old secret

    @Test(
        "after an edit, no live object holds the old secret of the server, with a maker and with none",
        arguments: [true, false], [true, false])
    func noLiveObjectHoldsTheOldSecret(whileOff: Bool, makesTransports: Bool) async throws {
        let factories = SecretHoldingFactories()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: factories.keychain, transports: { factories.factory(of: $0) },
            makesTransports: makesTransports)
        try await MCPTestSupport.withConnection(of: ground.server) {
            let old = try #require(factories.gates(of: Self.oldHTTPEntry.transport))

            try await Self.edit(ground, whileOff: whileOff) { try await ground.editAddressAndSecret() }
            try await Self.waitForTheRelease(of: old)

            // A maker made the new factory, and the server holds it; with no
            // maker, no factory of the new settings exists.
            #expect((factories.gates(of: Self.newHTTPTransport)?.factory.isOpen == false) == makesTransports)
        }
    }

    @Test(
        "a new secret of the name takes the old secret from a trashed server, and its restore does not connect",
        arguments: NewSecretPath.allCases)
    func aNewSecretTakesTheOldSecretFromATrashedServer(path: NewSecretPath) async throws {
        let factories = SecretHoldingFactories()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: factories.keychain, transports: { factories.factory(of: $0) })
        let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: ground.server)
        try await MCPTestSupport.withConnection(of: ground.server) {
            let old = try #require(factories.gates(of: Self.oldHTTPEntry.transport))
            let first = try await ground.trash()

            try await path.storeANewSecret(in: ground)
            try await Self.waitForTheRelease(of: old)
            try await Self.restore(first, in: ground)
            let answer = try await verb.call(arguments: MCPServerDisableTests.echoArguments)

            #expect(answer.contains(#""code":"\#(Self.editedCode)""#), "answer: \(answer)")
        }
    }

    @Test("an edit of the url alone of a new server with the name leaves a trashed server that its restore connects")
    func anEditOfTheURLLeavesATrashedServer() async throws {
        let hosts = Hosts()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: hosts.keychain, transports: { hosts.factory(of: $0) })
        let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: ground.server)
        try await MCPTestSupport.withConnection(of: ground.server) {
            let first = try await ground.trash()
            let added = try await ground.registry.add(Self.oldHTTPEntry)
            try #require(added == Self.oldHTTPEntry)
            try await ground.edit(MCPServerUpdate(url: Self.newAddress), saving: Self.newHTTPTransport)
            let changes = ground.sessions.changes()

            try await Self.restore(first, in: ground)
            await ground.wait(on: changes) { await ground.states == [.ready] }
            let answer = try await verb.call(arguments: MCPServerDisableTests.echoArguments)

            #expect(!answer.hasPrefix("Error:"), "answer: \(answer)")
        }
    }

    @Test("a restore of a record that is off gives a server whose secret changed the refusal of an edit")
    func aRestoreThatIsOffAfterANewSecretRefusesWithEdited() async throws {
        let factories = SecretHoldingFactories()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: factories.keychain, transports: { factories.factory(of: $0) })
        let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: ground.server)
        try await MCPTestSupport.withConnection(of: ground.server) {
            try await ground.turnOff()
            let first = try await ground.trash()
            try await NewSecretPath.add.storeANewSecret(in: ground)

            try await Self.restore(first, in: ground)
            let answer = try await verb.call(arguments: MCPServerDisableTests.echoArguments)

            #expect(answer.contains(#""code":"\#(Self.editedCode)""#), "answer: \(answer)")
        }
    }

    @Test("a restore while a new secret of the name waits to be stored does not connect with the old secret")
    func aRestoreDuringAStoreDoesNotConnect() async throws {
        let factories = SecretHoldingFactories()
        let secrets = HeldSecrets()
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        try await server.connect(via: factories.factory(of: Self.oldHTTPEntry), backoffPolicy: .default)
        let sessions = MCPSessionConnections(transports: { factories.factory(of: $0) })
        sessions.attach([server], to: ULID())
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage([Self.oldHTTPEntry]), secrets: secrets, connections: sessions)
        let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ensuring({ secrets.release.open() }) {
                let first = try await registry.trash(
                    named: Self.serverName, at: MCPServerTrashDisconnectTests.trashTime)
                let add = Task { try await registry.add(Self.oldHTTPEntry, secrets: [Self.secretKey: Self.newSecret]) }
                try await secrets.reached.wait()

                let restored = try await registry.restore(named: Self.serverName, trashID: first.trashID)
                try #require(restored.enabled)
                let answer = try await verb.call(arguments: MCPServerDisableTests.echoArguments)
                secrets.release.open()
                // The restore took the name back, so the add that waited fails.
                await #expect(throws: MCPServerRegistryError.self) { try await add.value }

                #expect(answer.contains(#""code":"\#(Self.editedCode)""#), "answer: \(answer)")
            }
        }
    }

    // MARK: - The order of the changes

    @Test("an edit while the new connect of an enable waits to start connects the server with the new settings")
    func anEditDuringAPendingEnableConnectsWithTheNewSettings() async throws {
        let hosts = Hosts()
        let held = MCPServerDisableTests.HeldReconnects()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: hosts.keychain, transports: { hosts.factory(of: $0) },
            hooks: held.hooks)
        let newArrival = Arrival(address: Self.newAddress, secret: Self.newSecret)
        try await MCPTestSupport.withConnection(of: ground.server) {
            try await ground.turnOff()
            try await ground.turnOn()

            try await ground.editAddressAndSecret()
            // The task of the enable, which the edit ended, and the task of the edit.
            await held.releaseAndWaitForEnds(MCPServerDisableTests.twoTasks)
            let mark = hosts.count
            _ = try await ground.callEcho()

            #expect(hosts.arrivals(after: mark) == [newArrival])
        }
    }

    @Test("an edit of a server that is on but disconnected by the host connects it with the new settings")
    func anEditOfAServerDisconnectedByTheHostConnectsIt() async throws {
        let hosts = Hosts()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: hosts.keychain, transports: { hosts.factory(of: $0) })
        let newArrival = Arrival(address: Self.newAddress, secret: Self.newSecret)
        try await MCPTestSupport.withConnection(of: ground.server) {
            await ground.server.disconnect()
            let changes = ground.sessions.changes()

            try await ground.editAddressAndSecret()
            await ground.wait(on: changes) {
                let ready = await ground.states == [.ready]
                return ready && hosts.arrivals(after: 0).contains(newArrival)
            }

            #expect(await ground.states == [.ready])
        }
    }

    @Test("an enable leaves a server that never connected alone, with no refusal of an edit")
    func anEnableLeavesAServerThatNeverConnected() async throws {
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        let ground = MCPServerDisableTests.Ground(attaching: server)

        try await ground.turnOn()

        #expect(await ground.states == [.connecting])
    }

    @Test("right after an edit of a server that is on returns, no call reaches the old address")
    func rightAfterAnEditNoCallReachesTheOldAddress() async throws {
        let hosts = Hosts()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: hosts.keychain, transports: { hosts.factory(of: $0) })
        try await MCPTestSupport.withConnection(of: ground.server) {
            try await ground.editAddressAndSecret()
            let mark = hosts.count
            _ = try await ground.callEcho()

            #expect(!hosts.arrivals(after: mark).contains { $0.address == Self.oldAddress })
        }
    }

    @Test("a detach while an edit closes the old connection leaves no new connect of the detached server")
    func aDetachDuringAnEditLeavesNoConnect() async throws {
        let maker = RecordingMaker()
        let holder = ScriptedServerHolder()
        let reached = TestGate()
        let release = TestGate()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: Self.keychainWithTheOldSecret(),
            transports: { maker.factory(of: $0) },
            connectingVia: {
                let scripted = await holder.makeEchoServer()
                return HeldDisconnectTransport(
                    wrapping: try await scripted.startOnInMemoryPair(), reached: reached, release: release)
            })
        try await MCPTestSupport.withConnection(of: ground.server) {
            try await ensuring({ release.open() }) {
                let changes = ground.sessions.changes()
                let edit = Task { try await ground.editAddressAndSecret() }
                try await reached.wait()

                await ground.sessions.detach(session: ground.session)
                release.open()
                try await withTaskCancellationHandler {
                    try await edit.value
                } onCancel: {
                    edit.cancel()
                }
                ground.sessions.attach([MCPTestSupport.makeServer(name: Self.sentinelName)], to: ULID())

                // The detach and the end of the edit each give one name; a new
                // connect gives one more at its start.
                #expect(await Self.namesBeforeTheSentinel(on: changes) == [Self.serverName, Self.serverName])
            }
        }
    }

    // MARK: - The Trash

    @Test("an edit of a new server with the name of a trashed server does not give the trashed server its settings")
    func anEditLeavesATrashedServerAlone() async throws {
        let maker = RecordingMaker()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: Self.keychainWithTheOldSecret(),
            transports: { maker.factory(of: $0) })
        try await MCPTestSupport.withConnection(of: ground.server) {
            try await ground.trash()
            let added = try await ground.registry.add(Self.oldHTTPEntry)
            try #require(added == Self.oldHTTPEntry)
            let mark = maker.count

            try await ground.edit(MCPServerUpdate(url: Self.newAddress), saving: Self.newHTTPTransport)

            #expect(maker.count == mark)
        }
    }

    // MARK: - The registry

    @Test("a change of the url gives the sessions the new entry, by the name before the change")
    func aChangeOfTheURLGivesTheNewEntry() async throws {
        let port = MCPServersCatalogTests.RecordingConnections()
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage([Self.oldHTTPEntry]), secrets: MCPSecretFixtures.RecordingSecrets(),
            connections: port)

        let saved = try await registry.update(
            named: Self.serverName, with: MCPServerUpdate(name: "renamed", url: Self.newAddress))

        #expect(port.editedServers == [Self.serverName] && port.editedEntries == [saved])
    }

    @Test("an add with a secret gives the sessions no edit, and tells the port that the secrets of the name changed")
    func anAddWithASecretGivesNoEdit() async throws {
        let port = MCPServersCatalogTests.RecordingConnections()
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage([]), secrets: MCPSecretFixtures.RecordingSecrets(), connections: port)

        let added = try await registry.add(Self.oldHTTPEntry, secrets: [Self.secretKey: Self.newSecret])
        try #require(added == Self.oldHTTPEntry)

        #expect(port.editedEntries.isEmpty && Set(port.secretsChangedNames) == [Self.serverName])
    }

    @Test("after a new secret whose save fails, an enable connects with the new secret")
    func aFailedSaveAfterANewSecretGivesTheNewSecret() async throws {
        let hosts = Hosts()
        let storage = SwitchableStorage([Self.oldHTTPEntry])
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: hosts.keychain, transports: { hosts.factory(of: $0) },
            storage: storage)
        let newArrival = Arrival(address: Self.oldAddress, secret: Self.newSecret)
        try await MCPTestSupport.withConnection(of: ground.server) {
            try await ground.turnOff()
            storage.savesFail.withLock { $0 = true }
            await #expect(throws: SwitchableStorage.SaveFailed.self) {
                try await ground.registry.update(
                    named: Self.serverName, with: MCPServerUpdate(addTags: ["work"]),
                    secrets: [Self.secretKey: Self.newSecret])
            }
            storage.savesFail.withLock { $0 = false }
            let mark = hosts.count
            let changes = ground.sessions.changes()

            try await ground.turnOn()
            await ground.wait(on: changes) {
                let ready = await ground.states == [.ready]
                return ready && hosts.arrivals(after: mark).contains(newArrival)
            }

            #expect(hosts.arrivals(after: mark) == [newArrival])
        }
    }

    @Test("after the user gives one secret and declines the next, a server that is on connects with the new secret")
    func aDeclinedSecondSecretGivesTheFirstNewSecret() async throws {
        let hosts = Hosts()
        let secrets = MCPSecretFixtures.OneAnswerSecrets(keeping: hosts.keychain)
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: hosts.keychain, transports: { hosts.factory(of: $0) })
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage([Self.oldHTTPEntry]), secrets: secrets, connections: ground.sessions)
        let tool = try MCPServersTool(registry: registry) { _ in true }
        let newArrival = Arrival(address: Self.oldAddress, secret: Self.newSecret)
        try await MCPTestSupport.withConnection(of: ground.server) {
            let mark = hosts.count
            let changes = ground.sessions.changes()

            let answer = try await tool.call(
                arguments: SessionsToolFixtures.payload(
                    "edit mcp server",
                    [("name", Self.serverName), ("secretHeaderNames", [Self.headerName, "X-Other"])]))
            let declined = "X-Other of MCP server \"\(Self.serverName)\" was not given"
            try #require(answer.contains(declined), "answer: \(answer)")
            await ground.wait(on: changes) {
                let ready = await ground.states == [.ready]
                return ready && hosts.arrivals(after: mark).contains(newArrival)
            }

            #expect(!hosts.arrivals(after: mark).contains { $0.secret == Self.oldSecret })
        }
    }

    @Test("the refresh after a failed change ends before a later edit, so the sessions keep the newer settings")
    func theRefreshAfterAFailureEndsBeforeALaterEdit() async throws {
        let port = HeldEditConnections()
        let storage = SwitchableStorage([Self.oldHTTPEntry])
        let registry = MCPServerRegistry(
            storage: storage, secrets: MCPSecretFixtures.RecordingSecrets(), connections: port)
        try await ensuring({ port.release.open() }) {
            storage.savesFail.withLock { $0 = true }
            let failing = Task {
                try await registry.update(
                    named: Self.serverName, with: MCPServerUpdate(addTags: ["work"]),
                    secrets: [Self.secretKey: Self.newSecret])
            }
            try await port.reached.wait()
            storage.savesFail.withLock { $0 = false }
            let later = Task {
                try await registry.update(named: Self.serverName, with: MCPServerUpdate(url: Self.newAddress))
            }

            port.release.open()
            await #expect(throws: SwitchableStorage.SaveFailed.self) { try await failing.value }
            let saved = try await later.value

            #expect(port.lastEntry == saved)
        }
    }

    @Test("a question that the user declines first, before any write, changes no session")
    func aFirstDeclinedQuestionChangesNoSession() async throws {
        let port = MCPServersCatalogTests.RecordingConnections()
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage([Self.oldHTTPEntry]),
            secrets: MCPSecretFixtures.RecordingSecrets(userGives: false), connections: port)
        let tool = try MCPServersTool(registry: registry) { _ in true }

        let answer = try await tool.call(
            arguments: SessionsToolFixtures.payload(
                "edit mcp server", [("name", Self.serverName), ("secretHeaderNames", [Self.headerName])]))
        try #require(answer.contains("was not given"), "answer: \(answer)")

        #expect(port.editedEntries.isEmpty)
    }

    @Test("an edit where the user gives one secret and declines the next keeps the stored server")
    func anEditWithADeclinedSecondSecretKeepsTheStoredServer() async throws {
        let storage = InMemoryMCPServerStorage([Self.oldHTTPEntry])
        let tool = try Self.toolGivingOneSecret(over: storage)

        _ = try await tool.call(
            arguments: SessionsToolFixtures.payload(
                "edit mcp server", [("name", Self.serverName), ("secretHeaderNames", [Self.headerName, "X-Other"])]))

        #expect(try await storage.loadServers() == [Self.oldHTTPEntry])
    }

    @Test("a rename where the user gives one secret and declines the next keeps the server with its old name")
    func aRenameWithADeclinedSecondSecretKeepsTheOldName() async throws {
        let storage = InMemoryMCPServerStorage([Self.oldHTTPEntry])
        let tool = try Self.toolGivingOneSecret(over: storage)

        _ = try await tool.call(arguments: Self.renameWithTwoSecrets)

        #expect(try await storage.loadServers() == [Self.oldHTTPEntry])
    }

    @Test("a rename where the user gives one secret and declines the next says that no MCP server changed")
    func aRenameWithADeclinedSecondSecretSaysNoServerChanged() async throws {
        let tool = try Self.toolGivingOneSecret(over: InMemoryMCPServerStorage([Self.oldHTTPEntry]))

        let answer = try await tool.call(arguments: Self.renameWithTwoSecrets)

        #expect(answer.contains("no MCP server was added or changed"), "answer: \(answer)")
    }

    @Test("an edit with no secret whose save fails changes no session")
    func aFailedSaveWithNoSecretChangesNoSession() async throws {
        let port = MCPServersCatalogTests.RecordingConnections()
        let storage = SwitchableStorage([Self.oldHTTPEntry])
        let registry = MCPServerRegistry(
            storage: storage, secrets: MCPSecretFixtures.RecordingSecrets(), connections: port)
        storage.savesFail.withLock { $0 = true }

        await #expect(throws: SwitchableStorage.SaveFailed.self) {
            try await registry.update(named: Self.serverName, with: MCPServerUpdate(addTags: ["work"]), secrets: [:])
        }

        #expect(port.editedEntries.isEmpty)
    }

    @Test("a question for a secret that the user declines still tells the port that the secrets of the name change")
    func aDeclinedQuestionTellsThePort() async throws {
        let port = MCPServersCatalogTests.RecordingConnections()
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage([]), secrets: MCPSecretFixtures.RecordingSecrets(userGives: false),
            connections: port)

        await #expect(throws: MCPServerRegistryError.self) {
            try await registry.requestSecrets([Self.secretKey], server: Self.serverName)
        }

        // One call before the writes, and one after them.
        #expect(port.secretsChangedNames == [Self.serverName, Self.serverName])
    }

    @Test("a store of a secret that fails still tells the port that the secrets of the name change")
    func aFailedStoreTellsThePort() async throws {
        let port = MCPServersCatalogTests.RecordingConnections()
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage([]), secrets: FailingSecrets(), connections: port)

        await #expect(throws: FailingSecrets.CallFailed.self) {
            try await registry.add(Self.oldHTTPEntry, secrets: [Self.secretKey: Self.newSecret])
        }

        // One call before the writes, and one after them.
        #expect(port.secretsChangedNames == [Self.serverName, Self.serverName])
    }

    @Test("an add that fails after it stored a secret still tells the port that the secrets of the name change")
    func aFailedAddAfterAStoreTellsThePort() async throws {
        let port = MCPServersCatalogTests.RecordingConnections()
        let registry = MCPServerRegistry(
            storage: MCPSecretFixtures.FailingSaveStorage(), secrets: MCPSecretFixtures.RecordingSecrets(),
            connections: port)

        await #expect(throws: MCPSecretFixtures.FailingSaveStorage.SaveFailed.self) {
            try await registry.add(Self.oldHTTPEntry, secrets: [Self.secretKey: Self.newSecret])
        }

        // One call before the writes, and one after them.
        #expect(port.secretsChangedNames == [Self.serverName, Self.serverName])
    }

    @Test("a change of the tags alone gives the sessions no edit")
    func aChangeOfTheTagsGivesNoEdit() async throws {
        let port = MCPServersCatalogTests.RecordingConnections()
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage([Self.oldHTTPEntry]), connections: port)

        _ = try await registry.update(named: Self.serverName, with: MCPServerUpdate(addTags: ["work"]))

        #expect(port.editedEntries.isEmpty)
    }

    @Test("a new value of a secret gives the sessions an edit, with the same reference")
    func aNewSecretValueGivesAnEdit() async throws {
        let port = MCPServersCatalogTests.RecordingConnections()
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage([Self.oldHTTPEntry]), secrets: MCPSecretFixtures.RecordingSecrets(),
            connections: port)

        let saved = try await registry.update(
            named: Self.serverName, with: MCPServerUpdate(), secrets: [Self.secretKey: Self.newSecret])
        try #require(saved.transport == Self.oldHTTPEntry.transport)

        #expect(port.editedEntries == [saved])
    }

    // MARK: - A port with no maker

    @Test("with no maker, an enable after an edit makes no connect with the old settings")
    func withNoMakerAnEnableMakesNoOldConnect() async throws {
        let factory = MCPServerDisableTests.CountingFactory()
        let server = try await factory.connectedServer()
        let ground = MCPServerDisableTests.Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.turnOff()
            try await Self.editArgs(of: ground)

            try await ground.turnOn()
            let answer = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: server)
                .call(arguments: MCPServerDisableTests.echoArguments)

            #expect(factory.calls == MCPServerDisableTests.CountingFactory.firstConnectOnly)
            #expect(answer.contains(#""code":"\#(Self.editedCode)""#), "answer: \(answer)")
        }
    }

    @Test("with no maker, a call after an edit of a server that is on is refused with MCP_SERVER_EDITED")
    func withNoMakerACallAfterAnEditIsRefused() async throws {
        let factory = MCPServerDisableTests.CountingFactory()
        let server = try await factory.connectedServer()
        let ground = MCPServerDisableTests.Ground(attaching: server)
        let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await Self.editArgs(of: ground)

            let answer = try await verb.call(arguments: MCPServerDisableTests.echoArguments)

            #expect(
                answer.hasPrefix("Error:") && answer.contains(#""code":"\#(Self.editedCode)""#), "answer: \(answer)")
        }
    }

    @Test("with no maker, an edit of a server that is on closes its connection")
    func withNoMakerAnEditClosesTheConnection() async throws {
        let factory = MCPServerDisableTests.CountingFactory()
        let server = try await factory.connectedServer()
        let ground = MCPServerDisableTests.Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await Self.editArgs(of: ground)

            #expect(await ground.states == [.disconnected])
        }
    }
}
