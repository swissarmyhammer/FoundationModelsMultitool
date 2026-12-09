import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsRouter
import Testing
import os

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the run-plane verb of the shell capability,
/// `tools.shell.execute`.
///
/// Ported from
/// `../FoundationModelsShelltool/Tests/ShellToolTests/ExecuteCommandTests.swift`.
/// The sibling drives its operation through `OperationTool.call` with a
/// `GeneratedContent` bag and races its own deadline; here the verb is a plain
/// `FoundationModels.Tool` and the shared background engine of Router owns the
/// tracking, the work bound and the cancel.
///
/// Each test makes a store in a temporary directory of its own, thus the tests
/// are independent and they run in parallel safely. Each test that starts a
/// long command ends it, through the canceler of the run or through the time
/// limit of the request, thus nothing leaks from one test to the next.
///
/// eventplan.md § "Consolidation of the siblings" makes the `commandID` of a
/// shell run its `correlationID` and its `completionToken` — one string on two
/// planes. Under a bound `ToolContext` the verb reads that string out of the
/// context, which is why most tests here bind one. With no context — a bare
/// `LanguageModelSession` — the verb mints the string itself and runs the
/// command to completion; one test here binds nothing for that reason.
@Suite("ShellExecuteTests", .ownsTemporaryDirectories)
struct ShellExecuteTests {

    /// Owns the temporary directories this test makes. Thus they go away when
    /// the test ends, and they do not collect in `$TMPDIR` run after run.
    private let scratch = TestScratch()

    /// The name prefix of the temporary directory of one test. Thus a leaked
    /// directory is traceable to this suite.
    private static let testDirectoryNamePrefix = "shellexecute-tests"

    /// The noun the verb renders under, which is the noun the shell capability
    /// gives it.
    private static let shellNoun = "shell"

    /// The rendered call path of the `execute` verb.
    private static let executePath = "shell.execute"

    /// The text the short command of the inline tests writes.
    private static let inlineMarker = "hello-from-execute"

    /// The exit code a command that ended with success reports.
    private static let successExitCode = 0

    /// How many lines the command of the progress test writes. More than one,
    /// thus the run has output to report before it ends.
    private static let progressLineCount = 3

    /// How many terminal events one run posts. The engine and the verb agree
    /// on exactly one — see `RunEventFunnel`, which drops a second.
    private static let terminalEventCount = 1

    /// How many single-byte writes the command of the collection test makes.
    /// The Django test runner wrote one byte for each of its tests, and that
    /// run posted one event for each byte (card `^2ny3k6k`).
    private static let singleByteWriteCount = 10_000

    /// The byte each single-byte write puts on the standard error.
    private static let singleByteWriteCharacter: Character = "."

    /// The count of `progress` events that the single-byte writes must stay
    /// under: a count that does not grow with the count of writes.
    private static let collectedProgressEventCeiling = 100

    /// How many lines the command of the byte-limit test writes.
    private static let byteLimitLineCount = 200

    /// The digits of one line of the byte-limit test, before its line feed.
    /// With the line feed, one line is 1 KiB.
    private static let byteLimitLineDigitCount = 1023

    /// The digit each line of the byte-limit test is written out of.
    private static let byteLimitLineDigit: Character = "0"

    /// The bytes of one line of the byte-limit test: its digits and its line
    /// feed.
    private static let byteLimitLineByteCount = byteLimitLineDigitCount + 1

    /// The minimum count of `progress` events of the byte-limit test. The
    /// output is more than one collection holds, thus one collection closes on
    /// the byte limit and at least one more closes when the command ends.
    private static let byteLimitMinimumEventCount = 2

    /// The bytes that the system accepts for the arguments and the environment
    /// of one child together.
    private static let systemArgumentLimit = sysconf(_SC_ARG_MAX)

    /// The name of the environment variable the environment cases set.
    private static let environmentVariableName = "SAH_PROBE"

    /// The command that prints the directory it runs in.
    ///
    /// `/bin/pwd` prints the physical directory (`/var` becomes `/private/var`
    /// on macOS), thus a test compares the result against `resolvedPath(_:)`
    /// of the directory it expects — the one resolver of this module.
    private static let printWorkingDirectoryCommand = "/bin/pwd"

    /// The words the rendered surface uses for the directory a call that omits
    /// `workingDirectory` runs in — UPSTREAM_ASKS.md Ask 6.
    private static let sessionDirectoryPhrase = "session's working directory"

    /// The words the surface used before Ask 6, which sent a model to the
    /// directory of the host process and thus to a refused run.
    private static let formerFallbackPhrase = "run in the current directory"

    // MARK: - The ground of one test

    /// Makes a store in a temporary directory this test owns.
    ///
    /// - Returns: A store that no other test shares.
    /// - Throws: When the directory or the store does not prepare.
    private func makeState() throws -> ShellState {
        try ShellState(
            preferredDirectory: scratch.makeShellStoreDirectory(prefix: Self.testDirectoryNamePrefix))
    }

    /// A whole capability over a store this test owns.
    ///
    /// - Parameters:
    ///   - outputChunkStream: The live view a host subscribes to, or `nil` for
    ///     none.
    ///   - defaultWorkingDirectory: The directory a call that omits
    ///     `workingDirectory` runs in, or `nil` for the current directory of
    ///     this process.
    /// - Returns: The capability.
    /// - Throws: When the directory, the store or the capability does not
    ///   prepare.
    private func makeCapability(
        outputChunkStream: ShellOutputChunkStream? = nil, defaultWorkingDirectory: URL? = nil
    ) throws -> ShellCapability {
        try ShellCapability(
            storeDirectory: scratch.makeShellStoreDirectory(prefix: Self.testDirectoryNamePrefix),
            outputChunkStream: outputChunkStream,
            defaultWorkingDirectory: defaultWorkingDirectory)
    }

    /// The surface the builder renders for the shell noun over one verb.
    ///
    /// - Parameter state: The store the verb records into.
    /// - Returns: The rendered surface.
    /// - Throws: When the surface does not render.
    private func renderedSurface(over state: ShellState) throws -> APISurface {
        try MultiTool.Builder(mode: .open)
            .addGroup(named: Self.shellNoun, [makeVerb(over: state)])
            .build()
    }

    /// The verb over a store, with a process-group registry private to this
    /// test.
    ///
    /// Never `ProcessRegistry.global`: an ordinary test must not touch the
    /// process-wide instance — see the doc comment of that property.
    ///
    /// - Parameters:
    ///   - state: The store the verb records into.
    ///   - clock: The clock of the runner. The default is a `GatedClock` that
    ///     no test opens, thus no collection closes on its interval and no
    ///     test waits on the real clock. A test of the progress collection
    ///     gives a `GatedClock` that it opens, thus a collection closes on its
    ///     interval only when the test opens the clock.
    /// - Returns: The verb.
    private func makeVerb(
        over state: ShellState, pacedBy clock: any Clock<Duration> = GatedClock()
    ) -> Execute {
        var runner = ShellRunner(state: state, registry: ProcessRegistry())
        runner.clock = clock
        return Execute(runner: runner)
    }

