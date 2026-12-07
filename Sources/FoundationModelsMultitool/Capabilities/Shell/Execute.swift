// `Execute` — the `tools.shell.execute` verb.
//
// A behavioral port of `../FoundationModelsShelltool/Sources/ShellTool/
// Operations/ExecuteCommand.swift`. The sibling is an `@Operation` that takes a
// `ShellContext`, races a deadline of its own and supervises its own backgrounding;
// this package has none of those, thus the verb is a plain
// `FoundationModels.Tool` and the shared background engine of
// FoundationModelsExtras owns the tracking, the work bound and the cancel.
//
// eventplan.md § "Consolidation of the siblings": "consolidation is promotion,
// not construction", and "Background supervision moves to the shared engine". So
// this file holds the shape of one request and the shape of one answer, and it
// holds no supervisor.
//
// **This verb is the RUN plane. Its two siblings are the content plane.**
// `tools.shell.getLines` and `tools.shell.grepHistory` read what a run wrote;
// this verb starts one. The join between the two planes is one string:
// eventplan.md states that "the `commandID` of a shell run is its
// `correlationID` is its `completionToken` — one string, two planes." Mounted
// under Router, this verb reads that string out of the ambient `ToolContext` at
// the start of the call, thus a run is reachable under the same identifier from
// the store, from the event stream and from the run plane. On a bare
// `LanguageModelSession` there is no context, so the verb mints the string
// itself: the store records the run under it, and no run-plane entry exists.
//
// **This verb has no gate on a command.** It asks no permission question, it
// prompts nobody, and it keeps no remembered answer. The command runs as
// `/bin/sh -c` with the rights of the user of this process, with no
// confinement. A host that must not give a shell does not register this
// capability: in the `sandboxed` tool mode the builder refuses it.
//
// **The background is a declaration of the verb, and never a choice of the
// call.** A command can run for hours, so the verb declares the background
// mount through `BackgroundTool`. A mounted call waits for the settle period
// that the host configured (`ToolMount.defaultInlineSettleGrace` when the host
// set none). A command that ends in that time answers with its report, the same
// as a synchronous call. Only a command that runs longer answers with the
// pending envelope, and its report comes back later as mail. There is no
// argument that selects the wait, because the host owns it. The verb never tracks a run
// itself — `RunPlane.start` is SPI of FoundationModelsExtras, and no code here
// names it. It DECLARES what kind of run this is and how to stop one, and the engine
// tracks it on those terms. See the extension below.
//
// **The answer is `String`, and its two siblings answer a `@Generable` value.**
// That is the rule of `ToolMounting` in FoundationModelsExtras rather than a
// preference:
// `ToolMounting.makeWrapped` gives `BackgroundToolRunner` to a `String`-output tool
// that declares the background, and `ContextBindingTool` — which never reaches
// the run plane — to every tool with another output. A verb that must reach the
// run plane therefore has one available output type. The answer is rendered
// through `ResultRenderer`, exactly as `runCode` renders its own, thus the model
// reads one format for both. A snippet does not read that text: the verb is a
// `SnippetOutputShaping` tool, so an inner `tools.shell.execute` call gives the
// snippet an object (`commandID`, `exitCode`, `durationMs`, `lineCount`, and the
// output tail as both `output` and `lines`).
// An inner call runs to completion and never gives the snippet a pending
// object, whatever the settle period (`RunToCompletionInnerTool`, task
// `^6nnykct`).
//
// A request the verb cannot make stays IN BAND, as a `correction`. It is never
// thrown: a blank command, a command over the length cap, an environment that
// is not a JSON object of strings, and an environment value the verb refuses
// are each a mistake the model corrects inside the same answer. A thrown error
// would end the answer instead.
//
// **The cap on the length of a command and the cap on the length of an
// environment value stand HERE.** `ShellRunner.run(_:)` states that they belong
// to this verb and that the runner takes input this verb already examined. Each
// is measured in UTF-8 BYTES rather than in characters, because what the caps
// stand in front of is `E2BIG` from `posix_spawn`, and the kernel counts the
// bytes of the argv and envp block. UTF-8 text runs up to four times longer in
// bytes than in grapheme clusters, so a count of characters would let a command
// through that the spawn then refuses.

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The arguments of `tools.shell.execute`: what to run, where, under what
/// environment, and for how long.
@Generable
struct ExecuteArguments {

    /// The command line that goes to `sh -c`.
    @Guide(description: "The shell command to run.")
    var command: String

    /// The time limit on the wall clock in seconds, or `nil` for no limit.
    @Guide(
        description:
            "Seconds before the command and every process it started are killed. Omit it for no "
            + "limit.")
    var timeout: Int?

    /// The directory the command runs in, or `nil` for the default working
    /// directory of the runner — the session root a host gave the capability —
    /// and, when the runner has no default, the current directory of this
    /// process.
    ///
    /// The `@Guide` text below names the session and not the process on
    /// purpose. The model cannot see the directory of the host process —
    /// UPSTREAM_ASKS.md Ask 6.
    @Guide(
        description:
            "The directory the command runs in. Omit it to run in the session's working "
            + "directory; a relative path resolves against that directory.")
    var workingDirectory: String?

