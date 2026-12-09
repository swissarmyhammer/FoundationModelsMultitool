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
// reap of a pid, the arrival of a call at the held tool, a change of the
// port, or a staged registry.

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

    /// The path of the echo verb of the server on the surface.
    private static let echoPath = "\(serverName).\(ScriptedServer.echoToolName)"

    /// Keeps each scripted server of a factory alive for the whole case.
    private actor ScriptedServerHolder {
        /// The servers retained so far.
        private var servers: [ScriptedServer] = []

        /// Retains `server`.
        ///
        /// - Parameter server: The server to keep alive.
        func retain(_ server: ScriptedServer) {
            servers.append(server)
        }
    }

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

        /// Attaches `server` to one session of a new port, and makes a
        /// registry over the port that stores one stdio server of the name of
        /// `server`.
        ///
        /// - Parameter server: The connected server.
        init(attaching server: MCPServer) {
            self.server = server
            sessions = MCPSessionConnections()
            sessions.attach([server], to: ULID())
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

    /// The arguments of one call of the echo tool.
    private static var echoArguments: [String: Value] {
        [ScriptedServer.echoTextArgument: .string(echoText)]
    }

    /// The text of the first content block of `result`.
    ///
    /// - Parameter result: The result of a call.
    /// - Returns: The text, or an empty text when the first block is no text.
    private static func text(of result: CallTool.Result) -> String {
        guard case .text(let text, _, _) = result.content.first else {
            return ""
        }
        return text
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
            try await ground.turnOff()

            #expect(await ground.states == [.disconnected])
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
        let sessions = MCPSessionConnections()
        let session = ULID()
        sessions.attach([server], to: session)
        try await MCPTestSupport.withConnection(of: server) {
            sessions.detach(session: session)

            #expect(await sessions.connections(of: Self.serverName).isEmpty)
        }
    }

    // MARK: - The refusal

    @Test("a call of a tool of a disabled server is refused with MCP_SERVER_DISABLED")
    func aCallAfterADisableIsRefused() async throws {
        let holder = ScriptedServerHolder()
        let server = try await Self.connectedServer(serving: [ScriptedServer.echoTool()], holder: holder)
        let ground = Ground(attaching: server)
        try await MCPTestSupport.withConnection(of: server) {
            try await ground.turnOff()

            let result = try await server.call(name: ScriptedServer.echoToolName, arguments: Self.echoArguments)

            #expect(Self.text(of: result) == MCPServerDisabledRefusal(server: Self.serverName).toolAnswer)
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
