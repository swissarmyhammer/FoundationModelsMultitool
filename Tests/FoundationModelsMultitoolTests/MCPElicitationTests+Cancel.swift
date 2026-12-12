// `MCPElicitationTests+Cancel` — a part of the `MCPElicitationTests` suite.
// The cases of a question before the event stream of the client, of two
// questions at one time, and of a cancel of the handler of a question.

import Foundation
import FoundationModelsExtras
import FoundationModelsRouter
import Logging
import MCP
import MCPTestServer
import Synchronization
import Testing
import ULID
@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

extension MCPElicitationTests {
    // MARK: - A question before the event stream

    /// The `SendReportingTransport` that a loopback makes from its server
    /// transport. The loopback makes it in its start, thus a step of the tool
    /// that runs after the connect reads it here.
    ///
    /// The slot is necessary: the loopback makes the double in a synchronous
    /// closure of its start, after the test made the tool that reads it. Here
    /// `nil` means that the loopback did not start, and the one reader of
    /// ``transport`` requires a value.
    private final class SendReporterSlot: Sendable {
        /// The double, or `nil` before the loopback made it.
        private let storage = Mutex<SendReportingTransport?>(nil)

        /// The double, or `nil` before the loopback made it.
        var transport: SendReportingTransport? {
            storage.withLock { $0 }
        }

        /// Makes the double over `serverTransport`, and keeps it.
        ///
        /// - Parameters:
        ///   - serverTransport: The server transport of the loopback.
        ///   - method: The JSON-RPC method of the message to report.
        /// - Returns: The double.
        func make(
            wrapping serverTransport: StatefulHTTPServerTransport, reporting method: String
        ) -> SendReportingTransport {
            let transport = SendReportingTransport(wrapping: serverTransport, reporting: method)
            storage.withLock { $0 = transport }
            return transport
        }
    }

