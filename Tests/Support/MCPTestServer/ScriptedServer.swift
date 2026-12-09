// `ScriptedServer` — a scriptable `MCP.Server` the MCP suites run against.
//
// A behavioral port of
// `../FoundationModelsMCP/Sources/MCPTestServer/ScriptedServer.swift`.
// eventplan.md § "Consolidation of the siblings" moves the MCP capability
// into this package, and the tests of that capability need a server they
// can script: register a tool, remove it, re-schema it, page `tools/list`,
// send `notifications/tools/list_changed` in a burst, elicit mid-call, report
// progress mid-call, drop the transport mid-call, and record the
// notifications the client sends.
//
// **Test support, not a shipped type.** This target is a product only so
// that `IntegrationTests/`, a separate package, can import it — see
// `testServerTargetName` in `Package.swift`. The library target of this
// package never links it.
//
// **What is not ported.** The source's `withResolvedSelf` guard threw when a
// weak `self` had gone. It stays, because the wrapped `MCP.Server` retains
// its handlers and a strong capture would cycle. The source's references to
// `Examples/` targets are gone: this package ships no examples.
//
// **No time.** No scripted scenario sleeps or waits on a clock. A progress
// tool sends its notifications back to back, a scheduled mutation runs when
// its trigger returns, and a test that waits for a recorded notification
// waits on an event that the recording sends.
//
// **The types are `public`.** A product exports its surface, and the two
// consumers of this one — the unit test target and the nested integration
// package — are other modules. Every public item carries a doc comment.

import Foundation
import MCP

