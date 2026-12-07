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

    /// Waits until each replaced attempt of `server` closed its transport. The
    /// test fails at once when the server did not start the close.
    ///
    /// - Parameter server: The server.
    /// - Throws: When the server did not start the close of an attempt.
    private static func waitForReplacedAttempts(of server: MCPServer) async throws {
        let generation = await server.connectGeneration
        for open in await server.openTransports.values where open.generation < generation {
            let ending = try #require(open.ending, "the server keeps the transport of a replaced connect open")
            await ending.value
        }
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
    /// connect does not wait for the factory. A change that waits for it makes
    /// the server wait for the close of the attempt, and that wait is the
    /// failure event of this test.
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
                orFail: "the connect ended before its factory was in flight")
            connecting.task.cancel()
            try await EventRace.requireOpen(
                connecting.ended, orFirstOf: { await server.waitUntilTransportCloseIsAwaited() },
                orFail: "the cancelled connect waits for its factory")
            let outcome = await connecting.task.result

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
    ///
    /// The close can come before, during or after the connect of the
    /// transport. When the transport opens after the first close, the attempt
    /// closes it again, and the connect does not wait for that second close.
    /// Thus the test waits for the end of the connect of the transport, and
    /// then for the close of the open transport. An attempt that does not close
    /// it reads from it, and that read is the failure event.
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
            try await gated.connectEnd.wait()
            if await gated.isOpen {
                try await EventRace.requireOpen(
                    gated.openTransportClose, orFirstOf: { try? await gated.receiveArrival.wait() },
                    orFail: "the cancelled attempt uses the transport that opened after its close")
            }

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
            try await Self.waitForReplacedAttempts(of: server)

            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(await gated.isClosed)
            #expect(await server.state == .ready)
            #expect(await server.client != nil)
        }
        withExtendedLifetime((oldServer, newServer)) {}
    }

    /// The attempt failed, and the close of its transport holds at its gate.
    /// The cancel comes during that close. After the release, the attempt must
    /// discard its failure: the state belongs to the cancel.
    ///
    /// The server was ready before. Thus a failure that the attempt does not
    /// discard emits a catalog snapshot, and that is the failure event.
    @Test("a cancel during the close of a failed try leaves the state disconnected", arguments: ConnectForm.allCases)
    func aCancelDuringTheCloseOfAFailedTry(_ form: ConnectForm) async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let closing = GatedDisconnectTransport(wrapping: AnsweringTransport(answer: .error(code: Self.errorCode)))
        let cancelled = TestGate()
        let discarded = TestGate()
        let logger = RecordHookLogHandler.makeLogger(label: "connect-cancel-test") { message in
            switch message {
            case MultitoolTelemetry.LogMessage.mcpConnectCancelled.rawValue: cancelled.open()
            case MultitoolTelemetry.LogMessage.mcpStaleFailureDiscarded.rawValue: discarded.open()
            default: break
            }
        }
        let server = MCPTestSupport.makeServer(name: Self.serverName, logger: logger)

        try await MCPTestSupport.withConnection(of: server) {
            try await ensuring({ await closing.release() }) {
                try await server.connect(via: transport)
                await Self.waitForCatalogSnapshot(of: server)
                let connecting = try await EventRace.watch(
                    { try await form.connect(server) { closing } }, untilOpen: closing.disconnectArrival,
                    orFail: "the connect ended before it closed the transport of its failed attempt")
                connecting.task.cancel()
                try await EventRace.requireOpen(
                    cancelled, orFirstOf: { await connecting.waitForEnd() },
                    orFail: "the connect ended and did not record the cancel")
                await closing.release()
                try await EventRace.requireOpen(
                    discarded, orFirstOf: { await Self.waitForCatalogSnapshot(of: server) },
                    orFail: "the failed attempt moved the state after the cancel")
                let outcome = await connecting.task.result

                #expect(throws: CancellationError.self) { try outcome.get() }
                #expect(await server.state == .disconnected)
            }
        }
        withExtendedLifetime(scripted) {}
    }

    /// The JSON-RPC code of an attempt that fails.
    private static let errorCode = -32603

    /// Waits for the next catalog snapshot of a server.
    ///
    /// - Parameter server: The server.
    private static func waitForCatalogSnapshot(of server: MCPServer) async {
        for await _ in await server.catalogUpdates {
            return
        }
    }

    /// The clock opens after the connect ended. Thus the sleep of the timer
    /// always ends, and only a cancel of the timer ends it with an error.
    @Test("a connect that succeeds ends the timer of its time limit")
    func aSuccessEndsTheTimer() async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let attemptClock = GatedClock()
        let server = MCPTestSupport.makeServer(name: Self.serverName, connectAttemptClock: attemptClock)

        try await MCPTestSupport.withConnection(of: server) {
            try await server.connect(via: transport, backoffPolicy: Self.twoAttempts)
            attemptClock.open()
            try await attemptClock.sleepEnd.wait()

            #expect(attemptClock.recordedSleeps == [Self.connectTimeout])
            #expect(attemptClock.cancelledSleepCount == 1)
        }
        withExtendedLifetime(scripted) {}
    }

    // MARK: - A connect that is replaced

    /// What replaces a connect.
    enum Replacement: CaseIterable, Sendable {
        /// A `disconnect()`.
        case disconnect

        /// A newer connect that succeeds.
        case newerConnect
    }

    /// The first attempt failed, and the delay before the second attempt holds
    /// at its clock. The clock opens only after the test, thus the replacement
    /// ends the delay. A delay that the replacement cannot end is not in
    /// `connectRaces`, and the test then fails before it waits.
    @Test("a disconnect and a newer connect between two tries stop the older connect", arguments: Replacement.allCases)
    func aReplacementBetweenTwoTries(_ replacement: Replacement) async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let backoffClock = GatedClock()
        let calls = CallCounter()
        let server = MCPTestSupport.makeServer(name: Self.serverName, clock: backoffClock)

        try await MCPTestSupport.withConnection(of: server) {
            try await ensuring({ backoffClock.open() }) {
                let connecting = EventRace.watch {
                    try await server.connect(
                        via: {
                            calls.increment()
                            throw MCPError.connectionClosed
                        }, backoffPolicy: Self.twoAttempts)
                }
                try await EventRace.firstOf(
                    { try? await backoffClock.waitForRecordedSleeps(atLeast: 1) },
                    or: { await connecting.waitForEnd() })
                try #require(backoffClock.recordedSleeps == [Self.backoffDelay])
                try #require(await server.connectRaces.count == 1, "a replacement cannot end the delay")
                switch replacement {
                case .disconnect: await server.disconnect()
                case .newerConnect: try await server.connect(via: transport)
                }
                let outcome = await connecting.task.result

                #expect(throws: CancellationError.self) { try outcome.get() }
                #expect(calls.count == 1)
                #expect(await server.state == (replacement == .disconnect ? .disconnected : .ready))
                #expect(await (server.client != nil) == (replacement == .newerConnect))
            }
        }
        withExtendedLifetime(scripted) {}
    }

    /// The only attempt of the older connect holds at its gate. The newer
    /// connect is in flight too when the clock of the time limit opens. An
    /// older connect that moves the generation on discards the newer one.
    @Test("the time limit of an older connect does not discard a newer connect in flight")
    func anOlderConnectThatTimesOutKeepsTheNewerOne() async throws {
        let (olderScripted, olderTransport) = try await Self.makeScriptedPair()
        let (newerScripted, newerTransport) = try await Self.makeScriptedPair()
        let older = GatedConnectTransport(wrapping: olderTransport)
        let newer = GatedConnectTransport(wrapping: newerTransport)
        let attemptClock = GatedClock()
        let policy = BackoffPolicy(
            connectTimeout: Self.connectTimeout, baseDelay: Self.backoffDelay, maxDelay: Self.backoffDelay,
            maxAttempts: 1)
        let server = MCPTestSupport.makeServer(name: Self.serverName, connectAttemptClock: attemptClock)

        try await MCPTestSupport.withConnection(of: server) {
            let olderConnect = try await EventRace.watch(
                { try await server.connect(via: { older }, backoffPolicy: policy) }, untilOpen: older.connectArrival,
                orFail: "the older connect ended before its transport was in flight")
            let newerConnect = try await EventRace.watch(
                { try await server.connect(via: newer) }, untilOpen: newer.connectArrival,
                orFail: "the newer connect ended before its transport was in flight")
            attemptClock.open()
            let outcome = await olderConnect.task.result
            #expect(throws: CancellationError.self) { try outcome.get() }
            await newer.release()
            try await newerConnect.task.value

            #expect(await server.state == .ready)
        }
        withExtendedLifetime((olderScripted, newerScripted)) {}
    }

    /// The server of the older connect never answers `initialize`, and the clock
    /// of the time limit never opens. Thus only the newer connect can end the
    /// older one. An older connect that still waits is in `connectRaces`, and
    /// the test then fails before it waits.
    @Test("a newer connect ends an older one whose server is silent", arguments: ConnectForm.allCases)
    func aNewerConnectEndsASilentOlderOne(_ form: ConnectForm) async throws {
        let (scripted, newerTransport) = try await Self.makeScriptedPair()
        let silent = AnsweringTransport(answer: .silence)
        let server = MCPTestSupport.makeServer(name: Self.serverName, connectAttemptClock: GatedClock())

        try await MCPTestSupport.withConnection(of: server) {
            let older = try await EventRace.watch(
                { try await form.connect(server) { silent } }, untilOpen: silent.requestArrival,
                orFail: "the older connect ended before it sent its first request")
            try await server.connect(via: newerTransport)
            try #require(await server.connectRaces.isEmpty, "the older connect waits for its silent server")
            let outcome = await older.task.result
            try await Self.waitForReplacedAttempts(of: server)

            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(await silent.isClosed)
            #expect(await server.state == .ready)
        }
        withExtendedLifetime(scripted) {}
    }

    /// What ends the wait of a connect for the close of the old transport.
    enum EndOfWait: CaseIterable, Sendable {
        /// A cancel of the task of the connect.
        case cancel

        /// A `disconnect()`.
        case disconnect
    }

    /// The close of the old transport holds at its gate until the connect ended.
    /// A wait that only the close can end is not in `connectRaces`, and the test
    /// then fails before it waits.
    @Test("a connect that waits for the close of the old transport ends at once", arguments: EndOfWait.allCases)
    func aConnectThatWaitsForTheOldTransportEndsAtOnce(_ end: EndOfWait) async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let closing = GatedDisconnectTransport(wrapping: transport)
        let calls = CallCounter()
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        try await MCPTestSupport.withConnection(of: server) {
            try await ensuring({ await closing.release() }) {
                try await server.connect(via: closing)
                let connecting = try await EventRace.watch(
                    {
                        try await server.connect(via: {
                            calls.increment()
                            throw MCPError.connectionClosed
                        })
                    }, untilOpen: closing.disconnectArrival,
                    orFail: "the connect ended before it closed the old transport")
                #expect(await server.state == .connecting)
                try #require(await server.connectRaces.count == 1, "only the close can end the wait of the connect")
                let disconnecting: Task<Void, Never>?
                switch end {
                case .cancel:
                    connecting.task.cancel()
                    disconnecting = nil
                case .disconnect:
                    disconnecting = Task { await server.disconnect() }
                }
                let outcome = await connecting.task.result

                #expect(throws: CancellationError.self) { try outcome.get() }
                #expect(await server.state == .disconnected)
                await closing.release()
                await disconnecting?.value
                await server.disconnect()
                #expect(calls.count == 0, "the stale connect must not start its transport")
            }
        }
        withExtendedLifetime(scripted) {}
    }

    /// The close of the transport ends the attempt. A loop that continues calls
    /// the factory again, because the clock of the delay does not wait.
    @Test("a disconnect during a try stops the connect", arguments: ConnectForm.allCases)
    func aDisconnectDuringATry(_ form: ConnectForm) async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let gated = GatedConnectTransport(wrapping: transport)
        let calls = CallCounter()
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        try await MCPTestSupport.withConnection(of: server) {
            let connecting = try await EventRace.watch(
                {
                    try await form.connect(server) {
                        calls.increment()
                        return gated
                    }
                }, untilOpen: gated.connectArrival, orFail: "the connect ended before its transport was in flight")
            await server.disconnect()
            let outcome = await connecting.task.result

            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(calls.count == 1)
            #expect(await server.state == .disconnected)
        }
        withExtendedLifetime(scripted) {}
    }

    // MARK: - The time limit and the success

    /// The state that the time limit of the last attempt leaves.
    private static let timedOutState = MCPServerState.faulted(String(describing: MCPServerError.connectAttemptTimedOut))

    /// The first attempt passes its time limit. The server then answers during
    /// the delay, which holds at its clock. A late success that is not discarded
    /// writes the record of a ready server, and that is the failure event.
    @Test("a success during the delay after a time limit is discarded")
    func aLateSuccessDuringTheDelayIsDiscarded() async throws {
        let (lateScripted, lateTransport) = try await Self.makeScriptedPair()
        let (scripted, transport) = try await Self.makeScriptedPair()
        let late = GatedConnectTransport(wrapping: lateTransport)
        let backoffClock = GatedClock()
        let attemptClock = GatedClock()
        let calls = CallCounter()
        let ready = TestGate()
        let discarded = TestGate()
        let logger = RecordHookLogHandler.makeLogger(label: "connect-cancel-test") { message in
            switch message {
            case MultitoolTelemetry.LogMessage.mcpServerInitialized.rawValue: ready.open()
            case MultitoolTelemetry.LogMessage.mcpStaleFailureDiscarded.rawValue,
                MultitoolTelemetry.LogMessage.mcpStaleSuccessDiscarded.rawValue:
                discarded.open()
            default: break
            }
        }
        let server = MCPTestSupport.makeServer(
            name: Self.serverName, clock: backoffClock, connectAttemptClock: attemptClock, logger: logger)

        try await MCPTestSupport.withConnection(of: server) {
            try await ensuring({
                await late.release()
                backoffClock.open()
            }) {
                let connecting = try await EventRace.watch(
                    {
                        try await server.connect(
                            via: { calls.increment() == 1 ? late : transport }, backoffPolicy: Self.twoAttempts)
                    }, awaiting: {
                        try? await late.connectArrival.wait()
                        try? await attemptClock.waitForRecordedSleeps(atLeast: 1)
                    }, requiring: { late.connectArrival.isOpen && attemptClock.recordedSleeps.count == 1 },
                    orFail: "the connect ended before its first attempt was in flight")
                attemptClock.openRecordedSleeps()
                try await EventRace.firstOf(
                    { try? await backoffClock.waitForRecordedSleeps(atLeast: 1) },
                    or: { await connecting.waitForEnd() })
                try #require(backoffClock.recordedSleeps == [Self.backoffDelay])
                await late.release()
                try await EventRace.requireOpen(
                    discarded, orFirstOf: { try? await ready.wait() },
                    orFail: "the attempt that passed its time limit made the server ready")

                #expect(await server.state == .connecting)
                #expect(await late.isClosed)
                backoffClock.open()
                try await connecting.task.value
                #expect(calls.count == 2)
                #expect(await server.state == .ready)
            }
        }
        withExtendedLifetime((lateScripted, scripted)) {}
    }

    /// The record of the ready server opens the clock of the time limit. Thus the
    /// limit ends after the success, and before or after the connect returns.
    /// The success owns the result in each of the two orders.
    @Test("a time limit that ends after the success changes nothing")
    func aTimeLimitAfterTheSuccessChangesNothing() async throws {
        let (scripted, transport) = try await Self.makeScriptedPair()
        let attemptClock = GatedClock()
        let logger = RecordHookLogHandler.makeLogger(label: "connect-cancel-test") { message in
            guard message == MultitoolTelemetry.LogMessage.mcpServerInitialized.rawValue else { return }
            attemptClock.open()
        }
        let server = MCPTestSupport.makeServer(
            name: Self.serverName, connectAttemptClock: attemptClock, logger: logger)

        try await MCPTestSupport.withConnection(of: server) {
            try await server.connect(via: transport, backoffPolicy: Self.twoAttempts)
            try await attemptClock.sleepEnd.wait()

            #expect(await server.state == .ready)
            #expect(await server.client != nil)
        }
        withExtendedLifetime(scripted) {}
    }

    /// The server never answers. A wait for the ready server starts before the
    /// time limit ends. The test reads the state before it waits for the end of
    /// that wait, thus a server that stays `.connecting` fails the test and does
    /// not hang it.
    @Test("the time limit of the last try ends each wait for the ready server")
    func theLastTimeLimitEndsTheWaitForReady() async throws {
        let silent = AnsweringTransport(answer: .silence)
        let attemptClock = GatedClock()
        let server = MCPTestSupport.makeServer(name: Self.serverName, connectAttemptClock: attemptClock)

        try await MCPTestSupport.withConnection(of: server) {
            let connecting = try await EventRace.watch(
                { try await server.connect(via: silent, backoffPolicy: BackoffPolicy(maxAttempts: 1)) },
                untilOpen: silent.requestArrival, orFail: "the connect ended before it sent its first request")
            let waiting = Task { try await server.waitUntilReady() }
            attemptClock.open()
            let outcome = await connecting.task.result
            let isClosed = await silent.isClosed
            let state = await server.state

            #expect(throws: MCPServerError.self) { try outcome.get() }
            #expect(isClosed, "the connect threw before its transport closed")
            // With another state the wait can stay open, so it ends before the check stops the test.
            if state != Self.timedOutState {
                waiting.cancel()
            }
            try #require(state == Self.timedOutState)
            await #expect(throws: MCPServerError.notReady(Self.timedOutState)) { try await waiting.value }
            await #expect(throws: MCPServerError.notReady(Self.timedOutState)) { try await server.waitUntilReady() }
        }
    }
}
