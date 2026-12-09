import MCP
import MCPTestServer
import TestConcurrency
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for the dynamic half of the catalog of `MCPServer`: the
/// `catalogUpdates` stream, the coalescing of a `tools/list_changed` burst
/// into one re-list, the snapshot a reconnect emits, the snapshot a failed
/// reconnect emits, `tool(named:)` against the current catalog, and the
/// three stages of the dynamic toolset scenario of `ScriptedServer`.
///
/// A port of the live cases of
/// `../FoundationModelsMCP/Tests/FoundationModelsMCPTests/LiveCatalogTests.swift`.
/// A re-list waits on no clock: it coalesces a burst on an event, the end of
/// its round trip. A case that sends a burst of more than one notification
/// holds the `tools/list` answer of the scripted server, and it lets the
/// answer go only after the server counted the whole burst (see
/// `emitBurstDuringOneRelist`).
///
/// **Two cases of the source are not here.**
/// `midCallFaultEmitsFaultedThenReadySnapshots` and
/// `modelCallOnVanishedToolShortCircuitsToNotAvailableResult` each drive the
/// call path — `server.call(toolNamed:)`, `MCPTool`, the follow-up tools —
/// which this package does not port; a later task rewrites the call path
/// onto the run plane of Router.
@Suite("LiveCatalogTests")
struct LiveCatalogTests {

    // MARK: - Shared test constants

    /// The name every server of this suite is constructed with, and so the
    /// identity every snapshot carries.
    private static let serverName = "live-catalog-server"

    /// The tool every scripted server of this suite starts with.
    private static let initialToolName = "echo"

    /// The tool a scripted server adds partway through.
    private static let addedToolName = "search"

    /// The tool a scripted server adds after ``addedToolName``.
    private static let secondAddedToolName = "archive"

    /// The tool that changes the tools of its own server during its call.
    private static let changingToolName = "change"

    /// How many notifications ``changingToolName`` sends in one call.
    private static let oneChange = 1

    /// The size of a "rapid burst" of `tools/list_changed` notifications.
    private static let burstCount = 5

    /// The epoch of the snapshot the first connect emits.
    private static let firstEpoch = 1

    /// The epoch of the snapshot one coalesced burst emits after the first
    /// connect.
    private static let secondEpoch = 2

    /// How many snapshots the stream holds right after the first connect.
    private static let snapshotsAfterConnect = 1

    /// How many snapshots the stream holds after one more emission.
    private static let snapshotsAfterOneMore = 2

    /// How many snapshots the stream holds after two more emissions.
    private static let snapshotsAfterTwoMore = 3

    /// How many snapshots the dynamic scenario produces: the connect, then
    /// one per stage of `advanceDynamicToolsetScenario()`.
    private static let dynamicScenarioSnapshots = 4

    /// How many leading connect attempts the flaky transport of the failed
    /// reconnect case fails.
    private static let oneFailingAttempt = 1

    /// How many `tools/list_changed` notifications one stage of the dynamic
    /// toolset scenario sends.
    private static let oneStageNotification = 1

    // MARK: - Helpers

    /// Collects every `MCPToolCatalog` snapshot read from `catalogUpdates`,
    /// in emission order.
    private actor CatalogSnapshotRecorder {
        /// Every snapshot recorded so far.
        private(set) var snapshots: [MCPToolCatalog] = []

        /// Whether the stream of snapshots finished. No snapshot comes after
        /// that.
        private var isFinished = false

        /// Each caller of ``waitForSnapshots(atLeast:)`` that waits, with the
        /// count of snapshots that ends its wait.
        private let waiters = WaitList<Int>()

        /// Appends one snapshot, and resumes each waiter whose count the
        /// recorder now holds.
        ///
        /// - Parameter snapshot: The snapshot to record.
        func append(_ snapshot: MCPToolCatalog) {
            snapshots.append(snapshot)
            let recorded = snapshots.count
            waiters.resume { $0 <= recorded }
        }

        /// Records that the stream of snapshots finished, and ends each wait:
        /// no snapshot comes any more.
        func finish() {
            isFinished = true
            waiters.endAll()
        }

        /// Waits until the recorder holds at least `count` snapshots. The
        /// wait ends on the append of the snapshot, not on a timer.
        ///
        /// The wait also ends on the first of two other events: the stream of
        /// snapshots finished, or the task of the caller is cancelled. The
        /// caller then checks the snapshots it got, and the check fails when
        /// one is missing.
        ///
        /// - Parameter count: The minimum number of snapshots to wait for.
        /// - Returns: The snapshots when the recorder holds `count` of them,
        ///   or when one of the other events ended the wait.
        func waitForSnapshots(atLeast count: Int) async -> [MCPToolCatalog] {
            if !isFinished {
                await waiters.wait(for: count, unless: { snapshots.count >= count })
            }
            return snapshots
        }
    }

