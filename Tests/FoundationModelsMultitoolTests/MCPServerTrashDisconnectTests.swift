// `MCPServerTrashDisconnectTests` — `trash mcp server` disconnects the server
// in each running session, as `disable mcp server` does, and `restore mcp
// server` connects it again only when the server is on (card
// 01M9ED4VFJ0KM7KCRCAACVYDW9).
//
// The cases use the fixtures of `MCPServerDisableTests`: one connected server
// attached to the live port of the sessions (`MCPSessionConnections`), and a
// registry over that port with a storage that has a Trash. A trash ends the
// connection: the program of a stdio server ends, and the connection of an
// http server closes. A call of a tool of the server is then refused with
// `MCP_SERVER_TRASHED`, a call in flight ends `.lost` with the reason of the
// trash, the surface loses the verbs of the server at the next submission
// boundary, and no live connection object keeps the secret of the server.
//
// No case reads a clock or waits for a time. A case waits for an event: the
// reap of a pid, the end of the message loop of the scripted server, the
// arrival of a call at the held tool, the release of a transport, a change of
// the port, or a staged registry. Each wait ends on a cancel of the case, so
// a missing event fails the case by its name. Each change requires its saved
// result before a case waits for its event.

import Foundation
import FoundationModels
import FoundationModelsExtras
import MCP
import MCPTestServer
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the disconnect of a trashed MCP server.
@Suite("MCPServerTrashDisconnectTests", .timeLimit(.minutes(1)))
struct MCPServerTrashDisconnectTests {
    // MARK: - Fixtures

    /// The name of the server of each case.
    private static let serverName = MCPServerDisableTests.serverName

    /// The code of the refusal of a call of a tool of a trashed server.
    private static let trashedCode = "MCP_SERVER_TRASHED"

    /// The code of the refusal of a call of a tool of a disabled server.
    private static let disabledCode = "MCP_SERVER_DISABLED"

    /// The reason of a call in flight at the trash.
    private static let trashedReason = "The MCP server “\(serverName)” is in the Trash."

    /// The time of each trash. The registry takes it from the caller, so no
    /// case reads a clock.
    static let trashTime = Date(timeIntervalSince1970: 0)

    /// The secret of the server: the value of an http header, or of a stdio
    /// env variable.
    private static let secret = "secret-token-of-the-trashed-server"

    /// The name of the server that a case attaches to another session after
    /// a change, so that its name on the changes of the port marks the end of
    /// the names of the change.
    private static let sentinelName = "sentinel"

    /// A server with the name of the server of each case and another
    /// program: a new server, not the trashed one.
    private static let newServer = MCPServerEntry(
        name: serverName, transport: .stdio(command: "/bin/other", args: [], env: [:]))

    /// A client transport that holds the secret of its server, as the
    /// transport of an http server holds the value of a header. It opens
    /// ``released`` at its deinit: then no object holds it, nor its secret.
    private actor SecretHoldingTransport: WrappingTransport {
        /// The transport every operation delegates to.
        let wrapped: any Transport

        /// The receive stream of ``wrapped``, cached by the connect.
        var wrappedReceiveStream: AsyncThrowingStream<Data, Swift.Error>?

        /// The secret of the server.
        let secret: String

        /// The gate that opens at the deinit of this transport.
        nonisolated let released: TestGate

        /// The logger of this double — a no-op.
        nonisolated let logger = SecretHoldingTransport.noOpLogger(label: "mcp.transport.secret-holding")

        /// Makes a wrapper around `wrapped` that holds `secret`.
        ///
        /// - Parameters:
        ///   - wrapped: The transport to delegate to.
        ///   - secret: The secret of the server.
        ///   - released: The gate to open at the deinit.
        init(wrapping wrapped: any Transport, secret: String, released: TestGate) {
            self.wrapped = wrapped
            self.secret = secret
            self.released = released
        }

        /// Delegates the connect to the wrapped transport.
        ///
        /// - Throws: What the `connect()` of the wrapped transport throws.
        func connect() async throws {
            try await connectWrapped()
        }

        deinit {
            released.open()
        }
    }

