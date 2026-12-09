// `MCPServerDisableTests` — `disable mcp server` disconnects the server in
// each running session, and `enable mcp server` connects it again (card
// 01M9E6Q03JVVMP8C6NMQHFCKJM).
//
// Each case attaches one connected server to the live port of the sessions
// (`MCPSessionConnections`), and changes the switch through the registry over
// that port. A disable ends the connection: the program of a stdio server
// ends, and the connection of an http server closes. A call of a tool of the
// server is then refused with `MCP_SERVER_DISABLED`, a call in flight ends
// `.lost` with the reason of the disable, and the surface loses the verbs of
// the server at the next submission boundary. An enable connects it again.
//
// No case reads a clock or waits for a time. A case waits for an event: the
// reap of a pid, the end of the message loop of the scripted server, the
// arrival of a call at the held tool, a change of the port, or a staged
// registry. Each wait ends on a cancel of the case, so a missing event fails
// the case by its name. Each switch requires its saved result before a case
// waits for its event.

import Foundation
import FoundationModels
import FoundationModelsExtras
import MCP
import MCPTestServer
import Synchronization
import TelemetryTestSupport
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the disconnect of a disabled MCP server.
@Suite("MCPServerDisableTests", .timeLimit(.minutes(1)))
struct MCPServerDisableTests {
    // MARK: - Fixtures

    /// The name of the server of each case.
    private static let serverName = "github"

    /// The name of the held tool of the in-flight case.
    private static let heldToolName = "held"

    /// The text each case sends to the echo tool.
    private static let echoText = "hi"

    /// The count of names that one new connect gives on the changes of the
    /// port: its start and its end.
    private static let startAndEnd = 2

    /// The count of tasks of a new connect that one enable starts.
    private static let oneTask = 1

    /// The count of tasks of a new connect that two enables start.
    private static let twoTasks = 2

    /// The path of the echo verb of the server on the surface.
    private static let echoPath = "\(serverName).\(ScriptedServer.echoToolName)"

    /// A staging that gives each staged registry, as its paths, in stage
    /// order, on one stream.
    private final class StreamingStaging: RegistryStaging {
        /// The paths of each staged registry, in stage order.
        let stages: AsyncStream<[String]>

        /// The continuation of ``stages``.
        private let continuation: AsyncStream<[String]>.Continuation

        /// Makes the staging.
        init() {
            (stages, continuation) = AsyncStream.makeStream()
        }

        /// Gives the paths of `registry` on ``stages``.
        ///
        /// - Parameter registry: The registry to stage.
        func stage(_ registry: MultiTool.Registry) {
            continuation.yield(registry.surface.entries.map(\.path))
        }
    }

    /// The pieces of one case: the server, the live port with the server
    /// attached to one session, and the registry over that port.
    private struct Ground {
        /// The connected server.
        let server: MCPServer

        /// The live port of the sessions.
        let sessions: MCPSessionConnections

        /// The registry over ``sessions``.
        let registry: MCPServerRegistry

        /// The session that has the server.
        let session = ULID()

        /// Attaches `server` to one session of `sessions`, and makes a
        /// registry over the port that stores one stdio server of the name of
        /// `server`.
        ///
        /// - Parameters:
        ///   - server: The connected server.
        ///   - sessions: The port. The default is a new port.
        init(attaching server: MCPServer, to sessions: MCPSessionConnections = MCPSessionConnections()) {
            self.server = server
            self.sessions = sessions
            sessions.attach([server], to: session)
            registry = MCPServerRegistry(
                storage: InMemoryMCPServerStorage([
                    MCPServerEntry(
                        name: MCPServerDisableTests.serverName, transport: .stdio(command: "/bin/github", args: [], env: [:]))
                ]),
                connections: sessions)
        }

        /// Turns the server off through the registry, and requires the saved
        /// switch before a case waits for an event of the disable.
        ///
        /// - Throws: An error of the registry, or the failed requirement.
        func turnOff() async throws {
            let saved = try await registry.setEnabled(false, named: MCPServerDisableTests.serverName)
            try #require(!saved.enabled)
        }

        /// Turns the server on through the registry, and requires the saved
        /// switch before a case waits for an event of the enable.
        ///
        /// - Throws: An error of the registry, or the failed requirement.
        func turnOn() async throws {
            let saved = try await registry.setEnabled(true, named: MCPServerDisableTests.serverName)
            try #require(saved.enabled)
        }

        /// The states of the connections of the server, one for each session.
        var states: [MCPServerState] {
            get async {
                await registry.connections(of: MCPServerDisableTests.serverName).map(\.state)
            }
        }
    }

