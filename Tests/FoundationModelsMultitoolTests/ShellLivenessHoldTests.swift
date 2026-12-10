import Foundation
import FoundationModels
import TelemetryTestSupport
import Testing
import ULID

// `@testable`: `LivenessHolds`, `LivenessHoldSource` and
// `BackgroundWork.freedWithNoEndMessage` are internal to
// FoundationModelsExtras. A test sink gives the context the holds that the
// test reads, the same as the funnel of a run gives them.
@testable import FoundationModelsExtras
@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// A shell command holds the timeout of the run that awaits it: the lease of
/// the command opens a `ToolContext` liveness hold before the process starts,
/// and it ends the hold when the call ends, on each path. Thus a command that
/// writes nothing for a long time does not end its run with "timed out with
/// no progress" (dotask24 django__django-13964 seq 4000:
/// `runtests.py 2>&1 | tail -6` printed nothing until its end).
///
/// No test waits on real time. Each held command waits on a
/// `ShellCommandGate`, the run clock of a session is a `ManualRunClock`, and
/// the clock of the shell runner is a `GatedClock`.
@Suite("ShellLivenessHoldTests", .ownsTemporaryDirectories)
struct ShellLivenessHoldTests {

    /// Owns the temporary directories of the shell stores of this test.
    private let scratch = TestScratch()

    /// The name prefix of the temporary directory of one test.
    private static let testDirectoryNamePrefix = "livenesshold-tests"

    /// How many full no-progress windows the silent command runs past. More
    /// than one, as in the hold test of FoundationModelsExtras
    /// (`RunToCompletionRunnerTests.openHoldSuspendsTimeout`): after each
    /// window the timer waits again.
    private static let heldWindowCount = 2

    /// The text that the command that the system refuses for its length
    /// writes. The command never runs.
    private static let refusedMarker = "refused-for-its-length"

    // MARK: - Helpers

    /// Makes a shell store in a temporary directory that this test owns.
    ///
    /// - Returns: The store.
    /// - Throws: When the directory or the store does not prepare.
    private func makeState() throws -> ShellState {
        try ShellState(
            preferredDirectory: scratch.makeShellStoreDirectory(prefix: Self.testDirectoryNamePrefix))
    }

    /// The holds and the work registry that one test reads, and the contexts
    /// whose sink gives those holds.
    private struct HeldSession {
        /// The holds that the test reads.
        let holds = LivenessHolds()

        /// The session of the contexts.
        let sessionID = ULID()

        /// The work registry of the session.
        let registry: WorkRegistry

        /// Makes the holds and the registry of one test.
        init() {
            registry = WorkRegistry(sessionID: sessionID)
        }

        /// Makes a context of one call in the session, whose sink gives
        /// ``holds``, as the funnel of a run gives its holds.
        ///
        /// - Returns: The context, with a new completion token.
        func makeContext() -> ToolContext {
            ToolContext(
                sessionID: sessionID, runPlane: RunPlane(userPresence: .interactive, workRegistry: registry),
                sink: HoldingEventSink(holds: holds), tool: "test", op: "test",
                completionToken: ToolContext.makeCompletionToken(), isCancelled: { false },
                inlineSettleGrace: FormerDefaults.inlineSettleGrace, correctiveRetryCap: nil,
                // No folder: these tests read only the holds, and no command reads a folder.
                personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: nil)
        }

        /// The state of ``holds``: open or not, and how many ends it had.
        var state: HoldState {
            HoldState(isHeld: holds.isHeld, endCount: holds.endCount)
        }
    }

    /// The state of the holds of one session.
    private struct HoldState: Equatable, CustomStringConvertible {
        /// `true` while a hold is open.
        let isHeld: Bool

        /// The number of ends of a hold.
        let endCount: Int

        /// The state after one hold opened and ended one time.
        static let endedOnce = HoldState(isHeld: false, endCount: 1)

        /// The state while one hold is open and none ended.
        static let heldOnce = HoldState(isHeld: true, endCount: 0)

        var description: String {
            "isHeld: \(isHeld), endCount: \(endCount)"
        }
    }

    /// Calls `verb` with the command of `gate` under `context`, waits until
    /// the command started, runs `steps`, and stops the command with the
    /// canceler of the run. It stops the command also when a step throws, and
    /// it waits for the end of the call on each path — see
    /// ``ShellExecuteVerb/callStopped(by:_:during:)``.
    ///
    /// - Parameters:
    ///   - verb: The verb.
    ///   - gate: The gate the command waits on.
    ///   - state: The store of the run.
    ///   - context: The context of the call.
    ///   - steps: The readings while the command runs.
    /// - Returns: What `steps` returned.
    /// - Throws: When the call ended before its command started, or what
    ///   `steps` or the call threw.
    private static func whileGated<Readings>(
        _ verb: Execute, gate: ShellCommandGate, in state: ShellState, under context: ToolContext,
        during steps: () async throws -> Readings
    ) async throws -> Readings {
        let stop = ShellRunner(state: state).canceler(completionToken: context.completionToken)
        return try await ShellExecuteVerb.callStopped(by: { _ = await stop() }) {
            try await ShellExecuteVerb.call(verb, ExecuteArguments(command: gate.waitCommand), under: context)
        } during: { call in
            try await ShellExecuteVerb.waitForStart(
                of: gate, in: state, commandID: context.completionToken, orUntil: { await call.waitForEnd() })
            return try await steps()
        }
    }