    /// The extra environment variables as JSON text, or `nil` for none.
    @Guide(
        description:
            "Extra environment variables, as a JSON object of string values — for example "
            + "'{\"KEY\":\"value\"}'. They stand on top of the environment this process holds. "
            + "Omit it to add none.")
    var environment: String?
}

// MARK: - What kind of run this is, and how to stop one

extension Execute: BackgroundTool {

    /// The mount every `execute` call carries, which stands over the mount of
    /// whatever composed this verb: the background.
    ///
    /// **A declared mount is the only way a call of this verb reaches the
    /// background.** `ToolMounting.makeWrapped` picks `BackgroundToolRunner` on the
    /// mount's mode alone. `ToolMounting` states that a declared mount wins
    /// over the composition site, and this is that declaration. It applies to
    /// a call that a session mounts. An inner `tools.*` call of a snippet does
    /// not reach the background: `RunToCompletionInnerTool` keeps the timeout
    /// of this mount and changes its mode to `.runToCompletion`, so a snippet
    /// that awaits the call gets the report (task `^6nnykct`). Each mounted
    /// call waits for the settle period of the host: the verb states no
    /// `inlineSettleGrace` of its own, so the default of `BackgroundTool`
    /// reads the configured value.
    /// A command that ends in that time answers with its report. Only a
    /// command that runs longer answers with the pending envelope, and goes on
    /// behind it.
    ///
    /// The work clock is deliberately absent. A shell run already carries its
    /// own hard limit — the `timeout` argument, which `ShellRunner` arms as a
    /// timer that kills the process group — so a second work clock in the
    /// engine would be a second authority over the same question, firing on
    /// its own schedule.
    var mount: ToolMount? {
        ToolMount(mode: .background, timeout: nil)
    }

    /// What kind of work a background `execute` call is: an OS process group.
    ///
    /// eventplan.md § "Processes and tasks stay different kinds" keeps this
    /// distinction mandatory. A `.swiftTask` is cancelled cooperatively and
    /// reports `.cancelled`; a `.process` dies by `killpg(SIGKILL)`, which is
    /// authoritative, and reports `.stopped`. The canceler below carries that
    /// half of the contract, and this property carries the declaration of it.
    var runKind: RunKind { .process }

    /// The canceler the engine tracks beside the run body: the one that kills
    /// the process group of the child and reports `.stopped`.
    ///
    /// It is `ShellRunner.canceler(completionToken:)` and nothing else. That
    /// closure was written as this canceler — its own doc comment says it is
    /// "the closure that
    /// `RunPlane.start(tool:op:kind:completionToken:canceler:body:)` takes
    /// beside the run body" — and it holds no pid of its own, reading the process group out of
    /// the store at the moment it runs. A second copy of that reading here
    /// could signal a group the store already gave up.
    ///
    /// The runner is built over this verb's own store rather than reusing the
    /// configured one, because the canceler reads the store and touches nothing
    /// else of the runner: no registry and no output stream reach it.
    ///
    /// - Parameter completionToken: The completion token of the run to stop.
    /// - Returns: The canceler of that run.
    func canceler(
        forCompletionToken completionToken: String
    ) -> (@Sendable () async -> OperationOutcome)? {
        ShellRunner(state: runner.state).canceler(completionToken: completionToken)
    }

    /// The description the pending envelope of a background command names
    /// the call by: `execute` and the first line of the command, cut short.
    ///
    /// The `next` sentence is the default of FoundationModelsExtras, which
    /// names this description and the commandID — the completion token, the
    /// string the mail of the settled run names it by — and asks for a
    /// plain-text status when no other work is left (task `^1dzf1za`). It
    /// sends the model to no `wait` tool and to no `tools.shell.getLines`: a
    /// wait inside a submission holds the model for every session on it, and
    /// Router delivers the terminal event of the run to the session as mail
    /// (`generation-queue.md` §5.5 rule 1).
    ///
    /// - Parameter arguments: The arguments of the call.
    /// - Returns: The description, or `nil` when the call holds no command.
    func callDescription(for arguments: GeneratedContent) -> String? {
        CallDescription.string("command", of: arguments).map { CallDescription.of(verb: name, text: $0) }
    }
}

// MARK: - The value a snippet gets

extension Execute: SnippetOutputShaping {

    /// The value an inner `tools.shell.execute` call gives a snippet: the
    /// report as an object, or a correction as an object. An inner call runs
    /// to completion, so the report is the report of a command that ended
    /// (see `RunToCompletionInnerTool`).
    ///
    /// The report text is capped by `ResultRenderer`, and a cut text is not
    /// JSON. The sorted keys put `commandID` first, thus a cut keeps it, and
    /// the fields are then read again from the store, where the whole run
    /// lives. So a snippet gets an object for every run, however long its
    /// output is.
    ///
    /// - Parameter output: The text the call gave.
    /// - Returns: The value for the snippet.
    func snippetValue(ofOutput output: String) async -> InterpreterValue {
        if let decoded = try? JSONDecoder().decode(InterpreterValue.self, from: Data(output.utf8)),
            case .object(var fields) = decoded
        {
            if case .string(let commandID)? = fields[Self.commandIDField] {
                fields[Self.wholeOutputField] = await Self.wholeOutput(of: commandID, in: runner.state)
            }
            return .object(fields)
        }
        guard let commandID = Self.leadingCommandID(in: output) else {
            return .string(output)
        }
        var fields = await Self.reportFields(of: commandID, in: runner.state)
        fields[Self.wholeOutputField] = await Self.wholeOutput(of: commandID, in: runner.state)
        return .object(fields)
    }