    /// The recorder of one test, the task that feeds it, and the server it
    /// records.
    private struct Recording {
        /// The recorder every snapshot lands in.
        let recorder: CatalogSnapshotRecorder

        /// The task iterating `catalogUpdates`; cancelled when the test ends.
        let task: Task<Void, Never>

        /// The server whose snapshots the task records.
        let server: MCPServer

        /// Waits until at least `count` snapshots were recorded. The wait
        /// ends on the event of the recorder, not on a deadline.
        ///
        /// The stream of snapshots finishes only when the server goes away,
        /// thus a wait for a snapshot that the server never emitted would
        /// not end. The server counts each snapshot it emits in its
        /// `catalogEpoch`, and the stream keeps each snapshot until the
        /// task reads it. Thus the test first reads that count: when the
        /// server emitted fewer than `count` snapshots, the test fails at
        /// once and does not wait. Otherwise the task records each of them,
        /// and the wait ends.
        ///
        /// - Parameter count: The minimum number of snapshots to wait for.
        /// - Returns: The snapshots at the moment `count` was reached, or the
        ///   snapshots recorded now when the server emitted fewer.
        func snapshots(atLeast count: Int) async -> [MCPToolCatalog] {
            let emitted = await server.catalogEpoch
            if emitted < count {
                Issue.record("the server emitted \(emitted) snapshots, fewer than \(count)")
                return await recorder.snapshots
            }
            return await recorder.waitForSnapshots(atLeast: count)
        }
    }

    /// Starts a background task that records every snapshot of `server`.
    ///
    /// - Parameter server: The server to subscribe to.
    /// - Returns: The recording; the caller cancels its task when done.
    private func recordCatalogUpdates(from server: MCPServer) async -> Recording {
        let recorder = CatalogSnapshotRecorder()
        let stream = await server.catalogUpdates
        let task = Task {
            for await snapshot in stream {
                await recorder.append(snapshot)
            }
            await recorder.finish()
        }
        return Recording(recorder: recorder, task: task, server: server)
    }

    /// A `ScriptedServer` named ``serverName`` serving ``initialToolName``.
    ///
    /// - Returns: The scripted server, not yet started.
    private static func scriptedServerWithInitialTool() async -> ScriptedServer {
        let scripted = ScriptedServer(name: serverName)
        await scripted.addEchoTool(named: initialToolName)
        return scripted
    }

    /// The names of the tools of `snapshot`, as a set.
    ///
    /// - Parameter snapshot: The snapshot to read.
    /// - Returns: The tool names.
    private static func toolNames(of snapshot: MCPToolCatalog) -> Set<String> {
        Set(snapshot.tools.map(\.name))
    }

    /// Records a failure unless `epochs` strictly increase.
    ///
    /// - Parameter snapshots: The snapshots whose epochs to check.
    private func expectStrictlyIncreasingEpochs(_ snapshots: [MCPToolCatalog]) {
        let epochs = snapshots.map(\.epoch)
        #expect(epochs == epochs.sorted())
        #expect(Set(epochs).count == epochs.count)
    }

    /// Sends a burst of ``burstCount`` notifications from `scripted` while
    /// the round trip of the re-list of `server` is open, and lets that
    /// round trip end only after `server` counted each notification.
    ///
    /// The first notification starts the re-list, and `scripted` holds its
    /// `tools/list` answer on a gate. A round trip that ends before the last
    /// notification of the burst arrives would split one burst into two
    /// re-lists on a slow machine. No test checks the speed of the machine
    /// (card `^pfvdg5b`), thus the event that ends the round trip is the
    /// count of the server, and not a time. Then it waits until the re-list
    /// ended, thus the server emitted its snapshot before this returns.
    ///
    /// - Parameters:
    ///   - scripted: The server that sends the burst.
    ///   - server: The server whose re-list coalesces the burst.
    /// - Throws: What the burst throws.
    private static func emitBurstDuringOneRelist(from scripted: ScriptedServer, to server: MCPServer) async throws {
        let listGate = ReleaseGate()
        await scripted.holdListAnswers { await listGate.wait() }
        do {
            // The server resumes this wait when it counts the last
            // notification of the burst.
            try await MCPTestSupport.waitForNotifications(of: server, count: burstCount) {
                try await scripted.emitToolListChangedBurst(count: burstCount)
            }
        } catch {
            await listGate.release()
            throw error
        }
        await listGate.release()
        await MCPTestSupport.waitForRelistEnd(of: server)
    }

