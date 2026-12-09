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
    private static let newSecret = "new-secret-of-the-server"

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
    private static func keychainWithTheOldSecret() -> MCPServerSecretsTests.RecordingSecrets {
        let keychain = MCPServerSecretsTests.RecordingSecrets()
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
        of headers: [String: String], in keychain: MCPServerSecretsTests.RecordingSecrets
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
                let scripted = ScriptedServer()
                await scripted.addTool(ScriptedServer.echoTool())
                await holder.retain(scripted)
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
                    env: env.sorted { $0.key < $1.key }.map { StdioServerProcess.EnvVariable(name: $0.key, value: $0.value) },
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

        /// The gates of the secret of each entry, by the entry.
        private let gates = Mutex<[MCPServerEntry: SecretGates]>([:])

        /// Keeps each scripted server alive.
        private let holder = ScriptedServerHolder()

        /// The gates of the secret of `entry`, or `nil` when no factory of
        /// it was made.
        ///
        /// - Parameter entry: The entry.
        /// - Returns: The gates.
        func gates(of entry: MCPServerEntry) -> SecretGates? {
            gates.withLock { $0[entry] }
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
            gates.withLock { $0[entry] = SecretGates(factory: secret.released, transport: transportReleased) }
            return { [holder] in
                let scripted = ScriptedServer()
                await scripted.addTool(ScriptedServer.echoTool())
                await holder.retain(scripted)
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
                let scripted = ScriptedServer()
                await scripted.addTool(ScriptedServer.echoTool())
                await holder.retain(scripted)
                return try await scripted.startOnInMemoryPair()
            }
        }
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
        /// session of a new port with `transports`, and makes a registry
        /// over the port that stores `entry`.
        ///
        /// - Parameters:
        ///   - entry: The server.
        ///   - keychain: The Keychain of the case.
        ///   - transports: The transport factory maker of the host.
        /// - Throws: What the connect throws.
        init(
            entry: MCPServerEntry, keychain: MCPServerSecretsTests.RecordingSecrets,
            transports: @escaping MCPSessionConnections.TransportFactoryMaker
        ) async throws {
            server = MCPTestSupport.makeServer(name: entry.name)
            try await server.connect(via: transports(entry), backoffPolicy: .default)
            sessions = MCPSessionConnections(logger: MCPSessionConnections.defaultLogger, transports: transports)
            sessions.attach([server], to: session)
            registry = MCPServerRegistry(
                storage: InMemoryMCPServerStorage([entry]), secrets: keychain, connections: sessions)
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

        /// Gives the http server the new address and the new secret.
        ///
        /// - Throws: An error of the registry, or the failed requirement.
        func editAddressAndSecret() async throws {
            try await edit(
                MCPServerUpdate(url: MCPServerEditReconnectTests.newAddress),
                secrets: [MCPServerEditReconnectTests.secretKey: MCPServerEditReconnectTests.newSecret],
                saving: MCPServerEditReconnectTests.newHTTPTransport)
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
        "after an edit of the address and the secret of an http server, its connection reaches the new address with the new secret",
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
            entry: try Self.oldStdioEntry(), keychain: MCPServerSecretsTests.RecordingSecrets(),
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
        "after an edit, no live object holds the old secret of the server",
        arguments: [true, false])
    func noLiveObjectHoldsTheOldSecret(whileOff: Bool) async throws {
        let factories = SecretHoldingFactories()
        let ground = try await Ground(
            entry: Self.oldHTTPEntry, keychain: factories.keychain, transports: { factories.factory(of: $0) })
        try await MCPTestSupport.withConnection(of: ground.server) {
            let old = try #require(factories.gates(of: Self.oldHTTPEntry))

            try await Self.edit(ground, whileOff: whileOff) { try await ground.editAddressAndSecret() }
            // The deinit of the factory and of the transport opens each gate.
            // An object that an object still holds never opens it, and the
            // time limit of the suite cancels the wait.
            try await old.factory.wait()
            try await old.transport.wait()

            #expect(old.factory.isOpen && old.transport.isOpen)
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
            let record = try await ground.registry.trash(named: Self.serverName, at: MCPServerTrashDisconnectTests.trashTime)
            try #require(record.item == Self.oldHTTPEntry)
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
            storage: InMemoryMCPServerStorage([Self.oldHTTPEntry]), secrets: MCPServerSecretsTests.RecordingSecrets(),
            connections: port)

        let saved = try await registry.update(
            named: Self.serverName, with: MCPServerUpdate(name: "renamed", url: Self.newAddress))

        #expect(port.editedServers == [Self.serverName] && port.editedEntries == [saved])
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
            storage: InMemoryMCPServerStorage([Self.oldHTTPEntry]), secrets: MCPServerSecretsTests.RecordingSecrets(),
            connections: port)

        let saved = try await registry.update(
            named: Self.serverName, with: MCPServerUpdate(), secrets: [Self.secretKey: Self.newSecret])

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
            let edited = try await ground.registry.update(
                named: Self.serverName, with: MCPServerUpdate(args: Self.newArgs))
            try #require(edited.transport == Self.newDisableGroundTransport)
            let changes = ground.sessions.changes()

            try await ground.turnOn()
            // The start and the end of the new connect each give one name.
            await MCPServerDisableTests.waitFor(MCPServerDisableTests.startAndEnd, of: changes)

            #expect(factory.calls == MCPServerDisableTests.CountingFactory.firstConnectOnly)
        }
    }

    @Test("with no maker, an edit of a server that is on closes its connection")
    func withNoMakerAnEditClosesTheConnection() async throws {
        let factory = MCPServerDisableTests.CountingFactory()
        let server = try await factory.connectedServer()
        let ground = MCPServerDisableTests.Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            let edited = try await ground.registry.update(
                named: Self.serverName, with: MCPServerUpdate(args: Self.newArgs))
            try #require(edited.transport == Self.newDisableGroundTransport)

            #expect(await ground.states == [.disconnected])
        }
    }
}
