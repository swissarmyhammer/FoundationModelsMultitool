import MCP
import MCPTestServer
import Testing

@testable import MultitoolTestSupport

/// Tests of the in-process HTTP loopback: a bare `MCP.Client` over
/// `HTTPClientTransport(endpoint:configuration:)` against a `ScriptedServer`
/// served through `LoopbackHTTPServer`, in one process, with no socket.
///
/// The three loopback tools (`echo`, `elicitEcho`, `elicitURL`) and the
/// `tools/list_changed` notification are the cases. The last test runs one case
/// over both transports of ``MCPTransportKind``.
///
/// The suite is `.serialized` so its tests run one at a time. Each test holds a
/// live SSE stream and a registry entry of `LoopbackHTTPServer` open for its
/// whole body, and that registry is process-wide, so one test at a time keeps
/// each of them owned by exactly one test. This is a platform-native
/// serialization trait, not an environment switch, and every test still runs on
/// every `swift test`.
///
/// The trait is not what makes a server-to-client message arrive. An earlier
/// note here said several open streams loaded the shared cooperative thread
/// pool past a threshold; that was measured wrong. The message was dropped, and
/// not delayed — see `concurrencyGate` in `LoopbackHTTPServer.swift`.
@Suite("LoopbackHTTPServer", .serialized)
struct LoopbackHTTPServerTests {
    /// The client name every test of this suite connects under.
    private static let clientName = "LoopbackHTTPServerTestClient"

    /// The text the echo test sends and expects back.
    private static let echoText = "over the loopback"

    /// The answer the elicitation test scripts the client to give.
    private static let scriptedAnswer = "42"

    /// The client capabilities the card names: form and URL elicitation.
    private static let elicitingCapabilities = Client.Capabilities(
        elicitation: Client.Capabilities.Elicitation(form: .init(), url: .init()))

    /// A counter of client-observed notifications. The SSE delivery of the
    /// server and the message loop of the client run on separate tasks, so
    /// the test waits on ``firstObserved`` and not on a poll.
    private actor NotificationCounter {
        /// How many notifications were observed.
        private(set) var count = 0

        /// The gate that the first notification opens.
        nonisolated let firstObserved = TestGate()

        /// Counts one notification, and opens ``firstObserved``.
        func increment() {
            count += 1
            firstObserved.open()
        }
    }

    /// A started loopback with a client connected over it.
    private struct Connection {
        /// The loopback server, to stop at the end of the test.
        let loopback: LoopbackHTTPServer

        /// The connected client.
        let client: Client

        /// Disconnects the client, then stops the loopback.
        func close() async {
            await client.disconnect()
            await loopback.stop()
        }
    }

    /// Starts `scripted` behind a loopback and connects a fresh client over
    /// `HTTPClientTransport(endpoint:configuration:)`, then waits until the
    /// standalone SSE stream of the client is open, so a server-initiated
    /// message has a stream to go to.
    ///
    /// A started loopback holds the one process-wide gate of
    /// `LoopbackHTTPServer` until its `stop()`, so a connect that throws after
    /// the start stops the loopback before it rethrows. A loopback nobody stops
    /// parks every later `.http` test of the process for ever, which reports as
    /// a hang of the whole run and not as the one failure that caused it.
    ///
    /// - Parameters:
    ///   - scripted: The server to serve.
    ///   - capabilities: The client capabilities to advertise.
    /// - Returns: The loopback and the connected client.
    /// - Throws: What the start or the connect throws.
    private func connect(
        to scripted: ScriptedServer,
        advertising capabilities: Client.Capabilities = .init()
    ) async throws -> Connection {
        let loopback = LoopbackHTTPServer(serving: scripted)
        let (endpoint, configuration) = try await loopback.start()
        do {
            let client = MCPTestSupport.makeClient(name: Self.clientName, capabilities: capabilities)
            _ = try await client.connect(
                transport: HTTPClientTransport(endpoint: endpoint, configuration: configuration))
            await loopback.waitUntilServingEventStream()
            return Connection(loopback: loopback, client: client)
        } catch {
            await loopback.stop()
            throw error
        }
    }

    // MARK: - initialize, tools/list, tools/call

