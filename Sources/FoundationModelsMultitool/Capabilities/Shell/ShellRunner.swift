// `ShellRunner` — starts one `sh -c {command}` child, writes its output into
// `ShellState`, and gives back how the child ended.
//
// The child goes into its OWN process group (`platformOptions.processGroupID =
// 0`, which swift-subprocess maps to `POSIX_SPAWN_SETPGROUP` and
// `posix_spawnattr_setpgroup(0)` on Darwin), thus the pid of the child is also
// the identifier of its process group. The time limit and the canceler each send
// `killpg(pid, SIGKILL)`, thus the whole tree dies and a grandchild that the
// command put in the background cannot stay alive. swift-subprocess reaps the
// direct child on each return path of its own `run(...)`. This file must only
// guarantee that the group dies on each exit path of the body, thus that reap
// can complete — see the `defer` inside the closure of the spawn.
//
// **This runner holds no race, no backgrounding and no supervision.** eventplan.md
// § "Consolidation of the siblings" states that "consolidation is promotion, not
// construction", and that "Background supervision moves to the shared engine". The
// `BackgroundToolRunner` engine of FoundationModelsExtras owns all three now:
// `run(_:)` is the run body that `RunPlane` tracks, and
// `canceler(completionToken:)` is the canceler that `RunPlane` tracks beside it.
// There is no `wait:` parameter here, there is no deadline race, and there is
// no supervisor.
//
// The canceler holds NO pid of its own. It reads the process group of the run
// from `ShellState.groupToCancel(commandID:)` at the moment it runs. The store
// is the one home of that group, and the group is a `ProcessGroupKill`, not a
// bare pid: the body closes it before `Subprocess.run` reaps the child, thus
// no kill of this file can reach the pid after the reap, when the kernel can
// give that pid to an unrelated process. A cancel can also arrive before that
// group exists at all — a mounted call answers the envelope before its command
// spawns, see `Execute.mount` — and `groupToCancel` answers
// that case by SUSPENDING instead of answering with a group it does not have
// yet: it waits for `ShellState.registerProcess(commandID:group:)` to give one,
// or for the run's own finalize to report there will never be one. Thus the
// canceler itself never returns until the process is dead or certainly never
// existed, and a cancel that outraces the spawn cannot leave the child to run
// unwatched.
//
// The record of the output is incremental, and it is not one write at the end.
// The two readers of the streams (standard output, standard error) each put
// their raw chunks into one shared `AsyncStream`, and ONE consumer task drains
// that stream in arrival order: it writes each chunk to the files of the command
// (`ShellCommandOutput`) before it looks at the next chunk. One consumer, and not
// two writers, is what keeps the lines in arrival order.
//
// That same consumer is where each live view of the output is teed: each chunk
// goes to every `ShellOutputChunkStream` of `outputChunkStreams` raw, after the
// write to the files. Thus a host that saw a chunk can also read it back. The one
// terminal marker of the run goes out from the `defer` of `run` — after the task
// group of the output ended, thus the marker can never pass a chunk, and on each
// exit path, thus it goes out exactly one time for each run. To offer a chunk
// never blocks (see the backpressure policy of that type), thus the tee cannot
// slow the consumer down and a host cannot starve it.
//
// A write that fails, for example on a full disk, stops the command: the runner
// kills the process group. The lines before the failure stay readable. The end
// of the command and the lost output are two facts: the end keeps its exit code
// or its time limit, and `ShellOutputLoss` tells what is lost, and whether the
// failed write is the cause of the end.
//
// There are TWO such views, and a run tees into both: the one a host configured
// on the runner (`outputChunkStream`), which outlives every run, and the one the
// caller of a single run drains for itself (`callerOutputChunkStream`). They are
// separate objects because that type hands each event to ONE consumer, so a
// caller that read the host's view would take the host's events away from it.

import Foundation
import FoundationModelsExtras
import Subprocess
import Synchronization
import System

/// Starts one shell command as an `sh -c` child, streams its output into the
/// files of the command, and applies the time limit of the request.
struct ShellRunner {

    /// The cap on the captured output, in bytes (10 MiB), which the standard
    /// output and the standard error share.
    static let defaultMaxOutputSize = 10_485_760

    /// The exit code the runner reports when a run has none to report: a death
    /// by signal, a time limit, a cancel, or a spawn that never happened.
    static let absentExitCode = -1

    /// The absolute path of the shell each command runs under.
    private static let shellPath = "/bin/sh"

    /// The flag that makes the shell read the command from its next argument.
    private static let shellCommandFlag = "-c"

    /// The store this runner writes the record and the output of each run into.
    let state: ShellState

    /// The cap on the captured output, in bytes, which the standard output and
    /// the standard error share.
    ///
    /// It takes `defaultMaxOutputSize` by default. A test gives a small cap
    /// here, thus it can prove the truncation with no 10 MiB of output.
    var maxOutputSize: Int = ShellRunner.defaultMaxOutputSize