    /// A server that connects through a factory, which makes a new scripted
    /// server with `tools` for each connect, so that a reconnect works.
    ///
    /// - Parameters:
    ///   - tools: The tools of each scripted server.
    ///   - kind: The transport of each connect.
    ///   - holder: Keeps each scripted server alive.
    /// - Returns: The connected server.
    /// - Throws: What the connect throws.
    private static func connectedServer(
        serving tools: [ScriptedTool], over kind: MCPTransportKind = .inMemory, holder: ScriptedServerHolder
    ) async throws -> MCPServer {
        let server = MCPTestSupport.makeServer(name: serverName)
        try await server.connect(
            via: {
                let scripted = ScriptedServer()
                for tool in tools {
                    await scripted.addTool(tool)
                }
                await holder.retain(scripted)
                return try await MCPTestSupport.clientTransport(serving: scripted, over: kind)
            }, backoffPolicy: .default)
        return server
    }

    /// The outcome of a call that a held tool can hold, with a wait that ends
    /// on a cancel: a cancel of the case (for example its time limit) cancels
    /// the call and releases the held tool, so the call ends and the check of
    /// the case fails by its name.
    ///
    /// - Parameters:
    ///   - call: The task of the call.
    ///   - held: The tool that holds the call.
    /// - Returns: The outcome of the call.
    private static func outcome(
        of call: Task<CallTool.Result, any Error>, releasing held: HeldScriptedTool
    ) async -> Result<CallTool.Result, any Error> {
        await withTaskCancellationHandler {
            await call.result
        } onCancel: {
            call.cancel()
            Task { await held.release() }
        }
    }

    /// A transport factory that counts its calls. Each call builds a new
    /// scripted server with the echo tool.
    private final class CountingFactory: Sendable {
        /// The count of calls of the first connect alone.
        static let firstConnectOnly = 1

        /// The count of the calls so far.
        private let count = Mutex(0)

        /// Keeps each scripted server alive.
        private let holder = ScriptedServerHolder()

        /// The count of the calls so far.
        var calls: Int {
            count.withLock { $0 }
        }

        /// Makes one transport.
        ///
        /// - Returns: The transport.
        /// - Throws: What the start of the scripted server throws.
        func make() async throws -> any Transport {
            count.withLock { $0 += 1 }
            let scripted = ScriptedServer()
            await scripted.addTool(ScriptedServer.echoTool())
            await holder.retain(scripted)
            return try await scripted.startOnInMemoryPair()
        }

        /// A server named ``MCPServerDisableTests/serverName`` that connects
        /// through this factory.
        ///
        /// - Returns: The connected server.
        /// - Throws: What the connect throws.
        func connectedServer() async throws -> MCPServer {
            let server = MCPTestSupport.makeServer(name: MCPServerDisableTests.serverName)
            try await server.connect(via: { try await self.make() }, backoffPolicy: .default)
            return server
        }
    }

    /// The hooks of the tasks of a new connect of a port: each task waits at
    /// its start until the case opens ``hold`` or cancels the task, and each
    /// task gives one event on ``ends`` at its end.
    private final class HeldReconnects: Sendable {
        /// The gate at the start of each task.
        let hold = TestGate()

        /// One event for the end of each task.
        let ends: AsyncStream<Void>

        /// The continuation of ``ends``.
        private let continuation: AsyncStream<Void>.Continuation

        /// Makes the hooks, with the gate closed.
        init() {
            (ends, continuation) = AsyncStream.makeStream()
        }

        /// The hooks to give the port.
        var hooks: MCPSessionConnections.ReconnectTaskHooks {
            MCPSessionConnections.ReconnectTaskHooks(
                start: { [hold] in try? await hold.wait() },
                end: { [continuation] in continuation.yield() })
        }

        /// A port with these hooks.
        var port: MCPSessionConnections {
            MCPSessionConnections(logger: MCPSessionConnections.defaultLogger, hooks: hooks)
        }

        /// Opens the gate, and waits until `count` tasks ended. A cancel of
        /// the case ends the wait.
        ///
        /// - Parameter count: The count of tasks.
        func releaseAndWaitForEnds(_ count: Int) async {
            hold.open()
            var iterator = ends.makeAsyncIterator()
            for _ in 0..<count {
                if await iterator.next() == nil {
                    return
                }
            }
        }
    }

    /// Whether the message loop of `scripted` ended: its transport closed.
    /// The wait ends on a cancel of the case too: the cancel drops the
    /// transport, and the answer is then false, so the check of the case
    /// fails by its name.
    ///
    /// - Parameter scripted: The scripted server.
    /// - Returns: True when the loop ended with no cancel.
    private static func loopEnded(of scripted: ScriptedServer) async -> Bool {
        await withTaskCancellationHandler {
            await scripted.waitUntilCompleted()
            return !Task.isCancelled
        } onCancel: {
            Task { await scripted.dropTransport() }
        }
    }

