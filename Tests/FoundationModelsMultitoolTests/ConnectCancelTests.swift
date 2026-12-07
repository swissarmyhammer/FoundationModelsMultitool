import Logging
import MCP
import MCPTestServer
import Synchronization
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for a cancel of the task that connects an `MCPServer`: the
/// connect ends at once with `CancellationError` in each state, and no
/// transport of the connect stays open.
///
/// Each case fixes the order of its events with gates. No case waits for a
/// real time.
@Suite("ConnectCancel")
struct ConnectCancelTests {
    /// The name of each server of this suite.
    private static let serverName = "connect-cancel-server"

    /// The time limit of each attempt. The test opens its clock, thus the
    /// value is arbitrary.
    private static let connectTimeout = Duration.seconds(10)

    /// The delay between two attempts. The test holds its clock, thus the
    /// value is arbitrary.
    private static let backoffDelay = Duration.milliseconds(10)

    /// The attempt limit of a policy that permits a second attempt.
    private static let attemptLimit = 2

    /// A policy that permits a second attempt.
    private static let twoAttempts = BackoffPolicy(
        connectTimeout: connectTimeout, baseDelay: backoffDelay, maxDelay: backoffDelay,
        maxAttempts: attemptLimit)

    /// The two forms of a connect over a factory.
    enum ConnectForm: CaseIterable, Sendable {
        /// `connect(via:)`: one attempt with no time limit.
        case single

        /// `connect(via:backoffPolicy:)`.
        case retried

        /// Connects `server` in this form.
        ///
        /// - Parameters:
        ///   - server: The server.
        ///   - factory: The transport factory.
        /// - Throws: What the connect throws.
        func connect(_ server: MCPServer, via factory: @escaping TransportFactory) async throws {
            switch self {
            case .single: try await server.connect(via: factory)
            case .retried: try await server.connect(via: factory, backoffPolicy: twoAttempts)
            }
        }
    }

    /// The client end of an in-memory pair that a fresh scripted server
    /// serves.
    ///
    /// - Returns: The scripted server, which the caller keeps alive, and the
    ///   client end.
    /// - Throws: What the start of the scripted server throws.
    private static func makeScriptedPair() async throws -> (scripted: ScriptedServer, transport: any Transport) {
        let scripted = ScriptedServer()
        return (scripted, try await MCPTestSupport.clientTransport(serving: scripted, over: .inMemory))
    }

    @Test("a connect in a task that is cancelled before the call changes nothing", arguments: ConnectForm.allCases)
    func aCancelBeforeTheFirstTry(_ form: ConnectForm) async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        let calls = CallCounter()