    /// The registry of process groups that each spawned child goes into for the
    /// length of its run, and that the teardown of the run takes it out of.
    ///
    /// The type is the SHARED `ProcessRegistry` of `FoundationModelsExtras`,
    /// and this package holds no copy of it. Thus every consumer of the family
    /// in one host process registers into one table, and one `atexit` sweep
    /// stands behind all of them.
    ///
    /// It takes `ProcessRegistry.global` by default, thus a production run
    /// stands behind that sweep. A test that must read or sweep the state of a
    /// registry gives a private `ProcessRegistry()` — see the doc comment of
    /// `ProcessRegistry.global` for the reason.
    var registry: ProcessRegistry = .global

    /// The gate that each run asks directly before its spawn, and that refuses
    /// the run once this process exits.
    ///
    /// It takes `ShellExitGate.process` by default, whose `atexit` handler
    /// runs before the exit handlers of swift-subprocess — see the header of
    /// `ShellExitGate`. A test that must refuse a run, or read the
    /// registration, gives a private gate here, thus it does not mark the
    /// gate of the process.
    var exitGate: ShellExitGate = .process

    /// The clock the timer of a time limit sleeps on, and the clock the
    /// interval of a progress collection of `Execute` sleeps on (see
    /// `OutputProgressCollector`).
    ///
    /// It takes the real `ContinuousClock` by default, thus a production limit
    /// measures wall-clock time. A test gives a clock it controls, thus the
    /// limit fires when the test lets it, and machine load cannot move the
    /// kill before or after the point the test checks. The same holds for the
    /// close of a progress collection.
    var clock: any Clock<Duration> = ContinuousClock()

    /// The live view of the output that each command of this runner tees its raw
    /// chunks into, or `nil` — the default where no host subscribed — to tee
    /// nothing.
    ///
    /// The tee happens inside `consume`, off the same one ordered queue that
    /// feeds the files, thus a host that watches the stream can neither
    /// reorder the internal consumer nor starve it. See `ShellOutputChunkStream`
    /// for the backpressure policy, which never blocks and reports a gap, and
    /// which thus makes a slow host harmless to the child.
    var outputChunkStream: ShellOutputChunkStream?

    /// A second live view of the output, private to the CALLER of one run,
    /// which that caller drains for itself, or `nil` — the default — for a run
    /// whose caller watches nothing.
    ///
    /// It stands BESIDE ``outputChunkStream`` and never in place of it: a run
    /// tees each chunk into both, and it delivers the terminal marker to both.
    /// Two views rather than one shared view, because
    /// `ShellOutputChunkStream` hands each event to ONE consumer — a caller
    /// that read the host's view would take the host's events away from it.
    ///
    /// The lifetimes differ, which is the other half of the reason. A host
    /// keeps its view across every run of the capability, and a caller ends its
    /// own view with `finish()` when its run is over. `Execute` is that caller:
    /// it drains this view to post one `progress` event for each collection
    /// of chunks. See `Execute.report(of:in:)`.
    var callerOutputChunkStream: ShellOutputChunkStream?

    /// Each live view one run of this runner tees into: the one a host
    /// configured, and the one the caller of this run drains.
    ///
    /// The two tee points — the chunk in `consume` and the terminal marker in
    /// `run` — each read this one list, thus neither can reach a view the other
    /// misses. A run with no view at all answers an empty list, and both tee
    /// points then do nothing, exactly as they did before a caller could pass
    /// one.
    private var outputChunkStreams: [ShellOutputChunkStream] {
        [outputChunkStream, callerOutputChunkStream].compactMap { $0 }
    }

    /// The directory a request runs in when it names none, or `nil` — the
    /// default — to keep the current directory of this process.
    ///
    /// The composition supplies it. A host whose session has a root of its own
    /// gives that root here, thus a request that omits `workingDirectory` runs
    /// in the session root, and not in the directory the host process happens
    /// to stand in. `effectiveWorkingDirectory(for:defaultWorkingDirectory:)`
    /// is the one place that reads it.
    var defaultWorkingDirectory: String?

    /// The session this runner runs commands for, read each time a command
    /// starts, or `nil` — the default — for none. A command whose call has a
    /// `ToolContext` names the session of that context instead, thus a
    /// sub-agent that shares this runner owns its own commands. This closure
    /// is the fallback for a call with no context. Each record this runner
    /// starts names the owner, thus a result read on a store that
    /// several sessions share says which session ran the command. It is read
    /// at the run, not at init, because a host builds its tools before it
    /// knows the session, and can replace the session under the same tools.
    var sessionID: @Sendable () -> String? = { nil }

    /// The signal that each kill of a process group sends: the canceler, the
    /// timer of a time limit, and the teardown of the body.
    ///
    /// It is `killpg(pid, SIGKILL)` by default. This is an internal hook for
    /// the tests: a test gives a recorder here, thus it can prove which kills
    /// reach a pid, and when, with no signal to a real process.
    var signalProcessGroup: ProcessGroupKill.Signal = ProcessGroupKill.killGroup

    /// What the canceler does after it wrote `.killed` and before it sends its
    /// kill. It does nothing by default.
    ///
    /// This is an internal hook for the tests: a test holds the canceler here,
    /// lets the child end and the run reap it, and only then lets the canceler
    /// go on. Thus the test drives the late kill path in a fixed order.
    var cancelerWillSignal: @Sendable () async -> Void = {}