    /// The hidden field that carries the whole stored output of a run to the
    /// snippet. The shell shape of the bindings moves it out of the fields a
    /// report serializes, and `r.output` and `r.lines` read it (checked24
    /// django__django-13710: `r.output.filter(l => /^FAIL:/.test(l))` on a
    /// 32-line tail found nothing, and the model ran the suite again 9 times).
    /// Inside a snippet a value costs no tokens; only what it returns is
    /// rendered and capped.
    static let wholeOutputField = "__wholeOutput"

    /// The most lines ``wholeOutputField`` carries: the last ones, when a run
    /// printed more.
    static let maximumSnippetLines = 20_000

    /// The texts of the last ``maximumSnippetLines`` stored lines of a run,
    /// without line numbers.
    ///
    /// - Parameters:
    ///   - completionToken: The completion token of the run.
    ///   - state: The store the run recorded into.
    /// - Returns: The texts, as an array.
    static func wholeOutput(of completionToken: String, in state: ShellState) async -> InterpreterValue {
        let stored = (try? await state.getLines(commandID: completionToken)) ?? []
        return .array(stored.suffix(maximumSnippetLines).map { .string($0.text) })
    }

    /// The name of the field that holds the identifier of a run.
    static let commandIDField = "commandID"

    /// The `commandID` at the start of a rendered report, or `nil`.
    ///
    /// - Parameter output: The rendered report, maybe cut.
    /// - Returns: The identifier of the run.
    private static func leadingCommandID(in output: String) -> String? {
        let prefix = "{\"\(commandIDField)\":\""
        guard output.hasPrefix(prefix) else { return nil }
        let rest = output.dropFirst(prefix.count)
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let commandID = String(rest[..<end])
        return commandID.isEmpty ? nil : commandID
    }
}

// MARK: - Running one command

extension Execute {

    /// How many trailing stored lines the answer echoes back, so that the
    /// ordinary "run a command, read its tail" case takes one round trip. The
    /// whole output stays in the store, where `tools.shell.getLines` reads it.
    private static let tailLineCount = 32

    /// The exit code of a command that ended with success.
    private static let successExitCode = 0

    /// Runs one command and answers with the report of the run. Mounted, the
    /// engine gives this report to the caller when the command ends inside the
    /// settle period. Otherwise it gives the pending envelope, and delivers
    /// this report as the terminal detail when the command ends.
    ///
    /// **The ambient context is read one time, at the start.** eventplan.md
    /// § "The ambient context" makes that rule mandatory: work that inherits
    /// no task local sees none, so a verb that read `ToolContext.current` again
    /// after an `await` would find `nil` exactly on the path this verb exists
    /// to serve. The value captured here is what every later post and every
    /// later identifier comes from.
    ///
    /// **There are two paths, and the ambient context decides between them.**
    /// Mounted under Router, the engine parks the run, the caller gets the
    /// report or, after the settle period, the pending envelope, and the
    /// `commandID` is the completion token the context carries. On a bare `LanguageModelSession` there is no
    /// context: the verb mints the `commandID` itself, runs the command to
    /// completion and returns the report — the same text the terminal detail
    /// carries when mounted. Every post through the absent context is a no-op.
    ///
    /// - Parameter arguments: What to run, and how.
    /// - Returns: The rendered report: the run's identifier, its status and the
    ///   tail of its output; or the correction that says why nothing ran.
    /// - Throws: What `ShellRunner.run(_:)` throws for a child that never
    ///   started, and what the pipeline of the output throws in the middle of a
    ///   run. A request this verb refuses does not reach it.
    func call(arguments: ExecuteArguments) async throws -> String {
        let context = ToolContext.current
        let commandID = context?.completionToken ?? RunPlane.makeCompletionToken()
        // The one way out of the call. The store must know the end of each call:
        // a cancel waits for the process of its run (`ShellState.callEnded`).
        let answer: Result<String, any Error>
        do {
            answer = .success(try await run(arguments, as: commandID, in: context))
        } catch {
            answer = .failure(error)
        }
        await runner.state.callEnded(commandID: commandID)
        return try answer.get()
    }

    /// Examines the arguments of one call, and runs its command.
    ///
    /// - Parameters:
    ///   - arguments: What to run, and how.
    ///   - commandID: The completion token of the call.
    ///   - context: The session context captured at the start of the call, or
    ///     `nil` on a bare session.
    /// - Returns: The rendered report, or the correction.
    /// - Throws: What `ShellRunner.run(_:)` throws.
    private func run(
        _ arguments: ExecuteArguments, as commandID: String, in context: ToolContext?
    ) async throws -> String {
        if arguments.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Self.corrected(Self.blankCommandCorrection)
        }

        let commandByteCount = arguments.command.utf8.count
        if commandByteCount > Self.maximumCommandLengthBytes {
            return Self.corrected(Self.commandTooLongCorrection(measuring: commandByteCount))
        }

