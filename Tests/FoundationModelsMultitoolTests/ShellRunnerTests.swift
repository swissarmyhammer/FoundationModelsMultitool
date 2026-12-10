import Foundation
import FoundationModelsExtras
import FoundationModelsRouter
import Subprocess
import Synchronization
import System
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for `ShellRunner` — real `sh -c` children, each one spawned
/// into a new `ShellState` that a temporary directory roots.
///
/// These tests start genuine child processes (`echo`, trees of `sleep`,
/// `pgrep`). Each test that starts a tree cleans it up, through the group-kill
/// of the runner itself or through the canceler, thus nothing leaks from one
/// test to the next.
///
/// Each run here carries a completion token that
/// `ToolContext.makeCompletionToken()` mints. eventplan.md § "Consolidation
/// of the siblings" makes the `commandID` of a shell run its `correlationID` and
/// its `completionToken` — one string on two planes — thus the tests mint a
/// token exactly as the background engine does.
@Suite("ShellRunnerTests")
struct ShellRunnerTests {

    /// Owns the temporary directories this test makes. Thus they go away when
    /// the test ends, and they do not collect in `$TMPDIR` run after run.
    private let scratch = TestScratch()

    /// The name prefix of the temporary directory of one test. Thus a leaked
    /// directory is traceable to this suite.
    private static let testDirectoryNamePrefix = "shellrunner-tests"

    /// The name of the store folder inside the directory of one test.
    private static let shellStoreDirectoryName = ".shell"

    /// The captured-output cap the runner must default to, in bytes: 10 MiB.
    /// The test states the number on its own, thus a change of the default is a
    /// failure and not a silent drift.
    private static let expectedDefaultOutputCap = 10_485_760

    /// The exit code of the command that ends without success. It is not 0 and
    /// it is not the sentinel of a signal death, thus it proves the runner
    /// reports the code the child gave.
    private static let nonZeroExitCode = 2

    /// The exit code the runner reports when the run has none to report: a
    /// signal death, a time limit, or a spawn that never happened.
    private static let absentExitCode = -1

    /// A small captured-output cap, in bytes, for the test of truncation. It
    /// stands above the marker line of about 41 bytes, thus a few dozen short
    /// lines go past it.
    private static let smallOutputCap = 200

    /// How many lines the command of the truncation test writes. The cap cuts
    /// the capture well before the last one.
    private static let truncationLineCount = 60

    /// How many bytes the command of the binary test writes: `abc`, one null
    /// byte, then `def`.
    private static let binaryByteCount = 7

    /// How many lines the command of the interleaving test writes: two on
    /// standard output, and two on standard error.
    private static let interleavedLineCount = 4

    /// How many members the process tree of a group-kill test holds: the two
    /// `sleep` children the command starts.
    private static let treeMemberCount = 2

    /// The lowest marker a test picks for the sleep duration that makes its own
    /// process tree unique to `pgrep`.
    private static let markerLowerBound = 100_000

    /// The highest marker a test picks for that sleep duration.
    private static let markerUpperBound = 999_999

    /// The time limit the run of the group-kill test carries. The timer sleeps
    /// on a `GatedClock`, thus it fires when the test opens the clock, and
    /// never before the test saw the tree.
    private static let treeKillTimeout = Duration.seconds(2)

    /// The time limit of the test that proves a limit kills the command. The
    /// timer sleeps on a `GatedClock`, thus the value is what the test reads
    /// back from the clock, and not a wait on the wall clock.
    private static let shortTimeout = Duration.milliseconds(400)

    /// The line a tree command writes after its shell started each member of
    /// the tree. The `&` of the shell forks each member before the shell runs
    /// the next command, thus each member is a process when the line arrives.
    private static let readyMarker = "ready"

    /// The tail of a tree command: it writes ``readyMarker``, and then waits for
    /// each member of the tree, thus the leader stays alive as long as the
    /// tree does.
    private static let readyThenWait = "echo \(readyMarker); wait"

    /// The path of the shell the runner starts each command under.
    private static let shellPath = "/bin/sh"

    /// The command that prints the path the shell started as.
    private static let printShellPathCommand = "echo $0"

    /// The command that prints the pid of the parent of the shell.
    private static let printParentProcessCommand = "echo $PPID"

    /// The name of the file a command makes to show that it ran.
    private static let spawnMarkerName = "spawned.marker"

    /// The directory a request of the fallback test names. It need not exist:
    /// `effectiveWorkingDirectory(for:defaultWorkingDirectory:)` picks a value
    /// and resolves nothing.
    private static let requestedDirectory = "/requested-shellrunner-tests-directory"

    /// The default a runner of the fallback test carries. It need not exist
    /// either, for the same reason.
    private static let defaultDirectory = "/default-shellrunner-tests-directory"

    /// The name of the directory a test gives a runner as its default.
    private static let defaultDirectoryName = "default"

    /// The name of the directory a test names in a request.
    private static let requestedDirectoryName = "requested"

    /// The name of the FIFO that holds a gated command alive. The FIFO is in
    /// the directory of one test, and the gated command runs in that
    /// directory, thus the command names no absolute path.
    private static let gateName = "gate"

    /// The permissions of the FIFO: read and write for the owner only.
    private static let gatePermissions: mode_t = 0o600

    /// A command that writes one line and then stays alive until the test
    /// opens the gate.
    ///
    /// The shell opens the FIFO as the standard input of the group BEFORE the
    /// group writes its line. Thus the arrival of the line proves that the
    /// child holds the read end. The test holds the write end from before the
    /// child starts, thus the open of the read end does not wait for a
    /// writer. `cat` then reads until the test closes the write end, and gets
    /// the end of the file. Thus the child ends only when the test lets it
    /// end, never on a timer, and no order of events can make it wait for a
    /// writer that does not come.
    private static let gatedCommand = "{ echo one; cat > /dev/null; } < \(gateName)"

    /// A `ShellRunner` over a `ShellState` that a new temporary directory roots.
    ///
    /// `scratch` owns that directory from the moment it exists, thus a throw
    /// from `ShellState.init` cannot leave behind a directory whose path no
    /// caller learned, and no caller has to remove it.
    ///
    /// - Parameters:
    ///   - registry: The process-group registry to give the runner. The
    ///     default is a new PRIVATE `ProcessRegistry()`, and never `.global`,
    ///     thus an ordinary test never touches the process-wide instance. Give
    ///     one here when a test must read the state of the registry.
    ///   - clock: The clock the timer of a time limit sleeps on. The default is
    ///     a `GatedClock` that no test opens, thus no test waits on the real
    ///     clock. A test of a time limit gives a `GatedClock` that it opens,
    ///     thus the limit fires when the test opens the clock.
    ///   - outputChunkStream: The live view of the output the runner tees into,
    ///     or `nil` — the default — for none. A test reads it to learn when the
    ///     command started its tree.
    /// - Returns: The runner, its store, and the temporary directory.
    /// - Throws: What `TestScratch.makeDirectory` or `ShellState.init` throws.
    private func makeRunner(
        registry: ProcessRegistry = ProcessRegistry(),
        clock: any Clock<Duration> = GatedClock(),
        outputChunkStream: ShellOutputChunkStream? = nil
    ) throws -> (runner: ShellRunner, state: ShellState, directory: URL) {
        let directory = try scratch.makeDirectory(prefix: Self.testDirectoryNamePrefix)
        let state = try ShellState(
            preferredDirectory: directory.appendingPathComponent(Self.shellStoreDirectoryName))
        var runner = ShellRunner(state: state, registry: registry, clock: clock)
        runner.outputChunkStream = outputChunkStream
        return (runner, state, directory)
    }

