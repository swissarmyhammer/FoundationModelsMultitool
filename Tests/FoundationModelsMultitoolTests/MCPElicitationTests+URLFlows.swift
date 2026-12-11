// `MCPElicitationTests+URLFlows` — a part of the `MCPElicitationTests` suite.
// The cases of a question that a bound context answers, of the end of a URL
// flow, of the posts of the Needs Input list, and of a question that no run can
// answer.

import Foundation
import FoundationModelsExtras
import FoundationModelsRouter
import MCP
import MCPTestServer
import TelemetryTestSupport
import Testing
import ULID
@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

extension MCPElicitationTests {
    // MARK: - A bound context answers

    @Test("the answer the test delivers through the session reaches elicitEcho", arguments: transports)
    func theSessionAnswerReachesTheTool(kind: MCPTransportKind) async throws {
        let (scripted, server) = try await Self.connected(over: kind)
        try await MCPTestSupport.withConnection(of: server) {
            try await BoundRun.with { run in
                let context = run.context
                let (call, event) = try await Self.startEliciting(on: run) {
                    try await Self.callTool(ScriptedServer.elicitEchoToolName, on: server, under: context)
                }
                let request = try #require(event.elicitation)
                #expect(request.mode == .form)
                #expect(request.message == ScriptedServer.elicitEchoMessage)
                #expect(
                    request.requestedSchema?.properties.keys.contains(ScriptedServer.elicitEchoAnswerField) == true)
                #expect(event.correlationID == run.context.completionToken)
                await run.session.respond(
                    elicitationId: request.elicitationId.description, response: Self.scriptedAccept)
                let result = try await call.value

                #expect(Self.answer(in: result) == Self.scriptedAnswer)
                #expect(Self.rendered(result).contains(Self.acceptText))
            }
        }
        withExtendedLifetime(scripted) {}
    }

    @Test("a URL-mode accept keeps the call open until the session completes the flow", arguments: transports)
    func aURLAcceptHoldsTheCallUntilTheSessionCompletes(kind: MCPTransportKind) async throws {
        let (scripted, server) = try await Self.connected(over: kind)
        try await MCPTestSupport.withConnection(of: server) {
            try await BoundRun.with { run in
                let (call, request) = try await Self.startElicitingCall(
                    ScriptedServer.elicitURLToolName, on: server, in: run)
                #expect(request.mode == .url)
                #expect(request.message == ScriptedServer.elicitURLMessage)
                #expect(request.url?.absoluteString == ScriptedServer.elicitURLLink)
                let delivery = await run.session.respond(
                    elicitationId: request.elicitationId.description, response: Self.urlAccept)
                #expect(delivery == .acceptedAwaitingCompletion)
                #expect(await server.inFlightCalls.count == Self.oneCallInFlight)
                await run.session.complete(elicitationId: request.elicitationId.description)
                let result = try await call.value

                #expect(Self.rendered(result).contains(Self.acceptText))
            }
        }
        withExtendedLifetime(scripted) {}
    }

    /// The main proof of the relay. The server sends the completion and then
    /// drops the transport. The relay reads the completion before the client
    /// loop, and before the drop, thus the run plane has no open flow when
    /// the call ended. Before the relay, the client loop waited in the
    /// handler, the completion did not reach the run plane, and the flow was
    /// still open after the drop ended the call.
    ///
    /// The drop ends the call in the two cases, thus the test does not wait
    /// for ever. The wait for the question also ends when the call ends with
    /// no question (``startContextURLFlow(on:runPlane:sink:)``). The sink
    /// posts the completion in a task of the run plane, thus the test waits
    /// for that post as an event. That wait also ends when the flow ends
    /// with no completion: the drop then ends the flow with a cancel, and the
    /// check of the completed flows fails.
    @Test("a wire completion of a URL flow under a context completes the flow on the run plane, one time")
    func aWireCompletionUnderAContextCompletesTheFlow() async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            let runPlane = RunPlane(userPresence: .interactive)
            let sink = RecordingEventSink()
            let flow = try await Self.startContextURLFlow(on: server, runPlane: runPlane, sink: sink)

            try await scripted.sendElicitationCompleteThenDrop(elicitationId: ScriptedServer.elicitURLElicitationId)
            _ = await flow.call.result
            let lateCompletion = await runPlane.complete(elicitationId: flow.request.elicitationId)
            await sink.waitUntilElicitationSettled()

            #expect(lateCompletion == .noPendingElicitation)
            #expect(await sink.completedElicitationIds == [flow.request.elicitationId])
        }
        withExtendedLifetime(scripted) {}
    }

    @Test("a runCode snippet suspends on the elicitation and returns the session answer over the HTTP loopback")
    func aSnippetSuspendsOnTheElicitationAndReturnsTheAnswer() async throws {
        let (scripted, server) = try await Self.connected(over: .http)
        try await MCPTestSupport.withConnection(of: server) {
            let registry = try await MultiTool.Builder(mode: .open).withMCP(servers: [server]).buildRegistry()
            let multiTool = MultiTool(registry: registry)
            try await BoundRun.with { run in
                let context = run.context
                let (snippet, event) = try await Self.startEliciting(on: run) {
                    try await ToolContext.$current.withValue(context) {
                        try await multiTool.call(arguments: RunCodeArguments(code: Self.elicitEchoSnippet))
                    }
                }
                let request = try #require(event.elicitation)
                await run.session.respond(
                    elicitationId: request.elicitationId.description, response: Self.scriptedAccept)
                let output = try await snippet.value

                let returned = try JSONDecoder().decode(String.self, from: Data(output.utf8))
                #expect(returned.contains(Self.scriptedAnswer), "the snippet returned: \(returned)")
                #expect(returned.contains(Self.acceptText))
            }
        }
        withExtendedLifetime(scripted) {}
    }

    /// The host shows the source of a question as the one that asks. For a
    /// question of an MCP server, that is the server, and not the `runCode`
    /// tool whose snippet made the call. The sink answers each question of
    /// the run, thus the snippet returns, and then the test reads the request
    /// that the sink observed.
    @Test("a question of an MCP server reaches the sink with the server as its source")
    func aServerQuestionHasTheServerNameAsItsSource() async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            let registry = try await MultiTool.Builder(mode: .open).withMCP(servers: [server]).buildRegistry()
            // No folder: an MCP call has no root folder.
            try await withStubRun(workingDirectory: nil) { stub in
                try await withScriptedElicitationSink(run: stub, answering: Self.scriptedAccept) { sink in
                    _ = try await runSnippet(Self.elicitEchoSnippet, over: registry, under: stub.context)
                    let request = try #require(await sink.observedRequest)

                    #expect(request.typedSource == .mcpServer(Self.serverName))
                    #expect(request.source == Self.serverName)
                }
            }
        }
        withExtendedLifetime(scripted) {}
    }

    /// A URL-mode question has the same source as a form question: the
    /// server.
    @Test("a URL-mode question of an MCP server carries the server as its source")
    func aServerURLQuestionHasTheServerAsItsSource() async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            try await BoundRun.with { run in
                let (call, request) = try await Self.startElicitingCall(
                    ScriptedServer.elicitURLToolName, on: server, in: run)
                await run.session.respond(elicitationId: request.elicitationId.description, response: .decline)
                _ = try await call.value

                #expect(request.typedSource == .mcpServer(Self.serverName))
                #expect(request.source == Self.serverName)
            }
        }
        withExtendedLifetime(scripted) {}
    }

    // MARK: - The end of a URL flow

    /// An accepted URL flow of a bound context waits for a completion that
    /// only its connection can carry: a completion that an old connection
    /// relays is dropped. A disconnect and a new connect end that
    /// connection, thus each ends the open question of the flow with a
    /// cancel and a reason. Before the fix, the question stayed open after
    /// the end of its connection, and nothing could end it.
    ///
    /// The order is fixed: the context accepts the flow, the connection
    /// ends, and then the test reads the ended questions and the open
    /// entries before it waits for the call. Then the test completes a
    /// question that is still open, and a disconnect ends the call that a
    /// new connect left in flight. Thus a question that stays open fails the
    /// test, and no wait stays open.
    @Test(
        "the end of a connection ends the open URL flow of a context with cancel and a reason",
        arguments: ConnectionEnd.allCases)
    func theEndOfAConnectionEndsTheContextURLFlow(end: ConnectionEnd) async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            let runPlane = RunPlane(userPresence: .interactive)
            let sink = RecordingEventSink()
            let flow = try await Self.startContextURLFlow(on: server, runPlane: runPlane, sink: sink)

            await Self.endConnection(of: server, with: end)

            let endedAfterTheEnd = await sink.endedElicitations
            let entriesAfterTheEnd = await server.pendingContextElicitations.count
            // A question that is still open ends here, thus no wait stays.
            let lateCompletion = await runPlane.complete(elicitationId: flow.request.elicitationId)
            await server.disconnect()
            _ = await flow.call.result
            #expect(
                endedAfterTheEnd == [
                    RecordingEventSink.EndedElicitation(
                        elicitationId: flow.request.elicitationId,
                        response: .cancel(reason: Self.connectionEndedReason))
                ])
            #expect(entriesAfterTheEnd == 0)
            #expect(lateCompletion == .noPendingElicitation)
        }
        withExtendedLifetime(scripted) {}
    }

    /// A URL question of a context first ends an earlier question under the
    /// same wire id, and that end suspends. When a disconnect or a new
    /// connect moves the connect generation during that end, the question
    /// belongs to a connection that ended: the end of the connection ran
    /// before the question has an entry, thus nothing can end the question
    /// then. The question ends at once with a cancel and a reason, it gets no
    /// entry, and it never reaches the run. Before the fix, the question got
    /// an entry of the old generation and opened on the run, and it stayed
    /// open until the next end of a connection.
    ///
    /// The order is fixed. A call under the context is in flight, thus its
    /// run is the one run that a question can go to. The earlier question
    /// reaches the run, and the run accepts it. Then the newer question
    /// starts, and the test waits for the first of two events: the sink
    /// holds the end post of the earlier question, or the newer answer ended
    /// — see ``startURLAnswer(on:generation:untilOpen:orFail:)``. When the end
    /// post is not held, the test fails at once. The held call then ends, and the
    /// connection ends. Then the test lets the end post go on, and waits for
    /// the first of two events: the newer question reached the sink, or the
    /// newer answer ended. The test reads the entries before it waits for the
    /// answers, and it declines a newer question that reached the run. Thus
    /// a question that opens fails the test, and no wait stays open.
    @Test(
        "a URL question of a context whose connection ends while it replaces an earlier question gets cancel",
        arguments: ConnectionEnd.allCases)
    func aContextQuestionWhoseConnectionEndsDuringTheReplacementCancels(end: ConnectionEnd) async throws {
        let (scripted, server, held) = try await Self.connectedForTwoCalls(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            let runPlane = RunPlane(userPresence: .interactive)
            let heldEnd = HeldCall()
            let sink = RecordingEventSink(holdingEndsOn: heldEnd)
            defer { heldEnd.release.open() }
            let context = Self.relayContext(on: runPlane, sink: sink)
            let generation = await server.connectGeneration
            let (earlier, newer) = try await Self.whileHolding(held, under: context, on: server) {
                let earlier = try await Self.startContextURLQuestion(on: server, sink: sink, after: [])
                let delivery = await runPlane.respond(elicitationId: earlier.request.elicitationId, Self.urlAccept)
                try #require(delivery == .acceptedAwaitingCompletion)
                let newer = try await Self.startURLAnswer(
                    on: server, generation: generation, untilOpen: heldEnd.arrival,
                    orFail: "the newer answer ended before the end of the earlier question")
                return (earlier, newer)
            }

            await Self.endConnection(of: server, with: end)
            let earlierId = earlier.request.elicitationId
            let isNewer: @Sendable (ElicitationRequest) -> Bool = { $0.elicitationId != earlierId }
            let lateAnswer = try await EventRace.start(
                {
                    heldEnd.release.open()
                    return try await newer.value
                },
                awaiting: { await sink.waitUntilEvent { $0.elicitation.map(isNewer) ?? false } })

            let newerQuestion = await sink.events.compactMap(\.elicitation).first(where: isNewer)
            let entriesAfterTheEnd = await server.pendingContextElicitations.count
            // A newer question that reached the run ends here, thus no answer stays open.
            if let newerQuestion {
                _ = await runPlane.respond(elicitationId: newerQuestion.elicitationId, .decline)
            }
            let newerResult = try await lateAnswer.value
            let earlierResult = try await earlier.answer.value
            #expect(newerQuestion?.elicitationId == nil)
            #expect(entriesAfterTheEnd == 0)
            #expect(newerResult.action == .cancel)
            #expect(Self.reason(of: newerResult) == .string(Self.connectionEndedReason))
            #expect(earlierResult.action == .cancel)
            #expect(Self.reason(of: earlierResult) == .string(Self.replacedByNewerFlowReason))
        }
        withExtendedLifetime(scripted) {}
    }

    /// A second URL question of a bound context under a wire id that an open
    /// question of a context already uses gets the entry of that id. The
    /// earlier question ends at once with a cancel and a reason. Thus a wire completion of the
    /// id ends the newer question, and a disconnect can end it too, because
    /// its entry is in the map. Before the fix, the newer question got no
    /// entry: the wire completion went to the earlier question, and nothing
    /// but the run could end the newer question.
    ///
    /// The order is fixed. A call under the context is in flight, thus its
    /// run is the one run that a question can go to. The earlier question
    /// reaches the run, and the run accepts it. Then the newer question
    /// reaches the run, and the run accepts it. The test reads the entry and
    /// the ended questions, and relays a wire completion of the id. Then the
    /// test completes on the run plane each question that is still open,
    /// thus no answer stays open, and then it reads the two answers.
    @Test("a second URL question of a context under a wire id in use ends the earlier question, and gets the entry")
    func aSecondContextQuestionUnderAWireIdInUseReplacesTheEarlierQuestion() async throws {
        let (scripted, server, held) = try await Self.connectedForTwoCalls(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            let runPlane = RunPlane(userPresence: .interactive)
            let sink = RecordingEventSink()
            let context = Self.relayContext(on: runPlane, sink: sink)
            try await Self.whileHolding(held, under: context, on: server) {
                let generation = await server.connectGeneration
                let earlier = try await Self.startContextURLQuestion(on: server, sink: sink, after: [])
                let earlierDelivery = await runPlane.respond(elicitationId: earlier.request.elicitationId, Self.urlAccept)
                let newer = try await Self.startContextURLQuestion(
                    on: server, sink: sink, after: [earlier.request.elicitationId])
                let newerDelivery = await runPlane.respond(elicitationId: newer.request.elicitationId, Self.urlAccept)
                let entry = await server.pendingContextElicitations[ScriptedServer.elicitURLElicitationId]
                let endedAfterTheNewer = await sink.endedElicitations

                await server.complete(elicitationId: ScriptedServer.elicitURLElicitationId, generation: generation)

                // A question that is still open ends here, thus no answer stays open.
                let lateNewerCompletion = await runPlane.complete(elicitationId: newer.request.elicitationId)
                _ = await runPlane.complete(elicitationId: earlier.request.elicitationId)
                let earlierResult = try await earlier.answer.value
                let newerResult = try await newer.answer.value
                #expect(earlierDelivery == .acceptedAwaitingCompletion)
                #expect(newerDelivery == .acceptedAwaitingCompletion)
                #expect(entry?.id == newer.request.elicitationId)
                #expect(entry?.generation == generation)
                #expect(
                    endedAfterTheNewer == [
                        RecordingEventSink.EndedElicitation(
                            elicitationId: earlier.request.elicitationId,
                            response: .cancel(reason: Self.replacedByNewerFlowReason))
                    ])
                #expect(lateNewerCompletion == .noPendingElicitation)
                #expect(earlierResult.action == .cancel)
                #expect(Self.reason(of: earlierResult) == .string(Self.replacedByNewerFlowReason))
                #expect(newerResult.action == .accept)
                #expect(await server.pendingContextElicitations.isEmpty)
            }
        }
        withExtendedLifetime(scripted) {}
    }

    /// A URL question that a client of an old connect delivers after a new
    /// connect moved the generation belongs to a connection that ended. It
    /// ends at once with a cancel and a reason, and it never opens a question
    /// on the run of the new connection. Before the fix, the question opened
    /// on that run under the generation of the new connection: a completion
    /// that the old transport relays was dropped, and the end of the old
    /// connection skipped the question.
    ///
    /// The order is fixed. The server connects two times. A call under the
    /// context of a run is in flight on the second connection, thus that
    /// run is the one run that a question can go to. Then the test delivers
    /// the question with the generation of the first connect. The sink of
    /// the run declines each question it gets at once, thus a question that
    /// reaches the run ends with no step of the test, and no wait stays open.
    @Test("a URL question of an old client gets cancel with a reason, and never reaches the run of the new connection")
    func aQuestionOfAnOldClientDoesNotReachTheRun() async throws {
        let reconnected = try await Self.reconnectedForTwoCalls()
        let server = reconnected.server
        try await MCPTestSupport.withConnection(of: server) {
            let holding = AnsweringRun(
                session: ULID(), runPlane: RunPlane(userPresence: .interactive),
                completionToken: Self.holdingRunToken, response: .decline)

            let result = try await Self.whileHolding(reconnected.held, under: holding.context, on: server) {
                await server.answerElicitation(
                    parameters: Self.urlElicitation, generation: reconnected.earlierGeneration)
            }

            #expect(result.action == .cancel)
            #expect(Self.reason(of: result) == .string(Self.oldConnectionQuestionReason))
            #expect(await holding.sink.questions.isEmpty)
            #expect(await server.pendingContextElicitations.isEmpty)
        }
        withExtendedLifetime((reconnected.earlier, reconnected.scripted)) {}
    }

    // MARK: - No run can answer

    @Test("with no context, elicitEcho gets cancel with the reason, and the call returns without a throw")
    func noContextCancels() async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            let tool = try await MCPTestSupport.tool(named: ScriptedServer.elicitEchoToolName, on: server)

            let output = try await Self.bareCall(tool)

            #expect(output.contains(Self.cancelText))
            let received = await scripted.receivedElicitationResults.last
            #expect(Self.reason(of: received) == .string(Self.noAnswererReason))
        }
        withExtendedLifetime(scripted) {}
    }

    // MARK: - Needs Input

    /// The server sends the completion and then drops the transport, as in
    /// ``aWireCompletionUnderAContextCompletesTheFlow()``. Thus a flow that
    /// does not complete ends with the drop, and no wait stays open.
    @Test("a URL flow of an MCP server posts the question, and then its completion")
    func aURLFlowPostsTheQuestionAndThenItsCompletion() async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            let sink = RecordingEventSink()
            let flow = try await Self.startContextURLFlow(
                on: server, runPlane: RunPlane(userPresence: .interactive), sink: sink)

            try await scripted.sendElicitationCompleteThenDrop(elicitationId: ScriptedServer.elicitURLElicitationId)
            _ = await flow.call.result
            await sink.waitUntilElicitationSettled()

            let id = flow.request.elicitationId
            #expect(await sink.elicitationPosts == [.question(id), .completion(id)])
        }
        withExtendedLifetime(scripted) {}
    }

    /// The MCP specification does not let a server ask for a secret in form
    /// mode, thus the relay sets no secret flag on a question of a server.
    @Test("a form question of an MCP server is not sensitive")
    func aServerFormQuestionIsNotSensitive() async throws {
        let sink = try await Self.answeringSinkAfterElicitEcho(
            serverPresence: .interactive, contextPresence: .interactive)

        #expect(await sink.questions.map(\.sensitive) == [false])
    }

    /// The answer of a user goes to the server only. A form accept and an
    /// accept of a URL flow each carry ``secretAnswer``, and the capture fails
    /// the case when a record holds that text. The check of the records proves
    /// that the capture got the records of the server.
    @Test("no log record of the server holds the content of an accepted answer")
    func noLogRecordHoldsTheContentOfAnAnswer() async throws {
        let answer = ElicitationResponse.accept(
            content: [ScriptedServer.elicitEchoAnswerField: .string(Self.secretAnswer)])
        let messages = try await TelemetryCapture.run(forbidding: [Self.secretAnswer]) { capture in
            let scripted = ScriptedServer()
            await scripted.addLoopbackTools()
            let server = try await MCPTestSupport.connectedMCPServer(
                to: scripted, over: .inMemory, name: Self.serverName, logger: capture.logger)
            try await MCPTestSupport.withConnection(of: server) {
                let runPlane = RunPlane(userPresence: .interactive)
                let answering = AnsweringEventSink(answeringOn: runPlane, with: answer)
                _ = try await Self.callTool(
                    ScriptedServer.elicitEchoToolName, on: server,
                    under: Self.relayContext(on: runPlane, sink: answering))
                let sink = RecordingEventSink()
                let context = Self.relayContext(on: runPlane, sink: sink)
                let call = try await EventRace.start(
                    { try await Self.callTool(ScriptedServer.elicitURLToolName, on: server, under: context) },
                    awaiting: { await sink.waitUntilEvent { $0.kind == .elicitation } })
                let request = try #require(await sink.events.compactMap(\.elicitation).first)
                _ = await runPlane.respond(elicitationId: request.elicitationId, answer)
                await server.complete(elicitationId: ScriptedServer.elicitURLElicitationId)
                _ = try await call.value
            }
            let received = await scripted.receivedElicitationResults
            #expect(received.allSatisfy { "\($0.content ?? [:])".contains(Self.secretAnswer) })
            #expect(received.count == Self.twoCalls)
            return capture.logRecords.map { "\($0.message)" }
        }

        #expect(messages.contains(MultitoolTelemetry.LogMessage.mcpElicitationCompletionRelayed.rawValue))
    }

    /// A cancel of the run of a question (`cancel(completionToken)`) ends the
    /// question on the run plane: the sink gets the question and then its end,
    /// and no completion.
    @Test("a cancel of the run of a question posts the end of the question, and the server gets the cancel")
    func aCancelOfTheRunEndsTheQuestion() async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            let sink = RecordingEventSink()
            let context = Self.relayContext(on: RunPlane(userPresence: .interactive), sink: sink)
            let call = try await EventRace.start(
                { try await Self.callTool(ScriptedServer.elicitEchoToolName, on: server, under: context) },
                awaiting: { await sink.waitUntilEvent { $0.kind == .elicitation } })
            let request = try #require(await sink.events.compactMap(\.elicitation).first)

            _ = await context.cancel(completionToken: Self.relayCompletionToken)
            _ = try await call.value

            let id = request.elicitationId
            #expect(
                await sink.elicitationPosts == [
                    .question(id), .end(id, .cancel(reason: RunPlane.runCancelledReason)),
                ])
            let received = await scripted.receivedElicitationResults.last
            #expect(Self.reason(of: received) == .string(RunPlane.runCancelledReason))
        }
        withExtendedLifetime(scripted) {}
    }

    // MARK: - An unknown completion

    @Test("a completion for an id no flow was opened under is ignored, from the host and from the wire")
    func anUnknownCompletionIsIgnored() async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            await server.complete(elicitationId: Self.unknownElicitationId)
            try await scripted.sendElicitationComplete(elicitationId: Self.unknownElicitationId)
            let echoed = try await server.call(
                name: ScriptedServer.echoToolName,
                arguments: [ScriptedServer.echoTextArgument: .string(Self.echoText)])

            #expect(Self.rendered(echoed).contains(Self.echoText))
            #expect(await server.pendingContextElicitations.isEmpty)
        }
        withExtendedLifetime(scripted) {}
    }
}