    /// A server that connects through a ``SecretHoldingTransport`` over a
    /// new scripted server with the echo tool.
    ///
    /// - Parameters:
    ///   - kind: The transport under the wrapper.
    ///   - released: The gate that the deinit of the transport opens.
    ///   - holder: Keeps each scripted server alive.
    /// - Returns: The connected server.
    /// - Throws: What the connect throws.
    private static func secretHoldingServer(
        over kind: MCPTransportKind, released: TestGate, holder: ScriptedServerHolder
    ) async throws -> MCPServer {
        let server = MCPTestSupport.makeServer(name: serverName)
        try await server.connect(
            via: {
                let scripted = ScriptedServer()
                await scripted.addTool(ScriptedServer.echoTool())
                await holder.retain(scripted)
                return SecretHoldingTransport(
                    wrapping: try await MCPTestSupport.clientTransport(serving: scripted, over: kind),
                    secret: secret, released: released)
            }, backoffPolicy: .default)
        return server
    }

    /// A registry over a port that records each call, with one stdio server
    /// in its storage.
    ///
    /// - Parameter enabled: The switch of the server.
    /// - Returns: The registry and its port.
    private static func recordingRegistry(
        enabled: Bool
    ) -> (registry: MCPServerRegistry, port: MCPServersCatalogTests.RecordingConnections) {
        let port = MCPServersCatalogTests.RecordingConnections()
        let entry = MCPServerEntry(
            name: serverName, transport: .stdio(command: "/bin/\(serverName)", args: [], env: [:]), enabled: enabled)
        return (MCPServerRegistry(storage: InMemoryMCPServerStorage([entry]), connections: port), port)
    }

    // MARK: - The disconnect

    @Test(
        "a trash leaves no open connection of the server, over each transport",
        arguments: [MCPTransportKind.inMemory, .http])
    func aTrashLeavesNoOpenConnection(over kind: MCPTransportKind) async throws {
        let holder = ScriptedServerHolder()
        let server = try await MCPServerDisableTests.connectedServer(
            serving: [ScriptedServer.echoTool()], over: kind, holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            let scripted = try #require(await holder.retained.first)

            try await ground.trash()

            #expect(await MCPServerDisableTests.loopEnded(of: scripted))
        }
    }

    @Test("a trash ends the program of a stdio server")
    func aTrashEndsTheProgramOfAStdioServer() async throws {
        let reaped = Mutex<[pid_t]>([])
        let stdio = try StdioServerProcess(
            command: TestServerLocator.executableURL().path,
            args: [ServerMode.flagName, ServerMode.echo.rawValue],
            name: Self.serverName,
            registry: ProcessRegistry(),
            didReap: { pid in reaped.withLock { $0.append(pid) } })
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        try await server.connect(via: stdio.respawn, backoffPolicy: .default)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        try await ensuring({ await stdio.shutdown() }) {
            let pid = try #require(stdio.currentPid)

            try await ground.trash()

            #expect(reaped.withLock { $0 } == [pid])
        }
    }

    @Test(
        "after a trash, no live connection object holds the secret of the server",
        arguments: [MCPTransportKind.inMemory, .http])
    func noLiveConnectionHoldsTheSecret(over kind: MCPTransportKind) async throws {
        let holder = ScriptedServerHolder()
        let released = TestGate()
        let server = try await Self.secretHoldingServer(over: kind, released: released, holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            try #require(!released.isOpen)

            try await ground.trash()
            // The deinit of the transport opens the gate. A transport that an
            // object still holds never opens it, and the time limit of the
            // suite cancels this wait.
            try await released.wait()

            #expect(await server.client == nil)
        }
    }

    // MARK: - The refusal

    @Test("a call of a tool of a trashed server is refused with MCP_SERVER_TRASHED")
    func aCallAfterATrashIsRefused() async throws {
        let holder = ScriptedServerHolder()
        let server = try await MCPServerDisableTests.connectedServer(
            serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.trash()

            let answer = try await verb.call(arguments: MCPServerDisableTests.echoArguments)

            #expect(
                answer.hasPrefix("Error:") && answer.contains(#""code":"\#(Self.trashedCode)""#), "answer: \(answer)")
        }
    }

    @Test("a call in flight at a trash ends lost, with the reason of the trash")
    func aCallInFlightEndsLost() async throws {
        let held = HeldScriptedTool(named: MCPServerDisableTests.heldToolName)
        let holder = ScriptedServerHolder()
        let server = try await MCPServerDisableTests.connectedServer(serving: [held.scriptedTool], holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ensuring({ await held.release() }) {
                let call = Task { try await server.call(name: MCPServerDisableTests.heldToolName, arguments: nil) }
                try await held.waitForArrival()

                try await ground.trash()
                let outcome = await MCPServerDisableTests.outcome(of: call, releasing: held)

                #expect(
                    throws: MCPServerError.lost(
                        serverName: Self.serverName, toolName: MCPServerDisableTests.heldToolName,
                        underlying: Self.trashedReason)
                ) {
                    try outcome.get()
                }
            }
        }
    }