        let environment: [String: String]
        switch Self.parsedEnvironment(arguments.environment) {
        case .parsed(let parsed):
            environment = parsed
        case .invalid(let message):
            return Self.corrected(message)
        }

        if let refusal = Self.environmentRefusal(in: environment) {
            return Self.corrected(refusal)
        }

        // noqueue24 django__django-14534: `workingDirectory: "repo"` with the
        // root named `repo` meant the root, not `…/repo/repo`.
        var workingDirectory = arguments.workingDirectory
        var note: String?
        if let requested = workingDirectory,
            ShellRunner.namesRootItself(requested, defaultWorkingDirectory: runner.defaultWorkingDirectory)
        {
            workingDirectory = nil
            note = Self.rootItselfNote(requested)
        }

        let request = ShellRunner.Request(
            command: arguments.command,
            completionToken: commandID,
            workingDirectory: workingDirectory,
            environment: environment,
            timeout: arguments.timeout.map { .seconds($0) }
        )

        return try await report(of: request, in: context, note: note)
    }

    /// The name of the report field that holds a note on how the call was read.
    static let noteField = "note"

    /// The note of a call whose `workingDirectory` named the root itself.
    ///
    /// - Parameter requested: The directory the call named.
    /// - Returns: The note.
    static func rootItselfNote(_ requested: String) -> String {
        "workingDirectory \"\(requested)\" is not a folder in the root; it is the name of the root itself, "
            + "so the command ran in the root."
    }

    /// Runs `request` to its end, reporting output as it arrives, and answers
    /// with the report of the run.
    ///
    /// The live view of the output is the reason this verb has progress to
    /// post at all: `ShellRunner` tees each raw chunk into the streams it is
    /// given, before the line buffer sees it, and one task here drains the
    /// stream this call made and posts what it reads, in collections — see
    /// `reportOutput(of:to:on:)`. The stream is ended after
    /// the run rather than by the drain, so the drain cannot outlive the run and
    /// a run with no output still ends its own pump.
    ///
    /// The stream goes into `ShellRunner.callerOutputChunkStream`, which stands
    /// BESIDE the stream a host configured, and never in place of it. Two
    /// reasons make this verb's stream its own rather than the host's. A
    /// `ShellOutputChunkStream` hands each event to ONE consumer, so a drain of
    /// the host's stream would take the host's chunks away from it. And this
    /// drain ends with `finish()`, which ends a stream for good — the host
    /// keeps its stream across every run of the capability, so this call has no
    /// business ending it.
    ///
    /// - Parameters:
    ///   - request: The command to run.
    ///   - context: The session context captured at the start of the call, or
    ///     `nil` on a bare session, where every post is a no-op.
    ///   - note: A note on how the call was read, or `nil` for none.
    /// - Returns: The rendered report of the run.
    /// - Throws: What `ShellRunner.run(_:)` throws.
    private func report(
        of request: ShellRunner.Request, in context: ToolContext?, note: String? = nil
    ) async throws -> String {
        // The lease opens before the spawn, and it ends after the terminal
        // event, on each path. See ``shellCommandLease(of:in:)``.
        let lease = Self.shellCommandLease(of: request, in: context)
        defer { lease?.end() }
        let stream = ShellOutputChunkStream()
        var running = runner
        running.callerOutputChunkStream = stream
        let clock = runner.clock
        let pump = Task { await Self.reportOutput(of: stream, to: context, on: clock) }
        let heartbeat = Task { await Self.reportHeartbeat(of: request.command, to: context, on: clock) }

        let ended: ShellRunner.Outcome
        do {
            ended = try await running.run(request)
        } catch {
            heartbeat.cancel()
            stream.finish()
            await pump.value
            throw error
        }
        heartbeat.cancel()
        stream.finish()
        await pump.value

        var fields = await Self.reportFields(of: request.completionToken, in: runner.state)
        if let note { fields[Self.noteField] = .string(note) }
        let rendered = Self.rendered(.object(fields))
        let failure = Self.failureValue(of: ended)
        // The report goes before the terminal event and before the return, thus
        // the run ends as failed while the call still returns the report.
        if let failure { context?.reportFailure(value: failure) }
        await Self.postTerminal(
            rendered, of: request.completionToken, in: runner.state, to: context, value: failure)
        return rendered
    }

    /// The value of the failure of a run: the exit code of a command that
    /// ended with a nonzero exit code, or `nil` for any other end.
    ///
    /// Each nonzero exit code is a failure, `grep` with exit code 1 included.
    /// No command has an exit code that means success, thus a caller or a hook
    /// that knows `grep` exit code 1 means "no match" reads the code in the
    /// value.
    ///
    /// A command that a signal killed has no exit code. A command that ran
    /// past its time limit or that a cancel stopped has none too. These runs
    /// give no value: a time limit and a stop already give their own outcome
    /// on the terminal event, and a signal gives the outcome `failed` from the
    /// record of the run.
    ///
    /// - Parameter ended: How the run ended.
    /// - Returns: The exit code as an integer value, or `nil` when the run has
    ///   no exit code to report or the exit code is zero.
    static func failureValue(of ended: ShellRunner.Outcome) -> OperationValue? {
        guard ended.status == .completed,
            ended.exitCode != successExitCode,
            ended.exitCode != ShellRunner.absentExitCode
        else { return nil }
        return .int(ended.exitCode)
    }

    /// Begins the ``FoundationModelsExtras/WorkKind/shellCommand`` lease of
    /// one command in the work registry of the session of `context`, under
    /// the `commandID` of the command.
    ///
    /// A command can live past the call that started it: a mounted call goes
    /// to the background after its settle period, and the model reads the
    /// output later with `tools.shell.getLines`. The session has work until
    /// the process exited and the report settled: the caller ends the lease
    /// after the terminal event. A cancel or a time limit kills the process
    /// group, and the run body then ends, thus the lease also ends on those
    /// paths. The run-plane lease of a background run ends at its settle,
    /// and a cancel settles the run before the process is reaped. This lease
    /// stays until the reap.
    ///
    /// The lease goes into the registry of the session of `context`. In a
    /// child session, for example a subagent, that is the registry of the
    /// child.
    ///
    /// - Parameters:
    ///   - request: The command to run.
    ///   - context: The session context captured at the start of the call,
    ///     or `nil` on a bare session, which has no registry.
    /// - Returns: The lease, or `nil` on a bare session.
    private static func shellCommandLease(
        of request: ShellRunner.Request, in context: ToolContext?
    ) -> BackgroundWork? {
        context?.beginBackgroundWork(.shellCommand, id: request.completionToken)
    }

    /// Drains the live view of one run, and posts its output as `progress`
    /// events: one event for each collection of chunks, and not one event for
    /// each chunk.
    ///
    /// Card `^2ny3k6k`: a child that writes one byte at a time posted one event
    /// for each byte. `OutputProgressCollector` holds the rule of a collection
    /// — its interval, its byte limit, and the decode of its bytes. The drain
    /// ends when the caller finishes the stream after the run, and the last
    /// collection then goes out, thus no output is lost from the events.
    ///
    /// - Parameters:
    ///   - stream: The live view of the output of the run.
    ///   - context: The session context captured at the start of the call, or
    ///     `nil` on a bare session, where the stream is drained and no event
    ///     is posted.
    ///   - clock: The clock the interval of a collection sleeps on: the clock
    ///     of the runner.
    private static func reportOutput(
        of stream: ShellOutputChunkStream, to context: ToolContext?, on clock: any Clock<Duration>
    ) async {
        let collector = OutputProgressCollector(context: context, clock: clock)
        for await event in stream {
            await collector.collect(event)
        }
        await collector.finish()
    }

    /// The time between two heartbeat events of a run: 30 seconds.
    ///
    /// A `runCode` call has no clock unless the host sets
    /// `MultiToolConfiguration.executionTimeLimit`. When the host sets one,
    /// this interval sits well inside any sensible no-progress window, thus a
    /// live command keeps the call that awaits it alive. One event in this
    /// time costs little in a transcript.
    static let heartbeatInterval = Duration.seconds(30)

    /// The most characters of the command line a heartbeat event names.
    private static let heartbeatCommandLimit = 80

    /// Posts one `progress` event each ``heartbeatInterval`` while the run
    /// lives, until the caller cancels the task after the run.
    ///
    /// dotask24 django__django-13964 seq 4000: `runtests.py 2>&1 | tail -6`
    /// printed nothing until its end, and the runCode that awaited it ended
    /// as "timed out after 120.0 seconds with no progress". A command that
    /// still runs is not a stalled one. Each event resets the no-progress
    /// window of the run that holds the call.
    ///
    /// - Parameters:
    ///   - command: The command line of the run.
    ///   - context: The session context captured at the start of the call, or
    ///     `nil` on a bare session, where nothing is posted.
    ///   - clock: The clock the interval sleeps on: the clock of the runner.
    private static func reportHeartbeat(
        of command: String, to context: ToolContext?, on clock: any Clock<Duration>
    ) async {
        guard let context else { return }
        let shown = command.count > heartbeatCommandLimit ? command.prefix(heartbeatCommandLimit) + "…" : command[...]
        var elapsed = Duration.zero
        while (try? await clock.sleep(for: heartbeatInterval)) != nil, !Task.isCancelled {
            elapsed += heartbeatInterval
            await context.progress("still running after \(elapsed.components.seconds) s: \(shown)")
        }
    }

    /// Posts the one terminal event of a run.
    ///
    /// eventplan.md § "Consolidation of the siblings": "The `detail` of each
    /// terminal event carries the output tail plus the run's identifier. As a
    /// result, the model always knows how to get more." The detail is therefore
    /// the same report the call answers with, and not a second rendering of it.
    ///
    /// Exactly one terminal event reaches a session however this run ended. A
    /// mounted call posts through `RunEventFunnel`, which settles the run on
    /// the first `.completed` it carries and drops every later one, so the
    /// event the engine would otherwise synthesize is dropped rather than
    /// added. An unmounted call under a bound context has this event and no
    /// other. A call on a bare session has no context and posts nothing.
    ///
    /// - Parameters:
    ///   - detail: The rendered report of the run.
    ///   - completionToken: The completion token of the run.
    ///   - state: The store the run recorded into.
    ///   - context: The session context captured at the start of the call, or
    ///     `nil` on a bare session.
    ///   - value: The value of the failure, or `nil` when the run has none.
    private static func postTerminal(
        _ detail: String, of completionToken: String, in state: ShellState, to context: ToolContext?,
        value: OperationValue?
    ) async {
        guard let context else { return }
        await context.post(
            OperationEvent(
                tool: context.tool,
                op: context.op,
                correlationID: completionToken,
                kind: .completed,
                detail: detail,
                outcome: await outcome(of: completionToken, in: state),
                value: value
            )
        )
    }

    /// The honest outcome of the run under `completionToken`, read from the
    /// finalized record of the store.
    ///
    /// The store is the authority and the runner is not: a cancel that ran
    /// while the body was still going wrote `.killed` into the record, and
    /// `completeIfRunning` kept it there, so the record is what reports that
    /// cancel faithfully.
    ///
    /// A `.killed` record is `.stopped` and never `.cancelled`, because a
    /// process group that took `killpg(SIGKILL)` is certainly dead — the
    /// authority distinction `OperationOutcome` makes mandatory. A record that
    /// still reads `.running` after the body finalized it, and a record that is
    /// not there at all, are each `.lost`: the outcome is not knowable, and no
    /// other word says so.
    ///
    /// - Parameters:
    ///   - completionToken: The completion token of the run.
    ///   - state: The store the run recorded into.
    /// - Returns: The outcome the terminal event carries.
    private static func outcome(
        of completionToken: String, in state: ShellState
    ) async -> OperationOutcome {
        guard let record = await state.record(commandID: completionToken) else { return .lost }
        switch record.status {
        case .completed:
            return record.exitCode == successExitCode ? .succeeded : .failed
        case .timedOut:
            return .timedOut
        case .killed:
            return .stopped
        case .running:
            return .lost
        }
    }
}