    /// What a run does after it recorded its command and `exitGate` admitted
    /// it, and before it spawns the child. It does nothing by default.
    ///
    /// This is an internal hook for the tests: the run calls it in its own
    /// task, thus `ToolContext.current` in it is the context of that run. A
    /// test reads the journal op of the run there, or keeps the context to
    /// read the run plane of a live session, with no change to the command
    /// that the run starts.
    var runWillSpawn: @Sendable (Request) -> Void = { _ in }

    /// One request to run a command.
    struct Request: Sendable {

        /// The command line that goes to `sh -c`.
        var command: String

        /// The completion token of the run.
        ///
        /// The caller mints it with `RunPlane.makeCompletionToken()` and
        /// gives it here. It is the identifier of the record in `ShellState`, it
        /// is the `correlationID` of each event the run posts, and it is the
        /// token that `canceler(completionToken:)` takes. One string on two
        /// planes — see `ShellState.startCommand(_:commandID:)`. With no
        /// session, this is a locally minted id, and no run-plane entry exists
        /// for it.
        var completionToken: String

        /// The directory the command runs in, or `nil` to take the default
        /// working directory of the runner, or the current directory of this
        /// process when the runner has none.
        var workingDirectory: String?

        /// The environment variables that stand on top of the environment this
        /// process gives the child.
        var environment: [String: String]

        /// The time limit on the wall clock, or `nil` for no limit.
        var timeout: Duration?

        /// Makes a request to run a command.
        ///
        /// - Parameters:
        ///   - command: The command line that goes to `sh -c`.
        ///   - completionToken: The completion token of the run.
        ///   - workingDirectory: The directory the command runs in, or `nil` to
        ///     take the default working directory of the runner, or the current
        ///     directory of this process when the runner has none.
        ///   - environment: The environment variables that stand on top of the
        ///     environment this process gives the child.
        ///   - timeout: The time limit on the wall clock, or `nil` for no limit.
        init(
            command: String,
            completionToken: String,
            workingDirectory: String? = nil,
            environment: [String: String] = [:],
            timeout: Duration? = nil
        ) {
            self.command = command
            self.completionToken = completionToken
            self.workingDirectory = workingDirectory
            self.environment = environment
            self.timeout = timeout
        }
    }

    /// How one run ended.
    ///
    /// It carries no identifier: the caller gave the completion token in the
    /// request, thus it already holds the one identifier of the run.
    struct Outcome: Sendable {

        /// The status the run ended in: `.completed`, `.timedOut` or
        /// `.outputFailed`.
        ///
        /// A cancel never reaches this value. The canceler writes `.killed` into
        /// the record itself, and the finalize of the body then does nothing —
        /// see `canceler(completionToken:)`.
        var status: CommandStatus

        /// The exit code the child gave, or `absentExitCode` when the run has
        /// none to report.
        var exitCode: Int
    }

    /// Which child task of the task group of the output ended.
    private enum BodyEvent: Sendable {

        /// One reader of a stream reached the end of that stream.
        case streamFinished

        /// The consumer drained the queue and closed the files of the output.
        case consumerFinished

        /// The timer of the time limit ended, either because the limit came or
        /// because the group cancelled the timer.
        case timerFinished
    }

    /// One raw chunk that a reader took from the standard output or the standard
    /// error of the child, with the stream it came from.
    ///
    /// The two readers put their chunks into one `AsyncStream`, thus `consume`
    /// writes them strictly in arrival order — see the
    /// header of this file.
    private struct StreamChunk: Sendable {

        /// The stream the bytes came from.
        let stream: ShellOutputStream

        /// The raw bytes, exactly as the reader took them.
        let bytes: [UInt8]
    }

    // MARK: - The canceler