    // MARK: - The surface

    @Test("a trash takes the verbs of the server off the surface, and a restore puts them back")
    func theSurfaceFollowsTheTrash() async throws {
        let holder = ScriptedServerHolder()
        let server = try await MCPServerDisableTests.connectedServer(
            serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        let builder = try await MultiTool.Builder(mode: .open).withMCP(servers: [server])
        let staging = MCPServerDisableTests.StreamingStaging()
        let refresher = SurfaceRefresher(source: builder.registrySource, staging: staging, servers: [server])
        var stages = staging.stages.makeAsyncIterator()
        try await MCPTestSupport.withConnection(of: server) {
            refresher.start()
            try await ensuring({ await refresher.stop() }) {
                // The snapshot of the connect stages one registry first.
                _ = await stages.next()

                try await ground.trash()
                let trashed = await stages.next()
                try await ground.restore()
                let restored = await stages.next()

                #expect(
                    [trashed, restored].map { $0?.contains(MCPServerDisableTests.echoPath) } == [false, true])
            }
        }
    }

    // MARK: - The restore

    @Test("a restore of an enabled server connects it again")
    func aRestoreOfAnEnabledServerConnectsAgain() async throws {
        let holder = ScriptedServerHolder()
        let server = try await MCPServerDisableTests.connectedServer(
            serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.trash()
            var changes = ground.sessions.changes().makeAsyncIterator()

            try await ground.restore()
            while await ground.states != [.ready], await changes.next() != nil {}

            #expect(await ground.states == [.ready])
        }
    }

    @Test("a restore of an enabled server puts back the servers that its trash disconnected, on")
    func aRestoreOfAnEnabledServerPutsItBackOn() async throws {
        let (registry, port) = Self.recordingRegistry(enabled: true)
        let record = try await registry.trash(named: Self.serverName, at: Self.trashTime)

        let restored = try await registry.restore(named: Self.serverName)
        try #require(restored.enabled)

        #expect(port.restoredIDs == [record.trashID])
        #expect(port.restoredSwitches == [true])
    }

    @Test("a restore of a disabled server puts it back off in the running sessions, after the refusal of the trash")
    func aRestoreOfADisabledServerPutsItBackOff() async throws {
        let (registry, port) = Self.recordingRegistry(enabled: false)
        _ = try await registry.trash(named: Self.serverName, at: Self.trashTime)

        let restored = try await registry.restore(named: Self.serverName)
        try #require(!restored.enabled)

        #expect(port.refusalCodes == [Self.trashedCode])
        #expect(port.restoredSwitches == [false])
    }

    @Test("a trash gives the port the trash id of its record")
    func aTrashGivesTheTrashID() async throws {
        let (registry, port) = Self.recordingRegistry(enabled: true)

        let record = try await registry.trash(named: Self.serverName, at: Self.trashTime)

        #expect(port.trashedIDs == [record.trashID])
    }

    @Test("a restore of the first record after the trash of a new server with the name gives the first trash id")
    func aRestoreOfTheFirstRecordGivesItsTrashID() async throws {
        let (registry, port) = Self.recordingRegistry(enabled: true)
        let first = try await registry.trash(named: Self.serverName, at: Self.trashTime)
        try await registry.add(Self.newServer)
        _ = try await registry.trash(named: Self.serverName, at: Self.trashTime)

        let restored = try await registry.restore(named: Self.serverName, trashID: first.trashID)
        try #require(restored == first.item)

        #expect(port.restoredIDs == [first.trashID])
    }

