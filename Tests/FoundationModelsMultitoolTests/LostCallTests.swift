import FoundationModels
import FoundationModelsRouter
import MCP
import MCPTestServer
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for the `lost` terminal outcome: a dropped transport destroys the
/// only channel a result was ever going to arrive on, so the outcome is
/// unknowable, never a reported failure, and never auto-retried by this
/// package.
///
/// A port of
/// `../FoundationModelsMCP/Tests/FoundationModelsMCPTests/LostCallTests.swift`,
/// adapted to the ambient context: the sibling read the outcome off a sink
/// its `MCPTool` was connected to; here the engine of Router settles the run,
/// and the sink the engine was given records the terminal event. The cases
/// that are here:
///
/// - `midCallTransportFaultPostsLostOutcome`, as
///   `aTransportDroppedBeforeTheCallThrowsLost`
/// - `noAutoRetryAfterReconnectEvenForIdempotentHintedTool`
///
/// The cases of the source that are not here, and why:
///
/// - `killingConnectionSettlesEveryDetachedCallAsLost` — a detach case. A
///   call never detaches: it runs inside the run that called it, and the
///   sweep of every in-flight call on a drop stands in
///   `aTransportDroppedBeforeTheCallThrowsLost` with one call.
/// - `getResultReportsLossThenNotFoundAfterEviction` — a `get_result` case.
///   The builtins of the run plane replaced the follow-up tools, and the
///   server retains no settled call.
///
/// The other terminal outcomes are covered by `MCPServerCallTests`; this suite
/// covers only what is new here.
@Suite("LostCallTests", .ownsTemporaryDirectories)
struct LostCallTests {

    // MARK: - Shared test constants

    /// The name every server of this suite is constructed with.
    private static let serverName = "lost-call-test-server"

    /// The text the echo case sends.
    private static let echoText = "hi"

    /// The name of the tool that hangs forever.
    private static let hangingToolName = "idempotent-hang"

    /// The marker the no-auto-retry case puts in the wire ledger after the
    /// lost call threw and before the reconnect starts.
    private static let reconnectMarker = "reconnect starts"

    /// The wire entry of one `tools/call` request.
    private static let callEntry = WireRecordingTransport.Entry.sent(method: CallTool.name)

    /// How many `tools/call` requests go out after the reconnect starts: the
    /// probe call only.
    private static let oneCallAfterReconnect = 1

    /// How many times the handler of the hanging tool ran: exactly the one
    /// call the test made.
    private static let oneInvocation = 1

    /// How many terminal events one run posts.
    private static let terminalEventCount = 1

    // MARK: - Helpers

    /// The hanging tool, annotated idempotent so a retry would be "safe";
    /// `counter` ticks once per invocation of its handler, and the handler
    /// then opens `arrival`.
    ///
    /// The handler waits on a gate that no one opens. Thus it never returns,
    /// and only a cancel of its task ends it.
    ///
    /// - Parameters:
    ///   - counter: The oracle of the no-auto-retry case.
    ///   - arrival: The gate the handler opens when it runs.
    /// - Returns: The scripted tool.
    private static func hangingTool(counting counter: CallCounter, arrival: TestGate) -> ScriptedTool {
        ScriptedTool(
            definition: MCP.Tool(
                name: hangingToolName,
                description: "Hangs forever; annotated idempotent so a retry would be safe.",
                inputSchema: JSONSchemaBuilder.emptySchema,
                annotations: MCP.Tool.Annotations(idempotentHint: true))
        ) { _ in
            counter.increment()
            arrival.open()
            try await TestGate().wait()
            return CallTool.Result(content: [])
        }
    }

    /// Whether `error` is `MCPServerError.lost`.
    ///
    /// A test asserts on this value. A `guard` in the test would stop the
    /// test before its other assertions run.
    ///
    /// - Parameter error: The error that a call threw, or `nil`.
    /// - Returns: `true` when `error` is `MCPServerError.lost`.
    private static func isLost(_ error: (any Error)?) -> Bool {
        guard case .lost? = error as? MCPServerError else { return false }
        return true
    }

    // MARK: - A transport drop settles the call as lost

