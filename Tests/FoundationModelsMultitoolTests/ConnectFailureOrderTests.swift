import Foundation
import FoundationModelsExtras
import MCP
import Synchronization
import System
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

extension MCPServer {
    /// Runs `body` as one step on this server: no other work of the server
    /// comes between two of its statements.
    ///
    /// - Parameter body: The step.
    /// - Returns: What `body` returns.
    /// - Throws: What `body` throws.
    fileprivate func inOneStep<Result: Sendable>(
        _ body: @Sendable (isolated MCPServer) throws -> Result
    ) rethrows -> Result {
        try body(self)
    }
}

/// Coverage for the cause of a connect that failed, in each order of its
/// events: the error answer, the end of the connection, the teardown of the
/// client, the time limit and the cancel.
///
/// The rule: an error answer to a request of this connect is the cause. With no
/// such answer, the end of the connection is the cause. With no such end, the
/// error that the attempt threw is the cause.
///
/// Each case fixes the order of its events with gates, or with one step on the
/// server. No case waits for a real time.
@Suite("ConnectFailureOrder")
struct ConnectFailureOrderTests {
    /// The name of each server of this suite.
    private static let serverName = "failure-order-server"

    /// A policy of one attempt. Its times are arbitrary: the clock of the time
    /// limit holds.
    private static let oneAttempt = BackoffPolicy(maxAttempts: 1)

    /// The code of a refusal. It is not the code that the SDK gives to each
    /// request when its client is torn down.
    private static let refusalCode = -32050

    /// The code that the SDK gives to each request when its client is torn
    /// down.
    private static let teardownCode = MCPError.internalError(nil).code

    /// The request of the connect that gets no good answer. The raw value is its
    /// index on the wire.
    enum RequestStep: Int, CaseIterable, Sendable {
        /// The first request of the connect.
        case initialize

        /// The second request of the connect.
        case toolsList

        /// The number of requests until this one.
        var requestCount: Int { rawValue + 1 }
    }

    /// An error of a transport that makes no retry useful.
    private struct PermanentFailure: NonRetryableConnectError {
        /// Always `true`.
        let isNonRetryable = true
    }

    // MARK: - The steps of a case

    /// Starts a connect of one attempt over `transport`, and returns when the
    /// request `step` arrived at `wire`.
    ///
    /// - Parameters:
    ///   - server: The server.
    ///   - wire: The far end.
    ///   - transport: The transport of the connect: `wire`, or a double around
    ///     it.
    ///   - step: The request to wait for.
    /// - Returns: The connect.
    /// - Throws: When the connect ended before the request arrived.
    private static func startConnect(
        of server: MCPServer, to wire: WireTransport, over transport: any Transport, until step: RequestStep
    ) async throws -> EventRace.Watched<Void> {
        let connecting = try await EventRace.watch(
            { try await server.connect(via: transport, backoffPolicy: oneAttempt) },
            untilOpen: wire.requestArrivals[RequestStep.initialize.rawValue],
            orFail: "the connect ended before its initialize request")
        if step == .toolsList {
            try await wire.answerInitialize(RequestStep.initialize.rawValue)
            try await EventRace.requireOpen(
                wire.requestArrivals[step.rawValue], orFirstOf: { await connecting.waitForEnd() },
                orFail: "the connect ended before its tools/list request")
        }
        return connecting
    }

    /// The error of a connect whose one attempt had `cause`.
    ///
    /// - Parameters:
    ///   - cause: The error that the text of the failure names.
    ///   - reason: The typed reason.
    /// - Returns: The error.
    private static func exhausted(_ cause: any Error, _ reason: ConnectFailureReason) -> MCPServerError {
        .backoffExhausted(
            serverName: serverName, attempts: oneAttempt.maxAttempts, lastError: String(describing: cause),
            stdioError: nil, reason: reason)
    }

    /// What the server threw for a refusal.
    private static let refusal = MCPError.serverError(code: refusalCode, message: AnsweringTransport.errorMessage)

    /// The error of a connect that the server refused.
    private static let refused = exhausted(refusal, .protocolError(code: refusalCode))

