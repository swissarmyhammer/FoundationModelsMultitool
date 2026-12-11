// `MCPElicitationTests+Refusals` — a part of the `MCPElicitationTests` suite.
// The cases of a decline and a cancel: of the user, of a headless session, of
// a schema or a url that Multitool refuses, and of a run that fails.

import Foundation
import FoundationModelsExtras
import FoundationModelsRouter
import MCP
import MCPTestServer
import Testing
@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

extension MCPElicitationTests {
    // MARK: - decline and cancel

    @Test("decline and cancel reach the server as those actions, and neither cancels the run", arguments: refusals)
    func aRefusalReachesTheServerAndKeepsTheRun(
        refusal: (response: FoundationModelsExtras.ElicitationResponse, text: String)
    ) async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            try await BoundRun.with { run in
                let (call, request) = try await Self.startElicitingCall(
                    ScriptedServer.elicitEchoToolName, on: server, in: run)
                await run.session.respond(
                    elicitationId: request.elicitationId.description, response: refusal.response)
                let result = try await call.value

                #expect(result.isError != true)
                #expect(Self.rendered(result).contains(refusal.text))
                let echoed = try await ToolContext.$current.withValue(run.context) {
                    try await server.call(
                        name: ScriptedServer.echoToolName,
                        arguments: [ScriptedServer.echoTextArgument: .string(Self.echoText)])
                }
                #expect(Self.rendered(echoed).contains(Self.echoText))
            }
        }
        withExtendedLifetime(scripted) {}
    }

    // MARK: - A headless session

    @Test("under a headless context, elicitEcho gets cancel with the no-user-present reason in _meta")
    func aHeadlessContextCancelsWithTheReason() async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory)
        try await MCPTestSupport.withConnection(of: server) {
            let result = try await Self.callTool(
                ScriptedServer.elicitEchoToolName, on: server, under: Self.headlessContext())

            #expect(Self.rendered(result).contains(Self.cancelText))
            let received = await scripted.receivedElicitationResults.last
            #expect(received?.action == .cancel)
            #expect(Self.reason(of: received) == .string(RunPlane.noUserPresentReason))
        }
        withExtendedLifetime(scripted) {}
    }

    @Test("a headless server cancels a bare elicitEcho with the reason")
    func aHeadlessServerCancelsABareCall() async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory, userPresence: .headless)
        try await MCPTestSupport.withConnection(of: server) {
            let tool = try await MCPTestSupport.tool(named: ScriptedServer.elicitEchoToolName, on: server)

            let output = try await Self.bareCall(tool)

            #expect(output.contains(Self.cancelText))
            let received = await scripted.receivedElicitationResults.last
            #expect(received?.action == .cancel)
            #expect(Self.reason(of: received) == .string(RunPlane.noUserPresentReason))
        }
        withExtendedLifetime(scripted) {}
    }

    @Test("two elicitEcho calls in flight on a headless server each get cancel with the reason")
    func twoCallsOnAHeadlessServerEachCancelWithTheReason() async throws {
        let (scripted, server) = try await Self.connected(over: .inMemory, userPresence: .headless)
        try await MCPTestSupport.withConnection(of: server) {
            let tool = try await MCPTestSupport.tool(named: ScriptedServer.elicitEchoToolName, on: server)

            async let first = Self.bareCall(tool)
            async let second = Self.bareCall(tool)
            let outputs = try await [first, second]

            #expect(outputs.allSatisfy { $0.contains(Self.cancelText) })
            let received = await scripted.receivedElicitationResults
            #expect(received.count == Self.twoCalls)
            #expect(received.allSatisfy { $0.action == .cancel })
            #expect(received.allSatisfy { Self.reason(of: $0) == .string(RunPlane.noUserPresentReason) })
        }
        withExtendedLifetime(scripted) {}
    }

    /// An interactive server in a headless session asks no one: the question
    /// goes through the bound context, and the headless run plane of the
    /// context cancels it before an event goes out. The sink accepts each
    /// question that it gets, thus a question that went out ends, and no wait
    /// of the test stays open.
    @Test("under a headless context, elicitEcho posts no elicitation event")
    func aHeadlessContextPostsNoElicitationEvent() async throws {
        let sink = try await Self.answeringSinkAfterElicitEcho(
            serverPresence: .interactive, contextPresence: .headless)

        #expect(await sink.questions.isEmpty)
    }

    /// An interactive server in a headless session opens no Needs Input item
    /// on the run plane of the bound context.
    @Test("under a headless context, elicitEcho opens no Needs Input item")
    func aHeadlessContextOpensNoNeedsInputItem() async throws {
        let sink = try await Self.answeringSinkAfterElicitEcho(
            serverPresence: .interactive, contextPresence: .headless)

        #expect(await sink.itemsAtQuestions.isEmpty)
    }

    /// A headless server cancels each question before it reaches a bound
    /// context, also the context of an interactive session.
    @Test("a headless server under an interactive context posts no elicitation event")
    func aHeadlessServerPostsNoElicitationEvent() async throws {
        let sink = try await Self.answeringSinkAfterElicitEcho(
            serverPresence: .headless, contextPresence: .interactive)

        #expect(await sink.questions.isEmpty)
    }

    /// Calls `elicitEcho` on a server with the user presence `serverPresence`,
    /// under a context whose run plane has the user presence
    /// `contextPresence`, and gives the sink of that context.
    ///
    /// The sink accepts each question that it gets with ``scriptedAccept``.
    ///
    /// - Parameters:
    ///   - serverPresence: The user presence of the server.
    ///   - contextPresence: The user presence of the run plane of the
    ///     context.
    /// - Returns: The sink of the context, after the call ended.
    /// - Throws: What the connect or the call throws.
    static func answeringSinkAfterElicitEcho(
        serverPresence: UserPresence, contextPresence: UserPresence
    ) async throws -> AnsweringEventSink {
        let runPlane = RunPlane(userPresence: contextPresence)
        let sink = AnsweringEventSink(answeringOn: runPlane, with: scriptedAccept)
        let (scripted, server) = try await connected(over: .inMemory, userPresence: serverPresence)
        try await MCPTestSupport.withConnection(of: server) {
            _ = try await callTool(
                ScriptedServer.elicitEchoToolName, on: server, under: relayContext(on: runPlane, sink: sink))
        }
        withExtendedLifetime(scripted) {}
        return sink
    }

    // MARK: - The restricted form schema

    /// A fresh scripted server that serves ``nestedToolName``, whose
    /// `requestedSchema` nests an object, beside a server named
    /// ``serverName`` connected against it in memory.
    ///
    /// - Returns: The scripted server, which the test keeps alive, and the
    ///   connected server.
    /// - Throws: What the connect throws.
    private static func connectedForTheNestedSchema() async throws -> (scripted: ScriptedServer, server: MCPServer) {
        let scripted = ScriptedServer()
        await scripted.addElicitingTool(
            named: nestedToolName,
            message: nestedMessage,
            requestedSchema: Elicitation.RequestSchema(
                properties: [nestedFieldName: .object(["type": .string(objectTypeName)])]))
        let server = try await MCPTestSupport.connectedMCPServer(to: scripted, over: .inMemory, name: serverName)
        return (scripted, server)
    }

    @Test("a requestedSchema outside the restricted subset is declined before it reaches the run")
    func aSchemaOutsideTheSubsetIsDeclined() async throws {
        let (scripted, server) = try await Self.connectedForTheNestedSchema()
        try await MCPTestSupport.withConnection(of: server) {
            try await BoundRun.with { run in
                let result = try await Self.callTool(Self.nestedToolName, on: server, under: run.context)

                #expect(Self.rendered(result).contains(Self.declineText))
                #expect(await recordedOperationEvents(of: run.stub).isEmpty)
            }
        }
        withExtendedLifetime(scripted) {}
    }

    // MARK: - Each decline and cancel of Multitool gives a reason

    /// The error of a calling run that fails to ask its question.
    private struct FailedRun: Error {}

    /// A decline that Multitool makes for a schema outside the subset tells
    /// the server why, under the `reason` key of `_meta`. Before the fix, the
    /// decline had no `_meta`, and only the log held the cause.
    @Test("a requestedSchema outside the restricted subset reaches the server as decline with the reason")
    func aSchemaOutsideTheSubsetDeclinesWithTheReason() async throws {
        let (scripted, server) = try await Self.connectedForTheNestedSchema()
        try await MCPTestSupport.withConnection(of: server) {
            _ = try await server.call(name: Self.nestedToolName, arguments: nil)

            let received = await scripted.receivedElicitationResults.last
            #expect(received?.action == .decline)
            #expect(Self.reason(of: received) == .string(Self.schemaOutsideTheSubsetReason))
        }
        withExtendedLifetime(scripted) {}
    }

    /// A decline that Multitool makes for a `url` that is not a valid URL
    /// tells the server why. Before the fix, the decline had no `_meta`.
    @Test("a URL-mode request whose url is not valid reaches the server as decline with the reason")
    func anInvalidURLDeclinesWithTheReason() async throws {
        let (scripted, server) = try await Self.connected(askingFor: Self.invalidURL)
        try await MCPTestSupport.withConnection(of: server) {
            _ = try await server.call(name: Self.invalidURLToolName, arguments: nil)

            let received = await scripted.receivedElicitationResults.last
            #expect(received?.action == .decline)
            #expect(Self.reason(of: received) == .string(Self.invalidURLReason))
        }
        withExtendedLifetime(scripted) {}
    }

    /// A fresh scripted server that serves ``invalidURLToolName`` with `url`,
    /// beside a server named ``serverName`` connected against it in memory.
    ///
    /// - Parameter url: The `url` of the URL-mode request of the tool.
    /// - Returns: The scripted server, which the test keeps alive, and the
    ///   connected server.
    /// - Throws: What the connect throws.
    static func connected(
        askingFor url: String
    ) async throws -> (scripted: ScriptedServer, server: MCPServer) {
        let scripted = ScriptedServer()
        await scripted.addURLElicitingTool(
            named: invalidURLToolName, message: ScriptedServer.elicitURLMessage, url: url,
            elicitationId: ScriptedServer.elicitURLElicitationId)
        let server = try await MCPTestSupport.connectedMCPServer(to: scripted, over: .inMemory, name: serverName)
        return (scripted, server)
    }

    /// Whether the run got the question of `call` before `call` ended.
    ///
    /// The order is fixed, and each wait ends on each result: one child task
    /// waits for the end of `call`, and one child task waits for the
    /// elicitation event of the run. When the run gets the question first,
    /// the session declines it, thus `call` ends also then. When `call` ends
    /// first, the cancel of the group ends the wait for the event.
    ///
    /// - Parameters:
    ///   - call: The call that the server can answer with a question.
    ///   - run: The run that `call` is bound to.
    /// - Returns: `true` when the run got the question, `false` when `call`
    ///   ended with no question to the run.
    /// - Throws: What a child task throws.
    private static func runGotTheQuestion(
        of call: Task<CallTool.Result, any Error>, on run: BoundRun
    ) async throws -> Bool {
        try await withThrowingTaskGroup(of: Bool.self) { group in
            group.addTask {
                _ = await call.result
                return false
            }
            group.addTask {
                await run.stub.recorder.waitUntil { events in events.contains { $0.kind == .elicitation } }
            }
            let gotTheQuestion = try await group.next() == true
            if gotTheQuestion {
                await declineTheQuestion(of: run, orCancel: call)
            }
            group.cancelAll()
            try await group.waitForAll()
            return gotTheQuestion
        }
    }

    /// Declines the question that the run recorded, thus the call that asked
    /// it ends. When the event of the run holds no request, the test cancels
    /// `call` in its place.
    ///
    /// - Parameters:
    ///   - run: The run that recorded the elicitation event.
    ///   - call: The call that asked the question.
    private static func declineTheQuestion(of run: BoundRun, orCancel call: Task<CallTool.Result, any Error>) async {
        let request = await recordedOperationEvents(of: run.stub, ofKind: .elicitation).first?.elicitation
        if let request {
            await run.session.respond(elicitationId: request.elicitationId.description, response: .decline)
        } else {
            call.cancel()
        }
    }

    /// A `url` that is not an absolute `http` or `https` URL with a host
    /// gets a decline with the reason, and the bound run gets no question.
    /// Before the fix, each such url went on to the run.
    @Test("a URL-mode url that is not an absolute http or https URL is declined before the run", arguments: notHTTPURLs)
    func aNotHTTPURLIsDeclinedBeforeTheRun(url: String) async throws {
        let (scripted, server) = try await Self.connected(askingFor: url)
        try await MCPTestSupport.withConnection(of: server) {
            try await BoundRun.with { run in
                let context = run.context
                let call = Task { try await Self.callTool(Self.invalidURLToolName, on: server, under: context) }
                let gotTheQuestion = try await Self.runGotTheQuestion(of: call, on: run)
                _ = try await call.value

                #expect(!gotTheQuestion, "the run got the question of the url \(url)")
                let received = await scripted.receivedElicitationResults.last
                #expect(received?.action == .decline)
                #expect(Self.reason(of: received) == .string(Self.invalidURLReason))
            }
        }
        withExtendedLifetime(scripted) {}
    }

    /// An absolute `https` URL with a host goes on to the run, also when its
    /// scheme is uppercase.
    @Test("a URL-mode url that is an absolute https URL goes on to the run", arguments: httpURLs)
    func anHTTPURLGoesOnToTheRun(url: String) async throws {
        let (scripted, server) = try await Self.connected(askingFor: url)
        try await MCPTestSupport.withConnection(of: server) {
            let runPlane = RunPlane(userPresence: .interactive)
            let sink = AnsweringEventSink(answeringOn: runPlane, with: .decline)

            _ = try await Self.callTool(
                Self.invalidURLToolName, on: server, under: Self.relayContext(on: runPlane, sink: sink))

            #expect(await sink.questions.map { $0.url?.absoluteString } == [url])
            #expect(await scripted.receivedElicitationResults.last?.action == .decline)
        }
        withExtendedLifetime(scripted) {}
    }

    /// The handler that an `MCPServer` registers on its client holds the
    /// server weakly. A request that arrives after the server is gone gets a
    /// cancel that tells the server why. Before the fix, the cancel had no
    /// `_meta`.
    ///
    /// The order is fixed: the server registers its handler on a client of
    /// the test, and the test releases the server. The test fails before
    /// the connect when the server is not gone. Then the client calls the
    /// eliciting tool, and disconnects also when the call throws.
    @Test("a request that arrives after the MCPServer is gone reaches the server as cancel with the reason")
    func aRequestAfterTheServerIsGoneCancelsWithTheReason() async throws {
        let scripted = ScriptedServer()
        await scripted.addLoopbackTools()
        let client = MCP.Client(
            name: Self.serverName, version: MCPServer.defaultClientVersion,
            capabilities: MCPServer.clientCapabilities(for: .interactive))
        weak var released: MCPServer?
        do {
            let server = MCPTestSupport.makeServer(name: Self.serverName)
            await server.registerElicitationHandler(on: client, generation: server.connectGeneration)
            released = server
        }
        try #require(released == nil, "the MCPServer stayed alive after its last reference went away")
        let transport = try await scripted.startOnInMemoryPair()
        try await MCPTestSupport.withConnection(of: client) {
            _ = try await client.connect(transport: transport)
            _ = try await client.callTool(name: ScriptedServer.elicitEchoToolName)
        }

        let received = await scripted.receivedElicitationResults.last
        #expect(received?.action == .cancel)
        #expect(Self.reason(of: received) == .string(Self.hostGoneReason))
    }

    /// A throw of the calling run answers a cancel that tells the server
    /// why. `ToolContext.elicit(_:)` throws only `CancellationError`, thus the
    /// test gives a question that throws another error to the seam of that
    /// call, and reads the wire result that the handler returns to the
    /// server. Before the fix, the cancel had no `_meta`.
    @Test("a throw of the calling run gives the server a cancel with the reason")
    func aThrowOfTheRunCancelsWithTheReason() async {
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        let response = await server.answerThroughRun { throw FailedRun() }

        let result = MCPServer.wireResult(of: response)
        #expect(result.action == .cancel)
        #expect(Self.reason(of: result) == .string(Self.runFailedReason))
    }
}