    @Test("a restore starts a new connect only of the servers that its own trash disconnected")
    func aRestoreConnectsOnlyTheServersOfItsTrash() async throws {
        let held = MCPServerDisableTests.HeldReconnects()
        let factory = MCPServerDisableTests.CountingFactory()
        let first = try await factory.connectedServer()
        let ground = MCPServerDisableTests.Ground(attaching: first, to: held.port)
        let second = try await factory.connectedServer()
        let secondSession = ULID()
        try await MCPTestSupport.withConnection(of: first) {
            try await MCPTestSupport.withConnection(of: second) {
                let record = try await ground.registry.trash(named: Self.serverName, at: Self.trashTime)
                try await ground.registry.add(Self.newServer)
                ground.sessions.attach([second], to: secondSession)
                _ = try await ground.registry.trash(named: Self.serverName, at: Self.trashTime)
                var changes = ground.sessions.changes().makeAsyncIterator()

                _ = try await ground.registry.restore(named: Self.serverName, trashID: record.trashID)
                ground.sessions.attach([MCPTestSupport.makeServer(name: Self.sentinelName)], to: ULID())

                // One new connect gives one name before the sentinel: the
                // server of the first trash, and not the server of the second.
                #expect(await changes.next() == Self.serverName)
                #expect(await changes.next() == Self.sentinelName)
                #expect(await second.isTurnedOff)
                await ground.sessions.detach(session: ground.session)
                await ground.sessions.detach(session: secondSession)
            }
        }
    }

    @Test("a restore of a disabled server keeps it off, and a later call is refused with MCP_SERVER_DISABLED")
    func aRestoreOfADisabledServerKeepsItOff() async throws {
        let holder = ScriptedServerHolder()
        let server = try await MCPServerDisableTests.connectedServer(
            serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.turnOff()
            try await ground.trash()
            let trashed = try await verb.call(arguments: MCPServerDisableTests.echoArguments)
            try #require(trashed.contains(#""code":"\#(Self.trashedCode)""#), "answer: \(trashed)")

            try await ground.restore()
            let answer = try await verb.call(arguments: MCPServerDisableTests.echoArguments)

            #expect(answer.contains(#""code":"\#(Self.disabledCode)""#), "answer: \(answer)")
        }
    }

    // MARK: - The empty of the Trash

    @Test("an empty of the Trash keeps a trashed server disconnected and refused")
    func anEmptyOfTheTrashKeepsItDisconnected() async throws {
        let holder = ScriptedServerHolder()
        let server = try await MCPServerDisableTests.connectedServer(
            serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.trash()

            try await ground.emptyTrash()
            let answer = try await verb.call(arguments: MCPServerDisableTests.echoArguments)

            #expect(await ground.states == [.disconnected])
            #expect(answer.contains(#""code":"\#(Self.trashedCode)""#), "answer: \(answer)")
        }
    }