// MARK: - The shape of one answer

extension Execute {

    /// The fields of the report of one run: its identifier, how it ended, and
    /// the tail of what it wrote.
    ///
    /// The tail is read back out of the store rather than kept from the run,
    /// because the store is the one place the output of a run lives and
    /// `tools.shell.getLines` reads it from there too. Thus the tail this verb
    /// answers and the lines that verb answers can never disagree.
    ///
    /// `output` and `lines` hold the same tail, each line as "N: text". In
    /// `tools.shell.getLines` and `tools.files.read`, `lines` is an array of
    /// line texts too, so a model that reads `r.lines` gets the lines and not
    /// a number (task `^pnqab9e`). `lineCount` is the count of lines the store
    /// holds for the run, beside `exitCode` and `durationMs`.
    ///
    /// `exitCode` is absent while a run has none to report, `sessionID` — the
    /// session that ran the command — is absent when its capability names
    /// none, and `outputNote` is absent unless the stored output ran past the
    /// tail. An absent field is
    /// left out of the object rather than written as null, which is what makes
    /// the rendered JSON read the way the sibling verbs' results read.
    ///
    /// - Parameters:
    ///   - completionToken: The completion token of the run.
    ///   - state: The store the run recorded into.
    /// - Returns: The fields of the report.
    static func reportFields(
        of completionToken: String, in state: ShellState
    ) async -> [String: InterpreterValue] {
        let record = await state.record(commandID: completionToken)
        let stored = (try? await state.getLines(commandID: completionToken)) ?? []
        let tail = InterpreterValue.array(
            stored.suffix(tailLineCount).map { .string("\($0.lineNumber): \($0.text)") })

        var fields: [String: InterpreterValue] = [
            commandIDField: .string(completionToken),
            "status": .string((record?.status ?? .running).rawValue),
            "lineCount": .number(Double(stored.count)),
            "durationMs": .number(Double(record?.durationMs ?? 0)),
            "output": tail,
            "lines": tail,
        ]
        if let exitCode = record?.exitCode {
            fields["exitCode"] = .number(Double(exitCode))
        }
        if let owner = record?.owner {
            fields["sessionID"] = .string(owner)
        }
        if stored.count > tailLineCount {
            fields["outputNote"] = .string(tailNote(shown: tailLineCount, of: stored.count))
        }
        return fields
    }

