import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsRouter
import MCP
import MCPTestServer
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for `MCPServer+Elicitation.swift` — the passthrough of a
/// server-initiated `elicitation/create` to the one elicitation machinery of
/// Router.
///
/// Ported from `ElicitationServerTests.swift`, `ElicitationCallContextTests.swift`
/// and `ElicitationCompleteTests.swift` of
/// `../FoundationModelsMCP/Tests/FoundationModelsMCPTests/`. The sibling
/// routed every request to a stubbed `ElicitationCoordinator`; here the
/// answerer is a bound `ToolContext` over a real `RunPlane`, or nothing at
/// all. The cases of the source that are not here, and why:
///
/// - the detached-call and deadline-suspension cases — a call never detaches,
///   and the engine of Router is the clock of a call made under a context;
/// - the no-secrets-in-form-mode downgrade — the restricted subset is
///   enforced by Router's `ElicitationRequestedSchema`, which the schema case
///   here drives, and the `secret` keyword of the sibling is not a spec field;
/// - the legacy-coordinator cases — no coordinator exists.
///
/// Each case that reaches the server over the wire runs over both transports
/// of ``MCPTransportKind``. The suite is `.serialized` for the reason
/// `LoopbackHTTPServerTests` states: a connect over `.http` holds a live SSE
/// stream and a process-wide registry entry of `LoopbackHTTPServer` open for
/// the whole test, and one test at a time keeps each of them owned by exactly
/// one test.
///
/// The suite has a time limit of one minute, the limit of the other suites
/// that have one. A test whose wait has no other event that ends it fails at
/// the limit and does not hang: each wait of the tests ends on the cancel of
/// the limit.
@Suite("MCPElicitationTests", .serialized, .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct MCPElicitationTests {

    // MARK: - Shared test constants

    /// The name every server of this suite is constructed with, and so the
    /// noun its verbs render under.
    static let serverName = "loopback"

    /// The name of the tool that asks two questions in one call.
    static let twiceElicitingToolName = "elicitTwice"

    /// The two transports every wire case runs over.
    static let transports: [MCPTransportKind] = [.inMemory, .http]

    /// The answer every accepting case delivers under the answer field.
    static let scriptedAnswer = "42"

    /// The text the eliciting loopback tools answer for each action.
    static let acceptText = "elicitation accept"

    /// The text the eliciting loopback tools answer for a decline.
    static let declineText = "elicitation decline"

    /// The text the eliciting loopback tools answer for a cancel.
    static let cancelText = "elicitation cancel"

    /// The name of the tool whose `requestedSchema` nests an object.
    static let nestedToolName = "askNested"

    /// The one field of the nested schema, itself an object.
    static let nestedFieldName = "profile"

    /// The prompt the nested-schema tool shows.
    static let nestedMessage = "Fill in your profile."

    /// The JSON Schema type of the nested field — outside the subset.
    static let objectTypeName = "object"

    /// An elicitation id no flow was ever opened under.
    static let unknownElicitationId = "never-opened"

    /// The text the echo case sends after a completion, to prove the
    /// connection still answers.
    static let echoText = "still alive"

    /// How many calls stand in flight while an elicitation is held.
    static let oneCallInFlight = 1

    /// How many calls the case of two calls in flight makes.
    static let twoCalls = 2

    /// The key of the reason in the `_meta` of an elicitation result. The
    /// test spells it out, and does not read the constant of the product, so
    /// the test compiles on the code before the change.
    private static let reasonMetaKey = "reason"

    /// The tool name and the op of the headless context.
    private static let headlessTool = "headless-probe"

    /// The completion token of the headless context.
    private static let headlessCompletionToken = "headless-run"

    /// The tool name and the op of the context of the relay case.
    private static let relayTool = "relay-probe"

    /// The completion token of the context of the relay case.
    static let relayCompletionToken = "relay-run"

    /// The name of the tool that holds its call until the test releases it:
    /// the first of two calls in flight.
    static let heldToolName = "holdOpen"

    /// The name of the form-mode eliciting tool that echoes the progress
    /// token of its call in the `_meta` of its `elicitation/create`.
    static let tokenEchoToolName = "elicitEchoWithToken"

    /// The name of the form-mode eliciting tool that sends a progress token
    /// that names no call in flight.
    static let unknownTokenToolName = "elicitEchoWithUnknownToken"

    /// The progress token that ``unknownTokenToolName`` sends. No call has
    /// it.
    static let unknownProgressToken = "no-call-in-flight"

    /// The tool name and the op of each run of the cases of two calls in
    /// flight.
    static let answeringTool = "answering-probe"

    /// The completion token of the run that holds the first call.
    static let holdingRunToken = "holding-run"

    /// The completion token of the run that makes the second call.
    static let askingRunToken = "asking-run"

    /// The answer that the sink of the holding run gives to each question.
    static let holdingRunAnswer = "answer of the holding run"

    /// The answer that the sink of the asking run gives to each question.
    static let askingRunAnswer = "answer of the asking run"

    /// How many questions the run that answers gets.
    static let oneQuestion = 1

    /// How many elicitation results the scripted server gets for the one
    /// question of a case of two calls in flight.
    static let oneElicitationResult = 1

    /// The reason of the cancel when the question cannot be linked to one
    /// call. The test spells it out, and does not read the constant of the
    /// product, so the test compiles on the code before the change.
    static let notLinkedReason =
        "the question cannot be linked to one tool call: 2 calls in flight from different runs"

    /// The message of the record of that cancel, spelled out for the same
    /// reason.
    static let notLinkedLogMessage =
        "mcp elicitation cancelled: the question cannot be linked to one tool call"

    /// The reason of the cancel that ends a held URL flow when its connection
    /// ends. The test spells it out, and does not read the constant of the
    /// product, so the test compiles on the code before the change.
    static let connectionEndedReason = "the connection to the MCP server ended before the URL flow completed"

    /// The reason of the cancel that ends a held URL flow when a newer URL
    /// flow uses the same wire id, spelled out for the same reason.
    static let replacedByNewerFlowReason = "a newer URL flow used the same elicitation id"

    /// The reason of the cancel of a question that a client of an old
    /// connect delivers after the connect generation moved, spelled out for
    /// the same reason.
    static let oldConnectionQuestionReason = "the connection to the MCP server ended before the question"

    /// The reason of the decline of a `requestedSchema` outside the
    /// restricted subset. The test spells it out, and does not read the
    /// constant of the product, so the test compiles on the code before the
    /// change.
    static let schemaOutsideTheSubsetReason =
        "the requested schema is outside the supported subset of the form schema"

    /// The reason of the decline of a URL-mode request whose `url` is not a
    /// valid URL, spelled out for the same reason.
    static let invalidURLReason = "the url of the URL-mode request is not a valid URL"

    /// The reason of the cancel of a request that arrives after the
    /// `MCPServer` of the client is gone, spelled out for the same reason.
    static let hostGoneReason = "the host side of the MCP connection no longer exists"

    /// The reason of the cancel of a question that the calling run threw on,
    /// spelled out for the same reason.
    static let runFailedReason = "the calling run failed to ask the question"

    /// The reason of the cancel of a question that no run can answer,
    /// spelled out for the same reason.
    static let noAnswererReason = "no run can answer the question"

    /// A text that a user types as an answer. No log record may hold it.
    static let secretAnswer = "qzvSecretAnswerMarker"

    /// The name of the URL-mode tool whose `url` is not a valid URL.
    static let invalidURLToolName = "elicitInvalidURL"

    /// The `url` of ``invalidURLToolName``: an empty string, which
    /// `URL(string:)` does not read as a URL.
    static let invalidURL = ""

    /// Each `url` that `URL(string:)` reads as a URL, but that is not an
    /// absolute `http` or `https` URL with a host: a relative reference, a
    /// `javascript` URL, and an `https` URL with no host.
    static let notHTTPURLs = ["foo", "javascript:x", "https:///no-host"]

    /// Each absolute `https` URL with a host that goes on to the host: one
    /// with a lowercase scheme, and one with an uppercase scheme, because
    /// URL schemes are not case-sensitive.
    static let httpURLs = ["https://example.com/verify", "HTTPS://example.com/verify"]

    /// A URL-mode `elicitation/create` with the message, the link and the
    /// wire id of the loopback URL tool.
    static let urlElicitation = CreateElicitation.Parameters.url(
        .init(
            message: ScriptedServer.elicitURLMessage, url: ScriptedServer.elicitURLLink,
            elicitationId: ScriptedServer.elicitURLElicitationId))

    /// The `runCode` snippet that awaits the eliciting verb with no arguments.
    static let elicitEchoSnippet =
        "return await tools.\(serverName).\(ScriptedServer.elicitEchoToolName)({});"

    /// The name of the tool that answers when a call of the held tool arrived
    /// at the server. A snippet awaits it, thus the held call is in flight
    /// before the snippet starts its next call.
    static let arrivalWaitToolName = "awaitHeldArrival"

    /// The name of the tool that releases the held tool. A snippet calls it
    /// when it does not need the held call in flight any more.
    static let releaseToolName = "releaseHeld"

    /// The `runCode` snippet that has two inner calls in flight on one server
    /// at the same time: the held call, and the eliciting call, which sends
    /// no progress token in its `_meta`. The order is fixed: the snippet
    /// starts the held call, waits until it arrived at the server, and only
    /// then starts the eliciting call. After the eliciting call ends, the
    /// snippet releases the held call, awaits it, and returns the result of
    /// the eliciting call.
    static let heldAndElicitingSnippet = """
        const held = tools.\(serverName).\(heldToolName)({});
        await tools.\(serverName).\(arrivalWaitToolName)({});
        const asked = await tools.\(serverName).\(ScriptedServer.elicitEchoToolName)({});
        await tools.\(serverName).\(releaseToolName)({});
        await held;
        return asked;
        """

    /// The accept every accepting case answers with: ``scriptedAnswer`` under
    /// the answer field the loopback tool requests.
    static let scriptedAccept = ElicitationResponse.accept(
        content: [ScriptedServer.elicitEchoAnswerField: .string(scriptedAnswer)])

    /// The accept of a URL-mode flow, which carries no content.
    static let urlAccept = ElicitationResponse.accept(content: nil)

    /// The two answers that are not an accept, beside the text each one
    /// makes the loopback tool answer.
    ///
    /// The tuple names the type with its module: Router declares a typealias
    /// of the same name, and the `@Test` arguments macro cannot resolve the
    /// bare name when this file imports the two modules.
    static let refusals: [(response: FoundationModelsExtras.ElicitationResponse, text: String)] = [
        (.decline, declineText),
        (.cancel, cancelText),
    ]

    // MARK: - Helpers

    /// A sink that records each post in ``recorded``, and holds each end of
    /// a question on ``heldEnd`` after it recorded that end. Thus a test can
    /// act while the run plane ends a question, and the end goes on when the
    /// test opens the release of ``heldEnd``.
    struct EndHoldingEventSink: OperationEventSink {
        /// The sink that records each post.
        let recorded = RecordingEventSink()

        /// The arrival and the release of each end post.
        let heldEnd = HeldCall()

        /// Records `event`.
        ///
        /// - Parameter event: The posted event.
        func post(event: OperationEvent) async {
            await recorded.post(event: event)
        }

        /// Records the completion of the URL flow `elicitationId`.
        ///
        /// - Parameter elicitationId: The id of the question that completed.
        func post(elicitationCompleted elicitationId: ULID) async {
            await recorded.post(elicitationCompleted: elicitationId)
        }

        /// Records the end of the question `elicitationId`, and then waits
        /// until the test opens the release of ``heldEnd``. A cancel of that
        /// wait lets the end go on, thus a cancelled test does not hold the
        /// run plane.
        ///
        /// - Parameters:
        ///   - elicitationId: The id of the question that ended.
        ///   - response: The answer that the run gets.
        func post(elicitationEnded elicitationId: ULID, response: ElicitationResponse) async {
            await recorded.post(elicitationEnded: elicitationId, response: response)
            try? await heldEnd.pass()
        }
    }

    /// The pieces of one run bound around a call: the session the test answers
    /// through, and the context it binds.
    ///
    /// A test cannot own the run plane of a session or inject a sink — both are internal to
    /// Router — so it owns a stub session instead. The elicitation event is
    /// read off that session's recorded transcript, and the answer is
    /// delivered through `RoutedSession.respond(elicitationId:response:)`.
    struct BoundRun {
        /// The stub run the elicitation suspends in.
        let stub: StubRun

        /// The context bound around the call.
        var context: ToolContext { stub.context }

        /// The session the answer is delivered through.
        var session: any RoutedSession { stub.session }

        /// Builds a fresh run, gives it to `body`, and closes its session
        /// when `body` returns or throws.
        ///
        /// - Parameter body: The work that uses the run.
        /// - Returns: What `body` returned.
        /// - Throws: whatever standing up the stub session throws, or what
        ///   `body` threw.
        static func with<Result>(_ body: (BoundRun) async throws -> Result) async throws -> Result {
            // No folder: an MCP call has no root folder.
            try await withStubRun(workingDirectory: nil) { stub in try await body(BoundRun(stub: stub)) }
        }
    }

    /// A fresh scripted server that serves the three loopback tools, beside a
    /// server named ``serverName`` connected against it over `kind`.
    ///
    /// - Parameters:
    ///   - kind: The transport to connect over.
    ///   - userPresence: Whether a person is present to answer an
    ///     elicitation. Defaults to `.interactive`, a test-only default: the
    ///     public initializer of `MCPServer` has none.
    /// - Returns: The scripted server, which the test keeps alive, and the
    ///   connected server.
    /// - Throws: What the connect throws.
    static func connected(
        over kind: MCPTransportKind, userPresence: UserPresence = .interactive
    ) async throws -> (scripted: ScriptedServer, server: MCPServer) {
        try await MCPTestSupport.connectedLoopbackMCPServer(over: kind, name: serverName, userPresence: userPresence)
    }

    /// A context over a headless run plane: no person is present, thus the
    /// run plane answers each question with a cancel and
    /// `RunPlane.noUserPresentReason` at once.
    ///
    /// - Returns: The context.
    static func headlessContext() -> ToolContext {
        ToolContext(
            sessionID: ULID(),
            runPlane: RunPlane(userPresence: .headless),
            sink: RecordingEventSink(),
            tool: headlessTool,
            op: headlessTool,
            completionToken: headlessCompletionToken,
            isCancelled: { false },
            inlineSettleGrace: FormerDefaults.inlineSettleGrace,
            correctiveRetryCap: nil,
            personNoticeSink: DroppingPersonNoticeSink(),
            // No folder: the elicitation tests have no session folder, and no MCP call reads one.
            workingDirectory: nil)
    }

    /// A context over `runPlane` that posts to `sink`: a context that the
    /// test owns, thus the test answers and completes its questions on
    /// `runPlane` itself.
    ///
    /// - Parameters:
    ///   - runPlane: The run plane of the context.
    ///   - sink: The sink of the context.
    /// - Returns: The context.
    static func relayContext(on runPlane: RunPlane, sink: any OperationEventSink) -> ToolContext {
        ToolContext(
            sessionID: ULID(),
            runPlane: runPlane,
            sink: sink,
            tool: relayTool,
            op: relayTool,
            completionToken: relayCompletionToken,
            isCancelled: { false },
            inlineSettleGrace: FormerDefaults.inlineSettleGrace,
            correctiveRetryCap: nil,
            personNoticeSink: DroppingPersonNoticeSink(),
            // No folder: the elicitation tests have no session folder, and no MCP call reads one.
            workingDirectory: nil)
    }

    /// The `reason` field of the `_meta` of `result`.
    ///
    /// - Parameter result: The elicitation result the scripted server got.
    /// - Returns: The value, or `nil` when there is no result, no `_meta` or
    ///   no `reason`.
    static func reason(of result: CreateElicitation.Result?) -> Value? {
        result?._meta?[reasonMetaKey]
    }

    /// Calls `tool` on `server` with no arguments under `context`.
    ///
    /// - Parameters:
    ///   - tool: The name of the tool to call.
    ///   - server: The server to call.
    ///   - context: The context to bind around the call.
    /// - Returns: The result of the call.
    /// - Throws: What the call throws.
    static func callTool(
        _ tool: String, on server: MCPServer, under context: ToolContext
    ) async throws -> CallTool.Result {
        try await ToolContext.$current.withValue(context) {
            try await server.call(name: tool, arguments: nil)
        }
    }

    /// Starts `work`, and waits until the run of `run` records its
    /// elicitation event, or until `work` ends.
    ///
    /// The wait is ``EventRace/start(_:awaiting:cleaningUpOnThrow:)``: it ends
    /// when the recorder of the run records the elicitation event, or when `work`
    /// ends with no question. When no elicitation event came, the test fails
    /// at once. The wait reads no clock and does not poll.
    ///
    /// - Parameters:
    ///   - run: The run whose recorder records the event.
    ///   - work: The work that asks the question under the context of `run`.
    /// - Returns: The task of `work`, and the elicitation event.
    /// - Throws: When `work` ended before the run recorded an elicitation
    ///   event, or when the task is cancelled first.
    static func startEliciting<Success: Sendable>(
        on run: BoundRun, _ work: @escaping @Sendable () async throws -> Success
    ) async throws -> (task: Task<Success, any Error>, event: OperationEvent) {
        let recorder = run.stub.recorder
        let task = try await EventRace.start(
            work,
            awaiting: { _ = await recorder.waitUntil { events in events.contains { $0.kind == .elicitation } } })
        let event = try #require(
            await recordedOperationEvents(of: run.stub, ofKind: .elicitation).first,
            "the work ended before the run recorded an elicitation event")
        return (task, event)
    }

    /// Starts one call of `tool` on `server` under the context of `run`, and
    /// waits until the run records its elicitation event, or until the call
    /// ends — ``startEliciting(on:_:)`` for one call.
    ///
    /// - Parameters:
    ///   - tool: The name of the eliciting tool.
    ///   - server: The server to call.
    ///   - run: The run that the call asks its question in.
    /// - Returns: The task of the call, and the question.
    /// - Throws: When the call ended before the question came, when the
    ///   event carries no question, or when the task is cancelled first.
    static func startElicitingCall(
        _ tool: String, on server: MCPServer, in run: BoundRun
    ) async throws -> (call: Task<CallTool.Result, any Error>, request: ElicitationRequest) {
        let context = run.context
        let (call, event) = try await startEliciting(on: run) {
            try await callTool(tool, on: server, under: context)
        }
        return (call, try #require(event.elicitation))
    }

    /// The answer field of the `structuredContent` of `result`.
    ///
    /// - Parameter result: The result of an eliciting tool.
    /// - Returns: The answer, or `nil`.
    static func answer(in result: CallTool.Result) -> String? {
        result.structuredContent?.objectValue?[ScriptedServer.elicitEchoAnswerField]?.stringValue
    }

    /// The rendered text of `result`, as the verb hands it to the model.
    ///
    /// - Parameter result: The result to render.
    /// - Returns: The text.
    static func rendered(_ result: CallTool.Result) -> String {
        ToolContentRenderer.render(result: result)
    }

    /// The bare call of `tool` with no arguments and no ambient context.
    ///
    /// - Parameter tool: The verb to call.
    /// - Returns: The rendered result.
    /// - Throws: What the verb throws.
    static func bareCall(_ tool: MCPTool) async throws -> String {
        try await tool.call(arguments: GeneratedContent(properties: [:]))
    }

    /// The error of a transport factory that makes no transport. A connect
    /// through it fails before it reaches a far end.
    private struct RefusedTransport: Error {}

    /// Delivers ``urlElicitation`` to `server` under `generation`, waits until
    /// `gate` opened, and fails the test at once when the answer ended first
    /// — see ``EventRace/watch(_:untilOpen:orFail:sourceLocation:)``.
    ///
    /// - Parameters:
    ///   - server: The server that answers the question.
    ///   - generation: The connect generation of the question.
    ///   - gate: The gate that the answer opens when it gets to its step.
    ///   - failure: What the failure of the test says when `gate` is not
    ///     open.
    /// - Returns: The task of the answer that `server` gives.
    /// - Throws: When the answer ended before `gate` opened, or when the
    ///   task is cancelled first.
    static func startURLAnswer(
        on server: MCPServer, generation: Int, untilOpen gate: TestGate, orFail failure: Comment
    ) async throws -> Task<CreateElicitation.Result, any Error> {
        try await EventRace.watch(
            { await server.answerElicitation(parameters: urlElicitation, generation: generation) },
            untilOpen: gate, orFail: failure
        ).task
    }

    /// The two events that end the connection of a URL flow.
    enum ConnectionEnd: CaseIterable, Sendable {
        /// `disconnect()`.
        case disconnect

        /// A new connect, whose factory makes no transport.
        case newConnect
    }

    /// Ends the connection of `server` with `end`.
    ///
    /// - Parameters:
    ///   - server: The connected server.
    ///   - end: The event that ends the connection.
    static func endConnection(of server: MCPServer, with end: ConnectionEnd) async {
        switch end {
        case .disconnect:
            await server.disconnect()
        case .newConnect:
            await #expect(throws: RefusedTransport.self) {
                try await server.connect(via: { throw RefusedTransport() })
            }
        }
    }

    /// One URL flow that a bound context accepted, and that waits for its
    /// completion.
    struct ContextURLFlow {
        /// The task of the call that asked the question.
        let call: Task<CallTool.Result, any Error>

        /// The question, with the `ToolContext` id that the server chose.
        let request: ElicitationRequest
    }

    /// Starts one call of the URL tool on `server` under a context over
    /// `runPlane`, waits until the question reaches `sink`, and accepts it.
    /// Then the flow waits for its completion.
    ///
    /// The wait for the question is
    /// ``EventRace/start(_:awaiting:cleaningUpOnThrow:)``:
    /// it ends when the question reached `sink`, or when the call ended with
    /// no question. When no question came, the test fails at once.
    ///
    /// - Parameters:
    ///   - server: The connected server.
    ///   - runPlane: The run plane of the context.
    ///   - sink: The sink of the context.
    /// - Returns: The flow.
    /// - Throws: When the call ended before the question came, or when the
    ///   task is cancelled first.
    static func startContextURLFlow(
        on server: MCPServer, runPlane: RunPlane, sink: RecordingEventSink
    ) async throws -> ContextURLFlow {
        let context = relayContext(on: runPlane, sink: sink)
        let call = try await EventRace.start(
            { try await callTool(ScriptedServer.elicitURLToolName, on: server, under: context) },
            awaiting: { await sink.waitUntilEvent { $0.kind == .elicitation } })
        let request = try #require(
            await sink.events.first(where: { $0.kind == .elicitation })?.elicitation,
            "the call ended before the question reached the sink")
        let delivery = await runPlane.respond(elicitationId: request.elicitationId, urlAccept)
        try #require(delivery == .acceptedAwaitingCompletion)
        return ContextURLFlow(call: call, request: request)
    }

    /// One URL question that `MCPServer.answerElicitation(parameters:generation:)`
    /// sent to the run of a bound context.
    struct ContextURLQuestion {
        /// The task of the answer that the server gives on the wire.
        let answer: Task<CreateElicitation.Result, any Error>

        /// The question, with the `ToolContext` id that the server chose.
        let request: ElicitationRequest
    }

    /// Delivers ``urlElicitation`` to `server` with the current connect
    /// generation, and waits until a new question reaches `sink`: a question
    /// whose id is not in `earlier`. The call in flight of a context over
    /// `sink` must be the one run that a question can go to.
    ///
    /// The wait for the question is
    /// ``EventRace/start(_:awaiting:cleaningUpOnThrow:)``:
    /// it ends when the new question reached `sink`, or when the answer ended
    /// with no question. When no new question came, the test fails at once.
    ///
    /// - Parameters:
    ///   - server: The connected server.
    ///   - sink: The sink of the context of the call in flight.
    ///   - earlier: The id of each question that reached `sink` before.
    /// - Returns: The question.
    /// - Throws: When the answer ended before the question came, or when the
    ///   task is cancelled first.
    static func startContextURLQuestion(
        on server: MCPServer, sink: RecordingEventSink, after earlier: [ULID]
    ) async throws -> ContextURLQuestion {
        let isNew: @Sendable (ElicitationRequest) -> Bool = { !earlier.contains($0.elicitationId) }
        let generation = await server.connectGeneration
        let answer = try await EventRace.start(
            { await server.answerElicitation(parameters: urlElicitation, generation: generation) },
            awaiting: { await sink.waitUntilEvent { $0.elicitation.map(isNew) ?? false } })
        let request = try #require(
            await sink.events.compactMap(\.elicitation).first(where: isNew),
            "the answer ended before the question reached the sink")
        return ContextURLQuestion(answer: answer, request: request)
    }
}