    /// Reads `live` until the output of the run holds ``readyMarker``, and then
    /// ends the view.
    ///
    /// The wait is for an event of the run, and not for a time: the line
    /// arrives when the command wrote it, and the completion marker of the run
    /// ends the wait when the command ends with no such line. Thus no
    /// deadline can expire under machine load.
    ///
    /// - Parameter live: The live view of the output of the run.
    /// - Returns: `true` when the line arrived, or `false` when the run ended
    ///   first.
    private static func waitForReadiness(on live: ShellOutputChunkStream) async -> Bool {
        defer { live.finish() }
        var output = ""
        for await event in live {
            switch event.kind {
            case .output(_, let bytes):
                output += String(decoding: bytes, as: UTF8.self)
                if output.contains(readyMarker) {
                    return true
                }
            case .gap:
                continue
            case .completed:
                return false
            }
        }
        return false
    }

    /// A sleep duration no other test uses, thus `pgrep -f` on it matches the
    /// process tree of one test only.
    ///
    /// - Returns: The marker, in whole seconds.
    private static func makeMarker() -> Int {
        Int.random(in: markerLowerBound...markerUpperBound)
    }

    /// The pids of the live processes whose whole command line matches
    /// `pattern`, through `pgrep -f`.
    ///
    /// `Subprocess.run` reads the output and waits for the exit with no
    /// blocked thread, thus the test holds no thread of the Swift
    /// cooperative pool while `pgrep` runs.
    ///
    /// - Parameter pattern: The pattern `pgrep -f` reads.
    /// - Returns: The pids, and an empty list when `pgrep` finds none.
    private func processIDs(matching pattern: String) async -> [pid_t] {
        let result = try? await Subprocess.run(
            .path(FilePath("/usr/bin/pgrep")),
            arguments: Arguments(["-f", pattern]),
            input: .none,
            output: .string(limit: .max),
            error: .discarded
        )
        let text = result?.standardOutput ?? ""
        return text.split(separator: "\n").compactMap { pid_t($0) }
    }

    /// Waits until each process of `members` exited, and counts the waits
    /// that ended.
    ///
    /// Each member is a grandchild of this process, thus this process cannot
    /// reap it, and the system reaps it at a time this process does not
    /// control. The wait is on the exit event of the kernel for each member
    /// (``ProcessExitWait/waitUntilGone(_:)``), and not on time. The end of
    /// each wait is the result, thus no state is read again after the waits:
    /// a second read can see a member in the exit window as live, or see a
    /// new process that took the pid again. A member that the kill missed
    /// never exits, and that wait is the failure of the test.
    ///
    /// - Parameter members: The pids of the tree, read while the tree ran.
    /// - Returns: The count of the members whose wait ended. It is equal to
    ///   the count of `members` when this call returns.
    private func exitedCount(of members: [pid_t]) async -> Int {
        var exited = 0
        for member in members {
            await ProcessExitWait.waitUntilGone(member)
            exited += 1
        }
        return exited
    }

    /// Waits until the store holds a line of `commandID`, and reads the lines.
    ///
    /// The wait is for an event: `ShellState.waitForStoredLines` ends when the
    /// store wrote the first line. Each caller runs a gated command, which
    /// cannot end before the test opens its gate, thus the line arrives while
    /// the command still runs, however slow the machine is.
    ///
    /// - Parameters:
    ///   - state: The store to read.
    ///   - commandID: The completion token of the run.
    /// - Returns: The lines of the run.
    /// - Throws: What `ShellState.getLines` throws.
    private func waitForLines(in state: ShellState, commandID: String) async throws -> [LogLine] {
        await state.waitForStoredLines(commandID: commandID, atLeast: 1)
        return try await state.getLines(commandID: commandID)
    }

    /// Reads `events` until the output of the run holds `marker`.
    ///
    /// The wait is for an event of the run, and not for a time. The iterator
    /// stays with the caller, thus a test can wait for several markers of one
    /// run, one after the other. When the run or the stream ends first, the
    /// test records an issue with the result of the run.
    ///
    /// - Parameters:
    ///   - marker: The text to wait for.
    ///   - events: The iterator of the live view of the output of the run.
    ///   - run: The task of the run, which gives the result for the issue.
    /// - Returns: `true` when the marker arrived, or `false` when the run or
    ///   the stream ended first.
    private static func waitForOutput(
        containing marker: String, from events: inout ShellOutputChunkStream.Iterator,
        run: Task<ShellRunner.Outcome, any Error>
    ) async -> Bool {
        var output = ""
        reading: while let event = await events.next() {
            switch event.kind {
            case .output(_, let bytes):
                output += String(decoding: bytes, as: UTF8.self)
                if output.contains(marker) {
                    return true
                }
            case .gap:
                continue
            case .completed:
                break reading
            }
        }
        let result = await run.result
        Issue.record("the output never held \(marker); the run gave \(result)")
        return false
    }

    /// Releases `gate` for the command of the run under `token`. The release
    /// also ends when the process of that command exits before it reads the
    /// line.
    ///
    /// The pid of the command is the pid that the store holds for the run.
    /// The caller calls this only after an event that the command made while
    /// it ran (a line of its output), thus the child registered its pid
    /// before. The release then ends on the first of two events: the command
    /// opens the gate, or the process of the command exits. When the command
    /// is gone, the test records an issue with the result of the run, and no
    /// wait stays open.
    ///
    /// - Parameters:
    ///   - gate: The gate the command waits on.
    ///   - token: The completion token of the run.
    ///   - state: The store of the run.
    ///   - run: The task of the run, which gives the result for the issue.
    /// - Returns: `true` when the command got the line.
    /// - Throws: What ``ShellCommandGate/release(whileAlive:)`` throws.
    private static func release(
        _ gate: ShellCommandGate, forCommandOf token: String, in state: ShellState,
        run: Task<ShellRunner.Outcome, any Error>
    ) async throws -> Bool {
        if let pid = await state.runningProcess(commandID: token),
            try await gate.release(whileAlive: pid) == .reached
        {
            return true
        }
        let result = await run.result
        Issue.record("the command ended before the gate released it; the run gave \(result)")
        return false
    }

    /// Makes a directory named `name` inside the directory of one test, thus a
    /// test has a working directory that is not the current directory of this
    /// process.
    ///
    /// - Parameters:
    ///   - name: The name of the new directory.
    ///   - directory: The directory of the test that holds it.
    /// - Returns: The new directory.
    /// - Throws: What `FileManager.createDirectory` throws.
    private func makeWorkDirectory(named name: String, in directory: URL) throws -> URL {
        let workDirectory = directory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(
            at: workDirectory, withIntermediateDirectories: true)
        return workDirectory
    }

    /// Makes the FIFO that `gatedCommand` reads in `directory`, opens its
    /// write end, and then starts `gatedCommand` through `runner` in that
    /// directory, on a new task.
    ///
    /// The test holds the write end BEFORE the child starts. Thus the child
    /// opens the read end at once, and it stays alive until the caller gives
    /// the write end to `openGate(_:)`. A check that needs a live child thus
    /// does not depend on a timer. When a test stops before it opens the gate,
    /// the release of the handle closes the write end, and the child ends.
    ///
    /// - Parameters:
    ///   - runner: The runner that starts the command.
    ///   - token: The completion token of the run.
    ///   - directory: The directory of the test.
    ///   - timeout: The time limit of the run, or `nil` — the default — for
    ///     none.
    /// - Returns: The task of the run, and the write end of the FIFO that
    ///   lets it end.
    /// - Throws: The `POSIXError` of `mkfifo(2)` or `open(2)` when it fails.
    private func startGatedRun(
        of runner: ShellRunner, token: String, in directory: URL, timeout: Duration? = nil
    ) throws -> (run: Task<ShellRunner.Outcome, any Error>, gate: FileHandle) {
        let path = directory.appendingPathComponent(Self.gateName, isDirectory: false).path
        guard mkfifo(path, Self.gatePermissions) == 0 else {
            throw Self.lastPOSIXError()
        }
        let gate = try Self.openWriteEnd(ofFIFOAt: path)
        let run = Task {
            try await runner.run(
                .init(
                    command: Self.gatedCommand, completionToken: token,
                    workingDirectory: directory.path, timeout: timeout))
        }
        return (run, gate)
    }