    /// What the answer says when it carries the tail of a longer output.
    ///
    /// - Parameters:
    ///   - shown: How many lines the answer carries.
    ///   - total: How many lines the store holds.
    /// - Returns: The note.
    private static func tailNote(shown: Int, of total: Int) -> String {
        "Showing the last \(shown) of \(total) lines. Call tools.shell.getLines with this "
            + "commandID to read the rest."
    }

    /// The empty answer one correction stands in place of.
    ///
    /// - Parameter message: Why nothing ran.
    /// - Returns: The rendered corrective answer.
    private static func corrected(_ message: String) -> String {
        rendered(.object(["correction": .string(message)]))
    }

    /// Renders one answer the way every other output of this package is
    /// rendered.
    ///
    /// Through `ResultRenderer` rather than an encode of its own, so an
    /// `execute` answer is capped and shaped exactly as a `runCode` return
    /// value is, and the model reads one format for both.
    ///
    /// This cap, `ResultRendererLimits.default.returnValueCharacterLimit`, is
    /// the one bound on the terminal detail of a background run. The tail
    /// holds only ``tailLineCount`` lines, but one line has no length limit,
    /// and Router carries the detail to the model as mail with no cut of its
    /// own. The sorted keys put `commandID` first, thus a cut keeps it.
    ///
    /// - Parameter value: The answer to render.
    /// - Returns: The verb's output text.
    private static func rendered(_ value: InterpreterValue) -> String {
        ResultRenderer.render(InterpreterResult(returnValue: value, consoleLines: []))
    }
}