    /// The `execute` verb of a whole capability that a host gave `stream` to,
    /// over a store this test owns.
    ///
    /// It goes through `ShellCapability` rather than through `Execute` alone,
    /// because what these tests examine is the path from the argument a host
    /// passes to the chunks that host reads, and the capability is the first
    /// step of it.
    ///
    /// The registry of the runner is replaced with a private one — see
    /// `ShellExecuteVerb.configured(in:)`.
    ///
    /// - Parameter stream: The live view the host subscribes to.
    /// - Returns: The verb of that capability.
    /// - Throws: When the directory, the store or the capability does not
    ///   prepare, or when the capability holds no `execute` verb.
    private func makeVerb(teeing stream: ShellOutputChunkStream) throws -> Execute {
        try ShellExecuteVerb.configured(in: makeCapability(outputChunkStream: stream))
    }

    /// Every event a host stream holds, read back after the run that fed it
    /// ended.
    ///
    /// The stream is finished first and drained afterward, which is the order
    /// that makes the read terminate: a stream nobody finished gives no end to
    /// a `for await` loop. `AsyncStream` hands out each event it already holds
    /// before it reports the end, thus finishing first takes nothing away.
    ///
    /// - Parameter stream: The live view the host subscribed to.
    /// - Returns: The events it holds, in delivery order.
    private static func events(of stream: ShellOutputChunkStream) async -> [ShellOutputEvent] {
        stream.finish()
        var events: [ShellOutputEvent] = []
        for await event in stream {
            events.append(event)
        }
        return events
    }

