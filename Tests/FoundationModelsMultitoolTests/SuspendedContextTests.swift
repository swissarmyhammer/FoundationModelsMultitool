import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsRouter
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Phase-1 coverage for the `runCode` background mount and its work bound.
///
/// The suspended JSC contexts that mount governs are eventplan.md § "The
/// constraint boundary, and the escape hatch".
///
/// A mounted `runCode` call whose snippet runs longer than its settle period
/// hands back a pending envelope and keeps running: the pending items are the promise the snippet is awaiting *and*
/// the suspended JSC context holding it. Everything here is about that state —
/// that the interpreter's own watchdog does not kill the context at the instant
/// the call returns, that the run settles into exactly one terminal event when
/// its inner call finally returns, and that `cancel()` genuinely tears one down.
///
/// Every test mounts `MultiTool` exactly as Router's native session does —
/// `ToolMounting.makeWrapped` under `synchronous` — so what is exercised
/// is the real composition, not a stand-in for it.
@Suite("SuspendedContext", .ownsTemporaryDirectories)
struct SuspendedContextTests {
    // MARK: - The declared mount and the work bound

    @Test("runCode declares the background mount, so no site can make it block")
    func runCodeDeclaresTheBackgroundMount() throws {
        let multiTool = MultiTool(registry: try Self.registry(exposing: GatedTool(latch: ToolReleaseLatch())))

        #expect(multiTool.mount == ToolMount(mode: .background, timeout: nil))
    }