    /// Opens the write end of the FIFO at `path`, with no wait for a reader.
    ///
    /// An `open(2)` of the write end with `O_NONBLOCK` fails with `ENXIO` when
    /// no reader holds the FIFO. Thus the function first opens a read end with
    /// `O_NONBLOCK`, which never waits, then opens the write end, and then
    /// closes its own read end. Each descriptor carries `O_CLOEXEC`, thus no
    /// child of this process gets a copy of the write end, and the close of
    /// the handle is the one close that the gated command waits for.
    ///
    /// - Parameter path: The path of the FIFO.
    /// - Returns: A handle on the write end, which closes the descriptor when
    ///   it is released.
    /// - Throws: The `POSIXError` of `open(2)` when it fails.
    private static func openWriteEnd(ofFIFOAt path: String) throws -> FileHandle {
        let readEnd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard readEnd >= 0 else { throw lastPOSIXError() }
        defer { close(readEnd) }
        let writeEnd = open(path, O_WRONLY | O_NONBLOCK | O_CLOEXEC)
        guard writeEnd >= 0 else { throw lastPOSIXError() }
        return FileHandle(fileDescriptor: writeEnd, closeOnDealloc: true)
    }

    /// The `POSIXError` that the current `errno` names.
    ///
    /// - Returns: The error of `errno`, or `EIO` when `errno` names no code
    ///   that `POSIXErrorCode` knows.
    private static func lastPOSIXError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    /// Lets a gated command end: closes the write end of the FIFO. `cat` then
    /// reads the end of the file, and the command ends.
    ///
    /// The close never waits. The gated command opens the read end before it
    /// writes its first line, thus call this only after that line arrived.
    ///
    /// - Parameter gate: The write end that `startGatedRun(of:token:in:)`
    ///   opened.
    /// - Throws: What `FileHandle.close()` throws.
    private func openGate(_ gate: FileHandle) throws {
        try gate.close()
    }

    /// Runs `/bin/pwd` through `runner` and gives back the directory it printed.
    ///
    /// `/bin/pwd` prints the physical directory (`/var` becomes `/private/var`
    /// on macOS), thus a caller compares the result against `resolvedPath(_:)`
    /// of the directory it expects — the one resolver of this module.
    ///
    /// - Parameters:
    ///   - runner: The runner that starts the command.
    ///   - state: The store the runner writes the output into.
    ///   - workingDirectory: The directory the request names, or `nil` for a
    ///     request that names none.
    /// - Returns: The one line the command printed.
    /// - Throws: What `ShellRunner.run` or `ShellState.getLines` throws, or a
    ///   failed `#require` when the command printed nothing.
    private func printedWorkingDirectory(
        of runner: ShellRunner, in state: ShellState, workingDirectory: String?
    ) async throws -> String {
        let token = ToolContext.makeCompletionToken()
        _ = try await runner.run(
            .init(
                command: "/bin/pwd", completionToken: token,
                workingDirectory: workingDirectory))
        let lines = try await state.getLines(commandID: token)
        return try #require(lines.first?.text, "pwd printed nothing")
    }

    // MARK: - The kill of a process group takes down the whole tree

    /// The load-bearing test: a `sh -c 'sleep N & sleep N & …'` tree that the
    /// own-process-group spawn of the runner started must die whole when the
    /// time limit fires the group kill. No `sleep` survives.
    ///
    /// The timer of the limit sleeps on a `GatedClock`. The test opens the
    /// clock only after the tree reported that it runs, thus the kill always
    /// finds the whole tree, whatever the load of the machine.
    @Test("the group kill at the time limit leaves no survivor in the process tree")
    func timeoutGroupKillLeavesNoSurvivorsInProcessTree() async throws {
        let clock = GatedClock()
        let live = ShellOutputChunkStream()
        let (runner, _, _) = try makeRunner(clock: clock, outputChunkStream: live)
        let token = ToolContext.makeCompletionToken()

        let marker = Self.makeMarker()
        let pattern = "sleep \(marker)"

        let runTask = Task {
            try await runner.run(
                .init(
                    command: "sleep \(marker) & sleep \(marker) & \(Self.readyThenWait)",
                    completionToken: token, timeout: Self.treeKillTimeout))
        }
        try await endingShellRun(runTask) {
            #expect(await Self.waitForReadiness(on: live), "the sleep tree never reported that it runs")
            let members = await processIDs(matching: pattern)
            #expect(members.count >= Self.treeMemberCount, "expected the sleep tree to run, saw \(members.count)")

            clock.open()
            let outcome = try await runTask.value
            #expect(outcome.status == .timedOut)
            #expect(outcome.exitCode == Self.absentExitCode)
            #expect(clock.recordedSleeps == [Self.treeKillTimeout])

            let exited = await exitedCount(of: members)
            #expect(exited == members.count, "the group kill left \(members.count - exited) survivor(s)")
        }
    }

    // MARK: - The default captured-output cap

    @Test("the default captured-output cap is 10 MiB")
    func defaultOutputCapIsTenMiB() {
        #expect(ShellRunner.defaultMaxOutputSize == Self.expectedDefaultOutputCap)
    }

    // MARK: - The round trip of one echo