    // MARK: - Coalescing

    /// A `tools/list_changed` notification starts its re-list at once: the
    /// re-list sleeps on no clock.
    @Test func aNotificationReListsWithNoWaitOnTheClock() async throws {
        let scripted = await Self.scriptedServerWithInitialTool()
        let clock = ManualClock()
        let server = try await MCPTestSupport.connectedMCPServer(
            to: scripted, over: .inMemory, name: Self.serverName, clock: clock)
        try await MCPTestSupport.withConnection(of: server) {
            await scripted.addTool(ScriptedServer.echoTool(named: Self.addedToolName))
            try await MCPTestSupport.waitForRelist(of: server, after: Self.oneChange) {
                try await scripted.emitToolListChanged()
            }
            #expect(clock.recordedSleeps.isEmpty)
        }
        withExtendedLifetime(scripted) {}
    }

    /// A disconnect that comes while a re-list waits for its answer ends that
    /// re-list and clears its state at once, and a notification on the next
    /// connection starts a re-list of its own, which reads the tools of the
    /// new server.
    ///
    /// A guard, not a red test of the old code: the SDK fails the pending
    /// request at the disconnect, thus the old watcher also ended, and only
    /// the order in which the actor runs the steps differed. No seam of a test
    /// sets that order.
    @Test func aNotificationAfterADisconnectDuringAReListGetsItsOwnReList() async throws {
        let first = await Self.scriptedServerWithInitialTool()
        let second = await Self.scriptedServerWithInitialTool()
        let server = try await MCPTestSupport.connectedMCPServer(to: first, over: .inMemory, name: Self.serverName)
        let listAsked = ReleaseGate()
        let listGate = ReleaseGate()
        await first.holdListAnswers {
            await listAsked.release()
            await listGate.wait()
        }
        do {
            try await MCPTestSupport.withConnection(of: server) {
                try await MCPTestSupport.waitForNotifications(of: server, count: Self.oneChange) {
                    try await first.emitToolListChanged()
                }
                await listAsked.wait()
                await server.disconnect()
                #expect(await server.coalescingTask == nil)
                #expect(await !server.isCoalescingToolListChanged)
                try await server.connect(
                    via: try await MCPTestSupport.clientTransport(serving: second, over: .inMemory))
                await second.addTool(ScriptedServer.echoTool(named: Self.addedToolName))
                try await MCPTestSupport.waitForRelist(of: server, after: Self.oneChange) {
                    try await second.emitToolListChanged()
                }
                #expect(await server.discoveredTools.map(\.name) == [Self.initialToolName, Self.addedToolName])
            }
        } catch {
            await listGate.release()
            throw error
        }
        await listGate.release()
        withExtendedLifetime((first, second)) {}
    }