    /// The error of a connect whose connection ended.
    private static let ended = exhausted(MCPError.connectionClosed, .connectionEnded)

    /// A question of the server. The client of the SDK reads no later frame
    /// until the host answered it.
    private static let question = Data(
        #"""
        {"jsonrpc":"2.0","id":"question","method":"elicitation/create","params":{"mode":"form","message":"?",
        "requestedSchema":{"type":"object","properties":{"name":{"type":"string"}}}}}
        """#.utf8)

    /// Makes an elicitation handler that holds the message loop of the client.
    ///
    /// - Parameter held: The gates of the hold.
    /// - Returns: The handler.
    private static func holdingHandler(_ held: HeldCall) -> MCPServer.ElicitationHandler {
        { _ in
            try? await held.pass()
            return .cancel(reason: "held")
        }
    }

    /// Holds the message loop of the client.
    ///
    /// - Parameters:
    ///   - held: The gates of the elicitation handler of the server.
    ///   - wire: The far end.
    ///   - connecting: The connect.
    /// - Throws: When the connect ended before the loop held.
    private static func holdClient(
        with held: HeldCall, over wire: WireTransport, during connecting: EventRace.Watched<Void>
    ) async throws {
        await wire.deliver(question)
        try await EventRace.requireOpen(
            held.arrival, orFirstOf: { await connecting.waitForEnd() },
            orFail: "the connect ended before the client held its loop")
    }

    /// Waits until the attempt closes its transport: the attempt has its
    /// failure then.
    ///
    /// - Parameters:
    ///   - closing: The transport, whose close holds.
    ///   - connecting: The connect.
    /// - Throws: When the connect ended before the close.
    private static func waitForClose(
        of closing: GatedDisconnectTransport, during connecting: EventRace.Watched<Void>
    ) async throws {
        try await EventRace.requireOpen(
            closing.disconnectArrival, orFirstOf: { await connecting.waitForEnd() },
            orFail: "the connect ended before it closed its transport")
    }

    // MARK: - The answer, the drop and the thrown error

    /// The client holds its loop. Thus the drop tears the client down before
    /// the client reads the answer, and the client throws the error of the
    /// teardown.
    @Test(
        "an error answer that the client did not read before the teardown is the cause",
        arguments: RequestStep.allCases, [false, true])
    func theTeardownBeforeTheClientReadsTheAnswer(_ step: RequestStep, isBatched: Bool) async throws {
        let wire = WireTransport(expectedRequests: step.requestCount)
        let held = HeldCall()
        let server = MCPTestSupport.makeServer(
            name: Self.serverName, elicitationHandler: Self.holdingHandler(held))

        try await ensuring({ held.release.open() }) {
            let connecting = try await Self.startConnect(of: server, to: wire, over: wire, until: step)
            try await Self.holdClient(with: held, over: wire, during: connecting)
            try await wire.refuse(step.rawValue, code: Self.refusalCode, isBatched: isBatched)
            await wire.finish()
            let outcome = await connecting.task.result

            #expect(throws: Self.refused) { try outcome.get() }
        }
    }

    /// The attempt closes its transport only after the client read the answer.
    /// The far end ends the connection during that close.
    @Test(
        "an error answer that the client read before the drop is the cause",
        arguments: RequestStep.allCases, [false, true])
    func theAnswerThenTheDrop(_ step: RequestStep, isBatched: Bool) async throws {
        let wire = WireTransport(expectedRequests: step.requestCount)
        let closing = GatedDisconnectTransport(wrapping: wire)
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        try await ensuring({ await closing.release() }) {
            let connecting = try await Self.startConnect(of: server, to: wire, over: closing, until: step)
            try await wire.refuse(step.rawValue, code: Self.refusalCode, isBatched: isBatched)
            try await Self.waitForClose(of: closing, during: connecting)
            await wire.finish()
            await closing.release()
            let outcome = await connecting.task.result

            #expect(throws: Self.refused) { try outcome.get() }
        }
    }

    @Test(
        "the end of the connection is the cause when no error answer came before it",
        arguments: RequestStep.allCases, [false, true])
    func theDropWithNoAnswerOrBeforeTheAnswer(_ step: RequestStep, hasLateAnswer: Bool) async throws {
        let wire = WireTransport(expectedRequests: step.requestCount)
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        let connecting = try await Self.startConnect(of: server, to: wire, over: wire, until: step)
        await wire.finish()
        if hasLateAnswer {
            try await wire.refuse(step.rawValue, code: Self.refusalCode)
        }
        let outcome = await connecting.task.result

        #expect(throws: Self.ended) { try outcome.get() }
    }

    @Test(
        "the thrown error is the cause when there is no error answer and no end of the connection",
        arguments: RequestStep.allCases)
    func noAnswerAndNoDrop(_ step: RequestStep) async throws {
        let failure = Errno.connectionRefused
        let wire = WireTransport(
            expectedRequests: step.requestCount, failingSend: .init(request: step.rawValue, error: failure))
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        let connecting = try await Self.startConnect(of: server, to: wire, over: wire, until: step)
        let outcome = await connecting.task.result

        #expect(throws: Self.exhausted(failure, .connectionRefused)) { try outcome.get() }
    }

    // MARK: - The answers that are not of this connect

    /// The server tells that its tools changed while the connect lists them.
    /// The server then refuses the second list with the code of the teardown,
    /// and ends. The second list is not a request of the connect.
    @Test("an error answer to a re-list during the connect is not the cause")
    func aRefusedRelistIsNotTheCause() async throws {
        let relist = RequestStep.toolsList.requestCount
        let wire = WireTransport(expectedRequests: relist + 1)
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        let connecting = try await Self.startConnect(of: server, to: wire, over: wire, until: .toolsList)
        await wire.deliver(Data(#"{"jsonrpc":"2.0","method":"notifications/tools/list_changed"}"#.utf8))
        try await EventRace.requireOpen(
            wire.requestArrivals[relist], orFirstOf: { await connecting.waitForEnd() },
            orFail: "the connect ended before the re-list")
        try await wire.refuse(relist, code: Self.teardownCode)
        await wire.finish()
        let outcome = await connecting.task.result

        #expect(throws: Self.ended) { try outcome.get() }
    }

    /// The first connect is cancelled and closed. The second connect uses the
    /// same transport instance. The refusal of the first `initialize` arrives
    /// on the stream of the second connect.
    @Test("a late error answer to an old connect over the same transport is not the cause")
    func aLateAnswerToAnOldConnectIsNotTheCause() async throws {
        let secondInitialize = RequestStep.initialize.requestCount
        let wire = WireTransport(expectedRequests: secondInitialize + 1)
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        let first = try await Self.startConnect(of: server, to: wire, over: wire, until: .initialize)
        first.task.cancel()
        _ = await first.task.result
        let second = try await EventRace.watch(
            { try await server.connect(via: wire, backoffPolicy: Self.oneAttempt) },
            untilOpen: wire.requestArrivals[secondInitialize],
            orFail: "the second connect ended before its initialize request")
        try await wire.refuse(RequestStep.initialize.rawValue, code: Self.teardownCode)
        await wire.finish()
        let outcome = await second.task.result

        #expect(throws: Self.ended) { try outcome.get() }
    }

    /// A frame that has the id of the `initialize` request, and that is not the
    /// error answer to it.
    enum OtherFrame: CaseIterable, Sendable {
        /// An error answer that came before the request: the answer to an old
        /// connect whose request had the same id.
        case answerBeforeTheRequest

        /// An error after the good answer.
        case secondAnswer

        /// A request of the server that uses the same id.
        case requestOfTheServer
    }

    /// The test reads each frame from the wrapper. The wrapper records a frame
    /// before it gives the frame. Thus each record is complete when the test
    /// reads it.
    @Test("a frame with the same id that is not the error answer is not the cause", arguments: OtherFrame.allCases)
    func anEqualIDIsNotEnough(_ other: OtherFrame) async throws {
        let id = MCP.ID.string("equal")
        let wire = WireTransport(expectedRequests: RequestStep.initialize.requestCount)
        let wrapper = DropObservingTransport(wrapping: wire, onDrop: {})
        try await wrapper.connect()
        var frames = await wrapper.receive().makeAsyncIterator()
        let request = Data(#"{"jsonrpc":"2.0","id":"equal","method":"initialize"}"#.utf8)
        let refusal = try AnsweringTransport.errorFrame(code: Self.refusalCode, id: id)

        switch other {
        case .answerBeforeTheRequest:
            await wire.deliver(refusal)
            _ = try await frames.next()
            try await wrapper.send(request)
        case .secondAnswer:
            try await wrapper.send(request)
            try await wire.answerInitialize(RequestStep.initialize.rawValue)
            _ = try await frames.next()
            await wire.deliver(refusal)
            _ = try await frames.next()
        case .requestOfTheServer:
            try await wrapper.send(request)
            let sameID = #"{"jsonrpc":"2.0","id":"equal","method":"ping","error":{"code":-32050,"message":"no"}}"#
            await wire.deliver(Data(sameID.utf8))
            _ = try await frames.next()
        }
        #expect(wrapper.connectFacts.refusal == nil)

        await wire.finish()
        await #expect(throws: MCPError.self) { _ = try await frames.next() }
        #expect(wrapper.connectFacts.isDropped)
        await wrapper.disconnect()
    }

    @Test("a wrapper whose connect ended keeps no request and no answer")
    func noRecordAfterTheConnect() async throws {
        let step = RequestStep.toolsList
        let wire = WireTransport(expectedRequests: step.requestCount)
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        try await MCPTestSupport.withConnection(of: server) {
            let connecting = try await Self.startConnect(of: server, to: wire, over: wire, until: step)
            try await wire.answerToolsList(step.rawValue)
            try await connecting.task.value
            let wrapper = try #require(await server.currentClient?.transport)
            try await wrapper.send(Data(#"{"jsonrpc":"2.0","id":"later","method":"initialize"}"#.utf8))

            #expect(wrapper.connectFacts.isConnecting == false)
            #expect(wrapper.connectFacts.requestID == nil)
            #expect(wrapper.connectFacts.refusal == nil)
        }
    }

    // MARK: - The time limit

    /// What made the attempt fail before its time limit.
    enum EarlierCause: CaseIterable, Sendable {
        /// An error answer.
        case refusal

        /// The end of the connection.
        case drop

        /// The send of the request threw.
        case thrownError
    }

    /// The close of the transport holds. The time limit ends during the close.
    /// The cause came before the limit.
    @Test("a time limit that ends during the close of a failed try is not the cause", arguments: EarlierCause.allCases)
    func theTimeLimitDuringTheClose(_ cause: EarlierCause) async throws {
        let step = RequestStep.toolsList
        let sendError = Errno.connectionRefused
        let wire = WireTransport(
            expectedRequests: step.requestCount,
            failingSend: cause == .thrownError ? .init(request: step.rawValue, error: sendError) : nil)
        let closing = GatedDisconnectTransport(wrapping: wire)
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        try await ensuring({ await closing.release() }) {
            let connecting = try await Self.startConnect(of: server, to: wire, over: closing, until: step)
            let expected: (error: MCPServerError, stateText: String)
            switch cause {
            case .refusal:
                try await wire.refuse(step.rawValue, code: Self.refusalCode)
                expected = (Self.refused, String(describing: Self.refusal))
            case .drop:
                await wire.finish()
                expected = (Self.ended, String(describing: MCPError.connectionClosed))
            case .thrownError:
                expected = (Self.exhausted(sendError, .connectionRefused), String(describing: sendError))
            }
            try await Self.waitForClose(of: closing, during: connecting)
            try await Self.expireTheAttempt(of: server)
            await closing.release()
            let outcome = await connecting.task.result

            #expect(throws: expected.error) { try outcome.get() }
            #expect(await server.state == .faulted(expected.stateText))
        }
    }

    /// The same order with an error that permits no retry. The state must not
    /// stay `.connecting`.
    @Test("a permanent failure before the time limit leaves the state faulted")
    func theTimeLimitAfterAPermanentFailure() async throws {
        let step = RequestStep.initialize
        let failure = PermanentFailure()
        let wire = WireTransport(
            expectedRequests: step.requestCount, failingSend: .init(request: step.rawValue, error: failure))
        let closing = GatedDisconnectTransport(wrapping: wire)
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        try await ensuring({ await closing.release() }) {
            let connecting = try await Self.startConnect(of: server, to: wire, over: closing, until: step)
            try await Self.waitForClose(of: closing, during: connecting)
            try await Self.expireTheAttempt(of: server)
            await closing.release()
            let outcome = await connecting.task.result

            #expect(
                throws: MCPServerError.connectConfigurationFailed(
                    serverName: Self.serverName, underlying: String(describing: failure), stdioError: nil)
            ) { try outcome.get() }
            #expect(await server.state == .faulted(String(describing: failure)))
        }
    }

    /// The time limit ends in the step in which the server gets the drop. The
    /// client did not throw yet. The wrapper recorded the cause before.
    @Test(
        "a cause on the wire before the time limit is the cause, also when the client did not throw",
        arguments: [false, true])
    func theTimeLimitBeforeTheClientThrows(isRefused: Bool) async throws {
        let step = RequestStep.toolsList
        let wire = WireTransport(expectedRequests: step.requestCount)
        let held = HeldCall()
        let expiring = Mutex<MCPServer?>(nil)
        let logger = RecordHookLogHandler.makeLogger(label: "failure-order-test") { message in
            guard message == MultitoolTelemetry.LogMessage.mcpTransportDropped.rawValue else { return }
            expiring.withLock { $0 }?.assumeIsolated { server in
                for raceID in Array(server.connectRaces.keys) {
                    server.expireRace(raceID)
                }
            }
        }
        let server = MCPTestSupport.makeServer(
            name: Self.serverName, elicitationHandler: Self.holdingHandler(held), logger: logger)
        expiring.withLock { $0 = server }

        try await ensuring({
            held.release.open()
            expiring.withLock { $0 = nil }
        }) {
            let connecting = try await Self.startConnect(of: server, to: wire, over: wire, until: step)
            try await Self.holdClient(with: held, over: wire, during: connecting)
            if isRefused {
                try await wire.refuse(step.rawValue, code: Self.refusalCode)
            }
            await wire.finish()
            let outcome = await connecting.task.result

            #expect(throws: isRefused ? Self.refused : Self.ended) { try outcome.get() }
        }
    }

    /// Ends the time limit of the one attempt of `server`, in one step.
    ///
    /// - Parameter server: The server.
    /// - Throws: When the server waits for no attempt.
    private static func expireTheAttempt(of server: MCPServer) async throws {
        try await server.inOneStep { server in
            server.expireRace(try #require(server.connectRaces.keys.first))
        }
    }

    // MARK: - The cancel

    /// The cancel and the read of the state are one step on the server. Thus no
    /// success of the attempt can come after the cancel and move the state to
    /// `.ready`. The good answer arrives after the step.
    @Test("a cancel makes the attempt stale in the same step")
    func theCancelIsOneStep() async throws {
        let step = RequestStep.toolsList
        let wire = WireTransport(expectedRequests: step.requestCount)
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        let connecting = try await Self.startConnect(of: server, to: wire, over: wire, until: step)
        let (before, after, state) = try await server.inOneStep { server in
            let raceID = try #require(server.connectRaces.keys.first)
            let before = server.connectGeneration
            connecting.task.cancel()
            server.cancelRace(raceID)
            return (before, server.connectGeneration, server.state)
        }
        try await wire.answerToolsList(step.rawValue)
        let outcome = await connecting.task.result

        #expect(after > before)
        #expect(state == .disconnected)
        #expect(throws: CancellationError.self) { try outcome.get() }
        #expect(await server.state == .disconnected)
        #expect(await server.client == nil)
    }
}