    @Test("the work bound is the configured ceiling, and no call can raise or lower it")
    func theWorkBoundIsAlwaysTheConfiguredCeiling() throws {
        let ceiling: TimeInterval = 30
        let multiTool = MultiTool(
            registry: try Self.registry(exposing: GatedTool(latch: ToolReleaseLatch())),
            configuration: MultiToolConfiguration(executionTimeLimit: ceiling)
        )

        // `RunCodeArguments` carries no clock, so there is nothing to clamp:
        // the host's ceiling is the whole answer. With no host ceiling the
        // snippet has no clock, and the caller cancels.
        #expect(Self.workBound(of: multiTool) == ceiling)
        #expect(Self.workBound(of: MultiTool(registry: try Self.registry(exposing: GatedTool(latch: ToolReleaseLatch()))))
            == MultiToolConfiguration.default.executionTimeLimit)
    }

    @Test("a mounted runCode call with no settle period answers the pending envelope at once, whatever mount the site applies")
    func everyMountedCallAnswersThePendingEnvelope() async throws {
        // The harshest site there is: run to completion under no clock. The
        // tool's own declaration wins over it. No inline wait: the stock
        // `inlineSettleGrace` holds a snippet that does not settle for that
        // long, and this test is about the mount, not about that wait.
        try await Self.withHarness(
            configuration: MultiToolConfiguration(inlineSettleGrace: 0), mount: .synchronous
        ) { harness in
            let rendered = try await harness.mounted.call(
                arguments: RunCodeArguments(code: Self.gatedSnippet)
            )

            // The gated snippet cannot settle before the test releases its latch.
            // Thus a call that answered at all did not wait for the snippet, and
            // its run still stands in the background. The test reads no real time
            // (card `^tm4x2hp`: no test checks the speed of the machine). The
            // order is fixed: the mount starts the run on the plane before it
            // returns the pending envelope, thus one read finds the run.
            #expect(PendingRunEnvelope.isRendered(text: rendered))
            let token = try Self.completionToken(of: rendered)
            #expect(await harness.run.context.backgroundRuns().contains { $0.completionToken == token })
            #expect(!harness.latch.isReleased)

            harness.latch.release()
            _ = try await Self.settledTerminal(
                of: try Self.completionToken(of: rendered), on: harness.run.context
            )
        }
    }

    // MARK: - The suspended context stays alive after the call returned

    @Test("a snippet whose call returned the envelope is still alive well after it, and still settles with its real result")
    func backgroundSnippetStaysAliveWellPastItsCall() async throws {
        let bounded = MultiToolConfiguration(executionTimeLimit: Self.hostRunTimeoutSeconds, inlineSettleGrace: 0)
        try await Self.withHarness(configuration: bounded) { harness in
            let rendered = try await harness.mounted.call(
                arguments: RunCodeArguments(code: Self.gatedSnippet)
            )
            let token = try Self.completionToken(of: rendered)
            // The run plane waits on the manual clock of the harness: the timeout
            // of the run, which the host sets here, is the one wait on it. The clock moves past the alive
            // window only after that timer waits, in a fixed order. A timer that
            // ends inside the window ends here, and no real time passes. The
            // wait also ends when the run ends, and the checks below then fail.
            let runEnded = try TerminalDetail.runEnd(of: rendered, in: harness.run.context)
            await harness.clock.waitForSleepers(atLeast: Self.runTimeoutSleepers, orUntil: runEnded)
            harness.clock.advance(by: Self.aliveWindow)

            // Alive: the run plane still holds the background run, and the
            // promise that the snippet awaits is still there.
            let backgrounded = await harness.run.context.backgroundRuns()
            #expect(backgrounded.contains { $0.completionToken == token })
            #expect(!harness.gated.wasCancelled)

            // Resumable: releasing the inner call still produces the snippet's own
            // value, long after the call returned.
            harness.latch.release()
            let terminal = try await Self.settledTerminal(of: token, on: harness.run.context)
            #expect(terminal.detail == Self.renderedGatedResult)
            #expect(terminal.outcome == .succeeded)
        }
    }

    // MARK: - The background run composes

    @Test("a snippet whose inner call is in flight settles into exactly one terminal event carrying its result")
    func backgroundSnippetSettlesIntoExactlyOneTerminalEvent() async throws {
        try await Self.withHarness { harness in
            let rendered = try await harness.mounted.call(
                arguments: RunCodeArguments(code: Self.gatedSnippet)
            )

            #expect(PendingRunEnvelope.isRendered(text: rendered))
            // The inner fixture call runs under the background run — the pending
            // promise, not a finished one. Awaited rather than read at the instant
            // the envelope returned: that instant races JSC start-up, which made a
            // true statement about the product fail whenever the machine was
            // loaded. The latch is still closed here, so the call starting at all
            // is what the assertion was always after. The wait also ends when
            // the run ends, and the test then fails at once.
            let runEnded = try TerminalDetail.runEnd(of: rendered, in: harness.run.context)
            try await harness.gated.requireStart(orUntil: runEnded)
            #expect(!harness.gated.wasCancelled)

            let token = try Self.completionToken(of: rendered)
            // Subscribed BEFORE the latch releases the run; the stream is live and
            // has no replay.
            harness.latch.release()
            let terminal = try await Self.settledTerminal(of: token, on: harness.run.context)

            #expect(terminal.detail == Self.renderedGatedResult)
            // Read off the caller-supplied sink, which observes each run's OWN
            // completionToken. The mount's own sink would re-stamp onto the
            // mounting run and this count could not be attributed.
            let completions = await harness.sink.events.filter {
                $0.kind == .completed && $0.correlationID == token
            }
            #expect(completions.count == 1)
            #expect(completions.first?.correlationID == token)
            #expect(completions.first?.detail == Self.renderedGatedResult)
        }
    }

    // MARK: - The hard unblock

    @Test("cancel(completionToken) on a suspended snippet tears its context down within the time limit")
    func cancellingASuspendedRunTearsDownItsContext() async throws {
        // A settle period of 0 sends each call to the background at once, so
        // that the cancel snippet also gives a token and a terminal event.
        try await Self.withHarness(configuration: MultiToolConfiguration(inlineSettleGrace: 0)) { harness in
            let rendered = try await harness.mounted.call(
                arguments: RunCodeArguments(code: Self.gatedSnippet)
            )
            let token = try Self.completionToken(of: rendered)

            // The envelope returns before JSC starts the first snippet. A cancel
            // that lands before the gated call starts leaves nothing to unwind,
            // so `wasCancelled` would never be written. Wait for the call to
            // start, then cancel. The wait also ends when the run ends, and the
            // test then fails at once.
            let runEnded = try TerminalDetail.runEnd(of: rendered, in: harness.run.context)
            try await harness.gated.requireStart(orUntil: runEnded)

            // A second snippet, in the same session and through the same mounted
            // tool, cancels the first through the sandbox's own `cancel()` global.
            //
            // The settle period is 0, thus that second snippet goes to the
            // background as well. The call hands back its own token, and the test
            // reads its answer from the background run, not from the call. The
            // cancel still occurs on its own run.
            let cancelRendered = try await harness.mounted.call(
                arguments: RunCodeArguments(code: "return await cancel(\"\(token)\");")
            )
            let cancelTerminal = try await Self.settledTerminal(
                of: try Self.completionToken(of: cancelRendered), on: harness.run.context
            )
            #expect(cancelTerminal.detail.contains("\"result\":\"cancelled\""))

            // The outcome `.cancelled` proves that the cancel ended the run, and
            // not the time limit of the run: a time limit gives another outcome.
            // The test reads no real time (card `^tm4x2hp`).
            let terminal = try await Self.settledTerminal(of: token, on: harness.run.context)
            #expect(terminal.outcome == .cancelled)
            // The pending promise's own work was torn down with the context —
            // nothing released the gate. `wasCancelled` is written by the tool's
            // own task as it unwinds, and the terminal event above can be observed
            // before that write lands, so wait for that event — sampling it here
            // is a race, not a check.
            try await harness.gated.waitUntilCancelled()
            #expect(!harness.latch.isReleased)
            let backgrounded = await harness.run.context.backgroundRuns()
            #expect(backgrounded.isEmpty)
        }
    }

    // MARK: - Fixtures

    /// How far the run clock moves after the call returned, while the
    /// suspended run must still be alive.
    ///
    /// Long enough that a watchdog armed at the moment the call returned would
    /// have fired. The clock is a `ManualRunClock`, thus no real time passes.
    private static let aliveWindow: Duration = .milliseconds(600)

    /// How many waits the run clock holds while the gated run is in the
    /// background under ``hostRunTimeoutSeconds``: the timeout of the run
    /// (`executionTimeLimit`). The settle period of the harness is `0`, thus
    /// it adds no wait.
    private static let runTimeoutSleepers = 1

    /// The `executionTimeLimit` a host sets for the alive-window test, in
    /// seconds. The default configuration sets none, so the test sets one to
    /// put a timer on the clock: longer than ``aliveWindow``, thus the run
    /// must still be alive when the clock moved that far.
    private static let hostRunTimeoutSeconds: TimeInterval = 1

    /// The snippet every suspended-context test runs.
    ///
    /// One awaited `tools.*` call that cannot return until the test releases
    /// it.
    private static let gatedSnippet = "return await tools.gated();"

    /// What `ResultRenderer` makes of `GatedTool`'s returned value.
    ///
    /// The text a settled run's terminal event carries.
    private static let renderedGatedResult = "\"\(gatedToolResult)\""

    /// Thrown by a fixture whose own setup or synchronization failed.
    ///
    /// Always thrown after the fixture has already recorded the `Issue`
    /// explaining what went wrong.
    private struct FixtureError: Error, Equatable {}

    /// One `runCode` tool mounted the way Router's native session mounts it.
    ///
    /// Carries the gated tool that its snippets call, and the stub run whose
    /// run plane holds its background runs.
    private struct Harness {
        /// The gated tool `gatedSnippet` calls.
        let gated: GatedTool

        /// The latch that releases `gated`.
        let latch: ToolReleaseLatch

        /// `MultiTool` wrapped in the shared engine.
        let mounted: any Tool<RunCodeArguments, String>

        /// The stub run whose context background runs are tracked on.
        let run: StubRun

        /// The sink each mounted run posts to, unstamped.
        let sink: RecordingEventSink

        /// The run clock of the session: each timer of a run waits on it, and
        /// it moves only when a test advances it.
        let clock: ManualRunClock
    }

    /// A registry exposing one gated tool as `tools.gated`.
    ///
    /// - Parameter gated: the tool to expose.
    /// - Returns: the registry.
    private static func registry(exposing gated: GatedTool) throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open).addTool(gated).buildRegistry()
    }

    /// Mounts a `runCode` tool over one gated tool.
    ///
    /// The mount is exactly the one Router's native session builds, unless a
    /// test asks for another site configuration to prove the tool's own
    /// declaration wins over it.
    ///
    /// - Parameters:
    ///   - configuration: the `MultiTool` knobs under test. Defaults to
    ///     `.default`, so what the tests prove holds at stock settings.
    ///   - mount: the site's own mount, which `runCode`'s declaration overrides.
    /// - Returns: the harness.
    /// The default configuration has no settle period. Each test here is
    /// about a snippet that is still running after its call answered, and a
    /// gated snippet would otherwise hold each call for the whole period.
    private static func makeHarness(
        configuration: MultiToolConfiguration = MultiToolConfiguration(inlineSettleGrace: 0),
        mount: ToolMount = .synchronous
    ) async throws -> Harness {
        let latch = ToolReleaseLatch()
        let gated = GatedTool(latch: latch)
        let multiTool = MultiTool(
            registry: try Self.registry(exposing: gated),
            configuration: configuration
        )
        let clock = ManualRunClock()
        // No folder: the calls of this test have no root folder.
        let run = try await makeStubRun(workingDirectory: nil, runClock: clock)
        // A caller-supplied sink, so a terminal carries the run's OWN token
        // rather than the mounting run's.
        let sink = RecordingEventSink()
        let mounted = run.context.mount(multiTool, as: mount, postingTo: sink)
        return Harness(
            gated: gated,
            latch: latch,
            mounted: mounted,
            run: run,
            sink: sink,
            clock: clock
        )
    }

    /// Makes a harness, gives it to `body`, and closes the session of its stub
    /// run when `body` returns or throws.
    ///
    /// - Parameters:
    ///   - configuration: the `MultiTool` knobs under test.
    ///   - mount: the site's own mount.
    ///   - body: the work that uses the harness.
    /// - Returns: what `body` returned.
    /// - Throws: what making the harness throws, or what `body` threw.
    private static func withHarness<Result>(
        configuration: MultiToolConfiguration = MultiToolConfiguration(inlineSettleGrace: 0),
        mount: ToolMount = .synchronous,
        _ body: (Harness) async throws -> Result
    ) async throws -> Result {
        let harness = try await makeHarness(configuration: configuration, mount: mount)
        return try await closing(harness.run.session) { try await body(harness) }
    }

    /// The per-call work bound `multiTool` reports for one `runCode` call.
    ///
    /// The round trip through `GeneratedContent` the engine itself makes.
    ///
    /// - Parameter multiTool: the tool answering the bound.
    /// - Returns: the bound the engine would use, or `nil` for the mount's own.
    private static func workBound(of multiTool: MultiTool) -> TimeInterval? {
        multiTool.timeout(from: RunCodeArguments(code: "return 1;").generatedContent)
    }

    /// The completion token of a rendered pending envelope.
    ///
    /// - Parameter rendered: the tool output a mounted call handed back.
    /// - Returns: the background run's completion token.
    private static func completionToken(of rendered: String) throws -> String {
        try JSONDecoder().decode(PendingRunEnvelope.self, from: Data(rendered.utf8)).completionToken
    }

    /// Waits until a background run settles on the run plane.
    ///
    /// - Parameters:
    ///   - completionToken: the background run's token.
    ///   - context: the session context the run is tracked on.
    /// - Returns: the run's terminal event.
    private static func settledTerminal(
        of completionToken: String, on context: ToolContext
    ) async throws -> OperationEvent {
        let settlement = await context.wait(
            completionToken: completionToken, seconds: scriptedRunSettlementSeconds
        )
        guard case .settled(let terminal) = settlement else {
            Issue.record("run \(completionToken) did not settle: \(settlement)")
            throw FixtureError()
        }
        return terminal
    }
}