    // MARK: - A silent command and the no-progress timeout

    @Test("a silent shell command that runs past the no-progress window of its runCode run does not time out")
    func aSilentCommandDoesNotTimeOut() async throws {
        let state = try makeState()
        let gate = try ShellCommandGate()
        let clock = ManualRunClock()
        // No folder: the shell has no default folder; the temporary folder holds only the store.
        try await withOuterRunContext(workingDirectory: nil, runClock: clock) { context in
            let mounted = try MountedRunCode.mounted(
                registry: try MultiTool.Builder(mode: .open)
                    .withCapability(ShellCapability(runner: ShellExecuteVerb.makeVerb(over: state).runner))
                    .buildRegistry(),
                window: MountedRunCode.stallWindowSeconds, on: context)
            let snippet =
                "const ran = await tools.shell.execute({ command: \"\(gate.waitCommand)\" }); return ran.exitCode;"

            let rendered = try await mounted.call(arguments: RunCodeArguments(code: snippet))
            let runEnded = try TerminalDetail.runEnd(of: rendered, in: context)
            let path = gate.path
            try await EventRace.firstOf({ _ = await state.waitForCommand(holding: path) }, or: runEnded)
            let commandID = try #require(
                await state.listCommands().first { $0.command.contains(path) }?.id,
                "the run ended before its command started")
            for _ in 0..<Self.heldWindowCount {
                await clock.waitForSleepers(atLeast: MountedRunCode.timeoutSleepers, orUntil: runEnded)
                clock.advance(by: .seconds(MountedRunCode.stallWindowSeconds))
            }
            await clock.waitForSleepers(atLeast: MountedRunCode.timeoutSleepers, orUntil: runEnded)
            let group = try #require(await state.groupToCancel(commandID: commandID))
            _ = try await gate.release(whileAlive: group.pid)

            let envelope = try JSONDecoder().decode(PendingRunEnvelope.self, from: Data(rendered.utf8))
            let terminal = try await TerminalDetail.settledEvent(of: envelope.completionToken, in: context)
            #expect(terminal.outcome == .succeeded, "terminal was: \(terminal)")
        }
    }

    // MARK: - The hold of each run

    @Test("a running shell command holds the timeout of its run")
    func aRunningCommandHoldsTheTimeout() async throws {
        let state = try makeState()
        let gate = try ShellCommandGate()
        let session = HeldSession()

        let whileRunning = try await Self.whileGated(
            ShellExecuteVerb.makeVerb(over: state), gate: gate, in: state, under: session.makeContext(),
            during: { session.state })

        #expect(whileRunning == .heldOnce)
    }

    @Test("the hold of a shell command ends when the process exits")
    func theHoldEndsWhenTheProcessExits() async throws {
        let state = try makeState()
        let session = HeldSession()
        let context = session.makeContext()

        _ = try await ShellExecuteVerb.call(
            ShellExecuteVerb.makeVerb(over: state),
            ExecuteArguments(command: "exit \(ShellExecuteVerb.failingExitCode)"), under: context)

        let exitCode = await state.record(commandID: context.completionToken)?.exitCode
        try #require(exitCode == ShellExecuteVerb.failingExitCode)
        #expect(session.state == .endedOnce)
    }

    /// The time limit of the runner sleeps on a `GatedClock`. The test opens
    /// that sleep only after the command started and the runner asked for
    /// it. The canceler of the run stops the command after the readings on
    /// each path, thus a time limit that never comes fails the test and does
    /// not hold the command.
    @Test("the hold of a shell command ends when its time limit kills the process")
    func theHoldEndsWhenTheTimeLimitKillsTheProcess() async throws {
        let state = try makeState()
        let gate = try ShellCommandGate()
        let clock = GatedClock()
        let session = HeldSession()
        let context = session.makeContext()
        let stop = ShellRunner(state: state).canceler(completionToken: context.completionToken)
        let limit = Duration.seconds(ShellExecuteVerb.timeLimitSeconds)
        let arguments = ExecuteArguments(command: gate.waitCommand, timeout: ShellExecuteVerb.timeLimitSeconds)
        let verb = ShellExecuteVerb.makeVerb(over: state, pacedBy: clock)

        try await ShellExecuteVerb.callStopped(by: { _ = await stop() }) {
            try await ShellExecuteVerb.call(verb, arguments, under: context)
        } during: { call in
            try await ShellExecuteVerb.waitForStart(
                of: gate, in: state, commandID: context.completionToken, orUntil: { await call.waitForEnd() })
            try await EventRace.firstOf(
                { try? await clock.waitForRecordedSleeps(atLeast: 1) }, or: { await call.waitForEnd() })
            try #require(clock.recordedSleeps.contains(limit), "the runner never slept on the time limit")
            clock.open(sleepsOf: limit)
            await call.waitForEnd()
        }

        try #require(await state.record(commandID: context.completionToken)?.status == .timedOut)
        #expect(session.state == .endedOnce)
    }

    @Test("the hold of a shell command ends when a cancel stops the process")
    func theHoldEndsWhenACancelStopsTheProcess() async throws {
        let state = try makeState()
        let gate = try ShellCommandGate()
        let session = HeldSession()
        let context = session.makeContext()

        try await Self.whileGated(
            ShellExecuteVerb.makeVerb(over: state), gate: gate, in: state, under: context, during: {})

        try #require(await state.record(commandID: context.completionToken)?.status == .killed)
        #expect(session.state == .endedOnce)
    }

    /// The hold opens before the spawn: a command whose process cannot start
    /// still opened its hold, and the throw ends it.
    @Test("the hold of a shell command opens before the spawn and ends when the process cannot start")
    func theHoldEndsWhenTheProcessCannotStart() async throws {
        let state = try makeState()
        let session = HeldSession()
        let context = session.makeContext()
        let missing = TestRunFolder.temporary
            .appendingPathComponent("livenesshold-missing-\(UUID().uuidString)").path

        await #expect(throws: (any Error).self) {
            try await ShellExecuteVerb.call(
                ShellExecuteVerb.makeVerb(over: state), ExecuteArguments(command: "true", workingDirectory: missing),
                under: context)
        }

        try #require(await state.record(commandID: context.completionToken) == nil)
        #expect(session.state == .endedOnce)
    }

    @Test("the hold of a shell command ends when the system refuses the command for its length")
    func theHoldEndsWhenTheCommandIsTooLong() async throws {
        let state = try makeState()
        let session = HeldSession()
        let limit = ShellExecuteVerb.systemArgumentLimit
        let command = ShellExecuteVerb.command(writing: Self.refusedMarker, ofByteCount: limit)

        let answer = try await ShellExecuteVerb.call(
            ShellExecuteVerb.makeVerb(over: state), ExecuteArguments(command: command), under: session.makeContext())

        try #require(answer.contains("fit in \(limit) bytes"), "answer was: \(answer)")
        #expect(session.state == .endedOnce)
    }

    // MARK: - The lease

    @Test("a shell command lease that is freed with no end ends its hold")
    func aFreedLeaseEndsItsHold() {
        let session = HeldSession()

        _ = ShellCommandLease(of: ToolContext.makeCompletionToken(), in: session.makeContext())

        #expect(session.state == .endedOnce)
    }

    @Test("a shell command lease that is freed with no end leaves the warning of its work")
    func aFreedLeaseWarnsOfItsWork() async throws {
        try await TelemetryCapture.run(forbidding: []) { capture in
            let session = HeldSession()

            _ = ShellCommandLease(of: ToolContext.makeCompletionToken(), in: session.makeContext())

            let warnings = capture.logRecords.filter {
                $0.level == .warning && "\($0.message)" == BackgroundWork.freedWithNoEndMessage
            }
            #expect(warnings.count == 1)
        }
    }

    @Test("a second end of a shell command lease ends its hold one time")
    func aSecondEndEndsTheHoldOneTime() {
        let session = HeldSession()
        let lease = ShellCommandLease(of: ToolContext.makeCompletionToken(), in: session.makeContext())

        lease.end()
        lease.end()

        #expect(session.state == .endedOnce)
    }

    @Test("a second end of a shell command lease ends its work one time")
    func aSecondEndEndsTheWorkOneTime() async {
        let session = HeldSession()
        let recorder = WorkTransitionsRecorder(session.registry)
        let lease = ShellCommandLease(of: ToolContext.makeCompletionToken(), in: session.makeContext())

        lease.end()
        lease.end()

        #expect(await recorder.close() == [.workStarted, .noWork])
    }
}

/// A sink that drops each event and gives the holds of a test, as the funnel
/// of a run gives the holds of that run.
private struct HoldingEventSink: OperationEventSink, LivenessHoldSource {
    /// The holds that the test reads.
    let holds: LivenessHolds

    /// The holds of the context of this sink.
    var livenessHolds: LivenessHolds? { holds }

    /// Drops `event`: these tests read the holds, not the events.
    ///
    /// - Parameter event: The event.
    func post(event: OperationEvent) async {}
}
