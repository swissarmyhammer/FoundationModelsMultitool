import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

// MARK: - The execute verb, one call of it, and its answer
//
// Two suites drive `tools.shell.run` through a whole `ShellCapability`
// rather than through a bare `Execute`: the suite of the verb itself, and the
// suite of a store that several sessions share. Both need the same two steps — take the configured verb out of the
// capability with a registry of its own, and read the JSON report back — so
// both steps stand here, and neither suite holds a copy of them.
//
// The suite of the verb, the suite of the work lease of a command, and the
// suite of the liveness hold of a command also drive a bare `Execute`: they
// make the verb over a store of their own, call it under a bound context,
// hold its command on a `ShellCommandGate`, and stop it. Those steps stand
// here too.

/// The `execute` verb of a configured `ShellCapability` or over a bare
/// store, one call of it, and the report one call of it answers with.
enum ShellExecuteVerb {

    /// The exit code of the failing command of a test.
    static let failingExitCode = 3

    /// The time limit of the timed-out command of a test, in seconds. The
    /// gated clock of the runner ends a sleep of this length at once.
    static let timeLimitSeconds = 7

    /// The bytes that the system accepts for the arguments and the environment
    /// of one child together.
    static let systemArgumentLimit = sysconf(_SC_ARG_MAX)

    /// A command of exactly `byteCount` UTF-8 bytes that writes `marker`.
    ///
    /// The padding stands behind a `#`, thus the shell reads it as a comment
    /// and the command runs however long it is.
    ///
    /// - Parameters:
    ///   - marker: The text that the command writes.
    ///   - byteCount: How many UTF-8 bytes the command must measure. It
    ///     stands at or over the length of the part that does the writing.
    /// - Returns: The command line.
    static func command(writing marker: String, ofByteCount byteCount: Int) -> String {
        let head = "echo \(marker) #"
        return head + String(repeating: "a", count: byteCount - head.utf8.count)
    }

    /// The verb over a store, with a process-group registry private to the
    /// test.
    ///
    /// Never `ProcessRegistry.global`: an ordinary test must not touch the
    /// process-wide instance — see the doc comment of that property.
    ///
    /// - Parameters:
    ///   - state: The store the verb records into.
    ///   - clock: The clock of the runner: the clock of the time limit and of
    ///     the progress collection. The default is a `GatedClock` that no test
    ///     opens, thus no collection closes on its interval and no test waits
    ///     on the real clock. A test of the progress collection gives a
    ///     `GatedClock` that it opens, thus a collection closes on its
    ///     interval only when the test opens the clock.
    /// - Returns: The verb.
    static func makeVerb(over state: ShellState, pacedBy clock: any Clock<Duration> = GatedClock()) -> Execute {
        var runner = ShellRunner(state: state, registry: ProcessRegistry())
        runner.clock = clock
        return Execute(runner: runner)
    }

    /// Runs one call of the verb under a bound ambient context, the way the
    /// background engine binds one around every mounted call.
    ///
    /// - Parameters:
    ///   - verb: The verb to call.
    ///   - arguments: The call's arguments.
    ///   - context: The ambient context to bind.
    /// - Returns: The rendered answer.
    /// - Throws: What the verb throws.
    static func call(
        _ verb: Execute, _ arguments: ExecuteArguments, under context: ToolContext
    ) async throws -> String {
        try await ToolContext.$current.withValue(context) {
            try await verb.call(arguments: arguments)
        }
    }