    /// The canceler of the run under `completionToken`: it kills the process
    /// group of the child and reports `.stopped`.
    ///
    /// This is the closure that
    /// `RunPlane.start(tool:op:kind:completionToken:canceler:body:)` takes
    /// beside the run body. It holds NO pid of its own. It reads the process group from
    /// `ShellState.groupToCancel(commandID:)` at the moment it runs, thus the
    /// store stays the one home of that group. The group is a
    /// `ProcessGroupKill` that the body closes before the reap of the child,
    /// thus a cancel that comes late sends nothing, and it cannot kill an
    /// unrelated process that took the pid after the reap.
    ///
    /// `groupToCancel` can also find no group yet, when this cancel outraces the
    /// spawn of its own child — a mounted call answers the envelope before its
    /// command spawns, see `Execute.mount`, so a cancel can
    /// reach this closure before `ShellRunner.run`'s spawn closure ever calls
    /// `registerProcess`. Rather than give up, `groupToCancel` SUSPENDS this
    /// closure until either that registration gives it a group to kill, or the
    /// run's own finalize reports there will never be one (a spawn that
    /// throws, above all). This closure therefore never returns having merely
    /// hoped a process died — it waits until it is certain.
    ///
    /// The order of the three steps is load bearing:
    ///
    /// 1. Await the group — see the paragraph above. `completeCommand` drops the
    ///    entry of the process group as it finalizes a record, thus the group
    ///    must be read before step 2 writes the record.
    /// 2. Write `.killed` with `completeIfRunning`, which is one hop of the
    ///    actor. This write comes BEFORE the signal. The signal ends the child,
    ///    and the body then reaches its own finalize. When the signal came
    ///    first, that finalize could win the actor before this write, and the
    ///    record would say `.completed` for a run that the cancel killed. With
    ///    this order the finalize finds a record that is already past
    ///    `.running`, and it does nothing.
    /// 3. Send `killpg(SIGKILL)` through the group, when step 1 found a group
    ///    and the body did not close it yet. A closed group sends nothing: the
    ///    child is dead and can be reaped, and its pid can be in use by an
    ///    unrelated process.
    ///
    /// The outcome is `.stopped`, and it is never `.cancelled`: `killpg` on the
    /// own process group of the child is authoritative, and this closure does
    /// not return until it has sent it or learned there was never a process to
    /// send it to, thus the work is certainly dead. The shared vocabulary
    /// keeps `.cancelled` for advisory cancellation, where the work can go on.
    ///
    /// A token that no command started under, and a run that already ended, each
    /// make a canceler that signals nothing and still reports `.stopped`.
    ///
    /// - Parameter completionToken: The completion token of the run to stop.
    /// - Returns: The canceler of that run.
    func canceler(completionToken: String) -> @Sendable () async -> OperationOutcome {
        let state = state
        let willSignal = cancelerWillSignal
        return {
            let group = await state.groupToCancel(commandID: completionToken)
            await state.completeIfRunning(
                commandID: completionToken, status: .killed, exitCode: Self.absentExitCode)
            await willSignal()
            group?.kill()
            return .stopped
        }
    }

    // MARK: - The run body

    /// Runs `request` to its end, and gives back how it ended.
    ///
    /// This is the whole body of one run: the spawn, the drain of the two
    /// streams, the teardown that kills the process group, and the finalize of
    /// the record. It is the body that
    /// `RunPlane.start(tool:op:kind:completionToken:canceler:body:)` takes,
    /// thus it takes no `wait:` of its own and it races no deadline.
    ///
    /// `state.completeIfRunning` runs on each path out of `Subprocess.run` after
    /// the child started, and not on the normal return alone. Without that
    /// finalize the record that `startCommand` made would stay `.running` for
    /// ever.
    ///
    /// When the child never started — the working directory does not exist,
    /// the system refused the length of the command, the files of the output
    /// cannot be made, or `exitGate` refused the run because this process
    /// exits — the `catch` removes the record. Nothing ran, thus the store
    /// must not say that a command ran.
    ///
    /// The folder of the host for the output belongs to the call. It is read
    /// here, at the start, because a command can run longer than its call.
    ///
    /// The `defer` below delivers the one terminal marker of the run to a
    /// subscribed host. This function runs exactly one time for each completion
    /// token, and the `defer` fires on each path out of it, thus "exactly one
    /// time" needs no bookkeeping. It also fires strictly after `Subprocess.run`
    /// returns, thus after the task group of the output ended, thus the marker
    /// can never pass a chunk. A command that never started gets the marker too: the host
    /// can know the token of the run from the session, and it then waits for
    /// the marker.
    ///
    /// The environment values are **not** examined again here. That check
    /// belongs to the `tools.shell.execute` verb, which examines each request
    /// before this call. The length of the command has no check before the
    /// spawn: the system owns that limit, and it refuses the spawn. See
    /// `isArgumentListTooLong(_:)`. The one cap the runner owns itself is
    /// `maxOutputSize`.
    ///
    /// - Parameter request: The command to run.
    /// - Returns: The status and the exit code of the run.
    /// - Throws: What `Subprocess.run` throws for a child that never started,
    ///   `ShellStateError.outputNotMade` when the files of the output cannot
    ///   be made, or `ShellExitGate.Refusal` when this process exits.
    func run(_ request: Request) async throws -> Outcome {
        let commandID = request.completionToken
        let context = ToolContext.current
        let didStart = Mutex(false)
        defer {
            for live in outputChunkStreams {
                live.complete(commandID: commandID)
            }
        }

        do {
            // Inside the `do`: when the files cannot be made, the `catch` ends
            // each cancel that waits for the process of this run.
            let output = try await state.startCommand(
                request.command, commandID: commandID, owner: context?.sessionID.ulidString ?? sessionID(),
                holdingRunToken: context?.holdingRunToken, hostFolder: context?.toolOutputFolder,
                maxOutputSize: maxOutputSize)

            // Directly before the spawn, thus a run cannot start once this
            // process exits. A refusal goes to the `catch`, which removes the
            // record; the files of the output close with their last reference.
            // The admission ends when the record holds the child, or here
            // when the spawn threw: the `atexit` handler of the gate waits
            // for it.
            let admission = try await exitGate.admitSpawn(of: FilePath(Self.shellPath))
            defer { admission.end() }
            runWillSpawn(request)

            let result = try await Subprocess.run(
                configuration(for: request), input: .none, output: .sequence, error: .sequence
            ) { execution in
                didStart.withLock { $0 = true }
                // Only here: a live view keeps the output for its full life, and
                // an output that no child writes to never closes its files.
                for live in outputChunkStreams {
                    live.follow(output)
                }
                let pid = execution.processIdentifier.value
                let group = ProcessGroupKill(pid: pid, signal: signalProcessGroup)
                await state.registerProcess(commandID: commandID, group: group)
                registry.register(pid)
                // The spawn ended: the `atexit` handler of the gate need not
                // wait for this run any longer.
                admission.end()
                // The teardown that each exit path of the body takes — a normal
                // end, a time limit, a cancel, or a thrown error. The kill of
                // the group makes each grandchild that the command put in the
                // background die, thus the reap of the library can complete. To
                // kill a group that is already dead gives a harmless `ESRCH`.
                // The close comes before `Subprocess.run` reaps the child, thus
                // no later kill — a canceler that comes late — reaches the pid
                // after the reap. The deregister leaves the registry with
                // nothing for a later `sweep(_:)` to kill again.
                defer {
                    group.killAndClose()
                    registry.deregister(pid)
                }

                return await waitForCompletion(
                    stdout: execution.standardOutput,
                    stderr: execution.standardError,
                    output: output,
                    timeout: request.timeout,
                    group: group
                )
            }

            let outcome = finalizeResult(
                of: output, stoppedBy: result.closureResult, terminationStatus: result.terminationStatus)
            await state.completeIfRunning(
                commandID: commandID, status: outcome.status, exitCode: outcome.exitCode)
            return outcome
        } catch {
            if didStart.withLock({ $0 }) {
                await state.completeIfRunning(
                    commandID: commandID, status: .completed, exitCode: Self.absentExitCode)
            } else {
                await state.removeUnstartedCommand(commandID: commandID)
            }
            throw error
        }
    }