/// A scriptable `MCP.Server` test double.
///
/// `MCP.Server` is a concrete `actor` of the swift-sdk with a fixed
/// `withMethodHandler` / `onNotification` registration surface, and it has
/// no concept of a scripted scenario. `ScriptedServer` wraps one `Server`,
/// owns the `tools/list` / `tools/call` dispatch pair over a mutable tool
/// registry (``addTool(_:)``, ``removeTool(named:)``, ``replaceTool(_:)``),
/// and layers scenario factories over that registry — the echo tool, the
/// filesystem tools, the progress tools, the eliciting tools, and the
/// transport-dropping tool — so that a test drives each scenario from plain
/// async code against a real `MCP.Client`.
public actor ScriptedServer {
    /// The error message a handler throws when its weak `self` capture is
    /// gone — one string, so every such guard reports the same words.
    private static let deallocatedErrorMessage = "ScriptedServer deallocated"

    /// Runs `body` with the resolved instance of a `[weak self]` capture, or
    /// throws ``deallocatedErrorMessage`` when the server is gone.
    ///
    /// Every handler closure below captures `self` weakly, because the
    /// wrapped `MCP.Server` retains the closure and a strong capture would
    /// cycle. Swift permits the `guard let self` sugar only as an
    /// optional-binding condition, so the resolved instance goes to `body`
    /// as a parameter.
    ///
    /// - Parameters:
    ///   - weakSelf: The captured `self`, an optional under `[weak self]`.
    ///   - body: Runs with the resolved, non-optional server.
    /// - Returns: What `body` returns.
    /// - Throws: `MCPError.internalError(deallocatedErrorMessage)` when
    ///   `weakSelf` is `nil`; otherwise what `body` throws.
    private static func withResolvedSelf<T>(
        _ weakSelf: ScriptedServer?,
        _ body: (ScriptedServer) async throws -> T
    ) async throws -> T {
        guard let weakSelf else {
            throw MCPError.internalError(deallocatedErrorMessage)
        }
        return try await body(weakSelf)
    }

    /// The wrapped swift-sdk server that speaks the MCP protocol.
    private let server: MCP.Server

    /// The transport the server was started with, kept so that
    /// ``dropTransport()`` can sever the connection on command.
    private var transport: (any Transport)?

    /// The tool registry, in registration order — the order `tools/list`
    /// pagination walks.
    private var tools: [ScriptedTool] = []

    /// The maximum number of tools per `tools/list` page, or `nil` for every
    /// tool in one page.
    private let toolsPageSize: Int?

    /// Every inbound notification this server observed, in receipt order.
    /// See ``RecordedNotification`` for what is captured.
    public private(set) var recordedNotifications: [RecordedNotification] = []

    /// Each wait of ``waitForRecordedNotifications(count:)`` that did not
    /// end. ``recordNotification(method:requestId:reason:)`` resumes each
    /// wait whose count it reaches.
    private let notificationWaiters = CountWaiters<RecordedNotification>()

    /// Each wait of ``waitForElicitationResults(count:)`` that did not end.
    /// ``recordElicitationResult(_:)`` resumes each wait whose count it
    /// reaches.
    private let elicitationResultWaiters = CountWaiters<CreateElicitation.Result>()

    /// The event each `tools/list` answer waits for, or `nil` when an answer
    /// goes out at once — see ``holdListAnswers(until:)``.
    private var listAnswerTrigger: (@Sendable () async -> Void)?

    /// Whether the message loop of the wrapped server ended: the transport
    /// closed, thus no notification and no elicitation result comes any
    /// more. A count wait that starts after the end returns at once.
    private var isMessageLoopEnded = false

    /// The capabilities the client declared in its `initialize` request, or
    /// `nil` before any client initialized — what a test reads to prove the
    /// wire carried a capability, and not only that the client held it.
    public private(set) var receivedClientCapabilities: Client.Capabilities?

    /// Each `elicitation/create` result that an eliciting tool of this server
    /// received, in receipt order. The tool appends the result before it
    /// returns, thus a test reads it after the call returned and needs no
    /// wait. A test that must know that the result arrived while the call is
    /// in flight waits with ``waitForElicitationResults(count:)``.
    public private(set) var receivedElicitationResults: [CreateElicitation.Result] = []

    /// The number of the questions of ``ask(_:requestedSchema:meta:)`` that
    /// ended, with an answer or with an error.
    public private(set) var endedQuestionCount = 0

    /// How many stages of the dynamic toolset scenario ran — the index of the
    /// stage `advanceDynamicToolsetScenario()` runs next. It is stored here,
    /// and not in `DynamicToolsetScenario.swift`, because an extension cannot
    /// hold a stored property.
    var dynamicToolsetStagesRun = 0

    /// The index of each stage of the dynamic toolset scenario that is done,
    /// in the order the stages ended. It is stored here for the same reason
    /// as ``dynamicToolsetStagesRun``.
    var doneDynamicToolsetStages: [Int] = []

    /// Whether the stage task of `runDynamicToolsetStages(on:)` ended. No
    /// stage comes on its clock after that.
    var isDynamicToolsetStageTaskEnded = false

    /// Each wait of `waitForDynamicToolsetStages(atLeast:)` that did not
    /// end. It is stored here for the same reason as
    /// ``dynamicToolsetStagesRun``.
    let dynamicToolsetStageWaiters = CountWaiters<Int>()

    /// Creates a scripted server around a fresh `MCP.Server`.
    ///
    /// - Parameters:
    ///   - name: The server name reported at `initialize`.
    ///   - version: The server version reported at `initialize`.
    ///   - toolsPageSize: The maximum tools per `tools/list` page. `nil`,
    ///     the default, returns every registered tool in one page.
    ///   - capabilities: The capabilities to advertise. The default declares
    ///     `tools(listChanged: true)`, because ``emitToolListChanged()`` and
    ///     ``emitToolListChangedBurst(count:)`` exist to exercise it.
    public init(
        name: String = "ScriptedServer",
        version: String = "1.0.0",
        toolsPageSize: Int? = nil,
        capabilities: MCP.Server.Capabilities = .init(tools: .init(listChanged: true))
    ) {
        self.toolsPageSize = toolsPageSize
        self.server = MCP.Server(name: name, version: version, capabilities: capabilities)
    }

    // MARK: - Lifecycle

    /// Registers the `tools/list`, `tools/call` and cancellation-recording
    /// handlers, then starts the wrapped server on `transport`.
    ///
    /// - Parameter transport: The transport to serve on — one end of an
    ///   `InMemoryTransport` pair in a test, or a `StdioTransport` in the
    ///   `mcp-test-server` executable.
    /// - Throws: What `MCP.Server.start(transport:)` throws.
    public func start(transport: any Transport) async throws {
        self.transport = transport
        isMessageLoopEnded = false
        await registerHandlers()
        try await server.start(transport: transport) { [weak self] _, capabilities in
            await self?.recordClientCapabilities(capabilities)
        }
        let server = self.server
        Task { [weak self] in
            await server.waitUntilCompleted()
            await self?.messageLoopDidEnd()
        }
    }

    /// Records that the message loop of the wrapped server ended, and ends
    /// each wait of ``waitForRecordedNotifications(count:)`` and of
    /// ``waitForElicitationResults(count:)``: no more message comes on the
    /// transport.
    ///
    /// The wrapped server runs each notification handler inside its message
    /// loop, before it reads the next message. Thus each notification that
    /// came before the transport closed is recorded before this runs.
    private func messageLoopDidEnd() {
        isMessageLoopEnded = true
        notificationWaiters.endAll(recorded: recordedNotifications)
        elicitationResultWaiters.endAll(recorded: receivedElicitationResults)
    }

    /// Starts this server on the server end of a fresh
    /// `InMemoryTransport.createConnectedPair()`, and returns the client end,
    /// ready for a connect — the in-process pair every in-memory suite
    /// connects over, in one place, so a consumer that names no `MCP` type
    /// of its own (the nested integration package) still gets the pair.
    ///
    /// - Returns: The client end of the pair.
    /// - Throws: What ``start(transport:)`` throws.
    public func startOnInMemoryPair() async throws -> any Transport {
        let (clientTransport, serverTransport) = await InMemoryTransport.createConnectedPair()
        try await start(transport: serverTransport)
        return clientTransport
    }

    /// Records the capabilities the client declared at `initialize` — the
    /// initialize hook ``start(transport:)`` installs.
    ///
    /// - Parameter capabilities: The declared capabilities.
    private func recordClientCapabilities(_ capabilities: Client.Capabilities) {
        receivedClientCapabilities = capabilities
    }

    /// Blocks until the message loop of the wrapped server ends.
    ///
    /// The `mcp-test-server` executable calls this to stay alive for the
    /// life of a stdio connection.
    public func waitUntilCompleted() async {
        await server.waitUntilCompleted()
    }

    /// Disconnects the transport the server was started with — a transport
    /// drop, on command from a test or from inside a tool handler (see
    /// ``addTransportDroppingTool(named:)``).
    public func dropTransport() async {
        await transport?.disconnect()
    }

    /// Registers the three handlers ``start(transport:)`` installs.
    private func registerHandlers() async {
        await server.withMethodHandler(ListTools.self) { [weak self] params in
            try await Self.withResolvedSelf(self) { instance in
                await instance.answerList(cursor: params.cursor)
            }
        }

        await server.withMethodHandler(CallTool.self) { [weak self] params in
            try await Self.withResolvedSelf(self) { instance in
                try await instance.dispatchCallTool(params)
            }
        }

        await server.onNotification(CancelledNotification.self) { [weak self] message in
            guard let self else { return }
            await self.recordNotification(
                method: CancelledNotification.name,
                requestId: message.params.requestId,
                reason: message.params.reason
            )
        }
    }

    // MARK: - Tool registry

    /// Adds one tool to the registry, after every tool already there.
    ///
    /// A tool with the same name stays in place and `tool` is appended as a
    /// second entry; ``replaceTool(_:)`` updates a tool in place.
    ///
    /// - Parameter tool: The definition and handler to register.
    public func addTool(_ tool: ScriptedTool) {
        tools.append(tool)
    }

    /// Removes every registered tool with the given name.
    ///
    /// - Parameter name: The tool name to remove.
    public func removeTool(named name: String) {
        tools.removeAll { $0.definition.name == name }
    }

    /// Replaces the tool named `tool.definition.name` in place, or appends
    /// `tool` when no tool has that name — the primitive behind "re-schema a
    /// tool on command".
    ///
    /// - Parameter tool: The replacement definition and handler.
    public func replaceTool(_ tool: ScriptedTool) {
        if let index = tools.firstIndex(where: { $0.definition.name == tool.definition.name }) {
            tools[index] = tool
        } else {
            tools.append(tool)
        }
    }

    /// Builds an `MCP.Tool` from `name`, `description` and `inputSchema` and
    /// registers it with `handler` — the plumbing every scripted tool
    /// factory shares, so each one spells out only what differs.
    ///
    /// - Parameters:
    ///   - name: The tool name.
    ///   - description: The tool description.
    ///   - inputSchema: The input JSON Schema of the tool.
    ///   - handler: The closure that answers `tools/call` for this tool.
    func addScriptedTool(
        name: String,
        description: String,
        inputSchema: Value,
        handler: @escaping @Sendable (CallTool.Parameters) async throws -> CallTool.Result
    ) {
        addTool(
            ScriptedTool(
                definition: MCP.Tool(name: name, description: description, inputSchema: inputSchema),
                handler: handler
            )
        )
    }

    /// Schedules `mutation` — an ``addTool(_:)``, a ``removeTool(named:)``, a
    /// ``replaceTool(_:)``, or a mix — to run when `trigger` returns: the
    /// "later, from the far side" half of the tool-mutation scenario.
    ///
    /// The trigger is an event that the test controls, for example the wait
    /// of a gate that the test opens. No time sets when the mutation runs.
    ///
    /// The task is unstructured on purpose. The caller returns at once and
    /// observes the mutation from the far side of the connection, so no
    /// scope can await it; it ends by itself once `mutation` returns, and it
    /// holds `self` weakly, so it never keeps a released server alive.
    ///
    /// The caller gets the task. Its end is the second event of a wait for
    /// the mutation: a task that ended applies no mutation any more, also
    /// when it ended with no mutation because the server was gone.
    ///
    /// - Parameters:
    ///   - trigger: The event the mutation waits for. The mutation runs when
    ///     it returns.
    ///   - mutation: The mutation to apply, given the live server.
    /// - Returns: The task that waits for `trigger` and then applies
    ///   `mutation`.
    @discardableResult
    public func scheduleMutation(
        after trigger: @escaping @Sendable () async -> Void,
        _ mutation: @escaping @Sendable (ScriptedServer) async -> Void
    ) -> Task<Void, Never> {
        Task { [weak self] in
            await trigger()
            guard let self else { return }
            await mutation(self)
        }
    }

    /// Holds each later `tools/list` answer until `trigger` returns: a
    /// round trip of a re-list that the test keeps open while it sends more
    /// notifications. No time sets when the answer goes out.
    ///
    /// - Parameter trigger: The event each answer waits for. The answer goes
    ///   out when it returns.
    public func holdListAnswers(until trigger: @escaping @Sendable () async -> Void) {
        listAnswerTrigger = trigger
    }

    /// Answers one `tools/list` request after the event of
    /// ``holdListAnswers(until:)``, when a test set one.
    ///
    /// - Parameter cursor: The cursor of the previous page, or `nil` for the
    ///   first page.
    /// - Returns: The page — see ``listToolsPage(cursor:)``.
    private func answerList(cursor: String?) async -> ListTools.Result {
        if let listAnswerTrigger {
            await listAnswerTrigger()
        }
        return listToolsPage(cursor: cursor)
    }

    /// Answers one `tools/list` request: every tool when ``toolsPageSize`` is
    /// `nil`, otherwise the page `cursor` names.
    ///
    /// - Parameter cursor: The cursor of the previous page, or `nil` for the
    ///   first page.
    /// - Returns: The page, with a `nextCursor` when more tools follow.
    private func listToolsPage(cursor: String?) -> ListTools.Result {
        let startIndex = cursor.flatMap(Int.init) ?? 0
        guard startIndex >= 0, startIndex <= tools.count else {
            return ListTools.Result(tools: [])
        }
        guard let pageSize = toolsPageSize else {
            return ListTools.Result(tools: tools.map(\.definition))
        }
        let endIndex = min(startIndex + pageSize, tools.count)
        let page = tools[startIndex..<endIndex].map(\.definition)
        let nextCursor = endIndex < tools.count ? String(endIndex) : nil
        return ListTools.Result(tools: page, nextCursor: nextCursor)
    }

    /// Answers one `tools/call` request through the handler of the named
    /// tool.
    ///
    /// - Parameter params: The call parameters.
    /// - Returns: What the handler of the tool returns.
    /// - Throws: `MCPError.invalidParams` when no tool has that name;
    ///   otherwise what the handler throws.
    private func dispatchCallTool(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        guard let tool = tools.first(where: { $0.definition.name == params.name }) else {
            throw MCPError.invalidParams("Unknown tool: \(params.name)")
        }
        return try await tool.handler(params)
    }

    // MARK: - tools/list_changed

    /// Sends one `notifications/tools/list_changed` notification.
    ///
    /// - Throws: What `MCP.Server.notify(_:)` throws.
    public func emitToolListChanged() async throws {
        try await server.notify(ToolListChangedNotification.message())
    }

    /// Sends `count` `notifications/tools/list_changed` notifications back
    /// to back, with no delay between them — a "rapid burst".
    ///
    /// - Parameter count: How many notifications to send.
    /// - Throws: What the first failing ``emitToolListChanged()`` throws;
    ///   the burst stops there.
    public func emitToolListChangedBurst(count: Int) async throws {
        for _ in 0..<count {
            try await emitToolListChanged()
        }
    }

    // MARK: - Progress

    /// Registers a tool that sends `totalSteps` progress notifications, back
    /// to back, before it returns — "periodic `notifications/progress`
    /// during a long call".
    ///
    /// Progress goes out only when the caller opted in with a
    /// `progressToken` in the `_meta` of the call, as the spec requires;
    /// otherwise the tool returns at once.
    ///
    /// - Parameters:
    ///   - name: The tool name.
    ///   - totalSteps: How many progress notifications to send.
    public func addProgressReportingTool(
        named name: String,
        totalSteps: Int
    ) {
        addProgressTool(
            named: name,
            description: "Reports progress over \(totalSteps) steps before completing.",
            totalSteps: totalSteps,
            perCallIdentity: nil)
    }

    /// Registers a tool that mints a fresh identity for every call, reports
    /// that identity as the `message` of each of its `totalSteps` progress
    /// notifications, and returns it as the result — so a test can tell two
    /// concurrent calls to the same tool apart from the far side.
    ///
    /// The identity is the server's own and has no relation to the progress
    /// token of the caller, which is what makes it an independent check that
    /// a client-side correlation key really keys each progress update to its
    /// call. Otherwise the same as
    /// ``addProgressReportingTool(named:totalSteps:)``, including the opt-in
    /// contract.
    ///
    /// - Parameters:
    ///   - name: The tool name.
    ///   - totalSteps: How many progress notifications to send.
    public func addCallIdentifyingProgressTool(
        named name: String,
        totalSteps: Int
    ) {
        addProgressTool(
            named: name,
            description: "Reports its own per-call identity over \(totalSteps) steps before completing.",
            totalSteps: totalSteps,
            perCallIdentity: { UUID().uuidString })
    }

    /// The result text of ``addProgressReportingTool(named:totalSteps:)``,
    /// which has no per-call identity to report — what a test of the
    /// rendered result of that tool expects.
    public static let progressToolCompletionText = "done"

    /// The registration ``addProgressReportingTool(named:totalSteps:)`` and
    /// ``addCallIdentifyingProgressTool(named:totalSteps:)`` share; the two
    /// differ only in the text one call reports and returns.
    ///
    /// - Parameters:
    ///   - name: The tool name.
    ///   - description: The model-facing description.
    ///   - totalSteps: How many progress notifications to send.
    ///   - perCallIdentity: Mints, once per call, the text that call reports
    ///     as every progress `message` and returns as its result; `nil`
    ///     reports no message and returns `progressToolCompletionText`.
    private func addProgressTool(
        named name: String,
        description: String,
        totalSteps: Int,
        perCallIdentity: (@Sendable () -> String)?
    ) {
        addScriptedTool(
            name: name,
            description: description,
            inputSchema: JSONSchemaBuilder.emptySchema
        ) { [weak self] params in
            try await Self.withResolvedSelf(self) { instance in
                let identity = perCallIdentity?()
                try await instance.conditionallyReportProgress(params: params) { token in
                    try await instance.sendProgressNotifications(
                        token: token, totalSteps: totalSteps
                    ) { _ in identity }
                }
                let text = identity ?? Self.progressToolCompletionText
                return CallTool.Result(content: [.text(text: text, annotations: nil, _meta: nil)])
            }
        }
    }

    /// Sends `totalSteps` `notifications/progress` notifications, back to
    /// back — the loop every progress-reporting tool shares.
    ///
    /// Each notification is on the wire before the next one goes out, and
    /// the last one is on the wire before the tool answers. Thus the client
    /// reads them in step order, before the result.
    ///
    /// - Parameters:
    ///   - token: The progress token the caller sent in the `_meta` of the
    ///     call.
    ///   - totalSteps: How many notifications to send.
    ///   - messageForStep: The `message` for a given 1-based step. The
    ///     default reports no message.
    /// - Throws: What `MCP.Server.notify(_:)` throws.
    private func sendProgressNotifications(
        token: ProgressToken, totalSteps: Int,
        messageForStep: (Int) -> String? = { _ in nil }
    ) async throws {
        for step in 1...totalSteps {
            try await server.notify(
                ProgressNotification.message(
                    .init(
                        progressToken: token, progress: Double(step),
                        total: Double(totalSteps), message: messageForStep(step))))
        }
    }

    /// Reports progress when the caller opted in with a `progressToken`, and
    /// does nothing otherwise — the opt-in branch every progress-reporting
    /// handler shares.
    ///
    /// - Parameters:
    ///   - params: The call parameters; `_meta.progressToken` decides.
    ///   - notify: Sends this tool's own `notifications/progress` sequence,
    ///     given the token of the caller.
    /// - Throws: What `notify` throws.
    private func conditionallyReportProgress(
        params: CallTool.Parameters,
        _ notify: (ProgressToken) async throws -> Void
    ) async throws {
        if let token = params._meta?.progressToken {
            try await notify(token)
        }
    }

    // MARK: - Slow build

    /// The build-phase labels the slow-build tool cycles through in its
    /// progress `message`, so a run reads like a build log and not a bare
    /// step counter.
    private static let slowBuildPhases = [
        "Resolving package dependencies",
        "Compiling Swift sources",
        "Linking binary",
        "Running unit tests",
        "Packaging artifact",
    ]

    /// The argument the slow-build tool reads to decide its terminal
    /// outcome — an argument, never a wall-clock guess; see
    /// ``addSlowBuildTool(named:totalSteps:)``.
    private static let slowBuildShouldFailArgument = "should_fail"

    /// The `inputSchema` of the slow-build tool: one optional boolean flag,
    /// its only caller-facing control.
    private static let slowBuildInputSchema: Value = JSONSchemaBuilder.object(
        properties: [
            slowBuildShouldFailArgument: .object([
                "type": .string("boolean"),
                "description": .string(
                    "If true, the build reports isError once its steps finish, instead of succeeding."
                ),
            ])
        ]
    )

    /// The default step count of ``addSlowBuildTool(named:totalSteps:)``.
    ///
    /// `public`, like ``ServerMode/slowBuildToolName``: a default argument of
    /// a public function must be at least as visible as the function, because
    /// Swift resolves defaults at the call site, in other modules too.
    public static let defaultSlowBuildStepCount = 20

    /// Registers a tool that simulates a multi-step build: `totalSteps`
    /// `notifications/progress` updates, back to back, each naming its
    /// phase (``slowBuildPhases``), then a success — or, when the caller
    /// passed `should_fail: true`, an `isError` result.
    ///
    /// The outcome is controlled by argument, not by wall-clock timing: the
    /// caller decides the terminal outcome at call time, so a test built on
    /// it is deterministic. `totalSteps` is a factory parameter, the shape
    /// ``addProgressReportingTool(named:totalSteps:)`` takes.
    ///
    /// - Parameters:
    ///   - name: The tool name. Defaults to ``ServerMode/slowBuildToolName``.
    ///   - totalSteps: How many progress notifications to send. Defaults to
    ///     ``defaultSlowBuildStepCount``.
    public func addSlowBuildTool(
        named name: String = ServerMode.slowBuildToolName,
        totalSteps: Int = ScriptedServer.defaultSlowBuildStepCount
    ) {
        addScriptedTool(
            name: name,
            description:
                "Simulates a multi-step build, reporting its current phase via notifications/progress at every step. Pass should_fail: true to have it finish as isError instead of succeeding.",
            inputSchema: Self.slowBuildInputSchema
        ) { [weak self] params in
            try await Self.withResolvedSelf(self) { instance in
                try await instance.conditionallyReportProgress(params: params) { token in
                    try await instance.sendSlowBuildProgress(token: token, totalSteps: totalSteps)
                }
                let shouldFail = params.arguments?[Self.slowBuildShouldFailArgument]?.boolValue ?? false
                return Self.slowBuildResult(totalSteps: totalSteps, shouldFail: shouldFail)
            }
        }
    }

    /// Sends `totalSteps` progress updates, back to back, each naming its
    /// build phase — ``sendProgressNotifications(token:totalSteps:messageForStep:)``
    /// with a step-dependent message.
    ///
    /// - Parameters:
    ///   - token: The progress token of the caller.
    ///   - totalSteps: How many notifications to send.
    /// - Throws: What `MCP.Server.notify(_:)` throws.
    private func sendSlowBuildProgress(token: ProgressToken, totalSteps: Int) async throws {
        try await sendProgressNotifications(token: token, totalSteps: totalSteps) { step in
            Self.slowBuildPhaseMessage(step: step, totalSteps: totalSteps)
        }
    }

    /// The progress `message` for `step` of `totalSteps` — cycles through
    /// ``slowBuildPhases``.
    ///
    /// - Parameters:
    ///   - step: The 1-based step number.
    ///   - totalSteps: The total step count.
    /// - Returns: The rendered message.
    private static func slowBuildPhaseMessage(step: Int, totalSteps: Int) -> String {
        let phase = slowBuildPhases[(step - 1) % slowBuildPhases.count]
        return "\(phase) (step \(step) of \(totalSteps))"
    }

    /// The terminal `tools/call` result of the slow-build tool.
    ///
    /// - Parameters:
    ///   - totalSteps: How many steps the build ran, for the message.
    ///   - shouldFail: Whether the caller asked for a failure.
    /// - Returns: An `isError` result when `shouldFail`, otherwise a success.
    private static func slowBuildResult(totalSteps: Int, shouldFail: Bool) -> CallTool.Result {
        guard shouldFail else {
            return CallTool.Result(
                content: [.text(text: "Build succeeded after \(totalSteps) steps.", annotations: nil, _meta: nil)])
        }
        return CallTool.Result(
            content: [
                .text(
                    text: "Build failed after \(totalSteps) steps: should_fail was set for this call.",
                    annotations: nil, _meta: nil)
            ],
            isError: true)
    }

    // MARK: - Elicitation

    /// Registers a tool that elicits user input mid-call through a form-mode
    /// `elicitation/create`, then reflects the elicitation result in its own
    /// `tools/call` result — a full elicit round trip.
    ///
    /// - Parameters:
    ///   - name: The tool name.
    ///   - message: The message shown to the user in the prompt.
    ///   - requestedSchema: The schema of the elicited response.
    ///   - elicitationMeta: Makes the `_meta` of the `elicitation/create`
    ///     from the parameters of the `tools/call`. The default sends no
    ///     `_meta`. ``progressTokenEcho(of:)`` echoes the progress token of
    ///     the call, as a server that links its question to its call does.
    public func addElicitingTool(
        named name: String,
        message: String,
        requestedSchema: Elicitation.RequestSchema,
        elicitationMeta: @escaping @Sendable (CallTool.Parameters) -> Metadata? = { _ in nil }
    ) {
        addScriptedTool(
            name: name,
            description: "Elicits user input mid-call and echoes it back.",
            inputSchema: JSONSchemaBuilder.emptySchema
        ) { [weak self] params in
            try await Self.withResolvedSelf(self) { instance in
                let result = try await instance.ask(
                    message, requestedSchema: requestedSchema, meta: elicitationMeta(params))
                return Self.buildElicitationResult(from: result)
            }
        }
    }

    /// Asks the client one form-mode question, and records the answer in
    /// ``receivedElicitationResults`` — the step of each tool that asks a
    /// form-mode question, also of a tool that a test writes itself.
    ///
    /// In a handler, the question belongs to the call of that handler. Thus
    /// it goes on the stream of the messages that the handler sent before it,
    /// and after them.
    ///
    /// - Parameters:
    ///   - message: The message shown to the user in the prompt.
    ///   - requestedSchema: The schema of the elicited response.
    ///   - meta: The `_meta` of the `elicitation/create`. The default sends no
    ///     `_meta`.
    /// - Returns: The answer of the client.
    /// - Throws: What `MCP.Server.requestElicitation` throws.
    public func ask(
        _ message: String, requestedSchema: Elicitation.RequestSchema, meta: Metadata? = nil
    ) async throws -> CreateElicitation.Result {
        defer { endedQuestionCount += 1 }
        let result = try await server.requestElicitation(
            message: message, requestedSchema: requestedSchema, _meta: meta)
        recordElicitationResult(result)
        return result
    }

    /// Registers a tool that asks two questions in one call: it asks the
    /// first one, awaits `beforeSecond` while the first one is open, and asks
    /// the second one. The call answers with the result of the first question
    /// when the client answered both.
    ///
    /// The two questions belong to one call, thus they go to the client on
    /// the same stream, in their order.
    ///
    /// - Parameters:
    ///   - name: The tool name.
    ///   - messages: The message of each question.
    ///   - requestedSchema: The schema of the response of each question.
    ///   - beforeSecond: Awaited before the tool asks the second question. A
    ///     throw ends the call with that error, and the tool does not ask the
    ///     second question. The scope then cancels the first question and
    ///     waits for its end: swift-sdk sends `notifications/cancelled` for it
    ///     to the client.
    public func addTwiceElicitingTool(
        named name: String,
        messages: (first: String, second: String),
        requestedSchema: Elicitation.RequestSchema,
        beforeSecond: @escaping @Sendable () async throws -> Void
    ) {
        addScriptedTool(
            name: name,
            description: "Elicits user input two times in one call.",
            inputSchema: JSONSchemaBuilder.emptySchema
        ) { [weak self] _ in
            try await Self.withResolvedSelf(self) { instance in
                // The first question is a child of this call (`async let`). When the second question throws, the
                // scope cancels the first one and waits for it; swift-sdk a8a0126 ends the wait for an answer of the
                // client on a cancel, so the call ends and no task stays after it.
                async let first = instance.ask(messages.first, requestedSchema: requestedSchema)
                try await beforeSecond()
                _ = try await instance.ask(messages.second, requestedSchema: requestedSchema)
                return Self.buildElicitationResult(from: try await first)
            }
        }
    }

    /// The `_meta` of an `elicitation/create` that echoes the
    /// `progressToken` of the `tools/call` that asks: the one standard key by
    /// which a client can link the question to its call.
    ///
    /// - Parameter parameters: The parameters of the `tools/call`.
    /// - Returns: A `_meta` with the progress token of the call, or `nil`
    ///   when the call sent no progress token.
    public static func progressTokenEcho(of parameters: CallTool.Parameters) -> Metadata? {
        parameters._meta?.progressToken.map { Metadata(progressToken: $0) }
    }

    /// Appends `result` to ``receivedElicitationResults``, and ends each wait
    /// of ``waitForElicitationResults(count:)`` whose count it reaches.
    ///
    /// - Parameter result: The result that an eliciting tool received.
    private func recordElicitationResult(_ result: CreateElicitation.Result) {
        receivedElicitationResults.append(result)
        elicitationResultWaiters.resume(reachedBy: receivedElicitationResults)
    }

    /// Waits until the eliciting tools of this server received at least
    /// `count` elicitation results.
    ///
    /// The record of a result sends the event that ends the wait. No time
    /// limits the wait. The wait also ends on the first of two other events:
    /// the message loop of the wrapped server ended, because the transport
    /// closed, or the task of the caller is cancelled. The caller then reads
    /// the count, and its check fails when a result did not come.
    ///
    /// - Parameter count: The minimum number of received results to wait
    ///   for.
    /// - Returns: ``receivedElicitationResults`` at the moment `count` was
    ///   reached, the message loop ended, or the task of the caller was
    ///   cancelled.
    public func waitForElicitationResults(count: Int) async -> [CreateElicitation.Result] {
        guard !isMessageLoopEnded else { return receivedElicitationResults }
        return await waitForCount(count, of: receivedElicitationResults, in: elicitationResultWaiters) { server, id in
            await server.cancelElicitationResultWait(id: id)
        }
    }

    /// Ends one wait for elicitation results whose task was cancelled, or
    /// marks the wait so that it ends when it is stored.
    ///
    /// - Parameter id: The id of the wait.
    private func cancelElicitationResultWait(id: Int) {
        elicitationResultWaiters.cancel(id: id, recorded: receivedElicitationResults)
    }

    /// Builds the `tools/call` result an eliciting tool returns once its
    /// `elicitation/create` resolves — shared by the form-mode and the
    /// URL-mode tools, which differ in how they request and not in how they
    /// report.
    ///
    /// - Parameter result: The elicitation result.
    /// - Returns: A result naming the action taken, with the elicited
    ///   content, if any, as `structuredContent`.
    private static func buildElicitationResult(from result: CreateElicitation.Result) -> CallTool.Result {
        let structuredContent: Value? = result.content.map(Value.object)
        return CallTool.Result(
            content: [
                .text(text: "elicitation \(result.action.rawValue)", annotations: nil, _meta: nil)
            ],
            structuredContent: structuredContent
        )
    }

    /// Registers a tool that sends a URL-mode `elicitation/create` mid-call
    /// — `URLParameters { message, mode: .url, url, elicitationId }` — then
    /// reflects the result in its own `tools/call` result: the URL-mode
    /// mirror of ``addElicitingTool(named:message:requestedSchema:elicitationMeta:)``.
    ///
    /// - Parameters:
    ///   - name: The tool name.
    ///   - message: The message shown to the user in the prompt.
    ///   - url: The link the user visits to complete the request.
    ///   - elicitationId: The identifier the `URLParameters.elicitationId`
    ///     of this request carries.
    public func addURLElicitingTool(
        named name: String,
        message: String,
        url: String,
        elicitationId: String
    ) {
        addScriptedTool(
            name: name,
            description: "Elicits user input mid-call via a URL and echoes it back.",
            inputSchema: JSONSchemaBuilder.emptySchema
        ) { [weak self] _ in
            try await Self.withResolvedSelf(self) { instance in
                let result = try await instance.server.requestElicitation(
                    message: message, url: url, elicitationId: elicitationId)
                await instance.recordElicitationResult(result)
                return Self.buildElicitationResult(from: result)
            }
        }
    }

    /// Sends one `notifications/elicitation/complete` notification — the
    /// third message of the URL-mode elicitation flow, which tells the
    /// client that the out-of-band interaction has finished.
    ///
    /// - Parameter elicitationId: The elicitation id the notification names.
    /// - Throws: What `MCP.Server.notify(_:)` throws.
    public func sendElicitationComplete(elicitationId: String) async throws {
        try await server.notify(ElicitationCompleteNotification.message(.init(elicitationId: elicitationId)))
    }

    /// Sends one `notifications/elicitation/complete`, and then drops the
    /// transport — the one place that fixes the order of the two.
    ///
    /// The client reads the completion before the end of its receive stream.
    /// Thus a client that relays the completion before it reads the next frame
    /// relays it before it sees the drop. The drop ends each call in flight,
    /// thus a test that awaits the call does not wait for ever when the
    /// completion does not reach the flow.
    ///
    /// - Parameter elicitationId: The elicitation id the notification names.
    /// - Throws: What `MCP.Server.notify(_:)` throws.
    public func sendElicitationCompleteThenDrop(elicitationId: String) async throws {
        try await sendElicitationComplete(elicitationId: elicitationId)
        await dropTransport()
    }

    // MARK: - Transport drop mid-call

    /// Registers a tool that drops the transport as its first action and
    /// never answers — "transport drop mid-call" as something a tool call
    /// triggers, not only something a test drives through
    /// ``dropTransport()``.
    ///
    /// - Parameter name: The tool name.
    public func addTransportDroppingTool(named name: String) {
        addScriptedTool(
            name: name,
            description: "Drops the transport connection mid-call.",
            inputSchema: JSONSchemaBuilder.emptySchema
        ) { [weak self] _ in
            try await Self.withResolvedSelf(self) { instance in
                await instance.dropTransport()
                throw MCPError.connectionClosed
            }
        }
    }

    // MARK: - Recorded notifications

    /// Appends one recorded notification, and ends each wait of
    /// ``waitForRecordedNotifications(count:)`` whose count it reaches.
    ///
    /// Not a trivial wrapper: `recordedNotifications` is actor-isolated
    /// mutable state, and a `[weak self]` notification closure that runs off
    /// the actor cannot append to it directly. This method is the isolation
    /// boundary.
    ///
    /// - Parameters:
    ///   - method: The JSON-RPC notification method.
    ///   - requestId: The id of the cancelled request, when carried.
    ///   - reason: The cancellation reason, when carried.
    private func recordNotification(method: String, requestId: ID?, reason: String?) {
        recordedNotifications.append(
            RecordedNotification(method: method, requestId: requestId, reason: reason))
        notificationWaiters.resume(reachedBy: recordedNotifications)
    }

    /// Waits until at least `count` notifications were recorded.
    ///
    /// The recording sends the event that ends the wait. No time limits the
    /// wait. The wait also ends on the first of two other events: the
    /// message loop of the wrapped server ended, because the transport
    /// closed, or the task of the caller is cancelled. The caller then reads
    /// the count, and its check fails when a notification did not come.
    ///
    /// A test that must know that no more notification comes closes the
    /// transport first, for example with `MCPServer.disconnect()`. That
    /// disconnect sends each pending `notifications/cancelled` before it
    /// closes the transport, and the loop records each of them before it
    /// ends.
    ///
    /// - Parameter count: The minimum number of recorded notifications to
    ///   wait for.
    /// - Returns: ``recordedNotifications`` at the moment `count` was
    ///   reached, the message loop ended, or the task of the caller was
    ///   cancelled.
    public func waitForRecordedNotifications(count: Int) async -> [RecordedNotification] {
        guard !isMessageLoopEnded else { return recordedNotifications }
        return await waitForCount(count, of: recordedNotifications, in: notificationWaiters) { server, id in
            await server.cancelNotificationWait(id: id)
        }
    }

    /// Ends one wait for recorded notifications whose task was cancelled, or
    /// marks the wait so that it ends when it is stored.
    ///
    /// - Parameter id: The id of the wait.
    private func cancelNotificationWait(id: Int) {
        notificationWaiters.cancel(id: id, recorded: recordedNotifications)
    }

    // MARK: - Count waits

    /// Waits until one record of this server holds at least `count` items —
    /// the one wait that ``waitForRecordedNotifications(count:)``,
    /// ``waitForElicitationResults(count:)`` and
    /// `waitForDynamicToolsetStages(atLeast:)` share. It is internal, and not
    /// private, because the last one stands in `DynamicToolsetScenario.swift`.
    ///
    /// The wait ends at once when the record already holds `count` items.
    /// Otherwise it is stored in `waiters`, and the record of an item or a
    /// cancel of the task of the caller ends it. No time limits the wait.
    ///
    /// - Parameters:
    ///   - count: The minimum number of recorded items to wait for.
    ///   - recorded: Reads the record now. The wait reads it again when it
    ///     stores itself.
    ///   - waiters: The open waits of that record.
    ///   - cancel: Ends the wait with the given id on the given server — the
    ///     per-record cancel wrapper, which is the isolation boundary of the
    ///     cancel handler.
    /// - Returns: The record at the moment `count` was reached, or at the
    ///   moment the task of the caller was cancelled.
    func waitForCount<Item: Sendable>(
        _ count: Int,
        of recorded: @autoclosure () -> [Item],
        in waiters: CountWaiters<Item>,
        cancel: @escaping @Sendable (ScriptedServer, Int) async -> Void
    ) async -> [Item] {
        if recorded().count >= count {
            return recorded()
        }
        let id = waiters.makeID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<[Item], Never>) in
                waiters.store(id: id, count: count, recorded: recorded(), continuation: continuation)
            }
        } onCancel: {
            Task { await cancel(self, id) }
        }
    }
}

/// One inbound notification ``ScriptedServer`` observed from a connected
/// client, recorded for a test to assert on.
///
/// Only `notifications/cancelled` is recorded today: it is the one inbound
/// notification a scripted test double needs to observe. To record another
/// method later is one more `onNotification` registration that appends the
/// same struct.
public struct RecordedNotification: Sendable, Equatable {
    /// The JSON-RPC notification method, for example
    /// `"notifications/cancelled"`.
    public let method: String

    /// The id of the cancelled request, when the notification carried one.
    public let requestId: ID?

    /// The human-readable cancellation reason, when the notification carried
    /// one.
    public let reason: String?
}