    /// `HTTPClientTransport` opens its event stream in a task of its own, and
    /// the connect does not wait for it. Thus a server can ask its question
    /// before the client has an event stream, and the question must still
    /// arrive. The sdk lost such a question before, and the call then waited
    /// with no end.
    ///
    /// The order is fixed: the loopback holds the `GET` of the client, the
    /// tool asks its first question, the question goes to the server
    /// transport, the `GET` goes on, and the event stream is served. Then the
    /// tool asks its second question in the same call. The test does not
    /// check on which stream a question comes: the two questions of one call
    /// go on the same stream, in their order, and the client reads them from
    /// its one receive stream in that order. The client runs the handler of
    /// each question in a task of its own, thus the handler of the second
    /// question can run before the handler of the first one. The test
    /// therefore reads what reached the client from its receive stream, not
    /// from the run. When the second question came and the first one did
    /// not, the first one is lost. The check then fails, and the disconnect
    /// ends the call: the test does not hang. When both came, the call ends
    /// with the answer of both, and the run got each question.
    @Test("a question that a server asks before the event stream of the client is open reaches the client")
    func aQuestionBeforeTheEventStreamReachesTheClient() async throws {
        let questions = (first: "before the event stream", second: "after the event stream")
        let scripted = ScriptedServer()
        let sendReporter = SendReporterSlot()
        let eventStreamRelease = TestGate()
        let loopback = LoopbackHTTPServer(
            serving: scripted,
            beforeEventStream: { try? await eventStreamRelease.wait() },
            wrapServerTransport: { sendReporter.make(wrapping: $0, reporting: CreateElicitation.name) })
        await scripted.addTwiceElicitingTool(
            named: Self.twiceElicitingToolName, messages: questions,
            requestedSchema: ScriptedServer.elicitEchoRequestedSchema,
            beforeSecond: { [weak loopback] in
                let reporter = try #require(
                    sendReporter.transport, "the loopback did not make the send-reporting double")
                await reporter.waitUntilSent()
                try #require(await reporter.hasSent, "the first question did not go out before the transport closed")
                eventStreamRelease.open()
                await loopback?.waitUntilServingEventStream()
            })
        let runPlane = RunPlane(userPresence: .interactive)
        let sink = RecordingEventSink()
        let context = Self.relayContext(on: runPlane, sink: sink)
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        let transport = ReceiveRecordingTransport(
            wrapping: try await MCPTestSupport.clientTransport(over: loopback), recording: CreateElicitation.name)
        try await MCPTestSupport.closingOnFailure(transport) {
            try await server.connect(via: transport)
        }
        try await MCPTestSupport.withConnection(of: server) {
            #expect(await !loopback.isServingEventStream)
            let call = try await EventRace.start(
                { try await Self.callTool(Self.twiceElicitingToolName, on: server, under: context) },
                awaiting: { await Self.waitForQuestions([questions.first, questions.second], in: sink) })

            let arrived = await transport.messages
            try #require(
                arrived == [questions.first, questions.second],
                "the question that the server asked before the event stream was open is lost")
            await Self.answerQuestions(of: sink, on: runPlane) { _ in Self.scriptedAccept }
            let result = try await call.value
            #expect(Self.rendered(result).contains(Self.acceptText))
            #expect(
                Set(await sink.events.compactMap(\.elicitation).map(\.message)) == [questions.first, questions.second])
        }
        withExtendedLifetime(scripted) {}
    }

    /// Waits until `sink` got a question with each message of `messages`.
    /// A cancel of the calling task ends the wait.
    ///
    /// - Parameters:
    ///   - messages: The messages of the questions.
    ///   - sink: The sink of the run.
    private static func waitForQuestions(_ messages: [String], in sink: RecordingEventSink) async {
        for message in messages {
            await sink.waitUntilEvent { $0.elicitation?.message == message }
        }
    }

    /// Answers each question that `sink` got, on `runPlane`.
    ///
    /// - Parameters:
    ///   - sink: The sink of the run.
    ///   - runPlane: The run plane of the run.
    ///   - answer: The answer of one question.
    private static func answerQuestions(
        of sink: RecordingEventSink, on runPlane: RunPlane,
        with answer: (ElicitationRequest) -> ElicitationResponse
    ) async {
        for question in await sink.events.compactMap(\.elicitation) {
            _ = await runPlane.respond(elicitationId: question.elicitationId, answer(question))
        }
    }

    /// The failure of the step before the second question of one call.
    private struct SecondQuestionFailure: Error {}

    /// The tool asks its first question, and the step of its second question
    /// fails while the run holds the first one. The call must end, and the
    /// first question must end with it: no task of the call stays behind.
    /// swift-sdk a8a0126 ends the wait of a question when its task is
    /// cancelled, and the tool asks the first question in an `async let`.
    @Test("a failed second question ends the call, and the first question ends with it")
    func aFailedSecondQuestionEndsTheCall() async throws {
        let scripted = ScriptedServer()
        let sink = RecordingEventSink()
        let context = Self.relayContext(on: RunPlane(userPresence: .interactive), sink: sink)
        await scripted.addTwiceElicitingTool(
            named: Self.twiceElicitingToolName, messages: (first: "held", second: "never asked"),
            requestedSchema: ScriptedServer.elicitEchoRequestedSchema,
            beforeSecond: {
                await Self.waitForQuestions(["held"], in: sink)
                throw SecondQuestionFailure()
            })
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        let transport = try await MCPTestSupport.clientTransport(serving: scripted, over: .inMemory)
        try await server.connect(via: transport)
        try await MCPTestSupport.withConnection(of: server) {
            _ = try? await Self.callTool(Self.twiceElicitingToolName, on: server, under: context)

            #expect(await scripted.endedQuestionCount == 1)
        }
        withExtendedLifetime(scripted) {}
    }

    /// Two calls of one server each ask a question, and the test answers no
    /// question until both arrived. Then it answers each question with its own
    /// text. Each call must get the answer of its own question.
    ///
    /// swift-sdk 071ef76 runs each request of the server in a task of its own.
    /// Before, the message loop of the client waited for each handler, so the
    /// second question did not arrive while the host held the first one. The
    /// time limit of the suite ends the test in that case: each wait of the
    /// test ends on the cancel.
    @Test(
        "two questions of one server reach the run at the same time, and each answer reaches its own call",
        arguments: transports)
    func twoQuestionsReachTheHostAtTheSameTime(kind: MCPTransportKind) async throws {
        let tools = (first: "askFirst", second: "askSecond")
        let questions = (first: "the first question", second: "the second question")
        let scripted = ScriptedServer()
        await scripted.addElicitingTool(
            named: tools.first, message: questions.first, requestedSchema: ScriptedServer.elicitEchoRequestedSchema)
        await scripted.addElicitingTool(
            named: tools.second, message: questions.second, requestedSchema: ScriptedServer.elicitEchoRequestedSchema)
        let runPlane = RunPlane(userPresence: .interactive)
        let sink = RecordingEventSink()
        let context = Self.relayContext(on: runPlane, sink: sink)
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        let transport = try await MCPTestSupport.clientTransport(serving: scripted, over: kind)
        try await MCPTestSupport.closingOnFailure(transport) {
            try await server.connect(via: transport)
        }
        try await MCPTestSupport.withConnection(of: server) {
            async let first = Self.callTool(tools.first, on: server, under: context)
            async let second = Self.callTool(tools.second, on: server, under: context)
            await Self.waitForQuestions([questions.first, questions.second], in: sink)
            await Self.answerQuestions(of: sink, on: runPlane) { question in
                .accept(content: [ScriptedServer.elicitEchoAnswerField: .string(question.message)])
            }
            let results = try await (first: first, second: second)

            #expect(Self.answer(in: results.first) == questions.first)
            #expect(Self.answer(in: results.second) == questions.second)
        }
        withExtendedLifetime(scripted) {}
    }

    /// A logger that opens `gate` when a record has the message of `event`.
    ///
    /// - Parameters:
    ///   - event: The log message to wait for.
    ///   - gate: The gate that the record opens.
    /// - Returns: The logger.
    static func logger(opening gate: TestGate, on event: MultitoolTelemetry.LogMessage) -> Logger {
        RecordHookLogHandler.makeLogger(label: "mcp-elicitation-test.hook") { message in
            if message == event.rawValue {
                gate.open()
            }
        }
    }

    /// The ways in which the client cancels the handler of a question that the
    /// run of a bound context holds.
    enum HandlerCancel: CaseIterable, Sendable {
        /// The server cancels the question: `notifications/cancelled`.
        case serverCancel

        /// The client closes: the disconnect of the server.
        case disconnect
    }

    /// The run of a bound context holds a question, and the client cancels
    /// the handler of the question. The cancel reaches `ToolContext.elicit(_:)`,
    /// thus the run plane must end the question of the run with a cancel that
    /// gives `RunPlane.taskCancelledReason`: the sink of the question gets the
    /// end, and the run resumes.
    @Test("a cancel of the handler ends the question that the run of a bound context holds", arguments: HandlerCancel.allCases)
    func aCancelOfTheHandlerEndsTheQuestionOfABoundRun(cancel: HandlerCancel) async throws {
        let scripted = ScriptedServer()
        let runPlane = RunPlane(userPresence: .interactive)
        let sink = RecordingEventSink()
        let context = Self.relayContext(on: runPlane, sink: sink)
        let isQuestion: @Sendable (OperationEvent) -> Bool = { $0.kind == .elicitation }
        // The second question stays back until the test ends, thus the run
        // holds one question only.
        let secondStep = TestGate()
        defer { secondStep.open() }
        await scripted.addTwiceElicitingTool(
            named: Self.twiceElicitingToolName, messages: (first: "held", second: "never asked"),
            requestedSchema: ScriptedServer.elicitEchoRequestedSchema,
            beforeSecond: {
                await sink.waitUntilEvent(where: isQuestion)
                if cancel == .serverCancel {
                    throw SecondQuestionFailure()
                }
                try await secondStep.wait()
            })
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        let transport = try await MCPTestSupport.clientTransport(serving: scripted, over: .inMemory)
        try await server.connect(via: transport)
        try await MCPTestSupport.withConnection(of: server) {
            let call = try await EventRace.start(
                { try await Self.callTool(Self.twiceElicitingToolName, on: server, under: context) },
                awaiting: { await sink.waitUntilEvent(where: isQuestion) })
            if cancel == .disconnect {
                await server.disconnect()
            }
            await sink.waitUntilElicitationSettled()
            let ended = await sink.endedElicitations

            _ = await call.result

            #expect(ended.map(\.response.action) == [.cancel])
            #expect(ended.first?.response.reason == RunPlane.taskCancelledReason)
        }
        withExtendedLifetime(scripted) {}
    }

    /// The run does not end its question at once on the cancel when the sink
    /// of the run holds the end post. The handler of the client must end all
    /// the same: swift-sdk 071ef76 cancels each handler at the close of the
    /// client and waits for its end, so `answerElicitation` must end on the
    /// cancel and not wait for the run.
    ///
    /// The time limit of the suite ends the test when the handler does not
    /// end: the wait of the test ends on the cancel, and the release of the
    /// end post follows.
    @Test(
        "a cancel of the handler ends the handler while the sink of the run holds the end of the question",
        arguments: HandlerCancel.allCases)
    func aCancelEndsTheHandlerWhileTheRunHoldsTheEnd(cancel: HandlerCancel) async throws {
        let scripted = ScriptedServer()
        let heldEnd = HeldCall()
        let sink = RecordingEventSink(holdingEndsOn: heldEnd)
        let context = Self.relayContext(on: RunPlane(userPresence: .interactive), sink: sink)
        let handlerCancelled = TestGate()
        let secondStep = TestGate()
        defer {
            heldEnd.release.open()
            secondStep.open()
        }
        await scripted.addTwiceElicitingTool(
            named: Self.twiceElicitingToolName, messages: (first: "held", second: "never asked"),
            requestedSchema: ScriptedServer.elicitEchoRequestedSchema,
            beforeSecond: {
                await Self.waitForQuestions(["held"], in: sink)
                if cancel == .serverCancel {
                    throw SecondQuestionFailure()
                }
                try await secondStep.wait()
            })
        let server = MCPTestSupport.makeServer(
            name: Self.serverName,
            logger: Self.logger(opening: handlerCancelled, on: .mcpElicitationHandlerCancelled))
        let transport = try await MCPTestSupport.clientTransport(serving: scripted, over: .inMemory)
        try await server.connect(via: transport)
        try await MCPTestSupport.withConnection(of: server) {
            let call = try await EventRace.start(
                { try await Self.callTool(Self.twiceElicitingToolName, on: server, under: context) },
                awaiting: { await Self.waitForQuestions(["held"], in: sink) })
            if cancel == .disconnect {
                await server.disconnect()
            }

            try await handlerCancelled.wait()

            #expect(!heldEnd.release.isOpen)
            heldEnd.release.open()
            _ = await call.result
        }
        withExtendedLifetime(scripted) {}
    }

    /// What a question of a bound run left behind when its task was cancelled
    /// just before the question went to the run.
    private struct CancelledBoundAsk {
        /// The answer of the question.
        let answer: ElicitationResponse

        /// The sink of the run.
        let sink: RecordingEventSink
    }

    /// Asks a question of a bound run from a task that is cancelled just
    /// before the question goes to the run, through the seam of
    /// `elicit(_:through:)`. The task waits on a gate that the test never
    /// opens, thus only the cancel ends that wait, and the question starts in
    /// a cancelled task. The run plane checks the cancel in the same step that
    /// adds the question, thus no cancel lands between the check and the add.
    ///
    /// - Returns: What the question left behind.
    private static func askBoundRunFromACancelledTask() async -> CancelledBoundAsk {
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        let sink = RecordingEventSink()
        let context = Self.relayContext(on: RunPlane(userPresence: .interactive), sink: sink)
        let request = ElicitationRequest(
            message: "never asked", elicitationId: ULID(), requestedSchema: ElicitationRequestedSchema(properties: [:]))
        let neverOpened = TestGate()
        let asking = Task {
            try? await neverOpened.wait()
            return await server.answerThroughRun { try await context.elicit(request) }
        }

        asking.cancel()
        return CancelledBoundAsk(answer: await asking.value, sink: sink)
    }

    @Test("a cancel just before the question of a bound run gives the cancel of the handler")
    func aCancelJustBeforeTheQuestionGivesTheCancelOfTheHandler() async {
        let ask = await Self.askBoundRunFromACancelledTask()

        #expect(ask.answer == .cancel(reason: MCPServer.handlerCancelledReason))
    }

    @Test("a cancel just before the question of a bound run sends no event to the run")
    func aCancelJustBeforeTheQuestionSendsNoEvent() async {
        let ask = await Self.askBoundRunFromACancelledTask()

        #expect(await ask.sink.events.isEmpty)
    }

    /// The handler of the client is cancelled before its answer starts. No
    /// run is asked, the answer is a cancel, and the log record of the
    /// cancelled handler is written. A call under the context is in flight,
    /// thus its run is the run that the question would go to. The task waits
    /// on a gate that the test never opens, thus only the cancel ends that
    /// wait, and the answer starts in a cancelled task.
    @Test("a handler that is cancelled before its answer starts asks no run, and writes its log record")
    func aCancelledHandlerAsksNoRun() async throws {
        let recorded = RecordedLogMessages()
        let (scripted, server, held) = try await Self.connectedForTwoCalls(over: .inMemory, logger: recorded.logger)
        try await MCPTestSupport.withConnection(of: server) {
            let sink = RecordingEventSink()
            let context = Self.relayContext(on: RunPlane(userPresence: .interactive), sink: sink)

            let result = try await Self.whileHolding(held, under: context, on: server) {
                let generation = await server.connectGeneration
                let neverOpened = TestGate()
                let answer = Task {
                    try? await neverOpened.wait()
                    return await server.answerElicitation(parameters: Self.urlElicitation, generation: generation)
                }
                answer.cancel()
                return await answer.value
            }

            #expect(result.action == .cancel)
            #expect(await sink.events.isEmpty)
            #expect(recorded.messages.contains(MultitoolTelemetry.LogMessage.mcpElicitationHandlerCancelled.rawValue))
        }
        withExtendedLifetime(scripted) {}
    }
}