    // MARK: - The limit of the system on the arguments

    /// The bytes that the system accepts for the arguments and the environment
    /// of one child together (`ARG_MAX`).
    static var systemArgumentLimit: Int { sysconf(_SC_ARG_MAX) }

    /// Whether the system refused the spawn because the arguments and the
    /// environment together are too long (`E2BIG`).
    ///
    /// The answer of the system is the check. A count before the spawn cannot
    /// be exact: the system also counts the environment that this process gives
    /// the child, the pointers and the path of the shell.
    ///
    /// - Parameter error: What `run(_:)` threw.
    /// - Returns: `true` for that refusal. The child did not start then.
    static func isArgumentListTooLong(_ error: any Error) -> Bool {
        (error as? SubprocessError)?.underlyingError?.rawValue == E2BIG
    }

    // MARK: - The configuration of the spawn

    /// The configuration to spawn for `request`: `/bin/sh` with
    /// `["-c", command]`, in the effective working directory, with no wrapper
    /// process in front of the shell.
    ///
    /// The working directory is always stated, and never left to
    /// `Configuration` as `nil`: `effectiveWorkingDirectory(for:defaultWorkingDirectory:)`
    /// decides it, thus a request that names none runs in the default of the
    /// runner, and the child inherits the directory of this process only when
    /// the runner has no default either.
    ///
    /// - Parameter request: The command to spawn.
    /// - Returns: The configuration that goes to `Subprocess.run`.
    private func configuration(for request: Request) -> Configuration {
        Configuration(
            executable: .path(FilePath(Self.shellPath)),
            arguments: Arguments([Self.shellCommandFlag, request.command]),
            environment: environment(overriding: request.environment),
            workingDirectory: FilePath(
                Self.effectiveWorkingDirectory(
                    for: request, defaultWorkingDirectory: defaultWorkingDirectory)),
            platformOptions: ownProcessGroupOptions()
        )
    }

    /// Whether `requested` names the base directory itself, by its own last
    /// folder name, and not a folder inside it.
    ///
    /// noqueue24 django__django-14534 seq 11936: `workingDirectory: "repo"`
    /// with the root named `repo` resolved to `…/repo/repo`, which is not
    /// there, and the spawn failed with "Failed to set working directory". A
    /// relative directory that is not a folder in the base, and that equals
    /// the last folder name of the base, means the base.
    ///
    /// - Parameters:
    ///   - requested: The directory the request names.
    ///   - defaultWorkingDirectory: The default of the runner, or `nil` for
    ///     none.
    /// - Returns: `true` when the command should run in the base instead.
    static func namesRootItself(_ requested: String, defaultWorkingDirectory: String?) -> Bool {
        guard !requested.hasPrefix("/") else { return false }
        let base = defaultWorkingDirectory ?? FileManager.default.currentDirectoryPath
        var name = Substring(requested)
        while name.hasPrefix("./") { name = name.dropFirst(2) }
        while name.hasSuffix("/") { name = name.dropLast() }
        guard !name.isEmpty, String(name) == (base as NSString).lastPathComponent else { return false }
        var isDirectory: ObjCBool = false
        let inside = (base as NSString).appendingPathComponent(String(name))
        return !(FileManager.default.fileExists(atPath: inside, isDirectory: &isDirectory) && isDirectory.boolValue)
    }