    @Test("a trash ends a new connect that an enable started before it ran, and the server stays off")
    func aTrashEndsAPendingReconnect() async throws {
        let factory = MCPServerDisableTests.CountingFactory()
        let held = MCPServerDisableTests.HeldReconnects()
        let server = try await factory.connectedServer()
        let ground = MCPServerDisableTests.Ground(attaching: server, to: held.port)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.turnOff()
            try await ground.turnOn()

            try await ground.trash()
            try await ground.emptyTrash()
            await held.releaseAndWaitForEnds(MCPServerDisableTests.oneTask)

            #expect(factory.calls == MCPServerDisableTests.CountingFactory.firstConnectOnly)
            #expect(await server.isTurnedOff)
        }
    }

    @Test("after a trash and an empty of the Trash, a new server with the name and its enable do not connect it")
    func aNewServerWithTheNameDoesNotConnectTheTrashedOne() async throws {
        let holder = ScriptedServerHolder()
        let server = try await MCPServerDisableTests.connectedServer(
            serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.trash()
            try await ground.emptyTrash()
            try #require(await ground.states == [.disconnected])
            try await ground.registry.add(Self.newServer)
            var changes = ground.sessions.changes().makeAsyncIterator()

            try await ground.turnOn()
            // The port gives each name in order: a new connect of the trashed
            // server gives its name before the name of the sentinel.
            ground.sessions.attach([MCPTestSupport.makeServer(name: Self.sentinelName)], to: ULID())

            #expect(await changes.next() == Self.sentinelName)
        }
    }

    @Test("a disable of a new server with the name keeps the refusal of the trash on the trashed server")
    func aDisableOfANewServerKeepsTheTrashRefusal() async throws {
        let holder = ScriptedServerHolder()
        let server = try await MCPServerDisableTests.connectedServer(
            serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.trash()
            try await ground.registry.add(Self.newServer)

            try await ground.turnOff()
            let answer = try await verb.call(arguments: MCPServerDisableTests.echoArguments)

            #expect(answer.contains(#""code":"\#(Self.trashedCode)""#), "answer: \(answer)")
        }
    }

    @Test("a detach takes the marks of the trash off the servers of the session")
    func aDetachTakesTheMarksOff() async throws {
        let held = MCPServerDisableTests.HeldReconnects()
        let factory = MCPServerDisableTests.CountingFactory()
        let server = try await factory.connectedServer()
        let ground = MCPServerDisableTests.Ground(attaching: server, to: held.port)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.trash()
            await ground.sessions.detach(session: ground.session)
            ground.sessions.attach([server], to: ground.session)
            var changes = ground.sessions.changes().makeAsyncIterator()

            await ground.sessions.reconnect(Self.serverName)
            ground.sessions.attach([MCPTestSupport.makeServer(name: Self.sentinelName)], to: ULID())

            #expect(await changes.next() == Self.serverName)
            await ground.sessions.detach(session: ground.session)
        }
    }

    @Test("an attach that replaces the servers of a session takes the marks of the trash off the old servers")
    func anAttachTakesTheMarksOffTheReplacedServers() async throws {
        let held = MCPServerDisableTests.HeldReconnects()
        let factory = MCPServerDisableTests.CountingFactory()
        let server = try await factory.connectedServer()
        let ground = MCPServerDisableTests.Ground(attaching: server, to: held.port)
        let otherSession = ULID()
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.trash()
            ground.sessions.attach([], to: ground.session)
            ground.sessions.attach([server], to: otherSession)
            var changes = ground.sessions.changes().makeAsyncIterator()

            await ground.sessions.reconnect(Self.serverName)
            ground.sessions.attach([MCPTestSupport.makeServer(name: Self.sentinelName)], to: ULID())

            #expect(await changes.next() == Self.serverName)
            await ground.sessions.detach(session: otherSession)
        }
    }

    // MARK: - The answer

    @Test(
        "the answer of restore mcp server says what the servers that the trash of the record disconnected do",
        arguments: [
            (true, ["makes a new connect"]),
            (false, ["The server is off.", "MCP_SERVER_DISABLED"]),
        ])
    func theAnswerOfARestoreFollowsTheSwitch(enabled: Bool, parts: [String]) async throws {
        let (registry, _) = Self.recordingRegistry(enabled: enabled)
        let tool = try MCPServersTool(registry: registry) { _ in true }
        _ = try await registry.trash(named: Self.serverName, at: Self.trashTime)

        let answer = try await tool.call(
            arguments: SessionsToolFixtures.payload("restore mcp server", [("id", Self.serverName)]))

        #expect(parts.allSatisfy(answer.contains), "answer: \(answer)")
    }

    @Test("the answer of trash mcp server says that each running session disconnects the server now")
    func theAnswerOfATrashSaysDisconnectedNow() async throws {
        let holder = ScriptedServerHolder()
        let server = try await MCPServerDisableTests.connectedServer(
            serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = MCPServerDisableTests.Ground(attaching: server)
        let tool = try MCPServersTool(registry: ground.registry) { _ in true }
        try await MCPTestSupport.withConnection(of: server) {
            let answer = try await tool.call(
                arguments: SessionsToolFixtures.payload("trash mcp server", [("id", Self.serverName)]))

            #expect(answer.contains("Each session that runs now disconnects the server now"), "answer: \(answer)")
        }
    }
}

extension MCPServerDisableTests.Ground {
    /// Moves the server to the Trash through the registry, and requires the
    /// saved record before a case waits for an event of the trash.
    ///
    /// - Throws: An error of the registry, or the failed requirement.
    func trash() async throws {
        let record = try await registry.trash(
            named: MCPServerDisableTests.serverName, at: MCPServerTrashDisconnectTests.trashTime)
        try #require(record.item.name == MCPServerDisableTests.serverName)
    }

    /// Puts the server back from the Trash through the registry, and requires
    /// the saved server before a case waits for an event of the restore.
    ///
    /// - Throws: An error of the registry, or the failed requirement.
    func restore() async throws {
        let entry = try await registry.restore(named: MCPServerDisableTests.serverName)
        try #require(entry.name == MCPServerDisableTests.serverName)
    }

    /// Deletes each record of the Trash through the registry, and requires
    /// the one deleted record.
    ///
    /// - Throws: An error of the registry, or the failed requirement.
    func emptyTrash() async throws {
        let deleted = try await registry.emptyTrash()
        try #require(deleted.map(\.item.name) == [MCPServerDisableTests.serverName])
    }
}