    @Test("a client completes initialize, tools/list and a tools/call of echo over the loopback")
    func initializeListAndCallEcho() async throws {
        let scripted = ScriptedServer()
        await scripted.addLoopbackTools()
        let connection = try await connect(to: scripted)
        try await ensuring({ await connection.close() }) {
            let page = try await connection.client.listTools()
            #expect(page.tools.map(\.name) == ScriptedServer.loopbackToolNames)

            let result = try await connection.client.callTool(
                name: ScriptedServer.echoToolName,
                arguments: [ScriptedServer.echoTextArgument: .string(Self.echoText)])
            #expect(result.content == [.text(text: Self.echoText, annotations: nil, _meta: nil)])
        }
    }

    // MARK: - elicitation/create over the loopback

    @Test("a server-initiated elicitation/create reaches the client, and the answer returns to the tool")
    func elicitEchoRoundTrip() async throws {
        let scripted = ScriptedServer()
        await scripted.addLoopbackTools()
        let connection = try await connect(to: scripted, advertising: Self.elicitingCapabilities)
        try await ensuring({ await connection.close() }) {
            await connection.client.withElicitationHandler { params in
                guard case .form(let formParams) = params else {
                    return CreateElicitation.Result(action: .decline)
                }
                #expect(formParams.message == ScriptedServer.elicitEchoMessage)
                return CreateElicitation.Result(
                    action: .accept, content: [ScriptedServer.elicitEchoAnswerField: .string(Self.scriptedAnswer)])
            }

            let context = try await connection.client.send(
                CallTool.request(.init(name: ScriptedServer.elicitEchoToolName)))
            let result = try await context.value
            #expect(result.isError != true)
            #expect(
                result.structuredContent?.objectValue?[ScriptedServer.elicitEchoAnswerField]?.stringValue
                    == Self.scriptedAnswer)
        }
    }

    // MARK: - tools/list_changed over the SSE stream

    @Test("notifications/tools/list_changed reaches the client over the loopback SSE stream")
    func toolListChangedOverEventStream() async throws {
        let scripted = ScriptedServer()
        await scripted.addLoopbackTools()
        let connection = try await connect(to: scripted)
        try await ensuring({ await connection.close() }) {
            let counter = NotificationCounter()
            await connection.client.onNotification(ToolListChangedNotification.self) { _ in
                await counter.increment()
            }
            try await scripted.emitToolListChanged()

            try await counter.firstObserved.wait()
            #expect(await counter.count == 1)
        }
    }

    // MARK: - a message before the event stream

    /// The order is fixed: the loopback holds the `GET` of the client, the
    /// server sends `notifications/tools/list_changed`, which belongs to no
    /// call, the `GET` goes on, and the event stream is served. Then the
    /// server sends `notifications/elicitation/complete`. The two
    /// notifications go on the event stream, in their order, and the client
    /// runs each handler before it reads the next message. Thus the second
    /// notification ends the wait also when the first one is lost.
    @Test("a message that a server sends before the event stream of the client is open reaches the client")
    func aMessageBeforeTheEventStreamReachesTheClient() async throws {
        let scripted = ScriptedServer()
        let eventStreamRelease = TestGate()
        let loopback = LoopbackHTTPServer(
            serving: scripted, beforeEventStream: { try? await eventStreamRelease.wait() })
        let early = NotificationCounter()
        let late = NotificationCounter()
        let client = MCPTestSupport.makeClient(name: Self.clientName)
        await client.onNotification(ToolListChangedNotification.self) { _ in await early.increment() }
        await client.onNotification(ElicitationCompleteNotification.self) { _ in await late.increment() }
        let transport = try await MCPTestSupport.clientTransport(over: loopback)
        try await MCPTestSupport.closingOnFailure(transport) {
            _ = try await client.connect(transport: transport)
        }
        try await MCPTestSupport.withConnection(of: client) {
            try await scripted.emitToolListChanged()
            eventStreamRelease.open()
            await loopback.waitUntilServingEventStream()
            try await scripted.sendElicitationComplete(elicitationId: ScriptedServer.elicitURLElicitationId)

            try await late.firstObserved.wait()
            #expect(await early.count == 1, "the message that came before the event stream is lost")
        }
    }

    // MARK: - one case over both transports

    @Test("tools/list names the loopback tools over each transport", arguments: [MCPTransportKind.inMemory, .http])
    func toolsListOverEachTransport(kind: MCPTransportKind) async throws {
        let scripted = ScriptedServer()
        await scripted.addLoopbackTools()
        let client = try await MCPTestSupport.connectedServer(
            to: scripted, over: kind, clientName: Self.clientName)
        try await MCPTestSupport.withConnection(of: client) {
            let page = try await client.listTools()
            #expect(page.tools.map(\.name) == ScriptedServer.loopbackToolNames)
        }
    }
}