    /// The directory `request` runs in: the directory the request names, else
    /// `defaultWorkingDirectory`, else the current directory of this process.
    ///
    /// This is the ONE place that spells that fallback. `configuration(for:)`
    /// gives the result to the spawn.
    ///
    /// A relative directory in the request resolves against the same base a
    /// request that names none runs in — `defaultWorkingDirectory`, else the
    /// current directory of this process. Left relative, the spawn would read
    /// it against the directory of this process, which a host can stand
    /// outside the session root (SWE-bench run bench24-1023: the agent stood
    /// in the parent of the root, and `.red-check-wt` inside the root was
    /// refused as outside it).
    ///
    /// The result is not resolved: a symbolic link stays as it came in.
    ///
    /// It is `static` because a test proves the order of the fallback with no
    /// runner and no spawn.
    ///
    /// - Parameters:
    ///   - request: The command whose directory to decide.
    ///   - defaultWorkingDirectory: The default of the runner, or `nil` for
    ///     none.
    /// - Returns: The directory the command runs in.
    static func effectiveWorkingDirectory(
        for request: Request, defaultWorkingDirectory: String?
    ) -> String {
        let base = defaultWorkingDirectory ?? FileManager.default.currentDirectoryPath
        guard let requested = request.workingDirectory else { return base }
        if requested.hasPrefix("/") { return requested }
        return (base as NSString).appendingPathComponent(requested)
    }

    /// The platform options that put the child in its own process group, thus
    /// the identifier of that group is the pid of the child and each `killpg`
    /// above reaches the tree of this command alone.
    ///
    /// - Returns: The platform options of the spawn.
    private func ownProcessGroupOptions() -> PlatformOptions {
        var options = PlatformOptions()
        options.processGroupID = 0
        return options
    }

    /// The environment of the child: the environment this process holds, with
    /// `overrides` on top of it — added, and not in place of it.
    ///
    /// - Parameter overrides: The variables the request states.
    /// - Returns: The environment that goes into the configuration.
    private func environment(overriding overrides: [String: String]) -> Environment {
        guard !overrides.isEmpty else { return .inherit }
        var updates: [Environment.Key: String?] = [:]
        for (key, value) in overrides {
            if let environmentKey = Environment.Key(rawValue: key) {
                updates[environmentKey] = value
            }
        }
        return Environment.inherit.updating(updates)
    }

    // MARK: - The drain of the output, and the time limit

    /// Runs the task group of the output of one child to its end.
    ///
    /// The two readers of the streams put their raw chunks into one shared
    /// `AsyncStream`, one consumer task writes them to the files of the command
    /// in arrival order (see the header of this file), and a
    /// timer that is there kills the process group of `pid` when the limit comes
    /// first. The call returns once the two streams reached their end and the
    /// consumer closed the files. Only then does it cancel a timer that still
    /// waits, thus the end of the streams races the time limit.
    ///
    /// - Parameters:
    ///   - stdout: The standard output of the child.
    ///   - stderr: The standard error of the child.
    ///   - output: The files that get the output.
    ///   - timeout: The time limit on the wall clock, or `nil` for no limit.
    ///   - group: The right to kill the process group of the child.
    /// - Returns: Why this runner stopped the child, or `nil` when it did not.
    ///   The first cause counts.
    private func waitForCompletion(
        stdout: SubprocessOutputSequence,
        stderr: SubprocessOutputSequence,
        output: ShellCommandOutput,
        timeout: Duration?,
        group processGroup: ProcessGroupKill
    ) async -> StopCause? {
        let stopCause = Mutex<StopCause?>(nil)
        let claim: @Sendable (StopCause) -> Bool = { cause in
            stopCause.withLock { first in
                guard first == nil else { return false }
                first = cause
                return true
            }
        }
        let (chunkStream, chunkContinuation) = AsyncStream<StreamChunk>.makeStream()
        await withTaskGroup(of: BodyEvent.self) { group in
            // The two output streams of the child, one reader task for each,
            // driven off this table instead of written out one time for each
            // stream: the tasks differ in the sequence they read and in the
            // stream they tag it with, and in nothing else. The length of the
            // table is also the count of ends the loop below waits for before it
            // closes the queue of chunks, thus a stream that is added here or
            // taken away here cannot fall out of step with that handshake.
            let readers: [(sequence: SubprocessOutputSequence, stream: ShellOutputStream)] = [
                (stdout, .stdout), (stderr, .stderr),
            ]
            for (sequence, stream) in readers {
                group.addTask {
                    await drain(sequence, from: stream, into: chunkContinuation)
                    return .streamFinished
                }
            }
            group.addTask {
                await consume(chunkStream, into: output, stopping: processGroup, claim: claim)
                return .consumerFinished
            }
            if let timeout {
                addTimeoutTask(to: &group, after: timeout, processGroup: processGroup) {
                    _ = claim(.timeLimit)
                }
            }

            await drainBodyEvents(
                group: &group, readerCount: readers.count, chunkContinuation: chunkContinuation)
        }

        return stopCause.withLock { $0 }
    }