    @Test func coalescesRapidBurstIntoOneRelist() async throws {
        let scripted = await Self.scriptedServerWithInitialTool()
        let server = try await MCPTestSupport.connectedMCPServer(
            to: scripted, over: .inMemory, name: Self.serverName)
        try await MCPTestSupport.withConnection(of: server) {
            let recording = await recordCatalogUpdates(from: server)
            defer { recording.task.cancel() }

            // The connect emits its own snapshot; wait for it, so the assertions
            // below count only what the burst produced.
            let afterConnect = await recording.snapshots(atLeast: Self.snapshotsAfterConnect)
            #expect(afterConnect.count == Self.snapshotsAfterConnect)
            #expect(afterConnect.first?.epoch == Self.firstEpoch)

            await scripted.addTool(ScriptedServer.echoTool(named: Self.addedToolName))
            try await Self.emitBurstDuringOneRelist(from: scripted, to: server)

            let afterBurst = await recording.snapshots(atLeast: Self.snapshotsAfterOneMore)

            // The burst coalesced into one snapshot, not five: the server
            // emitted one snapshot after the connect.
            #expect(await server.catalogEpoch == Self.secondEpoch)
            #expect(afterBurst.count == Self.snapshotsAfterOneMore)
            #expect(afterBurst.last?.epoch == Self.secondEpoch)
            #expect(
                afterBurst.last.map(Self.toolNames(of:))
                    == [Self.initialToolName, Self.addedToolName])
        }
        withExtendedLifetime(scripted) {}
    }

    // MARK: - Epoch monotonicity

    @Test func epochsStrictlyIncreaseAcrossEmissions() async throws {
        let first = await Self.scriptedServerWithInitialTool()
        let server = try await MCPTestSupport.connectedMCPServer(
            to: first, over: .inMemory, name: Self.serverName)
        let second = await Self.scriptedServerWithInitialTool()
        try await MCPTestSupport.withConnection(of: server) {
            let recording = await recordCatalogUpdates(from: server)
            defer { recording.task.cancel() }
            _ = await recording.snapshots(atLeast: Self.snapshotsAfterConnect)

            // A coalesced re-list.
            await first.addTool(ScriptedServer.echoTool(named: Self.addedToolName))
            try await Self.emitBurstDuringOneRelist(from: first, to: server)
            _ = await recording.snapshots(atLeast: Self.snapshotsAfterOneMore)

            // A reconnect to a differently-tooled server, same actor — an
            // implicit re-list: "the returning server may differ".
            await second.addTool(ScriptedServer.echoTool(named: Self.addedToolName))
            await second.addTool(ScriptedServer.echoTool(named: Self.secondAddedToolName))
            let transport = try await MCPTestSupport.clientTransport(serving: second, over: .inMemory)
            try await server.connect(via: transport)

            let afterReconnect = await recording.snapshots(atLeast: Self.snapshotsAfterTwoMore)

            #expect(afterReconnect.count == Self.snapshotsAfterTwoMore)
            expectStrictlyIncreasingEpochs(afterReconnect)
            // Every snapshot is complete: a consumer reads the whole tool set
            // from any one of them alone.
            #expect(afterReconnect.map(Self.toolNames(of:)) == [
                [Self.initialToolName],
                [Self.initialToolName, Self.addedToolName],
                [Self.initialToolName, Self.addedToolName, Self.secondAddedToolName],
            ])
        }
        withExtendedLifetime((first, second)) {}
    }

    // MARK: - A reconnect implies a re-list

    @Test func reconnectEmitsSnapshotReflectingReturningServer() async throws {
        let first = await Self.scriptedServerWithInitialTool()
        let server = try await MCPTestSupport.connectedMCPServer(
            to: first, over: .inMemory, name: Self.serverName)
        let second = await Self.scriptedServerWithInitialTool()
        try await MCPTestSupport.withConnection(of: server) {
            let recording = await recordCatalogUpdates(from: server)
            defer { recording.task.cancel() }
            let beforeReconnect = await recording.snapshots(atLeast: Self.snapshotsAfterConnect)
            #expect(beforeReconnect.first?.epoch == Self.firstEpoch)

            await server.disconnect()

            await second.addTool(ScriptedServer.echoTool(named: Self.addedToolName))
            let transport = try await MCPTestSupport.clientTransport(serving: second, over: .inMemory)
            try await server.connect(via: transport)

            let afterReconnect = await recording.snapshots(atLeast: Self.snapshotsAfterOneMore)
            #expect(afterReconnect.count == Self.snapshotsAfterOneMore)
            expectStrictlyIncreasingEpochs(afterReconnect)
            #expect(
                afterReconnect.last.map(Self.toolNames(of:))
                    == [Self.initialToolName, Self.addedToolName])
            // The identity stays put across the reconnect even though the tool
            // set changed — the returning server is still "the same server".
            #expect(afterReconnect.first?.identity == afterReconnect.last?.identity)
        }
        withExtendedLifetime((first, second)) {}
    }

    /// The reconnect through `reconnect()` — the retained factory called
    /// again — emits exactly one snapshot, with the tools of the fresh
    /// server the factory built.
    @Test func reconnectThroughRetainedFactoryEmitsOneSnapshot() async throws {
        let respawning = RespawningTransport {
            let (client, transport) = await InMemoryTransport.createConnectedPair()
            let scripted = await Self.scriptedServerWithInitialTool()
            await scripted.addTool(ScriptedServer.echoTool(named: Self.addedToolName))
            try await scripted.start(transport: transport)
            return (client, scripted)
        }
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        try await MCPTestSupport.withConnection(of: server) {
            try await server.connect(via: respawning, backoffPolicy: .default)
            let recording = await recordCatalogUpdates(from: server)
            defer { recording.task.cancel() }
            _ = await recording.snapshots(atLeast: Self.snapshotsAfterConnect)

            await respawning.disconnect()
            try await server.reconnect()

            let afterReconnect = await recording.snapshots(atLeast: Self.snapshotsAfterOneMore)
            // `reconnect()` emits its snapshot before it returns, thus the epoch
            // the server holds now counts every snapshot of the reconnect: one.
            #expect(await server.catalogEpoch == Self.secondEpoch)
            #expect(afterReconnect.count == Self.snapshotsAfterOneMore)
            #expect(afterReconnect.last?.state == .ready)
            expectStrictlyIncreasingEpochs(afterReconnect)
            #expect(
                afterReconnect.last.map(Self.toolNames(of:))
                    == [Self.initialToolName, Self.addedToolName])
        }
    }

    // MARK: - A readiness-state change

    @Test func failedReconnectEmitsFaultedSnapshot() async throws {
        let scripted = await Self.scriptedServerWithInitialTool()
        let transport = try await MCPTestSupport.clientTransport(serving: scripted, over: .inMemory)
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        try await MCPTestSupport.withConnection(of: server) {
            try await server.connect(via: transport)
            let recording = await recordCatalogUpdates(from: server)
            defer { recording.task.cancel() }
            let beforeReconnect = await recording.snapshots(atLeast: Self.snapshotsAfterConnect)
            #expect(beforeReconnect.count == Self.snapshotsAfterConnect)
            #expect(beforeReconnect.first?.epoch == Self.firstEpoch)
            #expect(beforeReconnect.first?.state == .ready)

            let flaky = FlakyConnectTransport(
                wrapping: transport, failingConnectAttempts: Self.oneFailingAttempt)
            await MCPTestSupport.expectConnectionClosed {
                try await server.connect(via: flaky)
            }

            let afterFailedReconnect = await recording.snapshots(atLeast: Self.snapshotsAfterOneMore)
            #expect(afterFailedReconnect.count == Self.snapshotsAfterOneMore)
            expectStrictlyIncreasingEpochs(afterFailedReconnect)
            guard case .faulted = afterFailedReconnect.last?.state else {
                Issue.record("expected the second snapshot to carry .faulted after the failed reconnect")
                return
            }
        }
        withExtendedLifetime(scripted) {}
    }

    // MARK: - tool(named:) resolution

    @Test func toolResolutionReturnsNilAfterScriptedRemoval() async throws {
        let scripted = await Self.scriptedServerWithInitialTool()
        let server = try await MCPTestSupport.connectedMCPServer(
            to: scripted, over: .inMemory, name: Self.serverName, clock: ManualClock())
        try await MCPTestSupport.withConnection(of: server) {
            let recording = await recordCatalogUpdates(from: server)
            defer { recording.task.cancel() }
            _ = await recording.snapshots(atLeast: Self.snapshotsAfterConnect)

            let resolvedBeforeRemoval = await server.tool(named: Self.initialToolName)
            #expect(resolvedBeforeRemoval?.name == Self.initialToolName)

            await scripted.removeTool(named: Self.initialToolName)
            try await MCPTestSupport.waitForRelist(of: server, after: Self.burstCount) {
                try await scripted.emitToolListChangedBurst(count: Self.burstCount)
            }
            _ = await recording.snapshots(atLeast: Self.snapshotsAfterOneMore)

            let resolvedAfterRemoval = await server.tool(named: Self.initialToolName)
            #expect(resolvedAfterRemoval == nil)
        }
        withExtendedLifetime(scripted) {}
    }

    // MARK: - A change of the tools inside a call

    /// The tool adds another tool, sends `tools/list_changed`, asks a
    /// question, and then holds its call until the test releases it. Over
    /// HTTP, the notification and the question come on the answer stream of
    /// that call, and the answer of the re-list comes on a stream of its own.
    ///
    /// The order is fixed by events. The client runs the handler of the
    /// notification before it reads the question, and the hold starts after
    /// the answer of the question. Thus when the call holds, the client
    /// counted the notification, or the notification is lost: the test then
    /// fails at once, and it does not wait for the re-list. The test releases
    /// the call only after the re-list ended.
    @Test(
        "tools/list_changed from inside a call refreshes the catalog while that call is still open",
        arguments: [MCPTransportKind.inMemory, .http])
    func aChangeInsideACallRefreshesTheCatalogDuringTheCall(kind: MCPTransportKind) async throws {
        let scripted = await Self.scriptedServerWithInitialTool()
        let held = HeldCall()
        await scripted.addTool(Self.changingTool(of: scripted, holding: held))
        let server = try await MCPTestSupport.connectedMCPServer(
            to: scripted, over: kind, name: Self.serverName, elicitationHandler: { _ in .decline })
        try await MCPTestSupport.withConnection(of: server) {
            #expect(await server.tool(named: Self.addedToolName) == nil)
            try await ensuring({ held.release.open() }) {
                let call = try await EventRace.watch(
                    { try await server.call(name: Self.changingToolName, arguments: [:]) },
                    untilOpen: held.arrival, orFail: "the call ended before its hold")
                let counted = await server.toolListChangedGeneration
                try #require(counted == Self.oneChange, "the client did not get the notification of the call")

                await MCPTestSupport.waitForRelistEnd(of: server)

                #expect(await server.tool(named: Self.addedToolName) != nil)
                #expect(!call.ended.isOpen, "the call ended before the test released it")
                held.release.open()
                let result = try await call.task.value
                #expect(result.isError != true)
            }
        }
        withExtendedLifetime(scripted) {}
    }

    /// A tool that changes the tools of its own server during its call — see
    /// ``aChangeInsideACallRefreshesTheCatalogDuringTheCall(kind:)``.
    ///
    /// - Parameters:
    ///   - scripted: The server that serves the tool. The tool holds it
    ///     weakly, because the server holds the tool.
    ///   - held: Holds the call after the change.
    /// - Returns: The tool.
    private static func changingTool(of scripted: ScriptedServer, holding held: HeldCall) -> ScriptedTool {
        ScriptedTool(
            definition: MCP.Tool(
                name: changingToolName, description: "Adds a tool, and holds its call.",
                inputSchema: JSONSchemaBuilder.emptySchema)
        ) { [weak scripted] _ in
            await scripted?.addTool(ScriptedServer.echoTool(named: addedToolName))
            try await scripted?.emitToolListChanged()
            _ = try await scripted?.ask(
                ScriptedServer.elicitEchoMessage, requestedSchema: ScriptedServer.elicitEchoRequestedSchema)
            try await held.pass()
            return CallTool.Result(content: [])
        }
    }

    // MARK: - The dynamic toolset scenario

    /// The three stages of the dynamic toolset scenario — add, re-schema,
    /// remove — each send one `tools/list_changed`, and each produces one
    /// snapshot whose diff against the previous one classifies exactly that
    /// stage.
    ///
    /// The test runs each stage on command, and waits for the snapshot of
    /// one stage before it runs the next. Thus no timer decides which stage
    /// a snapshot sees, and no two stages share one re-list.
    @Test func dynamicToolsetScenarioEmitsOneSnapshotPerStage() async throws {
        let scripted = ScriptedServer(name: Self.serverName)
        await scripted.startDynamicToolsetScenario()
        let server = try await MCPTestSupport.connectedMCPServer(
            to: scripted, over: .inMemory, name: Self.serverName, clock: ManualClock())
        try await MCPTestSupport.withConnection(of: server) {
            let recording = await recordCatalogUpdates(from: server)
            defer { recording.task.cancel() }

            _ = await recording.snapshots(atLeast: Self.snapshotsAfterConnect)
            for stage in 1...ScriptedServer.dynamicToolsetStageCount {
                // Each stage sends one notification, and the test waits until
                // its re-list ended.
                try await MCPTestSupport.waitForRelist(of: server, after: Self.oneStageNotification) {
                    #expect(await scripted.advanceDynamicToolsetScenario())
                }
                _ = await recording.snapshots(atLeast: Self.snapshotsAfterConnect + stage)
            }

            let snapshots = await recording.recorder.snapshots
            try #require(snapshots.count == Self.dynamicScenarioSnapshots)
            expectStrictlyIncreasingEpochs(snapshots)

            let added = snapshots[1].diff(from: snapshots[0])
            #expect(added.added.map(\.name) == [ScriptedServer.dynamicToolsetVanishingToolName])
            #expect(added.removed.isEmpty)
            #expect(added.changed.isEmpty)

            let reschemad = snapshots[2].diff(from: snapshots[1])
            #expect(reschemad.changed.map(\.after.name) == [ScriptedServer.dynamicToolsetReschemadToolName])
            #expect(reschemad.added.isEmpty)
            #expect(reschemad.removed.isEmpty)

            let removed = snapshots[3].diff(from: snapshots[2])
            #expect(removed.removed.map(\.name) == [ScriptedServer.dynamicToolsetVanishingToolName])
            #expect(removed.added.isEmpty)
            #expect(removed.changed.isEmpty)
        }
        withExtendedLifetime(scripted) {}
    }
}