        try await MCPTestSupport.withConnection(of: server) {
            try await server.connect(via: transport)
            let connecting = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                try await form.connect(server) {
                    calls.increment()
                    throw MCPError.connectionClosed
                }
            }
            let outcome = await connecting.result

            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(calls.count == 0)
            #expect(await server.state == .ready, "the cancelled connect must not touch the connection")
        }
        withExtendedLifetime(scripted) {}
    }

    /// The factory holds at its gate until the connect ended. Thus the
    /// connect does not wait for the factory. A change that waits for it
    /// makes this test hang: no event comes after such a wait.
    ///
    /// When the factory then gives its transport, the attempt releases it and
    /// never connects it. A stdio transport kills its process in that release.
    @Test("a cancel during the start of the process ends the connect at once", arguments: ConnectForm.allCases)
    func aCancelDuringTheFactory(_ form: ConnectForm) async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let spy = DisposableSpyTransport(wrapping: transport)
        let factory = GatedTransportFactory { spy }
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        try await ensuring({ await factory.release() }) {
            let connecting = try await EventRace.watch(
                { try await form.connect(server) { try await factory.make() } }, untilOpen: factory.makeArrival,
                orFail: "the connect ended before its factory was in flight"
            ).task
            connecting.cancel()
            let outcome = await connecting.result

            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(await server.state == .disconnected)

            await factory.release()
            try await EventRace.requireOpen(
                spy.disposeArrival, orFirstOf: { try? await spy.connectArrival.wait() },
                orFail: "the cancelled attempt did not release its transport")
            #expect(await spy.connectWasCalled == false)
        }
        withExtendedLifetime(scripted) {}
    }

    /// The test cancels the connect, and then also ends the time limit of the
    /// attempt and lets the transport connect. Thus a connect that does not
    /// read the cancel ends with a timeout or with a success, and the test
    /// fails and does not hang.
    @Test("a cancel during a try closes the transport, and gives no timeout", arguments: ConnectForm.allCases)
    func aCancelDuringATry(_ form: ConnectForm) async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let gated = GatedConnectTransport(wrapping: transport)
        let attemptClock = GatedClock()
        let server = MCPTestSupport.makeServer(name: Self.serverName, connectAttemptClock: attemptClock)

        try await MCPTestSupport.withConnection(of: server) {
            let connecting = try await EventRace.watch(
                { try await form.connect(server) { gated } }, untilOpen: gated.connectArrival,
                orFail: "the connect ended before its transport was in flight"
            ).task
            connecting.cancel()
            attemptClock.open()
            await gated.release()
            let outcome = await connecting.result

            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(await gated.isClosed)
            #expect(await gated.isOpen == false)
            #expect(await server.state == .disconnected)
        }
        withExtendedLifetime(scripted) {}
    }

    /// The first attempt passes its time limit and still holds its transport.
    /// The cancel comes in the delay before the second attempt. The transport
    /// of the first attempt must be closed when the connect ends.
    @Test("a cancel between two tries closes the transport of the attempt that timed out")
    func aCancelBetweenTwoTries() async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let gated = GatedConnectTransport(wrapping: transport)
        let backoffClock = GatedClock()
        let attemptClock = GatedClock()
        let calls = CallCounter()
        let server = MCPTestSupport.makeServer(
            name: Self.serverName, clock: backoffClock, connectAttemptClock: attemptClock)

        try await ensuring({ await gated.release() }) {
            let connecting = try await EventRace.watch(
                {
                    try await server.connect(
                        via: {
                            calls.increment()
                            return gated
                        }, backoffPolicy: Self.twoAttempts)
                }, untilOpen: gated.connectArrival, orFail: "the connect ended before its first attempt was in flight")
            attemptClock.open()
            try await EventRace.firstOf(
                { try? await backoffClock.waitForRecordedSleeps(atLeast: 1) }, or: { await connecting.waitForEnd() })
            try #require(backoffClock.recordedSleeps == [Self.backoffDelay])
            connecting.task.cancel()
            let outcome = await connecting.task.result

            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(calls.count == 1)
            #expect(await gated.isClosed)
            #expect(await server.state == .disconnected)
        }
        withExtendedLifetime(scripted) {}
    }

    /// The record of the ready server cancels the connect, thus the cancel
    /// comes after the success and before the connect returns.
    @Test("a cancel at the same time as the success closes the connection", arguments: ConnectForm.allCases)
    func aCancelDirectlyAfterTheSuccess(_ form: ConnectForm) async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let gated = GatedConnectTransport(wrapping: transport)
        let connectingTask = Mutex<Task<Void, any Error>?>(nil)
        let logger = RecordHookLogHandler.makeLogger(label: "connect-cancel-test") { message in
            guard message == MultitoolTelemetry.LogMessage.mcpServerInitialized.rawValue else { return }
            connectingTask.withLock { $0?.cancel() }
        }
        let server = MCPTestSupport.makeServer(name: Self.serverName, logger: logger)

        try await MCPTestSupport.withConnection(of: server) {
            let connecting = try await EventRace.watch(
                { try await form.connect(server) { gated } }, untilOpen: gated.connectArrival,
                orFail: "the connect ended before its transport was in flight"
            ).task
            connectingTask.withLock { $0 = connecting }
            await gated.release()
            let outcome = await connecting.result

            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(await gated.isClosed)
            #expect(await gated.isOpen == false)
            #expect(await server.state == .disconnected)
        }
        withExtendedLifetime(scripted) {}
    }

    /// A newer connect replaced the connect that the test cancels. The cancel
    /// ends only the attempt of its own connect.
    @Test("a cancel of an old connect does not touch the connection of a newer connect")
    func aCancelOfAnOldConnect() async throws {
        let (oldServer, oldTransport) = try await Self.makeScriptedPair()
        let (newServer, newTransport) = try await Self.makeScriptedPair()
        let gated = GatedConnectTransport(wrapping: oldTransport)
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        try await MCPTestSupport.withConnection(of: server) {
            let connecting = try await EventRace.watch(
                { try await server.connect(via: gated, backoffPolicy: Self.twoAttempts) },
                untilOpen: gated.connectArrival, orFail: "the connect ended before its transport was in flight"
            ).task
            try await server.connect(via: newTransport)
            connecting.cancel()
            await gated.release()
            let outcome = await connecting.result

            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(await gated.isClosed)
            #expect(await server.state == .ready)
            #expect(await server.client != nil)
        }
        withExtendedLifetime((oldServer, newServer)) {}
    }
}