    /// Drains the task group of `waitForCompletion` until the two readers
    /// reached the end of their streams and the consumer ended, then cancels
    /// whatever is left — most often a timer that still waits.
    ///
    /// The end of the two streams ends the queue of chunks, thus the consumer
    /// can take the last chunks, close the files and return. Only once the
    /// consumer ALSO ended is there nothing more to wait for. Only
    /// `.streamFinished` needs bookkeeping, through `handleStreamFinished`.
    /// `.consumerFinished` sets a flag, and `.timerFinished` needs nothing at
    /// all: the `switch` names all three because the enumeration holds three
    /// cases, and not because each one carries the same work.
    ///
    /// - Parameters:
    ///   - group: The task group of `waitForCompletion`.
    ///   - readerCount: How many reader tasks went into `group` — the count of
    ///     ends that `handleStreamFinished` waits for.
    ///   - chunkContinuation: The shared queue of chunks to finish once each
    ///     reader reached the end of its stream.
    private func drainBodyEvents(
        group: inout TaskGroup<BodyEvent>,
        readerCount: Int,
        chunkContinuation: AsyncStream<StreamChunk>.Continuation
    ) async {
        var streamsDone = 0
        var consumerDone = false
        while let event = await group.next() {
            switch event {
            case .streamFinished:
                handleStreamFinished(
                    streamsDone: &streamsDone, expecting: readerCount,
                    chunkContinuation: chunkContinuation)
            case .consumerFinished:
                consumerDone = true
            case .timerFinished:
                break
            }
            if streamsDone == readerCount, consumerDone {
                group.cancelAll()
                return
            }
        }
    }

    /// Handles one `.streamFinished` event.
    ///
    /// It counts the readers that reached the end of their stream and, once each
    /// one did, it finishes `chunkContinuation`, thus the consumer can take its
    /// last chunks and close the files.
    ///
    /// - Parameters:
    ///   - streamsDone: The running count of readers that reached the end.
    ///   - expecting: How many readers there are — taken from the table that
    ///     started them, and not held as a constant here, because a count that
    ///     is too low leaves the consumer on a queue that never ends, and a
    ///     count that is too high closes the files while a reader still writes.
    ///   - chunkContinuation: The shared queue of chunks to finish at the end.
    private func handleStreamFinished(
        streamsDone: inout Int,
        expecting: Int,
        chunkContinuation: AsyncStream<StreamChunk>.Continuation
    ) {
        streamsDone += 1
        if streamsDone == expecting {
            chunkContinuation.finish()
        }
    }

    /// Adds the timer of the time limit to the task group of
    /// `waitForCompletion`: it waits for `timeout` on ``clock`` and, when the
    /// group does not cancel it first, it kills `processGroup` and reports that
    /// the limit fired.
    ///
    /// It takes a closure instead of the flag itself: a `Mutex` cannot be
    /// copied, thus to give one here as a parameter would consume it, and the
    /// caller still reads it after the group ends. A closure that the call site
    /// captures, in the same scope as that later read, avoids the conflict of
    /// ownership.
    ///
    /// - Parameters:
    ///   - group: The task group of `waitForCompletion`.
    ///   - timeout: How long to wait before the kill of the process group.
    ///   - processGroup: The right to kill the process group of the child.
    ///   - markTimedOut: What to call when the limit comes before the cancel.
    private func addTimeoutTask(
        to group: inout TaskGroup<BodyEvent>,
        after timeout: Duration,
        processGroup: ProcessGroupKill,
        markTimedOut: @escaping @Sendable () -> Void
    ) {
        let timerClock = clock
        group.addTask {
            if (try? await timerClock.sleep(for: timeout)) != nil {
                markTimedOut()
                processGroup.kill()
            }
            return .timerFinished
        }
    }

    /// Drains one output stream of the child to its end, and puts each raw chunk
    /// into `continuation` with the stream it came from.
    ///
    /// It keeps reading past the cap of the output, thus a child that writes
    /// much never blocks on a full pipe. The `OutputCap` of the files simply
    /// drops what goes past the cap.
    ///
    /// - Parameters:
    ///   - sequence: The output stream of the child to read.
    ///   - stream: The stream each chunk carries the tag of.
    ///   - continuation: The shared queue of chunks.
    private func drain(
        _ sequence: SubprocessOutputSequence,
        from stream: ShellOutputStream,
        into continuation: AsyncStream<StreamChunk>.Continuation
    ) async {
        do {
            for try await chunk in sequence {
                let bytes = chunk.withUnsafeBytes { Array($0) }
                guard !bytes.isEmpty else { continue }
                continuation.yield(StreamChunk(stream: stream, bytes: bytes))
            }
        } catch {
            // A read that the termination monitor of the library cancelled — an
            // inherited grandchild that holds the pipe, or the kill of the group
            // of this runner — arrives as a thrown error. Read it as the end of
            // the stream.
        }
    }

