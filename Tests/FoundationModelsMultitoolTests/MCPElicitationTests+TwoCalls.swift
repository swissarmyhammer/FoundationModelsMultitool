// `MCPElicitationTests+TwoCalls` — a part of the `MCPElicitationTests` suite.
// The cases of a question that comes while two calls are in flight.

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
    // MARK: - Two calls in flight: helpers

    /// One run of a case of two calls in flight: the context the test binds
    /// around a call, and the sink that answers the questions of the run.
    struct AnsweringRun {
        /// The context of the run.
        let context: ToolContext

        /// The sink of the run.
        let sink: AnsweringEventSink

        /// Makes a run of the session `sessionID` on `runPlane`, with the
        /// completion token `completionToken`. Its sink accepts each question
        /// with `answer` under the answer field of the loopback tools.
        ///
        /// - Parameters:
        ///   - sessionID: The session of the run.
        ///   - runPlane: The run plane of the session.
        ///   - completionToken: The completion token of the run.
        ///   - answer: The answer the sink gives.
        init(session sessionID: ULID, runPlane: RunPlane, completionToken: String, answer: String) {
            self.init(
                session: sessionID, runPlane: runPlane, completionToken: completionToken,
                response: .accept(content: [ScriptedServer.elicitEchoAnswerField: .string(answer)]))
        }

        /// Makes a run of the session `sessionID` on `runPlane`, with the
        /// completion token `completionToken`. Its sink answers each question
        /// with `response`.
        ///
        /// - Parameters:
        ///   - sessionID: The session of the run.
        ///   - runPlane: The run plane of the session.
        ///   - completionToken: The completion token of the run.
        ///   - response: The answer the sink gives.
        init(session sessionID: ULID, runPlane: RunPlane, completionToken: String, response: ElicitationResponse) {
            sink = AnsweringEventSink(answeringOn: runPlane, with: response)
            context = ToolContext(
                sessionID: sessionID, runPlane: runPlane, sink: sink, tool: answeringTool, op: answeringTool,
                completionToken: completionToken, isCancelled: { false },
                inlineSettleGrace: FormerDefaults.inlineSettleGrace, correctiveRetryCap: nil,
                // No folder: the elicitation tests have no session folder, and no MCP call reads one.
                personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: nil)
        }
    }

    /// The two runs of a case of two calls in flight: one session and one run
    /// plane, two completion tokens, and two answers. The two runs share the
    /// session, thus a check that tells them apart cannot use the session.
    ///
    /// - Returns: The run that holds the first call, and the run that asks.
    private static func twoRunsOfOneSession() -> (holding: AnsweringRun, asking: AnsweringRun) {
        let sessionID = ULID()
        let runPlane = RunPlane(userPresence: .interactive)
        return (
            AnsweringRun(
                session: sessionID, runPlane: runPlane, completionToken: holdingRunToken, answer: holdingRunAnswer),
            AnsweringRun(
                session: sessionID, runPlane: runPlane, completionToken: askingRunToken, answer: askingRunAnswer)
        )
    }

    /// The log messages that a ``RecordingLogHandler`` got, in order.
    final class RecordedLogMessages: Sendable {
        /// The messages.
        private let storage = Mutex<[String]>([])

        /// Each message, in order.
        var messages: [String] {
            storage.withLock { $0 }
        }

        /// Adds `message`.
        ///
        /// - Parameter message: The message of one record.
        func append(_ message: String) {
            storage.withLock { $0.append(message) }
        }

        /// A logger that records each message here.
        var logger: Logger {
            Logger(label: "mcp-elicitation-test.recorded") { _ in RecordingLogHandler(recorded: self) }
        }
    }

    /// A `LogHandler` that records the message of each record, at each level.
    private struct RecordingLogHandler: LogHandler {
        /// Where the messages go.
        let recorded: RecordedLogMessages

        /// The metadata of the handler. The handler does not read it.
        var metadata: Logger.Metadata = [:]

        /// The lowest level the handler gets: each level.
        var logLevel: Logger.Level = .trace

        /// Reads or writes one value of ``metadata``.
        ///
        /// - Parameter key: The key of the value.
        subscript(metadataKey key: String) -> Logger.Metadata.Value? {
            get { metadata[key] }
            set { metadata[key] = newValue }
        }

        /// Records the message of `event`.
        ///
        /// - Parameter event: The record.
        func log(event: LogEvent) {
            recorded.append(event.message.description)
        }
    }

    /// A scripted tool with no arguments that does `step`, and then answers
    /// its own name as text.
    ///
    /// - Parameters:
    ///   - name: The name of the tool.
    ///   - description: The description of the tool.
    ///   - step: The work of each call.
    /// - Returns: The tool.
    private static func steppingTool(
        named name: String, description: String, step: @escaping @Sendable () async throws -> Void
    ) -> ScriptedTool {
        ScriptedTool(
            definition: MCP.Tool(name: name, description: description, inputSchema: JSONSchemaBuilder.emptySchema)
        ) { _ in
            try await step()
            return CallTool.Result(content: [.text(text: name, annotations: nil, _meta: nil)])
        }
    }

    /// The two tools that let a snippet set the order of its calls around
    /// `held`: one waits until a call of `held` arrived at the server, and
    /// one releases `held`. Thus a snippet orders its calls by events, and
    /// not by time.
    ///
    /// - Parameter held: The held tool.
    /// - Returns: The tool named ``arrivalWaitToolName`` and the tool named
    ///   ``releaseToolName``.
    private static func orderingTools(for held: HeldScriptedTool) -> [ScriptedTool] {
        [
            steppingTool(
                named: arrivalWaitToolName, description: "Answers when a call of the held tool arrived."
            ) { try await held.waitForArrival() },
            steppingTool(named: releaseToolName, description: "Releases the held tool.") { await held.release() },
        ]
    }

    /// A fresh scripted server that serves the held tool, the two tools that
    /// order calls around it, the loopback tools, the tool that echoes its
    /// progress token, and the tool that sends a token of no call, beside a
    /// server named ``serverName`` connected against it over `kind`.
    ///
    /// - Parameters:
    ///   - kind: The transport to connect over.
    ///   - logger: The logger of the connected server.
    /// - Returns: The scripted server, which the test keeps alive, the
    ///   connected server, and the held tool.
    /// - Throws: What the connect throws.
    static func connectedForTwoCalls(
        over kind: MCPTransportKind, logger: Logger = MCPServer.defaultLogger
    ) async throws -> (scripted: ScriptedServer, server: MCPServer, held: HeldScriptedTool) {
        let (scripted, held) = await scriptedForTwoCalls()
        let server = try await MCPTestSupport.connectedMCPServer(
            to: scripted, over: kind, name: serverName, logger: logger)
        return (scripted, server, held)
    }

    /// A fresh scripted server that serves the held tool, the two tools that
    /// order calls around it, the loopback tools, the tool that echoes its
    /// progress token, and the tool that sends a token of no call. No server
    /// is connected against it yet.
    ///
    /// - Returns: The scripted server, and the held tool that it serves.
    private static func scriptedForTwoCalls() async -> (scripted: ScriptedServer, held: HeldScriptedTool) {
        let scripted = ScriptedServer()
        let held = HeldScriptedTool(named: heldToolName)
        await scripted.addTool(held.scriptedTool)
        for tool in orderingTools(for: held) {
            await scripted.addTool(tool)
        }
        await scripted.addLoopbackTools()
        await scripted.addElicitingTool(
            named: tokenEchoToolName, message: ScriptedServer.elicitEchoMessage,
            requestedSchema: ScriptedServer.elicitEchoRequestedSchema,
            elicitationMeta: { ScriptedServer.progressTokenEcho(of: $0) })
        await scripted.addElicitingTool(
            named: unknownTokenToolName, message: ScriptedServer.elicitEchoMessage,
            requestedSchema: ScriptedServer.elicitEchoRequestedSchema,
            elicitationMeta: { _ in Metadata(progressToken: .string(unknownProgressToken)) })
        return (scripted, held)
    }

    /// A server that connected two times: first against an empty scripted
    /// server, and then against the scripted server of
    /// ``scriptedForTwoCalls()``. The second connect moved the connect
    /// generation, thus a client of the first connect is an old client.
    struct ReconnectedServer {
        /// The scripted server of the first connect, which the test keeps
        /// alive.
        let earlier: ScriptedServer

        /// The scripted server of the second connect, which the test keeps
        /// alive.
        let scripted: ScriptedServer

        /// The held tool that ``scripted`` serves.
        let held: HeldScriptedTool

        /// The server, connected over the second connect.
        let server: MCPServer

        /// The connect generation of the first connect: the generation that
        /// the client of an old connection has.
        let earlierGeneration: Int
    }

    /// Connects a server named ``serverName`` two times over the in-memory
    /// transport — see ``ReconnectedServer``.
    ///
    /// - Returns: The server and the facts of its two connects.
    /// - Throws: What a connect throws.
    static func reconnectedForTwoCalls() async throws -> ReconnectedServer {
        let earlier = ScriptedServer()
        let (scripted, held) = await scriptedForTwoCalls()
        let server = try await MCPTestSupport.connectedMCPServer(to: earlier, over: .inMemory, name: serverName)
        let earlierGeneration = await server.connectGeneration
        do {
            try await server.connect(via: try await MCPTestSupport.clientTransport(serving: scripted, over: .inMemory))
        } catch {
            // The test gets no server when the second connect throws, thus
            // this helper closes the connection before the throw.
            await server.disconnect()
            throw error
        }
        return ReconnectedServer(
            earlier: earlier, scripted: scripted, held: held, server: server, earlierGeneration: earlierGeneration)
    }

    /// Runs `body` while a call of `held` under `holding` is in flight on
    /// `server`, and returns what `body` returned.
    ///
    /// The order is fixed. The held call starts, and the test waits for the
    /// first of two events: the call arrived at the server, or the call
    /// ended — see ``EventRace/start(_:awaiting:cleaningUpOnThrow:)``. Each of the two
    /// events can occur, thus the wait always ends. When the call did not
    /// arrive, the test fails at once. Then `body` runs. On each path, also
    /// when the wait or `body` throws, the test releases the held call and
    /// waits until it ended, thus no call stays held.
    ///
    /// - Parameters:
    ///   - held: The held tool.
    ///   - holding: The context of the held call.
    ///   - server: The connected server.
    ///   - body: The work of the test while the held call is in flight.
    /// - Returns: What `body` returned.
    /// - Throws: When the held call ended before it arrived, what `body`
    ///   threw, or what the held call threw.
    static func whileHolding<Result>(
        _ held: HeldScriptedTool, under holding: ToolContext, on server: MCPServer,
        _ body: () async throws -> Result
    ) async throws -> Result {
        let holdingCall = try await EventRace.start(
            { try await callTool(held.name, on: server, under: holding) },
            awaiting: { try? await held.waitForArrival() },
            cleaningUpOnThrow: { call in await releaseHeldCall(held, call) })
        do {
            try #require(held.hasArrived, "the held call ended before it arrived at the server")
            let result = try await body()
            _ = try await releaseHeldCall(held, holdingCall).get()
            return result
        } catch {
            await releaseHeldCall(held, holdingCall)
            throw error
        }
    }

    /// Releases `held`, and waits until `call` ended — the one
    /// release-then-await teardown of a held call in this suite. A second
    /// release of `held` changes nothing, thus a caller can call this again
    /// when the first call of it threw.
    ///
    /// - Parameters:
    ///   - held: The held tool.
    ///   - call: The task of the call of `held`.
    /// - Returns: The result of `call`.
    @discardableResult
    private static func releaseHeldCall<Success: Sendable>(
        _ held: HeldScriptedTool, _ call: Task<Success, any Error>
    ) async -> Result<Success, any Error> {
        await held.release()
        return await call.result
    }

    /// Calls `tool` on `server` under `asking`, while a call of `held` under
    /// `holding` is in flight, and returns the result of `tool`.
    ///
    /// The order is fixed. The held call starts, and the test waits until it
    /// arrived at the server — see
    /// ``whileHolding(_:under:on:_:)``. Thus the held call is in flight
    /// before the second call starts. That wait also ends when the held call
    /// ends with no arrival, and then the test fails at once.
    ///
    /// Then the second call starts, and the test waits for the first of two
    /// events: the second call ends, or `scripted` got the answer to the
    /// question of the second call — see
    /// ``EventRace/start(_:awaiting:cleaningUpOnThrow:)``. After the answer, the link
    /// of the question is done, thus the held call is not necessary any more.
    /// Then the test releases the held call, on each path. Thus the release
    /// does not depend on the return of the second call. Last, the test
    /// awaits the second call.
    ///
    /// - Parameters:
    ///   - tool: The name of the tool of the second call.
    ///   - asking: The context of the second call.
    ///   - held: The held tool of the first call.
    ///   - holding: The context of the first call.
    ///   - server: The connected server.
    ///   - scripted: The scripted server that `server` is connected to.
    /// - Returns: The result of the second call.
    /// - Throws: When the held call ended before it arrived, what the second
    ///   call throws, or what the held call throws.
    static func call(
        _ tool: String, under asking: ToolContext,
        whileHolding held: HeldScriptedTool, under holding: ToolContext,
        on server: MCPServer, servedBy scripted: ScriptedServer
    ) async throws -> CallTool.Result {
        let askedCall = try await whileHolding(held, under: holding, on: server) {
            try await EventRace.start(
                { try await callTool(tool, on: server, under: asking) },
                awaiting: { _ = await scripted.waitForElicitationResults(count: oneElicitationResult) })
        }
        return try await askedCall.value
    }

    // MARK: - Two calls in flight

    @Test(
        "a question that echoes the progress token of its call reaches the run of that call, not the other run",
        arguments: transports)
    func theProgressTokenLinksTheQuestionToItsCall(kind: MCPTransportKind) async throws {
        let (scripted, server, held) = try await Self.connectedForTwoCalls(over: kind)
        try await MCPTestSupport.withConnection(of: server) {
            let (holding, asking) = Self.twoRunsOfOneSession()

            let result = try await Self.call(
                Self.tokenEchoToolName, under: asking.context, whileHolding: held, under: holding.context,
                on: server, servedBy: scripted)

            #expect(Self.answer(in: result) == Self.askingRunAnswer, "the call returned: \(Self.rendered(result))")
            #expect(await asking.sink.questions.count == Self.oneQuestion)
            #expect(await holding.sink.questions.isEmpty)
        }
        withExtendedLifetime(scripted) {}
    }

    @Test(
        "with two calls in flight from one run and no progress token, the question reaches that run",
        arguments: transports)
    func oneRunInFlightGetsTheQuestion(kind: MCPTransportKind) async throws {
        let (scripted, server, held) = try await Self.connectedForTwoCalls(over: kind)
        try await MCPTestSupport.withConnection(of: server) {
            let (holding, _) = Self.twoRunsOfOneSession()

            let result = try await Self.call(
                ScriptedServer.elicitEchoToolName, under: holding.context, whileHolding: held, under: holding.context,
                on: server, servedBy: scripted)

            #expect(Self.answer(in: result) == Self.holdingRunAnswer, "the call returned: \(Self.rendered(result))")
            #expect(await holding.sink.questions.count == Self.oneQuestion)
        }
        withExtendedLifetime(scripted) {}
    }

    @Test(
        "with two calls in flight from two runs, and no progress token, the question gets cancel with the reason",
        arguments: transports)
    func twoRunsWithNoLinkCancelWithTheReason(kind: MCPTransportKind) async throws {
        let recorded = RecordedLogMessages()
        let (scripted, server, held) = try await Self.connectedForTwoCalls(over: kind, logger: recorded.logger)
        try await MCPTestSupport.withConnection(of: server) {
            let (holding, asking) = Self.twoRunsOfOneSession()

            let result = try await Self.call(
                ScriptedServer.elicitEchoToolName, under: asking.context, whileHolding: held, under: holding.context,
                on: server, servedBy: scripted)

            #expect(Self.rendered(result).contains(Self.cancelText))
            let received = await scripted.receivedElicitationResults.last
            #expect(received?.action == .cancel)
            #expect(Self.reason(of: received) == .string(Self.notLinkedReason))
            #expect(recorded.messages.contains(Self.notLinkedLogMessage))
            #expect(await holding.sink.questions.isEmpty)
            #expect(await asking.sink.questions.isEmpty)
        }
        withExtendedLifetime(scripted) {}
    }

    @Test(
        "a progress token that names no call in flight falls to the one run in flight",
        arguments: transports)
    func anUnknownProgressTokenFallsToTheOneRun(kind: MCPTransportKind) async throws {
        let (scripted, server, held) = try await Self.connectedForTwoCalls(over: kind)
        try await MCPTestSupport.withConnection(of: server) {
            let (holding, _) = Self.twoRunsOfOneSession()

            let result = try await Self.call(
                Self.unknownTokenToolName, under: holding.context, whileHolding: held, under: holding.context,
                on: server, servedBy: scripted)

            #expect(Self.answer(in: result) == Self.holdingRunAnswer, "the call returned: \(Self.rendered(result))")
            #expect(await holding.sink.questions.count == Self.oneQuestion)
        }
        withExtendedLifetime(scripted) {}
    }

    /// Each inner `tools.*` call of a snippet is a run with its own
    /// completion token, and the `runCode` run holds each of them. Thus a
    /// question of one of two inner calls in flight, with no progress token,
    /// links to the `runCode` run. A comparison by the completion token of
    /// each call sees two runs, and cancels the question.
    @Test(
        "with two inner calls of one runCode snippet in flight and no progress token, the question reaches the runCode run",
        arguments: transports)
    func twoInnerCallsOfOneSnippetLinkTheQuestionToTheSnippetRun(kind: MCPTransportKind) async throws {
        let (scripted, server, held) = try await Self.connectedForTwoCalls(over: kind)
        try await MCPTestSupport.withConnection(of: server) {
            let registry = try await MultiTool.Builder(mode: .open).withMCP(servers: [server]).buildRegistry()
            let multiTool = MultiTool(registry: registry)
            let (snippetRun, _) = Self.twoRunsOfOneSession()
            let context = snippetRun.context

            // The wait ends on the first of two events: the snippet ends, or
            // the scripted server got the answer to the question. Then the
            // test releases the held call, also when the wait throws. Thus a
            // snippet that does not reach its own release does not keep the
            // held call open, and a second release changes nothing.
            let snippet = try await ensuring({ await held.release() }) {
                try await EventRace.start(
                    {
                        try await ToolContext.$current.withValue(context) {
                            try await multiTool.call(arguments: RunCodeArguments(code: Self.heldAndElicitingSnippet))
                        }
                    },
                    awaiting: { _ = await scripted.waitForElicitationResults(count: Self.oneElicitationResult) })
            }
            let output = await snippet.result

            let returned = try JSONDecoder().decode(String.self, from: Data(output.get().utf8))
            #expect(returned.contains(Self.holdingRunAnswer), "the snippet returned: \(returned)")
            #expect(returned.contains(Self.acceptText), "the snippet returned: \(returned)")
            #expect(await snippetRun.sink.questions.count == Self.oneQuestion)
        }
        withExtendedLifetime(scripted) {}
    }
}
