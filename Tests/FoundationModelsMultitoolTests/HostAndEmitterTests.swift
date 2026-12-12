import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsRouter
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The progress detail `AmbientRecordingTool(name: "recorder")` posts.
///
/// It goes out through whichever ambient context the tool ran under.
private let recorderProgressDetail = "recorder ran"

/// What that same tool returns, and the detail of the terminal event of its
/// call.
///
/// An inner call is mounted on the `runCode` context, thus its terminal event
/// reaches the session as a progress event with this detail.
private let recorderResult = "recorder-result"

/// What `ResultRenderer` makes of that same tool's returned value.
private let renderedRecorderResult = "\"\(recorderResult)\""

/// Phase-1 coverage for eventplan.md § "MultiTool is a host and an emitter".
///
/// `MultiTool` wires no emitter protocol, and its fork is a copy with the same
/// registry and its own store of full texts.
///
/// The emitter half is the ambient route. A registered tool posts through
/// `ToolContext.current` and the event arrives at whichever sink the host bound
/// around `runCode` — no conformance cast, no registry wiring, no second tool
/// protocol. `RunBindingTests` already pins that route for an inner call that
/// runs to completion; what is pinned here is the harder case, a
/// **background** run, where the outer call has already handed back its
/// pending envelope and the inner tool posts from the remainder.
///
/// The host half is `ForkableTool`, and what is pinned there is the discovery
/// shape, not fork semantics. `RunCodeBudgetTests` pins the one state that a fork
/// does not share, the store of the full texts (see `MultiTool+Forking.swift`).
/// What can regress here is the casting a host does to reach the fork: the conformance
/// staying visible off an `any Tool` existential, and the erased `forked()`
/// return still downcasting to the `runCode` tool type a host mounts and runs.
@Suite("HostAndEmitter", .ownsTemporaryDirectories)
struct HostAndEmitterTests {
    // MARK: - The emitter half: events from a background run

    @Test("an inner tool's own event reaches the session sink after its runCode run has gone to the background")
    func innerToolEventsReachTheSessionSinkAfterTheRunGoesToTheBackground() async throws {
        let latch = ToolReleaseLatch()
        let recorder = AmbientRecordingTool(name: "recorder")
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(GatedTool(latch: latch))
            .addTool(recorder)
            .buildRegistry()
        // The run clock of the session. The call goes to the background when
        // the test moves this clock past the settle period of `runCode`, and no
        // real time passes.
        let clock = ManualRunClock()
        // No folder: the calls of this test have no root folder.
        try await withStubRun(workingDirectory: nil, runClock: clock) { run in
            let sessionID = run.context.sessionID
            // A caller-supplied sink: this test reads the run's OWN correlation,
            // and the mount's own sink re-stamps onto the mounting run's token.
            let sink = RecordingEventSink()
            let mounted = try #require(
                // The stock session mount. `runCode` declares the background
                // mount itself, and the declaration wins over the site.
                run.context.mount(
                    MultiTool(registry: registry), as: .synchronous, postingTo: sink)
                    as? any Tool<RunCodeArguments, String>
            )

            // The latch holds the snippet, thus the call answers only when the
            // clock moves past the settle period. The default configuration sets
            // no run timeout, so the settle period is the one timer on the clock.
            let rendered = try await callPastSettlePeriod(
                on: clock, grace: FormerDefaults.inlineSettleGrace, timers: settlePeriodTimers
            ) {
                try await mounted.call(
                    arguments: RunCodeArguments(code: "await tools.gated(); return await tools.recorder();")
                )
            }

            // The run backgrounded with its snippet still inside the gated call, so the
            // recorder has not run yet and nothing of its own is on the sink.
            #expect(PendingRunEnvelope.isRendered(text: rendered))
            let beforeRelease = await sink.details(ofKind: .progress)
            #expect(!beforeRelease.contains(recorderProgressDetail))

            let token = try JSONDecoder().decode(PendingRunEnvelope.self, from: Data(rendered.utf8)).completionToken
            latch.release()
            let settlement = await run.context
                .wait(completionToken: token, seconds: scriptedRunSettlementSeconds, endsWhenBlocked: false)
            guard case .settled(let terminal) = settlement else {
                Issue.record("the background run never settled: \(settlement)")
                return
            }

            #expect(terminal.detail == renderedRecorderResult)
            // Posted after the envelope was already handed back, and still routed
            // to the one sink the host bound — on the outer run's correlation,
            // because `ToolContext.post` re-stamps what it forwards.
            let events = await sink.events
            let recorderEvent = try #require(events.first { $0.detail == recorderProgressDetail })
            #expect(recorderEvent.correlationID == token)
            // No wiring and no cast reached the tool: it read the context the
            // engine bound, which carries the host's session and its own token.
            let observation = try #require(recorder.observations.first)
            #expect(observation.sessionID == sessionID)
            #expect(observation.completionToken != token)
        }
    }

    // MARK: - The host half: the ForkableTool discovery shape

    @Test("runCode casts to ForkableTool off an any Tool existential, and the erased forked() return downcasts and serves the registry")
    func runCodeCastsToForkableToolAndTheErasedForkDowncastsAndServesTheRegistry() async throws {
        let recorder = AmbientRecordingTool(name: "recorder")
        let registry = try MultiTool.Builder(mode: .open).addTool(recorder).buildRegistry()
        // Exactly how a host derives a child session's instance: a conformance
        // cast against the `any Tool` existential — the shape `ForkableTool`
        // declares no associated types to support — and then `forked()`. The
        // assertions below see that both casts hold and that the value they
        // yield still runs the registry under the ambient context.
        let registered: any Tool = MultiTool(registry: registry)
        let forkable = try #require(registered as? any ForkableTool)
        let forked = try #require(forkable.forked() as? any Tool<RunCodeArguments, String>)
        // No folder: the tools of this test have no root folder.
        try await withStubRun(workingDirectory: nil) { run in
            let context = run.context

            let output = try await ToolContext.$current.withValue(context) {
                try await forked.call(arguments: RunCodeArguments(code: "return await tools.recorder();"))
            }

            #expect(output == renderedRecorderResult)
            // `settledOperationEvents` closes the session before it reads. The
            // scope closes it again on every path; a second close does nothing.
            #expect(
                await settledOperationEvents(of: run, ofKind: .progress).map(\.detail)
                    == [recorderProgressDetail, recorderResult])
            #expect(recorder.observations.first?.sessionID == context.sessionID)
        }
    }
}