    /// Drains `stream` strictly in the order the readers wrote into it, and
    /// writes each chunk to the files before it looks at the next chunk.
    ///
    /// No other caller writes to the files, thus nothing can reorder the lines —
    /// see the header of this file. Once `stream` ends, because each reader
    /// reached the end of its own stream, it finishes the files.
    ///
    /// This is also the point of the tee for each live view of the output. The
    /// bytes go on untouched: no cap, no marker of truncation and no placeholder
    /// of binary content reach a live view.
    ///
    /// A write that fails kills the process group. The task goes on until the
    /// dead group closes the pipes: the files get nothing more, but each chunk
    /// that arrived still goes to the live views.
    ///
    /// - Parameters:
    ///   - stream: The shared queue of chunks.
    ///   - output: The files of the command.
    ///   - processGroup: The right to kill the process group of the child.
    ///   - claim: Sets the cause of the stop, and gives `true`. It gives `false`
    ///     when a different cause came first.
    private func consume(
        _ stream: AsyncStream<StreamChunk>, into output: ShellCommandOutput, stopping processGroup: ProcessGroupKill,
        claim: @Sendable (StopCause) -> Bool
    ) async {
        let commandID = output.commandID
        let liveViews = outputChunkStreams
        for await chunk in stream {
            do {
                try output.append(chunk.bytes, from: chunk.stream)
            } catch {
                // `output.loss` keeps the reason. The failed write is the cause
                // of the end only when no cancel came first and the child is
                // alive. The kernel gives no identity for a child that ended.
                if await state.record(commandID: commandID)?.status == .running,
                    ProcessIdentity.of(pid: processGroup.pid) != nil, claim(.failedWrite)
                {
                    output.setStoppedByLoss(true)
                }
                processGroup.kill()
            }
            await state.outputGrew(commandID: commandID)
            for live in liveViews {
                live.send(commandID: commandID, from: chunk.stream, bytes: chunk.bytes)
            }
        }
        // The two streams are at their end, thus a failure here stops nothing.
        // `output.loss` keeps it.
        try? output.finish()
        await state.outputGrew(commandID: commandID)
    }

    // MARK: - The end of a run

    /// Why this runner stopped a child.
    private enum StopCause {
        /// The time limit of the request came.
        case timeLimit
        /// A write of the output failed.
        case failedWrite
    }

    /// Turns the end of a child into the outcome that `run` records and gives
    /// back.
    ///
    /// The end and the lost output are two facts, and a loss does not hide the
    /// end:
    ///
    ///   - A time limit always reports `.timedOut` with `absentExitCode`,
    ///     whatever way the process truly died.
    ///   - A normal end reports the code the child gave. A caller must not run a
    ///     completed command again. The status is `.completed`, or
    ///     `.outputFailed` when a write of the output failed.
    ///   - A death by signal reports `.completed` with `absentExitCode`. Only
    ///     when this runner killed the child because of a failed write, the
    ///     status is `.outputFailed`.
    ///
    /// - Parameters:
    ///   - output: The files of the command. They get the fact whether the
    ///     failed write is the cause of the end.
    ///   - cause: Why this runner stopped the child, or `nil` when it did not.
    ///   - terminationStatus: How the child ended.
    /// - Returns: The status and the exit code of the run.
    private func finalizeResult(
        of output: ShellCommandOutput, stoppedBy cause: StopCause?, terminationStatus: TerminationStatus
    ) -> Outcome {
        if cause == .timeLimit {
            return Outcome(status: .timedOut, exitCode: Self.absentExitCode)
        }
        switch terminationStatus {
        case .exited(let code):
            // The child ended by itself before the kill came.
            output.setStoppedByLoss(false)
            return Outcome(status: output.hasFailedWrite ? .outputFailed : .completed, exitCode: Int(code))
        case .signaled(let signal):
            let stoppedByLoss = cause == .failedWrite && signal == SIGKILL
            output.setStoppedByLoss(stoppedByLoss)
            return Outcome(status: stoppedByLoss ? .outputFailed : .completed, exitCode: Self.absentExitCode)
        }
    }
}

// MARK: - The runner of a capability or of a tool

extension ShellRunner {

    /// Makes the runner of one session over a store: the runner that
    /// `ShellCapability` and ``ShellTool`` give their verbs.
    ///
    /// The runner carries the store, the live view and the default directory
    /// to the run plane.
    ///
    /// - Parameters:
    ///   - store: The history and output store the runner records into.
    ///   - sessionID: The session the runner runs commands for — see
    ///     ``sessionID``.
    ///   - outputChunkStream: The live view of the output a subscribed host
    ///     reads, or `nil` to tee nothing.
    ///   - defaultWorkingDirectory: The directory a command runs in when the
    ///     call gives none, or `nil` for the current directory of this process.
    ///   - runWillSpawn: The closure that each run calls before it spawns its
    ///     child — see ``runWillSpawn``.
    init(
        store: ShellStore,
        sessionID: @escaping @Sendable () -> String?,
        outputChunkStream: ShellOutputChunkStream?,
        defaultWorkingDirectory: URL?,
        runWillSpawn: @escaping @Sendable (Request) -> Void
    ) {
        self.init(state: store.state, outputChunkStream: outputChunkStream)
        self.defaultWorkingDirectory = defaultWorkingDirectory?.path
        self.sessionID = sessionID
        self.runWillSpawn = runWillSpawn
    }
}