    /// The transport is severed before the call is made, so the request
    /// meets a dead connection — the "scripted transport drop" of
    /// `ResilienceTests`, for this suite's own outcome assertion.
    ///
    /// The test reads the sink of the mounted run itself. The run gives its
    /// terminal event to that sink before the call throws, thus the test
    /// reads the sink one time, with no wait.
    @Test("a transport dropped before the call throws lost, and the run posts exactly one completed event with outcome lost")
    func aTransportDroppedBeforeTheCallThrowsLost() async throws {
        let respawning = RespawningTransport.makeServingFreshScriptedServers {
            let scripted = ScriptedServer()
            await scripted.addEchoTool()
            return scripted
        }
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        try await server.connect(via: respawning, backoffPolicy: .default)
        let sink = RecordingEventSink()
        try await MCPTestSupport.withConnection(of: server) {
            // No folder: the tools of this test have no root folder.
            try await withOuterRunContext(workingDirectory: nil) { context in
                let engine = MCPCallProbe.mountedRunToCompletion(
                    MCPCallProbeTool(
                        server: server, toolName: ScriptedServer.echoToolName,
                        callArguments: [ScriptedServer.echoTextArgument: .string(Self.echoText)]),
                    on: context, postingTo: sink)

                await respawning.disconnect()
                try await server.waitUntilTransportDropped()
                // A drop after the connect does not change the state: only a
                // drop during the handshake ends the attempt as `.faulted`.
                #expect(await server.state == .ready)
                let thrown = await MCPCallProbe.thrownError {
                    _ = try await engine.call(arguments: NoArguments())
                }

                #expect(Self.isLost(thrown), "expected MCPServerError.lost, got \(String(describing: thrown))")
                let completed = await sink.events.filter { $0.kind == .completed }
                #expect(completed.count == Self.terminalEventCount)
                // `.lost` must never flatten into `.failed` in the shared envelope
                // vocabulary — the outcome is unknowable, not a reported failure.
                #expect(completed.first?.outcome == .lost)
            }
        }
    }

    // MARK: - Never auto-retried, regardless of ToolAnnotations

    /// How many `tools/call` requests the client sent after `marker` in the
    /// ledger of `wire`.
    ///
    /// - Parameters:
    ///   - marker: The marker the count starts at.
    ///   - wire: The transport whose ledger to read.
    /// - Returns: The count.
    /// - Throws: When the ledger does not hold `marker`.
    private static func callsSent(after marker: String, on wire: WireRecordingTransport) async throws -> Int {
        let ledger = await wire.ledger
        let markerPosition = try #require(
            await wire.position(of: .marker(marker)), "the ledger holds no marker \(marker): \(ledger)")
        return ledger[markerPosition...].filter { $0 == callEntry }.count
    }

    /// A forward-looking regression guard, not a test of the `lost`
    /// classification itself: this package never resends a request, so the
    /// wire carries no second request for the lost call. What it locks in is
    /// the decision — never wire `idempotentHint`, or any other
    /// `ToolAnnotations` hint, into an auto-retry later, even for a `lost`
    /// call — so a future change that adds one trips this test.
    ///
    /// The proof is an order on the wire, not a wait. After the reconnect,
    /// the test makes one probe call on the same connection. A re-send that
    /// the reconnect makes goes on the wire before the probe, thus when the
    /// probe answers, the ledger holds each such re-send. The counter of the
    /// handler is not this proof: the server starts each request handler in
    /// a task of its own, thus the probe can answer before the handler of an
    /// earlier request starts.
    @Test("no call is re-sent after reconnect, even for a tool annotated idempotentHint: true")
    func noAutoRetryAfterReconnectEvenForIdempotentHintedTool() async throws {
        let counter = CallCounter()
        let arrival = TestGate()
        let respawning = RespawningTransport.makeServingFreshScriptedServers {
            let scripted = ScriptedServer()
            await scripted.addTool(Self.hangingTool(counting: counter, arrival: arrival))
            await scripted.addEchoTool()
            return scripted
        }
        let wire = WireRecordingTransport(wrapping: respawning)
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        try await server.connect(via: wire, backoffPolicy: .default)
        try await MCPTestSupport.withConnection(of: server) {
            // No folder: the tools of this test have no root folder.
            try await withOuterRunContext(workingDirectory: nil) { context in
                // The wait for the arrival also ends when the call ends.
                let callTask = try await EventRace.watch(
                    {
                        try await ToolContext.$current.withValue(context) {
                            try await server.call(name: Self.hangingToolName, arguments: nil)
                        }
                    },
                    untilOpen: arrival, orFail: "the call ended before it reached the server"
                ).task
                #expect(counter.count == Self.oneInvocation)
                await respawning.disconnect()

                let thrown = await MCPCallProbe.thrownError {
                    _ = try await callTask.value
                }
                #expect(Self.isLost(thrown), "expected MCPServerError.lost, got \(String(describing: thrown))")

                await wire.mark(as: Self.reconnectMarker)
                try await server.reconnect()
                #expect(await server.state == .ready)
                let probe = try await ToolContext.$current.withValue(context) {
                    try await server.call(
                        name: ScriptedServer.echoToolName,
                        arguments: [ScriptedServer.echoTextArgument: .string(Self.echoText)])
                }
                #expect(probe.isError != true, "the probe call failed: \(probe)")
                let callsAfterReconnect = try await Self.callsSent(after: Self.reconnectMarker, on: wire)
                let ledger = await wire.ledger
                #expect(callsAfterReconnect == Self.oneCallAfterReconnect, "the ledger: \(ledger)")
                #expect(counter.count == Self.oneInvocation)
            }
        }
    }
}