// MARK: - The requests this verb refuses

extension Execute {

    /// What a command of only whitespace says to the model.
    static let blankCommandCorrection =
        "The command is empty, thus there is nothing to run. Give the command line to run."

    /// The longest command line this verb passes on, in UTF-8 BYTES: 256 KiB.
    ///
    /// The number is the one the sibling shell tool's settings defaults state
    /// for the length of a command. The MEASURE is not: the sibling counted
    /// grapheme clusters, and this verb counts bytes, because the cap stands
    /// in front of `E2BIG` from `posix_spawn` and the kernel counts the bytes
    /// of the argv block. One emoji is one cluster and four bytes, so a count
    /// of characters passes a command four times over the real limit.
    static let maximumCommandLengthBytes = 262_144

    /// The longest environment value this verb passes on, in UTF-8 BYTES.
    ///
    /// The number the sibling states, measured the same way and for the same
    /// reason as ``maximumCommandLengthBytes``: `envp` shares the block the
    /// kernel caps.
    static let maximumEnvironmentValueLengthBytes = 1024

    /// The byte a null is. No environment value may hold one.
    private static let nullByte = UInt8(ascii: "\0")

    /// The byte a line feed is. No environment value may hold one.
    private static let lineFeedByte = UInt8(ascii: "\n")

    /// The byte a carriage return is. No environment value may hold one.
    private static let carriageReturnByte = UInt8(ascii: "\r")

    /// What a command over ``maximumCommandLengthBytes`` says to the model.
    ///
    /// The message names the check, the cap and the measured length, because
    /// a model that reads "too long" alone cannot tell how much to cut.
    ///
    /// - Parameter byteCount: How many UTF-8 bytes the command measures.
    /// - Returns: The correction.
    static func commandTooLongCorrection(measuring byteCount: Int) -> String {
        "The command is \(byteCount) UTF-8 bytes, over the limit of \(maximumCommandLengthBytes) "
            + "bytes on the length of one command. Nothing was run. Write the long part to a file "
            + "and run that file instead."
    }

    /// The correction that names the one environment value this verb refuses,
    /// or `nil` when every value can go to the child.
    ///
    /// The entries are read in the order of their names, thus a map holding
    /// more than one bad value names the same one on every call. A dictionary
    /// carries no order of its own, and a message that moved from call to call
    /// would make one mistake read as several.
    ///
    /// - Parameter environment: The extra environment the call asked for.
    /// - Returns: The correction, or `nil` to run the command.
    static func environmentRefusal(in environment: [String: String]) -> String? {
        for name in environment.keys.sorted() {
            guard let value = environment[name],
                let defect = EnvironmentValueDefect.allCases.first(where: { $0.stands(in: value) })
            else { continue }
            return defect.correction(forValueNamed: name, measuring: value.utf8.count)
        }
        return nil
    }

    /// One way an environment value cannot go to a child process.
    ///
    /// The three checks the sibling's policy made on a value, ported whole and
    /// kept as data rather than as a chain of `if` statements: they differ in
    /// what they look for and in what the message calls them, and in nothing
    /// else. ``allCases`` is read in declaration order, which is the order the
    /// sibling examined them in.
    ///
    /// The null case and the line-break case are the injection-relevant two,
    /// and neither is decoration. `execve` takes each entry as one
    /// NUL-terminated C string, so a null inside a value silently truncates it
    /// and everything after the null goes away. A carriage return or a line
    /// feed inside a value ends the line of every reader that takes the
    /// environment back as text, so one value can write what reads as a second
    /// variable.
    enum EnvironmentValueDefect: Sendable, Equatable, CaseIterable {

        /// The value runs past ``Execute/maximumEnvironmentValueLengthBytes``.
        case overLength

        /// The value holds a null byte.
        case embeddedNull

        /// The value holds a carriage return or a line feed.
        case embeddedLineBreak

        /// Whether `value` carries this defect.
        ///
        /// Each test reads the UTF-8 bytes and never the characters. The
        /// length is a byte count for the reason the cap states, and the line
        /// break is a byte test because Swift reads a CR LF PAIR as ONE
        /// grapheme cluster, which equals neither `"\r"` nor `"\n"` — a search
        /// for either Character therefore passes a value holding that pair,
        /// which is exactly the value this check exists to stop.
        ///
        /// - Parameter value: The environment value to examine.
        /// - Returns: `true` when the value carries this defect.
        func stands(in value: String) -> Bool {
            switch self {
            case .overLength:
                return value.utf8.count > Execute.maximumEnvironmentValueLengthBytes
            case .embeddedNull:
                return value.utf8.contains(Execute.nullByte)
            case .embeddedLineBreak:
                return value.utf8.contains(Execute.lineFeedByte)
                    || value.utf8.contains(Execute.carriageReturnByte)
            }
        }