    /// Runs `call` beside `steps`, and then runs `stop`. It runs `stop` when
    /// `steps` returns and when `steps` throws, and always before it waits
    /// for the answer of `call`.
    ///
    /// The command of `call` waits on a `ShellCommandGate`, and the shell
    /// runner does not end a command on a cancel. Thus a stop on the return
    /// path alone makes the wait for the answer hang when a step throws. On
    /// each path this function waits for the end of `call` after `stop`, thus
    /// no call stays open after it returns.
    ///
    /// `steps` gets the started call. Thus a wait of a step also ends on the
    /// end of the call (``EventRace/Watched/waitForEnd()``): a call that
    /// ended cannot make the event of the step any more.
    ///
    /// - Parameters:
    ///   - stop: Ends the command of `call`.
    ///   - call: The call whose command waits until `stop` ends it.
    ///   - steps: The readings that the test makes while the command runs.
    /// - Returns: What `steps` returned.
    /// - Throws: What `steps` or `call` threw.
    static func callStopped<Readings>(
        by stop: () async -> Void,
        _ call: @escaping @Sendable () async throws -> String,
        during steps: (EventRace.Watched<String>) async throws -> Readings
    ) async throws -> Readings {
        let answer = EventRace.watch(call)
        let readings = try await ensuring(
            {
                await stop()
                _ = await answer.task.result
            }, after: { try await steps(answer) })
        _ = try await answer.task.value
        return readings
    }

    /// Waits until the command whose line holds the path of `gate` started,
    /// or until `ended` ends first, and then requires that the command of
    /// `commandID` still runs.
    ///
    /// - Parameters:
    ///   - gate: The gate that the command waits on.
    ///   - state: The store of the run.
    ///   - commandID: The completion token of the command.
    ///   - ended: The wait for the event that shows that the command cannot
    ///     start any more, for example the end of the call or of the run.
    /// - Throws: When the command is not running after the wait.
    static func waitForStart(
        of gate: ShellCommandGate, in state: ShellState, commandID: String,
        orUntil ended: @escaping @Sendable () async -> Void
    ) async throws {
        let path = gate.path
        try await EventRace.firstOf({ _ = await state.waitForCommand(holding: path) }, or: ended)
        try #require(
            await state.record(commandID: commandID)?.status == .running, "the command ended before the test read it")
    }

    /// The engines of the one tool of `capability`, the `shell` noun tool.
    ///
    /// - Parameter capability: The capability a test configured.
    /// - Returns: The engines of its tool.
    /// - Throws: When the capability holds no `shell` tool.
    static func verbs(of capability: ShellCapability) throws -> ShellVerbs {
        try #require(capability.tools.first as? ShellTool).verbs
    }

    /// The engines of the `shell` noun tool of `registry`, read from the
    /// verb `shell.run`.
    ///
    /// - Parameter registry: The registry with the shell capability.
    /// - Returns: The engines of its tool.
    /// - Throws: When the registry has no `shell` tool.
    static func verbs(in registry: MultiTool.Registry) throws -> ShellVerbs {
        try #require((registry.tools["shell.run"] as? OperationVerbTool)?.parent as? ShellTool).verbs
    }

    /// The `execute` verb of `capability`, with the registry of its runner
    /// replaced by a private one.
    ///
    /// The capability takes `ProcessRegistry.global`, and an ordinary test must
    /// not touch the process-wide instance — see the doc comment of that
    /// property. Nothing else of the configured runner is touched, thus the
    /// store, the live view and the default working directory stay the ones
    /// the capability built.
    ///
    /// - Parameter capability: The capability a test configured.
    /// - Returns: The verb of that capability.
    /// - Throws: When the capability holds no `shell` tool.
    static func configured(in capability: ShellCapability) throws -> Execute {
        var runner = try verbs(of: capability).execute.runner
        runner.registry = ProcessRegistry()
        return Execute(runner: runner)
    }

    /// The report one rendered answer carries, read back as a JSON object.
    ///
    /// The verb answers `String`, because only a `String`-output tool reaches
    /// `BackgroundToolRunner` and thus the run plane. So a test reads the answer
    /// the way the model does: as the JSON object `ResultRenderer` serialized.
    ///
    /// - Parameter output: The rendered answer of one call.
    /// - Returns: The fields of the report.
    /// - Throws: When the answer is not a JSON object.
    static func report(of output: String) throws -> [String: Any] {
        let data = try #require(output.data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