    /// The standard output of the run under `commandID`, joined out of the
    /// chunks a host stream delivered and decoded as UTF-8.
    ///
    /// - Parameters:
    ///   - events: The events the host stream held.
    ///   - commandID: The completion token of the run to read.
    /// - Returns: What that run wrote to its standard output.
    private static func stdoutText(in events: [ShellOutputEvent], of commandID: String) -> String {
        let bytes = events.flatMap { event -> [UInt8] in
            guard event.commandID == commandID,
                case .output(.stdout, let chunk) = event.kind
            else { return [] }
            return chunk
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The report one rendered answer carries, read back as a JSON object —
    /// see `ShellExecuteVerb.report(of:)`.
    ///
    /// - Parameter output: The rendered answer of one call.
    /// - Returns: The fields of the report.
    /// - Throws: When the answer is not a JSON object.
    private static func report(_ output: String) throws -> [String: Any] {
        try ShellExecuteVerb.report(of: output)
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
    private static func call(
        _ verb: Execute, _ arguments: ExecuteArguments, under context: ToolContext
    ) async throws -> String {
        try await ToolContext.$current.withValue(context) {
            try await verb.call(arguments: arguments)
        }
    }

    /// Runs one call of a mounted engine whose command the test holds, and
    /// moves the run clock past the settle period of `context`. Thus the call
    /// answers with its pending envelope, and no real time passes.
    ///
    /// - Parameters:
    ///   - engine: The mounted engine.
    ///   - command: A command that does not end before the test lets it.
    ///   - clock: The run clock of the session of `context`.
    ///   - context: The context the engine inherits. It gives the settle
    ///     period.
    /// - Returns: The rendered answer.
    /// - Throws: What the call throws.
    private static func callHeldCommand(
        _ engine: any Tool<ExecuteArguments, String>, command: String, on clock: ManualRunClock,
        in context: ToolContext
    ) async throws -> String {
        try await callPastSettlePeriod(
            on: clock, grace: context.inlineSettleGrace, timers: settlePeriodTimers
        ) {
            try await engine.call(arguments: ExecuteArguments(command: command))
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
    private static func callStopped<Readings>(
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

    /// A command of exactly `byteCount` UTF-8 bytes that writes
    /// ``inlineMarker``.
    ///
    /// The padding stands behind a `#`, thus the shell reads it as a comment
    /// and the command runs however long it is.
    ///
    /// - Parameter byteCount: How many UTF-8 bytes the command must measure.
    ///   It stands at or over the length of the part that does the writing.
    /// - Returns: The command line.
    private static func command(ofByteCount byteCount: Int) -> String {
        let head = "echo \(inlineMarker) #"
        return head + String(repeating: "a", count: byteCount - head.utf8.count)
    }

    /// One extra environment entry, as the JSON text the argument takes.
    ///
    /// - Parameter valueLiteral: The value of ``environmentVariableName``,
    ///   spelled the way JSON spells it.
    /// - Returns: The `environment` argument.
    private static func environmentJSON(valueLiteral: String) -> String {
        "{\"\(environmentVariableName)\":\"\(valueLiteral)\"}"
    }

    /// Calls the verb with one extra environment entry and answers the
    /// correction it gave back.
    ///
    /// Each environment case differs in the value alone, thus each of them
    /// calls this and reads the message.
    ///
    /// - Parameter valueLiteral: The value of ``environmentVariableName``,
    ///   spelled the way JSON spells it.
    /// - Returns: The corrective message.
    /// - Throws: When the store or the answer is not what the case needs.
    private func refusal(forEnvironmentValueLiteral valueLiteral: String) async throws -> String {
        let state = try makeState()
        let verb = makeVerb(over: state)
        return try await withOuterRunContext { context in
            let output = try await Self.call(
                verb,
                ExecuteArguments(
                    command: "echo \(Self.inlineMarker)",
                    environment: Self.environmentJSON(valueLiteral: valueLiteral)),
                under: context)

            #expect(await state.listCommands().isEmpty)
            return try #require(try Self.report(output)["correction"] as? String)
        }
    }

    // MARK: - The rendered surface

    /// eventplan.md § "Registration of capabilities: noun/verb": the path, the
    /// `findAPIs` result and the `help()` entry all come from the one pair
    /// `tools.<noun>.<verb>`, and the entry carries a runnable example.
    ///
    /// The example line is generated from the schema, so it runs as written
    /// only when `command` is the one required argument and every other one is
    /// optional.
    @Test("tools.shell.execute renders with an @example line that runs as written")
    func executeRendersWithARunnableExampleLine() throws {
        let state = try makeState()
        let surface = try renderedSurface(over: state)

        #expect(surface.entries.map(\.path) == [Self.executePath])

        let entry = try #require(surface.entries.first { $0.path == Self.executePath })
        #expect(entry.qualifiedExample.hasPrefix("await tools.\(Self.executePath)("))
        #expect(
            entry.block.contains("@example const r = await tools.\(Self.executePath)("),
            "block was: \(entry.block)")
        #expect(
            entry.qualifiedExample.contains("command:"),
            "example was: \(entry.qualifiedExample)")
    }

    /// UPSTREAM_ASKS.md Ask 6: the text the model reads names the directory a
    /// plain command runs in, and it no longer names the directory of this
    /// process — a directory the model cannot see, and one the sandbox
    /// refuses. The `@Guide` text of `workingDirectory` is the one place that
    /// text stands, and the rendered entry carries it as an `@param` line.
    @Test("the execute surface names the session's working directory")
    func theExecuteSurfaceNamesTheSessionWorkingDirectory() throws {
        let state = try makeState()
        let surface = try renderedSurface(over: state)

        let entry = try #require(surface.entries.first { $0.path == Self.executePath })
        #expect(entry.block.contains(Self.sessionDirectoryPhrase), "block was: \(entry.block)")
        #expect(!entry.block.contains(Self.formerFallbackPhrase), "block was: \(entry.block)")
    }

    // MARK: - The inline answer

    @Test("a short command answers with its output inline")
    func aShortCommandAnswersWithItsOutputInline() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        try await withOuterRunContext { context in
            let output = try await Self.call(
                verb, ExecuteArguments(command: "echo \(Self.inlineMarker)"), under: context)
            let report = try Self.report(output)

            #expect(report["status"] as? String == CommandStatus.completed.rawValue)
            #expect(report["exitCode"] as? Int == Self.successExitCode)
            let lines = try #require(report["output"] as? [String])
            #expect(lines.contains { $0.contains(Self.inlineMarker) }, "output was: \(lines)")
        }
    }

    // MARK: - One string on two planes

    /// eventplan.md § "Consolidation of the siblings": "the `commandID` of a
    /// shell run is its `correlationID` is its `completionToken` — one string,
    /// two planes."
    ///
    /// Under a bound context the verb mints nothing, so the store's key and the
    /// correlation of every event are the token the ambient context already
    /// carried.
    @Test("the commandID, the event correlationID and the completionToken are one string")
    func theThreeIdentifiersAreOneString() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        try await withStubRun { run in
            let context = run.context
            let token = context.completionToken

            let output = try await Self.call(
                verb, ExecuteArguments(command: "echo \(Self.inlineMarker)"), under: context)

            #expect(try Self.report(output)["commandID"] as? String == token)
            #expect(await state.record(commandID: token) != nil)

            let correlations = await Set(recordedOperationEvents(of: run).map(\.correlationID))
            #expect(correlations == [token], "correlations were: \(correlations)")
        }
    }

    // MARK: - The events of one run

    /// The card's contract: the verb posts a `progress` event as output
    /// arrives, and exactly one terminal event at the end.
    @Test("one terminal event stands after one or more progress events")
    func oneTerminalEventStandsAfterTheProgressEvents() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        try await withStubRun { run in
            let context = run.context
            let command = (1...Self.progressLineCount).map { "echo line\($0)" }.joined(separator: "; ")

            _ = try await Self.call(verb, ExecuteArguments(command: command), under: context)

            let events = await recordedOperationEvents(of: run)
            let kinds = events.map(\.kind)
            #expect(
                kinds.filter { $0 == .completed }.count == Self.terminalEventCount,
                "kinds were: \(kinds)")
            #expect(kinds.contains(.progress), "kinds were: \(kinds)")
            let terminalIndex = try #require(kinds.firstIndex(of: .completed))
            #expect(
                kinds[..<terminalIndex].contains(.progress),
                "no progress event stands before the terminal one: \(kinds)")
            #expect(events[terminalIndex].outcome == .succeeded)
            #expect(
                events[terminalIndex].detail.contains(context.completionToken),
                "the terminal detail carries no run identifier: \(events[terminalIndex].detail)")
        }
    }

    // MARK: - The live view of a subscribed host

    /// A host that hands a `ShellOutputChunkStream` to `ShellCapability` reads
    /// what a run wrote, and reads the terminal marker of that run.
    ///
    /// The verb makes a live view of its own for each run, which it drains to
    /// post the `progress` events. That private view stands BESIDE the one the
    /// host configured, and never in place of it.
    @Test("a stream handed to the capability receives the chunks of a run and its marker")
    func aHostStreamReceivesTheChunksOfARunAndItsMarker() async throws {
        let stream = ShellOutputChunkStream()
        let verb = try makeVerb(teeing: stream)
        try await withOuterRunContext { context in
            let token = context.completionToken

            _ = try await Self.call(
                verb, ExecuteArguments(command: "echo \(Self.inlineMarker)"), under: context)

            let events = await Self.events(of: stream)
            let written = Self.stdoutText(in: events, of: token)
            #expect(written.contains(Self.inlineMarker), "the host stream carried: \(written)")
            #expect(
                events.contains { $0.commandID == token && $0.kind == .completed },
                "the host stream carried no terminal marker: \(events)")
        }
    }

    /// The `progress` events of a run stand as they are with no host stream:
    /// one for each collection of output, naming the stream it came from.
    ///
    /// The command writes one line with one `echo` and ends, thus the run
    /// posts exactly one `progress` event and the whole list can be stated.
    /// `OutputProgressCollector` trims the line ending, which is why no `\n`
    /// stands in the expected text.
    @Test("the progress events of a run with a host stream are the ones it posts today")
    func theProgressEventsStandAsTheyDoWithNoHostStream() async throws {
        let stream = ShellOutputChunkStream()
        let verb = try makeVerb(teeing: stream)
        try await withStubRun { run in
            let context = run.context

            _ = try await Self.call(
                verb, ExecuteArguments(command: "echo \(Self.inlineMarker)"), under: context)

            let progress = await recordedOperationEvents(of: run, ofKind: .progress).map(\.detail)
            #expect(progress == ["stdout: \(Self.inlineMarker)"], "progress was: \(progress)")
            let kinds = await recordedOperationEvents(of: run).map(\.kind)
            #expect(
                kinds.filter { $0 == .completed }.count == Self.terminalEventCount,
                "kinds were: \(kinds)")
        }

        stream.finish()
    }

    // MARK: - The collection of progress events

    /// How many times `character` stands in `texts`, all together.
    ///
    /// - Parameters:
    ///   - character: The character to count.
    ///   - texts: The texts to count it in.
    /// - Returns: The count.
    private static func count(of character: Character, in texts: [String]) -> Int {
        texts.reduce(0) { total, text in total + text.count(where: { $0 == character }) }
    }

    /// The text of every line the store holds for the run under `commandID`,
    /// as `tools.shell.getLines` reads it.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the run.
    ///   - state: The store the run recorded into.
    /// - Returns: The stored lines.
    /// - Throws: What `GetLines` throws.
    private static func storedLines(of commandID: String, in state: ShellState) async throws -> [String] {
        try await GetLines(state: state).call(arguments: GetLinesArguments(commandID: commandID)).lines
    }

    /// Card `^2ny3k6k`: the Django test runner wrote one byte to its standard
    /// error for each test, and the run posted one `progress` event for each
    /// byte. The verb now collects the output into one event for each
    /// interval or byte limit, thus the count of events does not grow with
    /// the count of writes.
    ///
    /// The clock of the runner is a `GatedClock` that the test never opens.
    /// Thus no collection closes on its interval, and the test reads no
    /// wall clock. The output is also a check that the collection loses no
    /// byte: the events, the report and the line store each hold every byte.
    @Test("10000 single-byte writes give fewer than 100 progress events and lose no byte")
    func singleByteWritesGiveFewProgressEvents() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state, pacedBy: GatedClock())
        try await withStubRun { run in
            let context = run.context
            let command =
                "i=0; while [ $i -lt \(Self.singleByteWriteCount) ]; do "
                + "printf '\(Self.singleByteWriteCharacter)' >&2; i=$((i+1)); done"

            _ = try await Self.call(verb, ExecuteArguments(command: command), under: context)

            let progress = await recordedOperationEvents(of: run, ofKind: .progress).map(\.detail)
            #expect(
                progress.count < Self.collectedProgressEventCeiling,
                "the run posted \(progress.count) progress events")
            #expect(
                Self.count(of: Self.singleByteWriteCharacter, in: progress) == Self.singleByteWriteCount)
            let stored = try await Self.storedLines(of: context.completionToken, in: state)
            #expect(Self.count(of: Self.singleByteWriteCharacter, in: stored) == Self.singleByteWriteCount)
            // The fields of the report and not its rendered text: the one line of
            // the output is longer than the cap of `ResultRenderer`, which cuts
            // the rendered text before the JSON ends.
            let report = await Execute.reportFields(of: context.completionToken, in: state)
            #expect(report["output"] == .array(stored.map { .string($0) }))
        }
    }

    /// A command that writes one line and ends posts that line as its one
    /// `progress` event: the collection the end of the run closes is posted
    /// before the terminal event.
    @Test("a command that writes one line and ends still posts its progress event")
    func aOneLineCommandStillPostsItsProgressEvent() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state, pacedBy: GatedClock())
        try await withStubRun { run in
            _ = try await Self.call(
                verb, ExecuteArguments(command: "echo \(Self.inlineMarker)"), under: run.context)

            let progress = await recordedOperationEvents(of: run, ofKind: .progress).map(\.detail)
            #expect(progress == ["stdout: \(Self.inlineMarker)"], "progress was: \(progress)")
            let kinds = await recordedOperationEvents(of: run).map(\.kind)
            let terminalIndex = try #require(kinds.firstIndex(of: .completed))
            #expect(kinds[..<terminalIndex].contains(.progress), "kinds were: \(kinds)")
        }
    }

    /// Output that holds still goes out when its collection interval ends,
    /// and not only when the command ends.
    ///
    /// The command writes one line and then waits on a `ShellCommandGate`
    /// that the test never opens. The clock of the runner is a `GatedClock`,
    /// thus the test waits until the collection asks for its interval with no
    /// event posted, opens the sleeps of that interval alone, and then waits
    /// for the event while the command still runs. The canceler of the run
    /// ends the command after the readings, on each path: see
    /// ``callStopped(by:_:during:)``.
    @Test("output that holds still goes out when its collection interval ends")
    func outputGoesOutWhenItsCollectionIntervalEnds() async throws {
        let state = try makeState()
        let clock = GatedClock()
        let verb = makeVerb(over: state, pacedBy: clock)
        try await withStubRun { run in
            let context = run.context
            let stop = ShellRunner(state: state).canceler(completionToken: context.completionToken)
            let interval = OutputProgressCollector.collectionInterval
            let gate = try ShellCommandGate()
            let command = "echo \(Self.inlineMarker); \(gate.waitCommand)"

            let (isCollecting, progressBeforeInterval, progressAfterInterval) = try await Self.callStopped(
                by: { _ = await stop() }
            ) {
                try await Self.call(verb, ExecuteArguments(command: command), under: context)
            } during: { call in
                // Each wait also ends when the call ends first. Two sleeps:
                // the heartbeat of the run, and the interval of the collection.
                try await EventRace.firstOf(
                    { try? await clock.waitForRecordedSleeps(atLeast: 2) }, or: { await call.waitForEnd() })
                let isCollecting = clock.recordedSleeps.contains(interval)
                let before = await recordedOperationEvents(of: run, ofKind: .progress)
                clock.open(sleepsOf: interval)
                try await EventRace.firstOf(
                    { _ = await recordedOperationEvents(of: run, ofKind: .progress, awaiting: 1) },
                    or: { await call.waitForEnd() })
                let after = await recordedOperationEvents(of: run, ofKind: .progress).map(\.detail)
                return (isCollecting, before, after)
            }

            #expect(isCollecting, "the collection never waited on its interval")
            #expect(progressBeforeInterval.isEmpty, "progress before the interval: \(progressBeforeInterval)")
            #expect(
                progressAfterInterval == ["stdout: \(Self.inlineMarker)"],
                "progress after the interval: \(progressAfterInterval)")
        }
    }

    /// A command that prints nothing still posts `progress` while it runs.
    ///
    /// dotask24 django__django-13964 seq 4000 and django__django-14016 seq
    /// 4945: `runtests.py 2>&1 | tail -6` printed nothing until its end, and
    /// the runCode that awaited it ended as "timed out after 120.0 seconds
    /// with no progress". A live command is not a stalled one: the verb posts
    /// one heartbeat event each ``Execute/heartbeatInterval``, and each one
    /// resets the no-progress window of the run that holds the call.
    @Test("a silent command posts a heartbeat progress event when its interval ends")
    func aSilentCommandPostsAHeartbeat() async throws {
        let heartbeat = try await firstHeartbeat()

        #expect(heartbeat.isWaiting, "the heartbeat never waited on its interval")
        #expect(heartbeat.before.isEmpty, "progress before the interval: \(heartbeat.before)")
        #expect(
            heartbeat.after.count == 1 && heartbeat.after.first?.contains("still running") == true,
            "progress was: \(heartbeat.after)")
    }

    /// A heartbeat names the full command line: no count of characters cuts
    /// it (card ^442p8ys).
    @Test("a heartbeat names a command line of 200 characters whole")
    func aHeartbeatNamesALongCommandWhole() async throws {
        let heartbeat = try await firstHeartbeat(appending: " # " + String(repeating: "x", count: 200))

        #expect(
            heartbeat.after.first?.hasSuffix(CallDescription.firstLine(of: heartbeat.command)) == true,
            "progress was: \(heartbeat.after)")
    }

    /// A heartbeat names the first line of a command of several lines, as
    /// the call description does, and not the whole script.
    @Test("a heartbeat names the first line of a command of several lines")
    func aHeartbeatNamesTheFirstLineOfAScript() async throws {
        let heartbeat = try await firstHeartbeat(appending: "\necho second-line")

        #expect(heartbeat.after.first?.contains("second-line") == false, "progress was: \(heartbeat.after)")
    }

    /// What a held command posted until its first heartbeat event.
    private struct Heartbeat {
        /// The command line of the run.
        let command: String

        /// Tells if the heartbeat waited on its interval.
        let isWaiting: Bool

        /// The progress events before the interval ended.
        let before: [OperationEvent]

        /// The details of the progress events after the interval ended.
        let after: [String]
    }

    /// Runs a held command until its first heartbeat event, then stops it.
    ///
    /// - Parameter suffix: The text after the wait command of the gate, for
    ///   example a shell comment that makes the command line long.
    /// - Returns: The command line and what it posted.
    private func firstHeartbeat(appending suffix: String = "") async throws -> Heartbeat {
        let state = try makeState()
        let clock = GatedClock()
        let verb = makeVerb(over: state, pacedBy: clock)
        return try await withStubRun { run in
            let context = run.context
            let stop = ShellRunner(state: state).canceler(completionToken: context.completionToken)
            let interval = Execute.heartbeatInterval
            let gate = try ShellCommandGate()
            let command = gate.waitCommand + suffix

            return try await Self.callStopped(by: { _ = await stop() }) {
                try await Self.call(verb, ExecuteArguments(command: command), under: context)
            } during: { call in
                try await EventRace.firstOf(
                    { try? await clock.waitForRecordedSleeps(atLeast: 1) }, or: { await call.waitForEnd() })
                let isWaiting = clock.recordedSleeps.contains(interval)
                let before = await recordedOperationEvents(of: run, ofKind: .progress)
                clock.open(sleepsOf: interval)
                try await EventRace.firstOf(
                    { _ = await recordedOperationEvents(of: run, ofKind: .progress, awaiting: 1) },
                    or: { await call.waitForEnd() })
                let after = await recordedOperationEvents(of: run, ofKind: .progress).map(\.detail)
                return Heartbeat(command: command, isWaiting: isWaiting, before: before, after: after)
            }
        }
    }

    /// ``callStopped(by:_:during:)`` stops the call also when a step throws.
    ///
    /// The held command of a test waits on a `ShellCommandGate`, and the
    /// shell runner does not end a command on a cancel. Thus a step that
    /// throws before the stop makes the wait for the answer hang. Here the
    /// call answers at once, thus the test ends on each path, and the count
    /// of stops shows if the stop ran on the throw path. The order is fixed:
    /// the step throws, and then the test reads the count.
    @Test("a held call is stopped when a step throws before the stop")
    func aHeldCallIsStoppedWhenAStepThrows() async throws {
        let stops = OSAllocatedUnfairLock(initialState: 0)

        await #expect(throws: HeldCallStepFailure.self) {
            try await Self.callStopped(by: { stops.withLock { $0 += 1 } }) {
                "answered"
            } during: { (_: EventRace.Watched<String>) async throws -> Void in
                throw HeldCallStepFailure()
            }
        }

        #expect(stops.withLock { $0 } == 1, "the stop did not run on the throw path")
    }

    /// The failure of the step of ``aHeldCallIsStoppedWhenAStepThrows()``.
    private struct HeldCallStepFailure: Error {}

    /// A collection closes when it holds the byte limit, and not only on its
    /// interval. The clock never opens, thus each event but the last one is
    /// a collection the byte limit closed, and each such collection holds at
    /// least the byte limit. The count of events therefore stands between two
    /// and one more than the output divided by the byte limit.
    @Test("a collection that holds the byte limit goes out before its interval ends")
    func aCollectionAtTheByteLimitGoesOut() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state, pacedBy: GatedClock())
        try await withStubRun { run in
            let command =
                "for i in $(seq \(Self.byteLimitLineCount)); do "
                + "printf '%0\(Self.byteLimitLineDigitCount)d\\n' \(Self.byteLimitLineDigit); done"
            let outputByteCount = Self.byteLimitLineCount * Self.byteLimitLineByteCount
            let maximumEventCount = outputByteCount / OutputProgressCollector.collectionByteLimit + 1

            _ = try await Self.call(verb, ExecuteArguments(command: command), under: run.context)

            let progress = await recordedOperationEvents(of: run, ofKind: .progress).map(\.detail)
            #expect(
                (Self.byteLimitMinimumEventCount...maximumEventCount).contains(progress.count),
                "the run posted \(progress.count) progress events")
            #expect(
                Self.count(of: Self.byteLimitLineDigit, in: progress)
                    == Self.byteLimitLineCount * Self.byteLimitLineDigitCount)
        }
    }

    // MARK: - The background run

    /// The verb declares the background mount. With no settle period, a
    /// mounted call answers at once with the pending envelope, and the command
    /// goes on behind it. A short command is the sharpest case: the body could
    /// finish in microseconds, and the call still answers the envelope, never
    /// the report.
    @Test("a mounted execute call with no settle period answers with the pending envelope, and the report settles behind it")
    func aMountedCallWithNoSettlePeriodAnswersWithThePendingEnvelope() async throws {
        let state = try makeState()
        try await withOuterRunContext { context in
            // A settle period of 0 sends the call to the background at once, so that
            // the short command settles behind the pending envelope.
            let engine = ShellRunPlane.mounted(makeVerb(over: state), inheriting: context.settling(within: 0))

            let output = try await engine.call(
                arguments: ExecuteArguments(command: "echo \(Self.inlineMarker)"))

            #expect(PendingRunEnvelope.isRendered(text: output), "answer was: \(output)")
            let envelope = try JSONDecoder().decode(PendingRunEnvelope.self, from: Data(output.utf8))
            let terminal = try await TerminalDetail.settledEvent(of: envelope.completionToken, in: context)
            let report = try Self.report(terminal.detail)
            #expect(report["status"] as? String == CommandStatus.completed.rawValue)
            let lines = try #require(report["output"] as? [String])
            #expect(lines.contains { $0.contains(Self.inlineMarker) }, "output was: \(lines)")
        }
    }

    /// The `wait` argument selected a block window. There is no block window:
    /// the host sets the settle period of a mounted call, so the schema offers
    /// no such choice.
    @Test("the rendered execute schema has no wait argument")
    func theRenderedSchemaHasNoWaitArgument() throws {
        let state = try makeState()

        let schema = try ToolAPIRenderer.jsonSchemaString(for: makeVerb(over: state).parameters)

        #expect(!schema.contains("\"wait\""), "schema was: \(schema)")
    }

    /// A background command is named by `execute` and the first line of its
    /// command, thus the pending sentence says what runs.
    @Test("the call description of a command is execute and its first line")
    func theCallDescriptionNamesTheCommand() throws {
        let verb = makeVerb(over: try makeState())

        #expect(verb.callDescription(for: ExecuteArguments(command: "ls -la\necho done").generatedContent)
            == "execute ls -la")
    }

    /// No count of characters cuts the first line of a call description: a
    /// cut with no source can hide the part that tells two calls apart (the
    /// design of the numbers with no source, 2.28).
    @Test("the call description keeps a first line of 200 characters whole")
    func theCallDescriptionKeepsALongLineWhole() throws {
        let verb = makeVerb(over: try makeState())
        let long = "python -m pytest " + String(repeating: "t", count: 183)

        #expect(verb.callDescription(for: ExecuteArguments(command: long).generatedContent) == "execute " + long)
    }

    /// A standby snippet while a background command runs names the command
    /// and its commandID in the status it asks for, the same description the
    /// pending envelope of the command named.
    @Test("a standby snippet while a background execute runs names the command")
    func aStandbySnippetNamesTheOpenCommand() async throws {
        let state = try makeState()
        let clock = ManualRunClock()
        try await withOuterRunContext(runClock: clock) { context in
            let engine = ShellRunPlane.mounted(makeVerb(over: state), inheriting: context)
            let gate = try ShellCommandGate()
            _ = try await Self.callHeldCommand(engine, command: gate.waitCommand, on: clock, in: context)
            let going = try await ShellRunPlane.backgroundRun(in: context)

            let runCode = MultiTool(registry: MultiTool.Registry(surface: APISurface(entries: []), tools: [:]))
            let output = try await ToolContext.$current.withValue(context) {
                try await runCode.call(arguments: RunCodeArguments(code: "return \"standby\";"))
            }
            _ = await context.cancel(completionToken: going.completionToken)

            let named = CallDescription.of(verb: "execute", text: gate.waitCommand)
            #expect(output.contains("Waiting on \(named) (\(going.completionToken))"), "output was: \(output)")
        }
    }

    /// The pending `next` of a mounted background command names the command
    /// and the commandID, and asks for a status (task `^1dzf1za`).
    @Test("the pending next of a background execute names the command and the commandID")
    func thePendingNextNamesTheCommand() async throws {
        let state = try makeState()
        let clock = ManualRunClock()
        try await withOuterRunContext(runClock: clock) { context in
            let engine = ShellRunPlane.mounted(makeVerb(over: state), inheriting: context)
            let gate = try ShellCommandGate()

            let output = try await Self.callHeldCommand(engine, command: gate.waitCommand, on: clock, in: context)
            let going = try await ShellRunPlane.backgroundRun(in: context)
            _ = await context.cancel(completionToken: going.completionToken)

            let envelope = try JSONDecoder().decode(PendingRunEnvelope.self, from: Data(output.utf8))
            let named = CallDescription.of(verb: "execute", text: gate.waitCommand)
            #expect(envelope.next.contains(named), "next was: \(envelope.next)")
            #expect(envelope.next.contains(going.completionToken), "next was: \(envelope.next)")
            #expect(envelope.next.contains("Waiting on"), "next was: \(envelope.next)")
        }
    }

    /// The description of the verb tells the model the same thing about a
    /// pending command that the pending sentence tells it (task `^1dzf1za`).
    @Test("the execute description carries the shared pending text")
    func theDescriptionCarriesTheSharedPendingText() throws {
        let description = makeVerb(over: try makeState()).description

        #expect(description.contains(PendingRunEnvelope.pendingWorkInstruction))
    }

    /// The verb never blocks on its command past its settle period: the call
    /// hands back the run's identifier, and the builtins read the run from
    /// there.
    ///
    /// The command waits on a `ShellCommandGate` that the test never opens,
    /// thus the command cannot end while the test runs. A call that returned
    /// at all did not block on it, and the run still stands on the run plane.
    /// A call that blocks makes the test hang.
    ///
    /// The settle period waits on a `ManualRunClock`. The test moves that
    /// clock past the settle period after the timer of the call waits on it
    /// (``callPastSettlePeriod(on:grace:timers:_:)``), thus no real time
    /// passes.
    @Test("a mounted call answers with the run identifier and does not block")
    func aMountedCallAnswersWithTheIdentifierAndDoesNotBlock() async throws {
        let state = try makeState()
        let clock = ManualRunClock()
        try await withOuterRunContext(runClock: clock) { context in
            let engine = ShellRunPlane.mounted(makeVerb(over: state), inheriting: context)
            let gate = try ShellCommandGate()

            let output = try await Self.callHeldCommand(engine, command: gate.waitCommand, on: clock, in: context)

            let going = try await ShellRunPlane.backgroundRun(in: context)

            #expect(
                output.contains(going.completionToken),
                "the answer carries no run identifier: \(output)")

            // Awaited rather than deferred into a task of its own: an unstructured
            // task started at the end of a test need never run, and the command
            // this one stops never ends by itself.
            _ = await context.cancel(completionToken: going.completionToken)
        }
    }

    /// eventplan.md § "Processes and tasks stay different kinds": an OS
    /// process group is a `RunKind.process`, and never a `.swiftTask`.
    @Test("a background run stands in the run plane under RunKind.process")
    func aBackgroundRunStandsInTheRunPlaneAsAProcess() async throws {
        let state = try makeState()
        let clock = ManualRunClock()
        try await withOuterRunContext(runClock: clock) { context in
            let engine = ShellRunPlane.mounted(makeVerb(over: state), inheriting: context)
            let gate = try ShellCommandGate()

            _ = try await Self.callHeldCommand(engine, command: gate.waitCommand, on: clock, in: context)

            let going = try await ShellRunPlane.backgroundRun(in: context)

            #expect(going.kind == .process)
            // The record is written by the run body, which can start after the
            // call already answered its envelope; one read here is a race, not a
            // check. The runner records the command before it registers the pid,
            // and `groupToCancel` returns only after the registration (or after the
            // end of the command). Thus the wait is an event, and the record
            // stands after it.
            _ = await state.groupToCancel(commandID: going.completionToken)
            #expect(
                await state.record(commandID: going.completionToken) != nil,
                "the store holds no record of the run")

            // Awaited rather than deferred into a task of its own — see the reason
            // in the test above.
            _ = await context.cancel(completionToken: going.completionToken)
        }
    }

    /// eventplan.md § "Processes and tasks stay different kinds":
    /// `killpg(SIGKILL)` is authoritative, thus the honest outcome is
    /// `.stopped` and never `.cancelled`.
    @Test("cancel of a background run reports .stopped")
    func cancelOfABackgroundRunReportsStopped() async throws {
        let state = try makeState()
        let clock = ManualRunClock()
        try await withOuterRunContext(runClock: clock) { context in
            let engine = ShellRunPlane.mounted(makeVerb(over: state), inheriting: context)
            let gate = try ShellCommandGate()

            _ = try await Self.callHeldCommand(engine, command: gate.waitCommand, on: clock, in: context)
            let going = try await ShellRunPlane.backgroundRun(in: context)

            let outcome = await context.cancel(completionToken: going.completionToken)

            #expect(outcome == .reported(.stopped))
            #expect(await state.record(commandID: going.completionToken)?.status == .killed)
        }
    }

    /// The free tokens of the overlong run.
    private static let budgetTokens = 2_000

    /// How many lines the overlong command writes. It is the number of lines
    /// the tail of a report holds, thus every line of the output goes into
    /// the report before the budget cuts it.
    private static let overlongLineCount = 32

    /// The length of one line of the overlong command. The lines together are
    /// longer than ``budgetTokens``.
    private static let overlongLineLength = 100

    /// Router commit f3b72f5 removed its tail cut of a run's `detail`, and the
    /// detail comes back to the model as mail. The tail of the report holds a
    /// fixed count of lines, but a line has no length limit. Thus the report
    /// fits in the budget of the host, and the `commandID` stays, so the model
    /// can still read the rest with `getLines`.
    @Test("the mail of a background run with too much output fits in the budget and keeps the commandID")
    func anOverlongBackgroundRunGivesAMailWithinTheBudget() async throws {
        let command =
            "for i in $(seq \(Self.overlongLineCount)); do printf '%0\(Self.overlongLineLength)d\\n' 0; done"

        let terminal = try await settledMail(
            of: makeVerb(over: try makeState()), calledWith: ExecuteArguments(command: command),
            budget: .units(Self.budgetTokens))

        let shown = try #require(shownPart(of: terminal.detail), "the mail was: \(terminal.detail)")
        #expect(shown.contains(terminal.correlationID))
        #expect(terminal.detail.contains("Call getLines with the commandID \(terminal.correlationID)"))
        #expect(terminal.detail.utf16.count <= Self.budgetTokens)
    }

    // MARK: - The corrective answers

    @Test("a blank command answers with a correction and runs nothing")
    func aBlankCommandAnswersWithACorrection() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        try await withOuterRunContext { context in
            let output = try await Self.call(verb, ExecuteArguments(command: "   "), under: context)

            #expect(try Self.report(output)["correction"] as? String != nil, "answer was: \(output)")
            #expect(await state.listCommands().isEmpty)
        }
    }

    @Test("an environment that is not a JSON object of strings answers with a correction")
    func anUnparsableEnvironmentAnswersWithACorrection() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        try await withOuterRunContext { context in
            let output = try await Self.call(
                verb,
                ExecuteArguments(command: "echo \(Self.inlineMarker)", environment: "not-json"),
                under: context)

            #expect(try Self.report(output)["correction"] as? String != nil, "answer was: \(output)")
            #expect(await state.listCommands().isEmpty)
        }
    }

    // MARK: - The bare session

    /// A constituent verb is a plain `FoundationModels.Tool`, and it works on
    /// a bare `LanguageModelSession` with no Router. With no ambient context
    /// the verb mints the `commandID` itself, runs the command to completion
    /// and answers with the report; the store records the run under that id,
    /// so `tools.shell.getLines` reads it back as usual.
    @Test("a call with no session runs the command to completion and answers with the report")
    func aCallWithNoSessionRunsToCompletionAndAnswersWithTheReport() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)

        let output = try await verb.call(
            arguments: ExecuteArguments(command: "printf '%s' \(Self.inlineMarker)"))
        let report = try Self.report(output)

        #expect(report["status"] as? String == CommandStatus.completed.rawValue)
        #expect(report["exitCode"] as? Int == Self.successExitCode)
        let commandID = try #require(report["commandID"] as? String)
        #expect(!commandID.isEmpty, "the report carries no run identifier: \(output)")
        let lines = try #require(report["output"] as? [String])
        #expect(lines.contains { $0.contains(Self.inlineMarker) }, "output was: \(lines)")

        let stored = try await GetLines(state: state)
            .call(arguments: GetLinesArguments(commandID: commandID))
        #expect(stored.commandID == commandID)
        #expect(
            stored.lines.contains { $0.contains(Self.inlineMarker) },
            "getLines read: \(stored.lines)")
    }

    // MARK: - The fields of the report

    /// How many lines the command of the field test writes. More than the
    /// tail of a report holds, thus the count of stored lines and the count
    /// of lines the report carries differ.
    private static let reportFieldLineCount = 40

    /// Task `^pnqab9e`: `lines` of an execute result is an array of line
    /// texts, as in `tools.shell.getLines` and `tools.files.read`, and not a
    /// count. It is the same tail as `output`, and `lineCount` holds the count
    /// of stored lines.
    @Test("lines of the report is the output tail and lineCount is the count of stored lines")
    func linesIsTheOutputTailAndLineCountIsTheStoredCount() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)

        let output = try await verb.call(
            arguments: ExecuteArguments(command: "seq \(Self.reportFieldLineCount)"))
        let report = try Self.report(output)

        let tail = try #require(report["output"] as? [String])
        let lines = try #require(report["lines"] as? [String], "lines was: \(report["lines"] ?? "absent")")
        #expect(lines == tail)
        #expect(lines.last == "\(Self.reportFieldLineCount): \(Self.reportFieldLineCount)")
        #expect(report["lineCount"] as? Int == Self.reportFieldLineCount)
        let commandID = try #require(report["commandID"] as? String)
        let stored = try await Self.storedLines(of: commandID, in: state)
        #expect(stored.count == Self.reportFieldLineCount)
    }

    // MARK: - The default working directory

    /// UPSTREAM_ASKS.md Ask 6: a call that omits `workingDirectory` runs in
    /// the default the capability was built with, and not in the current
    /// directory of this process. The default is a temporary directory, thus
    /// it cannot be the process directory by accident. A bare call, with no
    /// session: the report is the whole answer.
    @Test("execute with no workingDirectory runs in the default of the capability")
    func executeWithNoWorkingDirectoryRunsInTheCapabilityDefault() async throws {
        let root = try scratch.makeDirectory(prefix: Self.testDirectoryNamePrefix)
        let verb = try ShellExecuteVerb.configured(
            in: makeCapability(defaultWorkingDirectory: root))

        let output = try await verb.call(
            arguments: ExecuteArguments(command: Self.printWorkingDirectoryCommand))
        let report = try Self.report(output)

        #expect(report["status"] as? String == CommandStatus.completed.rawValue)
        let lines = try #require(report["output"] as? [String])
        // Each line of the report carries its line number in front of the
        // text, thus the test reads the end of the line.
        let expected = resolvedPath(root.path)
        #expect(
            lines.contains { $0.hasSuffix(expected) }, "pwd printed \(lines); expected \(expected)")
    }

    // MARK: - The limit of the system on the arguments and the environment

    /// The verb has no limit of its own on the length of a command: the system
    /// owns that limit.
    @Test("a command of half the limit of the system runs")
    func aCommandOfHalfTheLimitOfTheSystemRuns() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        try await withOuterRunContext { context in
            let output = try await Self.call(
                verb,
                ExecuteArguments(command: Self.command(ofByteCount: Self.systemArgumentLimit / 2)),
                under: context)
            let report = try Self.report(output)

            #expect(report["status"] as? String == CommandStatus.completed.rawValue)
            let lines = try #require(report["output"] as? [String])
            #expect(lines.contains { $0.contains(Self.inlineMarker) }, "output was: \(lines)")
        }
    }

    @Test("a command that the system refuses for its length answers with a correction")
    func aCommandThatTheSystemRefusesForItsLengthAnswersWithACorrection() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        let byteCount = Self.systemArgumentLimit
        try await withOuterRunContext { context in
            let output = try await Self.call(
                verb, ExecuteArguments(command: Self.command(ofByteCount: byteCount)), under: context)

            let message = try #require(try Self.report(output)["correction"] as? String)
            #expect(message.contains("The command is \(byteCount) UTF-8 bytes"), "message was: \(message)")
            #expect(message.contains("fit in \(Self.systemArgumentLimit) bytes"), "message was: \(message)")
            #expect(await state.listCommands().isEmpty)
        }
    }

    /// The call had no event before the refusal, thus no reader waits for an
    /// end.
    @Test("a refused command under a bound context posts no event")
    func aRefusedCommandPostsNoEvent() async throws {
        let verb = makeVerb(over: try makeState())
        try await withStubRun { run in
            _ = try await Self.call(
                verb, ExecuteArguments(command: Self.command(ofByteCount: Self.systemArgumentLimit)),
                under: run.context)

            #expect(await recordedOperationEvents(of: run).isEmpty)
        }
    }

    /// The pending envelope told the session that the run started, thus the
    /// session must see its end.
    @Test("a refused command of a background run ends the run one time, with the correction")
    func aRefusedBackgroundCommandEndsItsRunOneTime() async throws {
        let state = try makeState()
        try await withStubRun { run in
            let engine = ShellRunPlane.mounted(makeVerb(over: state), inheriting: run.context.settling(within: 0))

            let output = try await engine.call(
                arguments: ExecuteArguments(command: Self.command(ofByteCount: Self.systemArgumentLimit)))

            let token = try JSONDecoder().decode(PendingRunEnvelope.self, from: Data(output.utf8)).completionToken
            let terminal = try await TerminalDetail.settledEvent(of: token, in: run.context)
            #expect(try Self.report(terminal.detail)["correction"] as? String != nil)
            let ends = await recordedOperationEvents(
                of: run, ofKind: .completed, correlatedTo: [token], awaiting: Self.terminalEventCount)
            #expect(ends.count == Self.terminalEventCount)
            #expect(await state.listCommands().isEmpty)
        }
    }

    /// A host that learned the token of the run from the session waits for the
    /// marker.
    @Test("a host stream gets the one marker of a refused command")
    func aHostStreamGetsTheMarkerOfARefusedCommand() async throws {
        let stream = ShellOutputChunkStream()
        let verb = try makeVerb(teeing: stream)
        try await withOuterRunContext { context in
            _ = try await Self.call(
                verb, ExecuteArguments(command: Self.command(ofByteCount: Self.systemArgumentLimit)), under: context)

            let events = await Self.events(of: stream)
            #expect(events.map(\.commandID) == [context.completionToken])
            #expect(events.map(\.kind) == [.completed])
        }
    }

    /// The environment alone is too long here, thus a shorter command corrects
    /// nothing.
    @Test("a short command with an environment that is too long names the environment in the correction")
    func aShortCommandWithALargeEnvironmentNamesTheEnvironment() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        let command = "echo hi"
        let value = String(repeating: "v", count: Self.systemArgumentLimit)
        try await withOuterRunContext { context in
            let output = try await Self.call(
                verb,
                ExecuteArguments(command: command, environment: Self.environmentJSON(valueLiteral: value)),
                under: context)

            let message = try #require(try Self.report(output)["correction"] as? String)
            let environmentByteCount = Self.environmentVariableName.utf8.count + value.utf8.count
            #expect(
                message.contains(
                    "The command is \(command.utf8.count) UTF-8 bytes and its extra environment is "
                        + "\(environmentByteCount) bytes"))
            #expect(message.contains("give a smaller environment"))
            #expect(await state.listCommands().isEmpty)
        }
    }

    /// The limit is for the arguments AND the environment together. Each of the
    /// two fits alone here, and the two together do not fit.
    @Test("a command that fits only with no extra environment answers with a correction")
    func aCommandThatDoesNotFitWithItsEnvironmentAnswersWithACorrection() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        let byteCount = Self.systemArgumentLimit / 2
        let value = String(repeating: "v", count: byteCount)
        try await withOuterRunContext { context in
            let output = try await Self.call(
                verb,
                ExecuteArguments(
                    command: Self.command(ofByteCount: byteCount),
                    environment: Self.environmentJSON(valueLiteral: value)),
                under: context)

            let message = try #require(try Self.report(output)["correction"] as? String)
            let environmentByteCount = Self.environmentVariableName.utf8.count + byteCount
            #expect(
                message.contains("its extra environment is \(environmentByteCount) bytes"),
                "message was: \(message)")
            #expect(message.contains("fit in \(Self.systemArgumentLimit) bytes"), "message was: \(message)")
        }
    }

    /// The verb has no limit of its own on the length of a value. The old limit
    /// was 1024 bytes.
    @Test("a long environment value goes to the command as it is")
    func aLongEnvironmentValueGoesToTheCommand() async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        let byteCount = 5000
        try await withOuterRunContext { context in
            let output = try await Self.call(
                verb,
                ExecuteArguments(
                    command: "echo ${#\(Self.environmentVariableName)}",
                    environment: Self.environmentJSON(valueLiteral: String(repeating: "a", count: byteCount))),
                under: context)

            let lines = try #require(try Self.report(output)["output"] as? [String])
            #expect(lines == ["1: \(byteCount)"])
        }
    }

    // MARK: - The environment values that the verb refuses

    /// A null byte inside a value truncates it at the `execve` boundary, where
    /// each entry is a NUL-terminated C string.
    @Test("an environment value holding a null byte answers with a correction")
    func anEnvironmentValueHoldingANullByteAnswersWithACorrection() async throws {
        let message = try await refusal(forEnvironmentValueLiteral: "a\\u0000b")

        #expect(message.contains("holds a null byte"), "message was: \(message)")
    }

    @Test("an environment value holding a line feed answers with a correction")
    func anEnvironmentValueHoldingALineFeedAnswersWithACorrection() async throws {
        let message = try await refusal(forEnvironmentValueLiteral: "a\\nb")

        #expect(
            message.contains("holds a carriage return or a line feed"), "message was: \(message)")
    }

    @Test("an environment value holding a carriage return answers with a correction")
    func anEnvironmentValueHoldingACarriageReturnAnswersWithACorrection() async throws {
        let message = try await refusal(forEnvironmentValueLiteral: "a\\rb")

        #expect(
            message.contains("holds a carriage return or a line feed"), "message was: \(message)")
    }

    /// Swift reads a CR LF pair as ONE grapheme cluster, which equals neither
    /// `"\r"` nor `"\n"`, so a search for either Character passes this value
    /// through. The check reads the UTF-8 bytes for that reason.
    @Test("an environment value holding a CR LF pair answers with a correction")
    func anEnvironmentValueHoldingACarriageReturnLineFeedPairAnswersWithACorrection() async throws {
        let message = try await refusal(forEnvironmentValueLiteral: "a\\r\\nb")

        #expect(
            message.contains("holds a carriage return or a line feed"), "message was: \(message)")
    }

    // MARK: - A cancel of a call that starts no command

    /// Calls that start no command: each refusal of the verb, and a spawn that
    /// throws.
    static let callsWithNoCommand = [
        ExecuteArguments(command: " "),
        ExecuteArguments(command: String(repeating: "a", count: systemArgumentLimit + 1)),
        ExecuteArguments(command: "true", environment: "not an object"),
        ExecuteArguments(command: "true", environment: #"{"NAME": "a\nb"}"#),
        ExecuteArguments(command: "true", workingDirectory: "/absent-\(UUID().uuidString)"),
    ]

    /// A cancel waits for the process of its run, thus the store must know the
    /// end of each call that starts no process.
    ///
    /// The order is fixed, and no run can hang. The cancel waits before the
    /// call, or it starts after the call. Then the test registers a group that
    /// sends nothing. A cancel that still waits gets that group, and the check
    /// fails.
    @Test("a cancel of a call that starts no command ends, before and after the call",
        arguments: callsWithNoCommand.indices, [true, false])
    func aCancelOfACallWithNoCommandEnds(index: Int, cancelsFirst: Bool) async throws {
        let state = try makeState()
        let verb = makeVerb(over: state)
        try await withStubRun { run in
            let token = run.context.completionToken
            var cancel = cancelsFirst ? await state.waitingCancel(of: token) : nil

            _ = try? await Self.call(verb, Self.callsWithNoCommand[index], under: run.context)
            if cancel == nil { cancel = await state.waitingCancel(of: token) }
            await state.registerProcess(
                commandID: token, group: ProcessGroupKill(pid: getpid(), signal: { _ in }))

            let group = await cancel?.value
            #expect(group == nil, "the cancel waited for a process that never comes")
        }
    }
}

extension ShellState {
    /// Starts the wait of a cancel for the process of a run. When the function
    /// returns, the wait is in the store, or the cancel has its answer.
    ///
    /// - Parameter commandID: The completion token of the run.
    /// - Returns: The task of the wait, with the process group to kill.
    fileprivate func waitingCancel(of commandID: String) -> Task<ProcessGroupKill?, Never> {
        Task.immediate { await self.groupToCancel(commandID: commandID) }
    }
}