        /// What this defect says to the model.
        ///
        /// One shape for all three cases, thus each message names the check
        /// that failed, the cap, and the measured length in bytes, and the
        /// model reads one sentence pattern however the value went wrong.
        ///
        /// - Parameters:
        ///   - name: The name of the environment variable.
        ///   - byteCount: How many UTF-8 bytes its value measures.
        /// - Returns: The correction.
        func correction(forValueNamed name: String, measuring byteCount: Int) -> String {
            "The environment value for \(name) \(summary). A value must hold no null byte, no "
                + "carriage return and no line feed, and must be within "
                + "\(Execute.maximumEnvironmentValueLengthBytes) UTF-8 bytes; this one measures "
                + "\(byteCount) bytes. Nothing was run."
        }

        /// What the correction calls this defect.
        private var summary: String {
            switch self {
            case .overLength: return "is over the cap on the length of an environment value"
            case .embeddedNull: return "holds a null byte"
            case .embeddedLineBreak: return "holds a carriage return or a line feed"
            }
        }
    }

    /// The parsed extra environment, or the correction that says why the text
    /// is not one.
    ///
    /// Absent text and empty text each mean no extra environment, and neither
    /// is a mistake. Text that is not a JSON object of string values is one,
    /// and the message names the value that is not a string, because a map of
    /// many entries with one bad value is otherwise a search.
    ///
    /// - Parameter text: The `environment` argument of the call.
    /// - Returns: The parsed map, or the correction.
    static func parsedEnvironment(_ text: String?) -> EnvironmentParse {
        guard let text, !text.isEmpty else { return .parsed([:]) }
        guard let data = text.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data),
            let entries = object as? [String: Any]
        else {
            return .invalid(
                "environment is not a JSON object: it must map string keys to string values, for "
                    + "example '{\"KEY\":\"value\"}'. Nothing was run.")
        }

        var environment: [String: String] = [:]
        for (key, value) in entries {
            guard let value = value as? String else {
                return .invalid(
                    "The environment value for \(key) is not a string. Every value of the JSON "
                        + "object must be a string. Nothing was run.")
            }
            environment[key] = value
        }
        return .parsed(environment)
    }

    /// The outcome of reading the `environment` argument: the parsed map, or
    /// the correction that says why the text is not a JSON object of strings.
    enum EnvironmentParse: Sendable, Equatable {

        /// The extra environment the call asked for.
        case parsed([String: String])

        /// Why the text is not a JSON object of string values.
        case invalid(String)
    }
}

/// Runs one shell command in the background, and reports the tail of its
/// output when it ends.
///
/// ```swift
/// // In a snippet the model writes:
/// //   const run = await tools.shell.execute({ command: "swift build" });
/// ```
///
/// The store it records into is the store the capability owns, thus each verb
/// of one capability answers for the same session.
struct Execute: Tool {

    /// The verb this tool renders as, which the shell noun stands in front of:
    /// `tools.shell.execute`.
    let name = "execute"

    /// The usage instructions, as the model reads them.
    let description = """
        execute runs one command, and it is how you do everything the file verbs cannot. Run the \
        project's test suite with it, run one failing test, run the build, run a script or any \
        other program. It is also the whole of the reach this surface has to version control: \
        run git status through it to see which files you have changed, and git diff to see what \
        changed in them. Use it as well to delete a file or a whole directory, to move one, and \
        to copy one. A command that ends within a few seconds answers with its report at once: \
        the tail of its output, its status and its exit code. A command that runs longer \
        continues in the background, and the answer is pending. \(PendingRunEnvelope.pendingWorkInstruction) \
        In a snippet the report is an object, so read \
        r.exitCode, r.output and r.commandID. In the snippet, r.output is every line the command \
        printed, as raw text, so r.output.filter(l => /^FAIL/.test(l)) finds a line anywhere in it; \
        r.lines is the same lines, each "N: text"; r.text is the output as one string; and \
        r.lineCount is how many lines it printed in all. A report you return or read shows only \
        the last 32 lines, so filter in the snippet and return what you found. \
        A pending result is {pending: true, commandID}. \
        commandID is the run's completion token: \
        pass it to tools.shell.getLines to read everything the command printed so far, and to \
        tools.shell.grepHistory to search it. Give timeout to bound the command, \
        workingDirectory to run it somewhere else, and environment as a JSON object of string \
        values to add variables. A command that is empty or longer than 262144 UTF-8 bytes, an \
        environment that is not a JSON object of strings, an environment value longer than 1024 \
        UTF-8 bytes or holding a null byte, a carriage return or a line feed each come back as a \
        correction rather than as an error — read it, correct the call, and ask again.
        """

    /// The runner this verb spawns each command through, which holds the store
    /// and the process-group registry of the capability.
    let runner: ShellRunner

    /// Makes the verb over one runner.
    ///
    /// The runner is the whole of what this verb is configured with, and that
    /// is why it takes one rather than a bare store: the process-group registry
    /// and the live view of the output both stand on it. A test gives it a
    /// runner whose process registry is private this way.
    ///
    /// - Parameter runner: The runner each command of this verb spawns through.
    init(runner: ShellRunner) {
        self.runner = runner
    }
}