    @Test("an echo round trip captures one line and exits zero")
    func echoRoundTripCapturesOneLineAndExitsZero() async throws {
        let (runner, state, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()

        let outcome = try await runner.run(.init(command: "echo hi", completionToken: token))
        #expect(outcome.status == .completed)
        #expect(outcome.exitCode == 0)

        let lines = try await state.getLines(commandID: token)
        #expect(lines == [LogLine(lineNumber: 1, text: "hi")])
    }

    // MARK: - An exit code is data, and not an error of the tool

    @Test("an exit code of zero is reported and successful")
    func zeroExitIsReportedAndSuccessful() async throws {
        let (runner, _, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()

        let outcome = try await runner.run(.init(command: "exit 0", completionToken: token))
        #expect(outcome.status == .completed)
        #expect(outcome.exitCode == 0)
    }

    @Test("an exit code that is not zero is reported, and it is not a thrown error")
    func nonZeroExitIsReportedAndNotAThrownError() async throws {
        let (runner, _, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()

        // A run that ends without success is a call that WORKED, and it reports
        // the code the child gave.
        let outcome = try await runner.run(
            .init(command: "exit \(Self.nonZeroExitCode)", completionToken: token))
        #expect(outcome.status == .completed)
        #expect(outcome.exitCode == Self.nonZeroExitCode)
    }

    @Test("a death by signal reports the absent exit code")
    func signalDeathReportsTheAbsentExitCode() async throws {
        let (runner, _, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()

        // The shell kills itself. A death by signal has no exit code to report,
        // and it is not a time limit.
        let outcome = try await runner.run(.init(command: "kill -KILL $$", completionToken: token))
        #expect(outcome.status == .completed)
        #expect(outcome.exitCode == Self.absentExitCode)
    }

    // MARK: - The environment stands on top of the inherited environment

    @Test("the requested environment stands on top of the inherited environment")
    func requestedEnvironmentIsAddedOnTopOfTheInheritedOne() async throws {
        let (runner, state, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()

        // SHELLRUNNER_TEST comes from the request. HOME is inherited, and it
        // must survive.
        let outcome = try await runner.run(
            .init(
                command: #"printf '%s|%s' "$SHELLRUNNER_TEST" "${HOME:+haveHOME}""#,
                completionToken: token,
                environment: ["SHELLRUNNER_TEST": "present"]))
        #expect(outcome.status == .completed)

        let lines = try await state.getLines(commandID: token)
        #expect(lines == [LogLine(lineNumber: 1, text: "present|haveHOME")])
    }

    // MARK: - The working directory

    @Test("the command runs in the requested working directory")
    func runsInRequestedWorkingDirectory() async throws {
        let (runner, state, directory) = try makeRunner()
        let requested = try makeWorkDirectory(named: Self.requestedDirectoryName, in: directory)

        let printed = try await printedWorkingDirectory(
            of: runner, in: state, workingDirectory: requested.path)

        let expected = resolvedPath(requested.path)
        #expect(printed == expected, "pwd printed \(printed); expected \(expected)")
    }

    /// The composition supplies the default: a request that names no directory
    /// runs in `defaultWorkingDirectory`, and not in the current directory of
    /// this process. The default is a temporary directory, thus it cannot be
    /// the process directory by accident.
    @Test("a request with no directory runs in the runner default")
    func aRequestWithNoDirectoryRunsInTheRunnerDefault() async throws {
        var (runner, state, directory) = try makeRunner()
        let fallback = try makeWorkDirectory(named: Self.defaultDirectoryName, in: directory)
        runner.defaultWorkingDirectory = fallback.path

        let printed = try await printedWorkingDirectory(
            of: runner, in: state, workingDirectory: nil)

        let expected = resolvedPath(fallback.path)
        #expect(printed == expected, "pwd printed \(printed); expected \(expected)")
    }

    /// A directory the request names wins over the default of the runner.
    @Test("a request directory wins over the runner default")
    func aRequestDirectoryWinsOverTheRunnerDefault() async throws {
        var (runner, state, directory) = try makeRunner()
        let fallback = try makeWorkDirectory(named: Self.defaultDirectoryName, in: directory)
        let requested = try makeWorkDirectory(named: Self.requestedDirectoryName, in: directory)
        runner.defaultWorkingDirectory = fallback.path

        let printed = try await printedWorkingDirectory(
            of: runner, in: state, workingDirectory: requested.path)

        let expected = resolvedPath(requested.path)
        #expect(printed == expected, "pwd printed \(printed); expected \(expected)")
    }

    // MARK: - The cap cuts at a line boundary, and it marks the cut

    @Test("output just past the cap is cut at a line boundary, with the marker")
    func outputJustOverCapTruncatesAtLineBoundaryWithMarker() async throws {
        let directory = try scratch.makeDirectory(prefix: Self.testDirectoryNamePrefix)
        let state = try ShellState(
            preferredDirectory: directory.appendingPathComponent(Self.shellStoreDirectoryName))
        // A small cap that still stands above the marker line, thus a few dozen
        // short lines go past it. `ShellCommandOutputTests` covers the logic of the
        // cap itself; this test proves the runner carries truncation and the
        // marker through to the log.
        let runner = ShellRunner(
            state: state, maxOutputSize: Self.smallOutputCap, registry: ProcessRegistry())
        let token = ToolContext.makeCompletionToken()

        let outcome = try await runner.run(
            .init(
                command: "for i in $(seq 1 \(Self.truncationLineCount)); do echo \"line$i\"; done",
                completionToken: token))
        #expect(outcome.status == .completed)
        #expect(outcome.exitCode == 0)

        let lines = try await state.getLines(commandID: token)
        // The cut falls on a line boundary — no part line — and the marker is
        // last.
        #expect(lines.first?.text == "line1")
        #expect(!lines.map(\.text).contains("line\(Self.truncationLineCount)"))
        #expect(lines.last?.text == "[Output truncated - exceeded size limit]")
    }

    // MARK: - The placeholder of binary content

    @Test("a null byte in the output gives the binary placeholder")
    func nullByteInOutputYieldsBinaryPlaceholder() async throws {
        let (runner, state, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()

        // Seven bytes: a b c NUL d e f. The null starts the binary detection.
        _ = try await runner.run(.init(command: #"printf 'abc\000def'"#, completionToken: token))

        let lines = try await state.getLines(commandID: token)
        #expect(
            lines == [LogLine(lineNumber: 1, text: "[Binary content: \(Self.binaryByteCount) bytes]")]
        )
    }

    // MARK: - Each stream keeps its own write order

    /// `ShellRunner` reads standard output and standard error on two reader
    /// tasks that the runtime schedules on their own, and both funnel their
    /// chunks into one shared stream. One consumer then flushes what it takes
    /// off that queue, in the order it takes it.
    ///
    /// That order is NOT the wall-clock write order of the child: when both
    /// readers hold a chunk, ordinary task scheduling picks which one comes
    /// first, and under load one reader can wait long enough that a later chunk
    /// of the OTHER stream lands first.
    ///
    /// What the package DOES guarantee, because one reader task drains each
    /// stream in sequence, is that the lines of a single stream land in the
    /// order the child wrote them, and that no line of either stream goes away
    /// or arrives twice. This test states that guarantee, and no more.
    ///
    /// The writes alternate in fixed steps, and no step waits on time. The
    /// command waits on its own `ShellCommandGate` after each write: one gate
    /// for each wait. The test reads the write on the live view, and only then
    /// releases the gate of that step. One gate for all the waits is not
    /// correct: a release closes its write end only after the write, and in
    /// that interval the shell can open the same FIFO for the next wait. That
    /// open ends at once on the write end of the step before, and the close of
    /// that write end gives the next `read` the end of the file. The shell then
    /// goes past the next wait with no release.
    ///
    /// When the shell exits before it reads a release — a kill from outside,
    /// for example — the release ends on the exit event of the shell, and the
    /// test records the result of the run. Thus that fault is a failure of
    /// the test, and never a wait with no end.
    @Test("standard output and standard error each keep their own write order")
    func stdoutAndStderrEachStayInWriteOrderWithAlternatingWrites() async throws {
        let live = ShellOutputChunkStream()
        let (runner, state, _) = try makeRunner(outputChunkStream: live)
        let token = ToolContext.makeCompletionToken()
        let afterOut1 = try ShellCommandGate()
        let afterErr1 = try ShellCommandGate()
        let afterOut2 = try ShellCommandGate()
        var events = live.makeAsyncIterator()
        defer { live.finish() }

        let command = """
            printf 'out1\\n'; \(afterOut1.waitCommand)
            printf 'err1\\n' >&2; \(afterErr1.waitCommand)
            printf 'out2\\n'; \(afterOut2.waitCommand)
            printf 'err2\\n' >&2
            """
        let runTask = Task { try await runner.run(.init(command: command, completionToken: token)) }
        try await endingShellRun(runTask) {
            for (step, gate) in [("out1", afterOut1), ("err1", afterErr1), ("out2", afterOut2)] {
                let wrote = await Self.waitForOutput(containing: step, from: &events, run: runTask)
                try #require(wrote, "the step \(step) never wrote")
                let released = try await Self.release(gate, forCommandOf: token, in: state, run: runTask)
                try #require(released, "the gate after the step \(step) did not reach the command")
            }
            _ = try await runTask.value
            let lines = try await state.getLines(commandID: token)

            // Each line arrived exactly one time — none went away, and none came
            // twice — whatever order the two streams happened to take.
            #expect(lines.count == Self.interleavedLineCount)
            #expect(Set(lines.map(\.text)) == ["out1", "out2", "err1", "err2"])

            // The lines of one stream stand in write order.
            #expect(lines.filter { $0.text.hasPrefix("out") }.map(\.text) == ["out1", "out2"])
            #expect(lines.filter { $0.text.hasPrefix("err") }.map(\.text) == ["err1", "err2"])
        }
    }

    // MARK: - The output reaches the store while the command still runs

    @Test("lines are visible in the store while the command still runs")
    func linesAreVisibleInShellStateWhileTheCommandIsStillRunning() async throws {
        let (runner, state, directory) = try makeRunner()
        let token = ToolContext.makeCompletionToken()
        let (runTask, gate) = try startGatedRun(of: runner, token: token, in: directory)
        try await endingShellRun(runTask, closing: gate) {
            let lines = try await waitForLines(in: state, commandID: token)
            #expect(lines == [LogLine(lineNumber: 1, text: "one")])

            // The record must still read `running`: the child stays alive until
            // the test opens the gate below.
            let record = await state.record(commandID: token)
            #expect(record?.status == .running)

            try openGate(gate)
            let outcome = try await runTask.value
            #expect(outcome.status == .completed)
        }
    }

    // MARK: - The canceler

    /// The canceler stops a long command and reports `.stopped`.
    ///
    /// `killpg(SIGKILL)` on the own process group of the child is
    /// authoritative, thus the honest outcome is `.stopped` and never
    /// `.cancelled` — the contract of `RunKind.process`.
    @Test("the canceler stops a long command, reports .stopped, and leaves no child")
    func cancelerStopsALongCommandAndReportsStopped() async throws {
        let live = ShellOutputChunkStream()
        let (runner, state, _) = try makeRunner(outputChunkStream: live)
        let token = ToolContext.makeCompletionToken()
        let marker = Self.makeMarker()
        let pattern = "sleep \(marker)"

        let runTask = Task {
            try await runner.run(
                .init(command: "sleep \(marker) & \(Self.readyThenWait)", completionToken: token))
        }
        try await endingShellRun(runTask) {
            #expect(await Self.waitForReadiness(on: live), "the command never reported that it runs")
            let members = await processIDs(matching: pattern)
            #expect(members.count >= 1, "expected the command to run, saw \(members.count)")

            let outcome = await runner.canceler(completionToken: token)()
            #expect(outcome == .stopped)

            let exited = await exitedCount(of: members)
            #expect(exited == members.count, "the canceler left \(members.count - exited) survivor(s)")

            _ = try? await runTask.value
            let record = try #require(await state.record(commandID: token))
            #expect(record.status == .killed)
        }
    }

    /// The canceler never sends a kill after the run reaped its child.
    ///
    /// After the reap, the kernel can give the pid of the child to a new
    /// process, and that process can lead its own group. A late `killpg` with
    /// the old pid can thus kill an unrelated process — in a parallel run, the
    /// shell of another test.
    ///
    /// The test drives the late path in a fixed order, with no real pid reuse:
    /// a recorder stands in for the kill, and the hook
    /// `cancelerWillSignal` holds the canceler after it took the process group
    /// and before it sends its kill. While the canceler waits there, the test
    /// lets the child end and waits until the run returned, thus until
    /// `Subprocess.run` reaped the child. Only then does the canceler go on.
    /// The kills the recorder holds at the end must be the kills it held when
    /// the run returned.
    @Test("the canceler sends no kill after the run reaped its child")
    func cancelerSendsNoKillAfterTheRunReapedItsChild() async throws {
        let kills = KillRecorder()
        var (runner, state, directory) = try makeRunner()
        let entered = TestGate()
        let (released, releasedContinuation) = AsyncStream<Void>.makeStream()
        runner.signalProcessGroup = { pid in kills.record(pid) }
        runner.cancelerWillSignal = {
            entered.open()
            for await _ in released {}
        }
        let token = ToolContext.makeCompletionToken()
        let (runTask, gate) = try startGatedRun(of: runner, token: token, in: directory)
        defer { releasedContinuation.finish() }

        try await endingShellRun(runTask, closing: gate) {
            // The first line is stored inside the body, after the registration of
            // the process group, thus the canceler finds a group to kill.
            _ = try await waitForLines(in: state, commandID: token)
            let canceler = runner.canceler(completionToken: token)
            // The wait for the hook also ends when the canceler ends first.
            let cancel = try await EventRace.watch(
                { await canceler() }, untilOpen: entered,
                orFail: "the canceler ended before it came to the hook before its kill")

            try openGate(gate)
            _ = try await runTask.value
            let killsAtReap = kills.count

            releasedContinuation.finish()
            #expect(try await cancel.task.value == .stopped)
            #expect(
                kills.count == killsAtReap,
                "the canceler sent \(kills.count - killsAtReap) kill(s) after the run reaped its child")
        }
    }

    /// The canceler signals the whole process group, and not the leader alone:
    /// a command that put a child in the background dies with its tree.
    @Test("the canceler kills the whole process group, and not the leader alone")
    func cancelerKillsTheWholeProcessGroupAndNotTheLeaderAlone() async throws {
        let live = ShellOutputChunkStream()
        let (runner, _, _) = try makeRunner(outputChunkStream: live)
        let token = ToolContext.makeCompletionToken()
        let marker = Self.makeMarker()
        let pattern = "sleep \(marker)"

        let runTask = Task {
            try await runner.run(
                .init(
                    command: "sleep \(marker) & sleep \(marker) & \(Self.readyThenWait)",
                    completionToken: token))
        }
        try await endingShellRun(runTask) {
            #expect(await Self.waitForReadiness(on: live), "the sleep tree never reported that it runs")
            let members = await processIDs(matching: pattern)
            #expect(members.count >= Self.treeMemberCount, "expected the sleep tree to run, saw \(members.count)")

            let outcome = await runner.canceler(completionToken: token)()
            #expect(outcome == .stopped)

            let exited = await exitedCount(of: members)
            #expect(
                exited == members.count, "the canceler left \(members.count - exited) member(s) of the group alive")

            _ = try? await runTask.value
        }
    }

    // MARK: - The wall clock of the time limit, and the default of no limit

    /// The gated command cannot end by itself: it ends only when the test
    /// opens its gate, and the test holds the gate shut until the run ended.
    /// Thus a run that ends proves that the limit killed the command, and the
    /// clock proves that the limit the request named is the one that fired.
    @Test("the requested time limit kills well before the command would end")
    func requestedTimeoutKillsWellBeforeTheCommandWouldFinish() async throws {
        let clock = GatedClock()
        let (runner, _, directory) = try makeRunner(clock: clock)
        let token = ToolContext.makeCompletionToken()
        let (runTask, gate) = try startGatedRun(
            of: runner, token: token, in: directory, timeout: Self.shortTimeout)
        try await endingShellRun(runTask, closing: gate) {
            clock.open()
            let outcome = try await runTask.value

            #expect(outcome.status == .timedOut)
            #expect(outcome.exitCode == Self.absentExitCode)
            #expect(clock.recordedSleeps == [Self.shortTimeout])
            try openGate(gate)
        }
    }

    /// With no limit the command runs to its own end. The command writes one
    /// line and then waits on a `ShellCommandGate`, thus it cannot end before
    /// the test releases it. The test waits until the store holds that line,
    /// thus the child registered its pid. The release returns only after the
    /// command opened the FIFO, or after the command exited, thus no wait
    /// stays open. The command then ends by itself. The timer of a limit
    /// sleeps on the `GatedClock` of the runner. A clock that recorded no
    /// sleep proves that the runner started no timer at all.
    @Test("no time limit applies when the request asks for none")
    func noTimeoutIsAppliedWhenNoneRequested() async throws {
        let clock = GatedClock()
        let (runner, state, _) = try makeRunner(clock: clock)
        let token = ToolContext.makeCompletionToken()
        let gate = try ShellCommandGate()

        let runTask = Task {
            try await runner.run(
                .init(command: "printf 'ready\\n'; \(gate.waitCommand)", completionToken: token))
        }
        try await endingShellRun(runTask) {
            await state.waitForStoredLines(commandID: token, atLeast: 1)
            let released = try await Self.release(gate, forCommandOf: token, in: state, run: runTask)
            try #require(released, "the gate did not reach the command")
            let outcome = try await runTask.value

            #expect(outcome.status == .completed)
            #expect(outcome.exitCode == 0)
            #expect(clock.recordedSleeps.isEmpty, "a run with no limit slept on its clock: \(clock.recordedSleeps)")
        }
    }

    // MARK: - The registry across one run

    /// `run(_:)` registers the pid of the child right after
    /// `state.registerProcess` — thus it is visible in the registry while the
    /// command still runs — and it deregisters the pid on the teardown, thus a
    /// run that ended leaves a private registry empty again.
    @Test("a run registers its child while it runs, and deregisters it at the end")
    func runRegistersTheChildDuringExecutionAndDeregistersAfterCompletion() async throws {
        let registry = ProcessRegistry()
        let (runner, state, directory) = try makeRunner(registry: registry)
        let token = ToolContext.makeCompletionToken()
        let (runTask, gate) = try startGatedRun(of: runner, token: token, in: directory)
        try await endingShellRun(runTask, closing: gate) {
            // The line arrives only after the child started, and the child stays
            // alive until the test opens the gate. Thus the registry certainly
            // holds the pid at this point.
            _ = try await waitForLines(in: state, commandID: token)
            #expect(
                !registry.registeredPids.isEmpty,
                "expected the pid of the child to be registered while it runs")

            try openGate(gate)
            _ = try await runTask.value

            #expect(
                registry.registeredPids.isEmpty,
                "expected the registry to be empty once the run ended")
        }
    }

    // MARK: - The record is finalized when the body throws

    /// The child never spawns — the working directory does not exist — thus the
    /// spawn throws before the body of the run ever starts. The command did not
    /// run, thus the history must not count it as a run, and a cancel must not
    /// wait for a process that never comes.
    @Test("a working directory that is absent leaves no record, and a later cancel ends")
    func anAbsentWorkingDirectoryLeavesNoRecord() async throws {
        let (runner, state, directory) = try makeRunner()
        let token = ToolContext.makeCompletionToken()
        let missing = directory.appendingPathComponent("does-not-exist", isDirectory: true)

        await #expect(throws: (any Error).self) {
            _ = try await runner.run(
                .init(command: "echo hi", completionToken: token, workingDirectory: missing.path))
        }

        #expect(await state.listCommands().isEmpty)
        #expect(await runner.canceler(completionToken: token)() == .stopped)
    }

    /// A blank line is a line that the command wrote, thus it has a number.
    @Test("a blank line of the output is stored")
    func aBlankLineIsStored() async throws {
        let (runner, state, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()

        _ = try await runner.run(.init(command: #"printf 'a\n\nb\n'"#, completionToken: token))

        let lines = try await state.getLines(commandID: token)
        #expect(lines.map(\.text) == ["a", "", "b"])
    }

    /// The refused command has no record. A cancel that comes after the refusal
    /// must not wait for a process that never comes.
    @Test("a cancel after a refusal for the length ends, and no record stays")
    func aCancelAfterARefusalForTheLengthEnds() async throws {
        let (runner, state, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()
        let command = "#" + String(repeating: "a", count: ShellRunner.systemArgumentLimit)

        await #expect(throws: (any Error).self) {
            _ = try await runner.run(.init(command: command, completionToken: token))
        }

        #expect(await state.listCommands().isEmpty)
        #expect(await runner.canceler(completionToken: token)() == .stopped)
    }

    /// The text of a report about the loss of output.
    ///
    /// - Parameters:
    ///   - token: The completion token of the run.
    ///   - state: The store of the run.
    /// - Returns: The text, or an empty text when the report has none.
    private static func lossNote(of token: String, in state: ShellState) async -> String {
        guard case .string(let note)? = await Execute.reportFields(of: token, in: state)[Execute.lossField] else {
            return ""
        }
        return note
    }

    /// Runs a command that stores one line and waits on `gate`, makes the next
    /// write of its output fail, and then opens the gate.
    ///
    /// - Parameters:
    ///   - command: What the command does after the gate.
    ///   - gate: The gate. Each run needs a new one.
    ///   - token: The completion token of the run.
    ///   - runner: The runner.
    ///   - isIndex: `true` when the write of the index must fail, and `false`
    ///     for the write of the standard output.
    /// - Returns: How the run ended.
    private static func runWithAFailedWrite(
        _ command: String, after gate: ShellCommandGate, as token: String, on runner: ShellRunner, ofIndex isIndex: Bool
    ) async throws -> ShellRunner.Outcome {
        let state = runner.state
        let run = Task {
            try await runner.run(
                .init(command: "echo first; \(gate.waitCommand); \(command)", completionToken: token))
        }
        await state.waitForStoredLines(commandID: token, atLeast: 1)
        let pid = try #require(await state.runningProcess(commandID: token))
        try #require(await state.record(commandID: token)).output.failWrites(ofIndex: isIndex)
        try #require(try await gate.release(whileAlive: pid) == .reached)
        return try await run.value
    }

    /// A write of the output that fails, as on a full disk, stops the command.
    /// The command waits on a gate that the test never opens, thus the run ends
    /// only because the runner kills it.
    @Test("a failed write of the output stops the command, and the stored lines stay readable")
    func aFailedWriteOfTheOutputStopsTheCommand() async throws {
        let (runner, state, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()
        let closed = try ShellCommandGate()

        let outcome = try await Self.runWithAFailedWrite(
            "echo more; \(closed.waitCommand)", after: ShellCommandGate(), as: token, on: runner, ofIndex: false)

        #expect(outcome.status == .outputFailed)
        #expect(outcome.exitCode == ShellRunner.absentExitCode)
        let record = try #require(await state.record(commandID: token))
        #expect(record.status.rawValue == "output_failed")
        #expect(record.completedAt != nil)
        #expect(try await state.getLines(commandID: token).map(\.text) == ["first"])
        #expect(await Self.lossNote(of: token, in: state).contains("was stopped"))
        #expect(await Execute.outcome(of: token, in: state) == .failed)
    }

    /// The last line has no line end, thus its record is written after the two
    /// streams ended: the command ended by itself before the write fails.
    @Test("a command that ended before a failed write keeps its exit code", arguments: [0, 3])
    func anEndedCommandKeepsItsExitCode(code: Int) async throws {
        let (runner, state, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()

        let outcome = try await Self.runWithAFailedWrite(
            "printf last; exit \(code)", after: ShellCommandGate(), as: token, on: runner, ofIndex: true)

        #expect(outcome.status == .outputFailed)
        #expect(outcome.exitCode == code)
        #expect(await state.record(commandID: token)?.exitCode == code)
        let note = await Self.lossNote(of: token, in: state)
        #expect(note.contains("is lost") && !note.contains("stopped"), "note: \(note)")
        #expect(await Execute.outcome(of: token, in: state) == (code == 0 ? .succeeded : .failed))
        #expect(Execute.failureValue(of: outcome) == (code == 0 ? nil : .int(code)))
    }

    /// The live view needs no disk, thus it also gets the output that the files
    /// do not have.
    @Test("the live view gets each byte that arrived, also after a failed write")
    func theLiveViewGetsTheOutputAfterAFailedWrite() async throws {
        let live = ShellOutputChunkStream()
        let (runner, _, _) = try makeRunner(outputChunkStream: live)
        let token = ToolContext.makeCompletionToken()

        _ = try await Self.runWithAFailedWrite(
            "echo lost; echo error >&2", after: ShellCommandGate(), as: token, on: runner, ofIndex: false)

        live.finish()
        var delivered: [ShellOutputStream: [UInt8]] = [:]
        for await event in live {
            if case .output(let stream, let bytes) = event.kind { delivered[stream, default: []] += bytes }
        }
        let info = try #require(live.outputInfo(for: token))
        #expect(delivered[.stdout] == Array("first\nlost\n".utf8))
        #expect(delivered[.stdout]?.count == info.stdout.arrivedByteCount)
        #expect(delivered[.stderr, default: []].count == info.stderr.arrivedByteCount)
    }

    /// The open files of this process below a folder.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The path of each open file.
    private static func openFiles(below folder: URL) throws -> [String] {
        let root = TestSupport.canonicalDirectory(folder).path + "/"
        return try OpenDescriptors.list().compactMap { file in
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(file, F_GETPATH, &path) == 0 else { return nil }
            return String(decoding: path.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        }.filter { $0.hasPrefix(root) }
    }

    /// A host keeps one live view for a session, thus a file that stays open
    /// for each failed start uses all the descriptors of the process.
    @Test("a command that does not start keeps no file open, and the live view does not keep its output")
    func anUnstartedCommandKeepsNoFileOpen() async throws {
        let live = ShellOutputChunkStream()
        let (runner, state, directory) = try makeRunner(outputChunkStream: live)
        let token = ToolContext.makeCompletionToken()
        let missing = directory.appendingPathComponent("does-not-exist", isDirectory: true)

        await #expect(throws: (any Error).self) {
            _ = try await runner.run(
                .init(command: "echo hi", completionToken: token, workingDirectory: missing.path))
        }

        #expect(try Self.openFiles(below: state.directory).isEmpty)
        #expect(live.outputInfo(for: token) == nil)
    }

    /// The files of the output have no place, thus no command starts.
    @Test("a command whose output has no place does not start, and no record stays")
    func anOutputWithNoPlaceStartsNothing() async throws {
        let (runner, state, _) = try makeRunner()
        // A file where the folder must be.
        try Data().write(to: state.directory.appendingPathComponent("output"))
        let token = ToolContext.makeCompletionToken()

        await #expect(throws: ShellStateError.self) {
            _ = try await runner.run(.init(command: "echo hi", completionToken: token))
        }

        #expect(await state.listCommands().isEmpty)
        #expect(await runner.canceler(completionToken: token)() == .stopped)
    }

    // MARK: - The gate of the process exit

    /// A runner over a new store whose gate already says that the process
    /// exits.
    ///
    /// The gate is private to the test, thus no test marks the gate of the
    /// process, which each other run of this process reads.
    ///
    /// - Returns: The runner, its store, and the temporary directory.
    /// - Throws: What ``makeRunner(registry:clock:outputChunkStream:)``
    ///   throws.
    private func makeRunnerAtExit() throws -> (runner: ShellRunner, state: ShellState, directory: URL) {
        var (runner, state, directory) = try makeRunner()
        let gate = ShellExitGate {}
        gate.markExiting()
        runner.exitGate = gate
        return (runner, state, directory)
    }

    /// A command that would make a marker file is refused, thus the file is
    /// not there: no child started.
    @Test("a run after the exit began is refused, and no child starts")
    func aRunAtTheExitStartsNoChild() async throws {
        let (runner, _, directory) = try makeRunnerAtExit()
        let marker = directory.appendingPathComponent(Self.spawnMarkerName)

        await #expect(throws: ShellExitGate.Refusal.self) {
            _ = try await runner.run(
                .init(command: "/usr/bin/touch \(marker.path)", completionToken: ToolContext.makeCompletionToken()))
        }

        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    /// The refused command did not run, thus the history has no record of it,
    /// and a cancel must not wait for a process that never comes.
    @Test("a refused run leaves no record, and a later cancel ends")
    func aRefusedRunLeavesNoRecord() async throws {
        let (runner, state, _) = try makeRunnerAtExit()
        let token = ToolContext.makeCompletionToken()

        await #expect(throws: ShellExitGate.Refusal.self) {
            _ = try await runner.run(.init(command: "true", completionToken: token))
        }

        #expect(await state.listCommands().isEmpty)
        #expect(await runner.canceler(completionToken: token)() == .stopped)
    }

    /// The run makes the files of its output before it asks the gate, thus a
    /// refusal must close them.
    @Test("a refused run keeps no file of its output open")
    func aRefusedRunKeepsNoFileOpen() async throws {
        let (runner, state, _) = try makeRunnerAtExit()

        await #expect(throws: ShellExitGate.Refusal.self) {
            _ = try await runner.run(.init(command: "true", completionToken: ToolContext.makeCompletionToken()))
        }

        #expect(try Self.openFiles(below: state.directory).isEmpty)
    }

    /// The gate registers its handler one time, after its own spawn of the
    /// shell. A second run registers nothing more. The order against the
    /// handlers of swift-subprocess itself comes from the source of the
    /// library — see the header of `ShellExitGate`.
    @Test("the gate registers its exit handler one time, after its own spawn of the shell")
    func theGateRegistersOneTime() async throws {
        var (runner, _, _) = try makeRunner()
        let registrations = Mutex(0)
        runner.exitGate = ShellExitGate { registrations.withLock { $0 += 1 } }

        for _ in 0..<2 {
            _ = try await runner.run(.init(command: "true", completionToken: ToolContext.makeCompletionToken()))
        }

        #expect(registrations.withLock { $0 } == 1)
    }

    /// The gate registers its handler after its own spawn, thus a spawn of the
    /// run that fails does not keep the gate from its registration.
    @Test("a run whose spawn fails still registers the exit handler")
    func aFailedSpawnStillRegisters() async throws {
        var (runner, _, directory) = try makeRunner()
        let registrations = Mutex(0)
        runner.exitGate = ShellExitGate { registrations.withLock { $0 += 1 } }
        let missing = directory.appendingPathComponent("does-not-exist", isDirectory: true)

        await #expect(throws: SubprocessError.self) {
            _ = try await runner.run(
                .init(command: "true", completionToken: ToolContext.makeCompletionToken(), workingDirectory: missing.path))
        }

        #expect(registrations.withLock { $0 } == 1)
    }

    /// A gate that already says that the process exits refuses before its own
    /// spawn of the shell, thus it registers no handler.
    @Test("a refused run registers no exit handler")
    func aRefusedRunRegistersNothing() async throws {
        var (runner, _, _) = try makeRunner()
        let registrations = Mutex(0)
        let gate = ShellExitGate { registrations.withLock { $0 += 1 } }
        gate.markExiting()
        runner.exitGate = gate

        await #expect(throws: ShellExitGate.Refusal.self) {
            _ = try await runner.run(.init(command: "true", completionToken: ToolContext.makeCompletionToken()))
        }

        #expect(registrations.withLock { $0 } == 0)
    }

    // MARK: - The files of the output close on each end of a run

    /// A command that ends by itself, with any exit code or by a signal,
    /// leaves no file of its output open.
    @Test(
        "a run that ends by itself keeps no file of its output open",
        arguments: ["true", "exit \(nonZeroExitCode)", "kill -9 $$"])
    func anEndedRunKeepsNoFileOpen(command: String) async throws {
        let (runner, state, _) = try makeRunner()

        _ = try await runner.run(.init(command: command, completionToken: ToolContext.makeCompletionToken()))

        #expect(try Self.openFiles(below: state.directory).isEmpty)
    }

    /// The time limit kills the command, and the run closes the files of its
    /// output.
    @Test("a run at its time limit keeps no file of its output open")
    func aRunAtItsTimeLimitKeepsNoFileOpen() async throws {
        let clock = GatedClock()
        let (runner, state, directory) = try makeRunner(clock: clock)
        let (runTask, gate) = try startGatedRun(
            of: runner, token: ToolContext.makeCompletionToken(), in: directory, timeout: Self.shortTimeout)
        try await endingShellRun(runTask, closing: gate) {
            clock.open()
            #expect(try await runTask.value.status == .timedOut)
            #expect(try Self.openFiles(below: state.directory).isEmpty)
            try openGate(gate)
        }
    }

    /// The canceler kills the command, and the run closes the files of its
    /// output.
    @Test("a cancelled run keeps no file of its output open")
    func aCancelledRunKeepsNoFileOpen() async throws {
        let (runner, state, directory) = try makeRunner()
        let token = ToolContext.makeCompletionToken()
        let (runTask, gate) = try startGatedRun(of: runner, token: token, in: directory)
        try await endingShellRun(runTask, closing: gate) {
            await state.waitForStoredLines(commandID: token, atLeast: 1)
            #expect(await runner.canceler(completionToken: token)() == .stopped)
            _ = try? await runTask.value
            #expect(try Self.openFiles(below: state.directory).isEmpty)
            try openGate(gate)
        }
    }

    /// A failed write of the output stops the command, and the run closes the
    /// files of its output that were still open.
    @Test("a run whose write of the output failed keeps no file of its output open")
    func aRunWithAFailedWriteKeepsNoFileOpen() async throws {
        let (runner, state, _) = try makeRunner()
        let closed = try ShellCommandGate()

        let outcome = try await Self.runWithAFailedWrite(
            "echo more; \(closed.waitCommand)", after: ShellCommandGate(), as: ToolContext.makeCompletionToken(),
            on: runner, ofIndex: false)

        #expect(outcome.status == .outputFailed)
        #expect(try Self.openFiles(below: state.directory).isEmpty)
    }

    // MARK: - The spawn is `/bin/sh -c`, with no wrapper process

    /// The runner starts `/bin/sh` itself. `$0` of a `sh -c` command is the
    /// path the shell started as, thus a runner that put a different shell
    /// first gives a different first line.
    @Test("the command runs under /bin/sh")
    func theCommandRunsUnderBinSh() async throws {
        let (runner, state, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()

        _ = try await runner.run(.init(command: Self.printShellPathCommand, completionToken: token))

        let lines = try await state.getLines(commandID: token)
        #expect(lines.map(\.text) == [Self.shellPath])
    }

    /// No wrapper process stands between this process and the shell. The
    /// parent of the shell is this process, thus a runner that starts a
    /// wrapper, which then starts the shell as its own child, gives a
    /// different parent.
    @Test("the parent of the shell is this process, and not a wrapper")
    func theParentOfTheShellIsThisProcess() async throws {
        let (runner, state, _) = try makeRunner()
        let token = ToolContext.makeCompletionToken()

        _ = try await runner.run(.init(command: Self.printParentProcessCommand, completionToken: token))

        let lines = try await state.getLines(commandID: token)
        #expect(lines.map(\.text) == [String(getpid())])
    }

    // MARK: - The hook before the spawn

    /// `runWillSpawn` gets the request of the run, thus a test can read the
    /// run it observes by its completion token and by its command.
    @Test("the hook before the spawn gets the request of the run")
    func theHookBeforeTheSpawnGetsTheRequestOfTheRun() async throws {
        var (runner, _, _) = try makeRunner()
        let observed = Mutex<[String]>([])
        runner.runWillSpawn = { request in observed.withLock { $0.append(request.completionToken) } }
        let token = ToolContext.makeCompletionToken()

        _ = try await runner.run(.init(command: "true", completionToken: token))

        #expect(observed.withLock { $0 } == [token])
    }

    /// The hook runs before the child starts. The command makes a marker
    /// file, and the hook reads whether the file is there, thus a hook that
    /// came after the spawn could see the file.
    @Test("the hook before the spawn runs before the child starts")
    func theHookBeforeTheSpawnRunsBeforeTheChildStarts() async throws {
        var (runner, _, directory) = try makeRunner()
        let marker = directory.appendingPathComponent(Self.spawnMarkerName)
        let markerWasThere = Mutex<[Bool]>([])
        runner.runWillSpawn = { _ in
            markerWasThere.withLock { $0.append(FileManager.default.fileExists(atPath: marker.path)) }
        }
        let token = ToolContext.makeCompletionToken()

        _ = try await runner.run(.init(command: "/usr/bin/touch \(marker.path)", completionToken: token))

        #expect(markerWasThere.withLock { $0 } == [false])
    }

    // MARK: - The working directory a request runs in

    /// The one place that spells the fallback, proved with no runner and no
    /// spawn: the request first, then the default of the runner, then the
    /// current directory of this process. No path here is resolved, thus none
    /// of them has to exist.
    @Test("the effective working directory prefers the request, then the default, then the process directory")
    func effectiveWorkingDirectoryPrefersTheRequestThenTheDefault() {
        let token = ToolContext.makeCompletionToken()
        let named = ShellRunner.Request(
            command: "echo hi", completionToken: token,
            workingDirectory: Self.requestedDirectory)
        let unnamed = ShellRunner.Request(command: "echo hi", completionToken: token)

        #expect(
            ShellRunner.effectiveWorkingDirectory(
                for: named, defaultWorkingDirectory: Self.defaultDirectory)
                == Self.requestedDirectory)
        #expect(
            ShellRunner.effectiveWorkingDirectory(
                for: unnamed, defaultWorkingDirectory: Self.defaultDirectory)
                == Self.defaultDirectory)
        #expect(
            ShellRunner.effectiveWorkingDirectory(for: unnamed, defaultWorkingDirectory: nil)
                == FileManager.default.currentDirectoryPath)
    }

    /// SWE-bench run bench24-1023: a relative `workingDirectory` resolves
    /// against the default of the runner — the session root — and not against
    /// the directory of this process, which can stand outside the root. With
    /// no default, it resolves against the directory of this process.
    @Test("a relative working directory resolves against the default, then the process directory")
    func aRelativeWorkingDirectoryResolvesAgainstTheDefault() {
        let token = ToolContext.makeCompletionToken()
        let relative = ShellRunner.Request(
            command: "echo hi", completionToken: token, workingDirectory: "sub/dir")

        #expect(
            ShellRunner.effectiveWorkingDirectory(
                for: relative, defaultWorkingDirectory: Self.defaultDirectory)
                == Self.defaultDirectory + "/sub/dir")
        #expect(
            ShellRunner.effectiveWorkingDirectory(for: relative, defaultWorkingDirectory: nil)
                == FileManager.default.currentDirectoryPath + "/sub/dir")
    }
}