    /// The arguments of one call of the echo verb.
    private static var echoArguments: GeneratedContent {
        GeneratedContent(properties: [ScriptedServer.echoTextArgument: echoText])
    }

    /// Waits until `changes` gave `count` names, or ended on a cancel.
    ///
    /// - Parameters:
    ///   - changes: The changes of the port.
    ///   - count: The count of names to wait for.
    private static func waitFor(_ count: Int, of changes: AsyncStream<String>) async {
        var iterator = changes.makeAsyncIterator()
        for _ in 0..<count {
            if await iterator.next() == nil {
                return
            }
        }
    }

    // MARK: - The disconnect

    @Test(
        "a disable leaves no open connection of the server, over each transport",
        arguments: [MCPTransportKind.inMemory, .http])
    func aDisableLeavesNoOpenConnection(over kind: MCPTransportKind) async throws {
        let holder = ScriptedServerHolder()
        let server = try await Self.connectedServer(serving: [ScriptedServer.echoTool()], over: kind, holder: holder)
        let ground = Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            let scripted = try #require(await holder.retained.first)

            try await ground.turnOff()

            #expect(await Self.loopEnded(of: scripted))
        }
    }

    @Test("a disable ends the program of a stdio server")
    func aDisableEndsTheProgramOfAStdioServer() async throws {
        let reaped = Mutex<[pid_t]>([])
        let stdio = try StdioServerProcess(
            command: TestServerLocator.executableURL().path,
            args: [ServerMode.flagName, ServerMode.echo.rawValue],
            name: Self.serverName,
            registry: ProcessRegistry(),
            didReap: { pid in reaped.withLock { $0.append(pid) } })
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        try await server.connect(via: stdio.respawn, backoffPolicy: .default)
        let ground = Ground(attaching: server)
        try await ensuring({ await stdio.shutdown() }) {
            let pid = try #require(stdio.currentPid)

            try await ground.turnOff()

            #expect(reaped.withLock { $0 } == [pid])
        }
    }

    @Test("a detached session has no connection of the server")
    func aDetachedSessionHasNoConnection() async throws {
        let holder = ScriptedServerHolder()
        let server = try await Self.connectedServer(serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            await ground.sessions.detach(session: ground.session)

            #expect(await ground.states.isEmpty)
        }
    }

    @Test("a detach ends a new connect that an enable started before it ran, and no connect comes after it")
    func aDetachEndsAPendingReconnect() async throws {
        let factory = CountingFactory()
        let held = HeldReconnects()
        let server = try await factory.connectedServer()
        let ground = Ground(attaching: server, to: held.port)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.turnOff()
            try await ground.turnOn()

            await ground.sessions.detach(session: ground.session)
            await held.releaseAndWaitForEnds(Self.oneTask)

            #expect(factory.calls == CountingFactory.firstConnectOnly)
        }
    }

    @Test("a disable ends a new connect that an enable started before it ran, and the server stays off")
    func aDisableAfterAnEnableLeavesItOff() async throws {
        let factory = CountingFactory()
        let held = HeldReconnects()
        let server = try await factory.connectedServer()
        let ground = Ground(attaching: server, to: held.port)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.turnOff()
            try await ground.turnOn()

            try await ground.turnOff()
            await held.releaseAndWaitForEnds(Self.oneTask)

            #expect(factory.calls == CountingFactory.firstConnectOnly)
            #expect(await server.isTurnedOff)
        }
    }

    @Test("a disable after two enables ends the new connect of each enable, and the server stays off")
    func aDisableAfterTwoEnablesLeavesItOff() async throws {
        let factory = CountingFactory()
        let held = HeldReconnects()
        let server = try await factory.connectedServer()
        let ground = Ground(attaching: server, to: held.port)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.turnOff()
            try await ground.turnOn()
            try await ground.turnOn()

            try await ground.turnOff()
            await held.releaseAndWaitForEnds(Self.twoTasks)

            #expect(factory.calls == CountingFactory.firstConnectOnly)
            #expect(await server.isTurnedOff)
        }
    }

    // MARK: - The refusal

    @Test("a call of a tool of a disabled server is refused with MCP_SERVER_DISABLED")
    func aCallAfterADisableIsRefused() async throws {
        let holder = ScriptedServerHolder()
        let server = try await Self.connectedServer(serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = Ground(attaching: server)
        let verb = try await MCPTestSupport.tool(named: ScriptedServer.echoToolName, on: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.turnOff()

            let answer = try await verb.call(arguments: Self.echoArguments)

            #expect(
                answer.hasPrefix("Error:") && answer.contains(#""code":"MCP_SERVER_DISABLED""#), "answer: \(answer)")
        }
    }

    @Test("a call in flight at a disable ends lost, with the reason of the disable")
    func aCallInFlightEndsLost() async throws {
        let held = HeldScriptedTool(named: Self.heldToolName)
        let holder = ScriptedServerHolder()
        let server = try await Self.connectedServer(serving: [held.scriptedTool], holder: holder)
        let ground = Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ensuring({ await held.release() }) {
                let call = Task { try await server.call(name: Self.heldToolName, arguments: nil) }
                try await held.waitForArrival()

                try await ground.turnOff()
                let outcome = await Self.outcome(of: call, releasing: held)

                #expect(
                    throws: MCPServerError.lost(
                        serverName: Self.serverName, toolName: Self.heldToolName,
                        underlying: MCPServerDisabledRefusal(server: Self.serverName).message)
                ) {
                    try outcome.get()
                }
            }
        }
    }

    // MARK: - The enable

    @Test("an enable after a disable connects the server again")
    func anEnableConnectsAgain() async throws {
        let holder = ScriptedServerHolder()
        let server = try await Self.connectedServer(serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.turnOff()
            var changes = ground.sessions.changes().makeAsyncIterator()

            try await ground.turnOn()
            while await ground.states != [.ready], await changes.next() != nil {}

            #expect(await ground.states == [.ready])
        }
    }

    @Test("a new connect after an enable that fails is reported to the logger")
    func aFailedReconnectIsLogged() async throws {
        let records = try await TelemetryCapture.run(forbidding: []) { context in
            let (scripted, server) = try await MCPTestSupport.connectedMCPServer(serving: [], name: Self.serverName)
            let ground = Ground(attaching: server, to: MCPSessionConnections(logger: context.logger))
            return try await MCPTestSupport.withConnection(of: server) {
                try await ground.turnOff()
                let changes = ground.sessions.changes()

                try await ground.turnOn()
                // The start and the end of the new connect each give one name.
                await Self.waitFor(Self.startAndEnd, of: changes)
                withExtendedLifetime(scripted) {}
                return context.logRecords
            }
        }

        let failed = try #require(LogReadback.records(.mcpReconnectAfterEnableFailed, in: records).first)
        #expect(failed.level == .warning)
    }

    // MARK: - The rebuild

    @Test("a rebuild leaves out a server that the user turned off")
    func aRebuildLeavesOutATurnedOffServer() async throws {
        let holder = ScriptedServerHolder()
        let server = try await Self.connectedServer(serving: [ScriptedServer.echoTool()], holder: holder)
        let builder = try await MultiTool.Builder(mode: .open).withMCP(servers: [server])
        try await MCPTestSupport.withConnection(of: server) {
            await server.disconnect(refusing: MCPServerDisabledRefusal(server: Self.serverName))

            let rebuilt = try await builder.registrySource.rebuildRegistry()

            #expect(!rebuilt.surface.entries.map(\.path).contains(Self.echoPath))
        }
    }

    @Test("a rebuild with a server that the host disconnected for another reason still throws notReady")
    func aRebuildWithADisconnectedServerThrows() async throws {
        let holder = ScriptedServerHolder()
        let server = try await Self.connectedServer(serving: [ScriptedServer.echoTool()], holder: holder)
        let builder = try await MultiTool.Builder(mode: .open).withMCP(servers: [server])
        await server.disconnect()

        await #expect(throws: MCPServerError.notReady(.disconnected)) {
            try await builder.registrySource.rebuildRegistry()
        }
    }

    // MARK: - The surface

    @Test("a disable takes the verbs of the server off the surface, and an enable puts them back")
    func theSurfaceFollowsTheSwitch() async throws {
        let holder = ScriptedServerHolder()
        let server = try await Self.connectedServer(serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = Ground(attaching: server)
        let builder = try await MultiTool.Builder(mode: .open).withMCP(servers: [server])
        let staging = StreamingStaging()
        let refresher = SurfaceRefresher(source: builder.registrySource, staging: staging, servers: [server])
        var stages = staging.stages.makeAsyncIterator()
        try await MCPTestSupport.withConnection(of: server) {
            refresher.start()
            try await ensuring({ await refresher.stop() }) {
                // The snapshot of the connect stages one registry first.
                _ = await stages.next()

                try await ground.turnOff()
                let off = await stages.next()
                try await ground.turnOn()
                let on = await stages.next()

                #expect([off, on].map { $0?.contains(Self.echoPath) } == [false, true])
            }
        }
    }
}
