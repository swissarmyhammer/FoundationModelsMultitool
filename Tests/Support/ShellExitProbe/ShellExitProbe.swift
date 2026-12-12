// `ShellExitProbe` — starts shell commands while its own process exits, and
// tells what happened (task `^wang0ea`).
//
// Test support — see `shellExitProbeExecutableName` in `Package.swift`.
// `ShellExitRaceTests` starts this binary with the name of one mode, and reads
// its one output line and its exit status.
//
// swift-subprocess registers `atexit` handlers at its first use. The handler
// of its worker thread joins the thread and frees the lock of the work queue.
// A spawn after that handler puts its work on a queue that no thread reads,
// and it locks freed memory. The C library runs the `atexit` handlers in the
// reverse order of their registration. Thus this probe registers its
// reporter handler FIRST, before any spawn: the reporter runs LAST, after each
// handler of the library and of the exit gate. It writes the result line and
// ends the process.
//
// THE MODES (see `ShellExitProbeContract.Mode`):
//
//   - `lateRun`: before the exit, the probe counts its open descriptors around
//     one run on each path of a run: a command that ends with status 0, with
//     another status, or by a signal; a spawn that fails after the library
//     opened the pipes of the child; a cancel; a time limit; and a failed
//     write of the output. Each run must leave the count as it found it. Only
//     a process with no other work can count its descriptors: in the test
//     process, the suites that run in parallel open and close descriptors at
//     each moment. Then the reporter starts one more command, after each exit
//     handler. The exit gate must refuse it, with no new open descriptor.
//   - `heldRun`: before the exit, the probe starts a run that the exit gate
//     admits, and holds it directly before its spawn. A handler that the
//     probe registers after each handler of the library and of the gate runs
//     first at the exit, and lets the held run go on. The handler of the gate
//     runs next: it must wait until the held run spawned, before the handler
//     of the worker thread frees the queue. The reporter then checks that the
//     record of the held run holds its process, or that the run ended: thus
//     the spawn ended before the reporter. With no wait in the gate, the held
//     spawn races the exit handlers, and the reporter finds the run before
//     its spawn.
//
// A spawn into the freed queue crashes the probe when the test runs it under
// Guard Malloc. Each other failure gives status 1 and a line that names it.

import Foundation
import FoundationModelsExtras
import Synchronization
import System

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The runner and the folder of the probe, and each run of it.
enum ShellExitProbe {

    /// The status of a probe whose runs gave the expected result.
    private static let successStatus: Int32 = 0

    /// The status of a probe whose runs gave another result.
    static let failureStatus: Int32 = 1

    /// The command that ends at once with status 0 and no output.
    private static let command = "true"

    /// A status of the shell that is not 0. The shell gives 1, 2, 126 and
    /// 127 for its own errors (`sh(1)`), thus 3 can come only from the
    /// command.
    private static let nonZeroExitStatus = 3

    /// The command that ends with ``nonZeroExitStatus``.
    private static let failingCommand = "exit \(nonZeroExitStatus)"

    /// The command that the kernel ends with `SIGKILL`.
    private static let killedCommand = "kill -KILL $$"

    /// The command of a run that a cancel or a time limit kills: it writes
    /// one line, and then stops itself, thus it ends only by the kill of its
    /// group.
    private static let stoppedCommand = "echo ready; kill -STOP $$"

    /// The command of the run that the probe holds before its spawn. Only
    /// that run has this text, thus the hook of the runner knows it.
    private static let heldCommand = "true # held"

    /// The completion token of the held run.
    private static let heldToken = ToolContext.makeCompletionToken()

    /// The name of a folder that the probe never makes, thus a spawn in it
    /// fails after the library opened the pipes of the child.
    private static let missingFolderName = "missing"

    /// The name of the FIFO that holds the command of the failed write.
    private static let fifoName = "gate"

    /// The permissions of that FIFO: read and write for the owner only.
    private static let fifoPermissions: mode_t = 0o600

    /// The bytes that let the command that waits on the FIFO go on.
    private static let fifoReleaseLine = Data("go\n".utf8)

    /// The store and the runner of the probe.
    private struct Setup: Sendable {
        /// The folder of the store.
        let folder: URL

        /// The runner. Its hook holds the run of ``heldCommand``.
        let runner: ShellRunner

        /// Makes the store and the runner in a new temporary folder.
        ///
        /// - Throws: What `ShellState.init` throws.
        init() throws {
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("shell-exit-probe-\(UUID().uuidString)", isDirectory: true)
            var made = ShellRunner(state: try ShellState(preferredDirectory: folder))
            made.runWillSpawn = { request in
                guard request.command == ShellExitProbe.heldCommand else { return }
                ShellExitProbe.heldRunReached.continuation.yield()
                ShellExitProbe.heldRunRelease.wait()
            }
            runner = made
        }
    }

    /// The mode that the test named, made at the first read.
    private static let mode = Result { try ShellExitProbeContract.Mode(arguments: CommandLine.arguments) }

    /// The store and the runner, made at the first read.
    private static let setup = Result { try Setup() }

    /// The event that the held run reached its spawn.
    private static let heldRunReached = AsyncStream<Void>.makeStream()

    /// The signal that lets the held run go on to its spawn.
    private static let heldRunRelease = DispatchSemaphore(value: 0)

    /// The task of the held run. The first read starts it. The reporter waits
    /// for it only when its record is gone, thus when it already threw: after
    /// the exit handlers of the library, the reads of the output of a run that
    /// spawned can wait for ever.
    private static let heldRun = Task {
        try await setup.get().runner.run(.init(command: heldCommand, completionToken: heldToken))
    }

    // MARK: - The steps of `main`

    /// Registers the reporter. The call must come before the first spawn,
    /// thus the reporter runs after each handler that swift-subprocess and the
    /// exit gate register.
    static func registerReporter() {
        atexit {
            ShellExitProbe.report()
        }
    }

    /// Runs one command, thus the library and the exit gate register their
    /// exit handlers, and then the steps of the mode before the exit.
    ///
    /// - Returns: `nil` when each step gave the expected result, else the
    ///   line that tells which step failed.
    /// - Throws: What a step throws.
    static func runBeforeExit() async throws -> String? {
        let setup = try Self.setup.get()
        _ = try await setup.runner.run(.init(command: command, completionToken: ToolContext.makeCompletionToken()))
        switch try Self.mode.get() {
        case .lateRun:
            return try await checkDescriptorPaths(on: setup)
        case .heldRun:
            await holdARunIntoTheExit()
            return nil
        }
    }

    // MARK: - The descriptors of each path

    /// Runs one command on each path whose descriptors the probe counts, and
    /// counts the open descriptors of this process before and after each one.
    ///
    /// - Parameter setup: The runner and its folder.
    /// - Returns: `nil` when each path happened and left the count as it found
    ///   it, else the line that tells which path failed.
    /// - Throws: ``OpenDescriptors/ListingFailed``, or what a path throws.
    private static func checkDescriptorPaths(on setup: Setup) async throws -> String? {
        let runner = setup.runner
        let missing = setup.folder.appendingPathComponent(missingFolderName, isDirectory: true).path
        let paths: [(name: String, run: () async throws -> Bool)] = [
            ("a run that ends with status 0", { try await status(of: command, on: runner) == .completed }),
            ("a run that ends with another status", { try await status(of: failingCommand, on: runner) == .completed }),
            ("a run that ends by a signal", { try await status(of: killedCommand, on: runner) == .completed }),
            ("a failed spawn", { await spawnFails(on: runner, in: missing) }),
            ("a cancelled run", { await runIsCancelled(on: runner) }),
            ("a run at its time limit", { try await status(of: stoppedCommand, on: timed(runner), timeout: .zero) == .timedOut }),
            ("a run whose write failed", { try await writeFails(on: runner, in: setup.folder) }),
        ]
        for path in paths {
            let before = try OpenDescriptors.list().count
            guard try await path.run() else { return "PATH NOT TAKEN: \(path.name)" }
            let after = try OpenDescriptors.list().count
            guard after == before else { return "DESCRIPTORS of \(path.name): \(before) -> \(after)" }
        }
        return nil
    }

    /// `runner` with a `ManualClock`, whose sleeps end at once: the time
    /// limit of a run comes with no wait, on no real clock. The command of such
    /// a run never ends by itself, thus no time decides which end comes first.
    ///
    /// - Parameter runner: The runner.
    /// - Returns: The runner with the clock.
    private static func timed(_ runner: ShellRunner) -> ShellRunner {
        var timed = runner
        timed.clock = ManualClock()
        return timed
    }

    /// Runs `command` to its end.
    ///
    /// - Parameters:
    ///   - command: The command.
    ///   - runner: The runner.
    ///   - timeout: The time limit, or `nil` for none.
    /// - Returns: The status of the run.
    /// - Throws: What `ShellRunner.run(_:)` throws.
    private static func status(of command: String, on runner: ShellRunner, timeout: Duration? = nil) async throws
        -> CommandStatus
    {
        try await runner.run(
            .init(command: command, completionToken: ToolContext.makeCompletionToken(), timeout: timeout)
        ).status
    }

    /// Runs a command in a folder that is not there. The spawn fails after the
    /// library opened the pipes of the child.
    ///
    /// - Parameters:
    ///   - runner: The runner.
    ///   - missing: The path of the folder that is not there.
    /// - Returns: `true` when the run threw, and not because of the exit gate.
    private static func spawnFails(on runner: ShellRunner, in missing: String) async -> Bool {
        do {
            _ = try await runner.run(
                .init(command: command, completionToken: ToolContext.makeCompletionToken(), workingDirectory: missing))
            return false
        } catch {
            return !(error is ShellExitGate.Refusal)
        }
    }

    /// Runs a command that stops itself, and cancels it when its first line is
    /// stored. The cancel kills the group of the command.
    ///
    /// - Parameter runner: The runner.
    /// - Returns: `true` when the record of the run says that the cancel
    ///   killed it.
    private static func runIsCancelled(on runner: ShellRunner) async -> Bool {
        let token = ToolContext.makeCompletionToken()
        let run = Task { try await runner.run(.init(command: stoppedCommand, completionToken: token)) }
        await runner.state.waitForStoredLines(commandID: token, atLeast: 1)
        _ = await runner.canceler(completionToken: token)()
        _ = try? await run.value
        return await runner.state.record(commandID: token)?.status == .killed
    }

    /// Runs a command that writes one line, waits on a FIFO, and then writes
    /// one more line. When the first line is stored, the probe makes each
    /// later write of the output fail and lets the command go on. The failed
    /// write stops the command: it waits on the FIFO again, and only the kill
    /// of its group ends it.
    ///
    /// - Parameters:
    ///   - runner: The runner.
    ///   - folder: The folder that gets the FIFO.
    /// - Returns: `true` when the run ended because the write failed.
    /// - Throws: The `POSIXError` of `mkfifo(2)` or `open(2)`, the error of the
    ///   write hook, or what `ShellRunner.run(_:)` throws.
    private static func writeFails(on runner: ShellRunner, in folder: URL) async throws -> Bool {
        let fifo = folder.appendingPathComponent(fifoName, isDirectory: false).path
        guard mkfifo(fifo, fifoPermissions) == 0 else { throw lastPOSIXError() }
        let token = ToolContext.makeCompletionToken()
        let wait = "read line < '\(fifo)'"
        let run = Task {
            try await runner.run(.init(command: "echo first; \(wait); echo more; \(wait)", completionToken: token))
        }
        await runner.state.waitForStoredLines(commandID: token, atLeast: 1)
        guard let record = await runner.state.record(commandID: token) else { return false }
        try record.output.failWrites()
        try releaseOneWait(onFIFOAt: fifo)
        return try await run.value.status == .outputFailed
    }

    /// Lets one `read` on the FIFO at `path` go on: opens the write end, which
    /// waits until the command opened the read end, writes one line, and
    /// closes it.
    ///
    /// - Parameter path: The path of the FIFO.
    /// - Throws: The `POSIXError` of `open(2)`, or the error of the write.
    private static func releaseOneWait(onFIFOAt path: String) throws {
        let writeEnd = open(path, O_WRONLY | O_CLOEXEC)
        guard writeEnd >= 0 else { throw lastPOSIXError() }
        let handle = FileHandle(fileDescriptor: writeEnd, closeOnDealloc: true)
        try handle.write(contentsOf: fifoReleaseLine)
        try handle.close()
    }

    /// The `POSIXError` that the current `errno` names.
    ///
    /// - Returns: The error of `errno`, or `EIO` when `errno` names no code
    ///   that `POSIXErrorCode` knows.
    private static func lastPOSIXError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    // MARK: - The held run

    /// Starts the run of ``heldCommand``, waits until the hook of the runner
    /// holds it after its admission, and registers the handler that lets it
    /// go on.
    ///
    /// The registration comes after the first run, thus after each handler of
    /// the library and of the exit gate: the handler runs first at the exit.
    /// The read of ``heldRun`` starts the run.
    private static func holdARunIntoTheExit() async {
        _ = heldRun
        var reached = heldRunReached.stream.makeAsyncIterator()
        _ = await reached.next()
        atexit {
            ShellExitProbe.heldRunRelease.signal()
        }
    }

    // MARK: - The reporter

    /// The reporter: in the `lateRun` mode, runs one command, writes the
    /// result line, and ends the process with the status of the result; in
    /// the `heldRun` mode, checks that the held run spawned, and ends the
    /// process with the result.
    ///
    /// It waits for the late run on a semaphore, because an `atexit` handler
    /// cannot `await`. The run itself goes on a thread of the global executor.
    private static func report() {
        guard case .success(let mode) = Self.mode, case .success(let setup) = Self.setup else {
            finish(line: "NO SETUP", status: failureStatus)
        }
        switch mode {
        case .heldRun:
            reportHeldRun(on: setup.runner)
        case .lateRun:
            reportLateRun(on: setup.runner)
        }
    }

    /// Checks that the spawn of the held run ended before the reporter, and
    /// ends the process with the result.
    ///
    /// The record of a run holds its process from the end of its admission
    /// until the run completes, and the record of a run whose spawn threw is
    /// gone. Thus a record that holds a process, or that is no longer
    /// running, tells that the spawn ended and a child started. When the
    /// record is gone, the run threw, and the line gives its error.
    ///
    /// - Parameter runner: The runner.
    private static func reportHeldRun(on runner: ShellRunner) -> Never {
        let failure = Mutex<String?>(nil)
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            let found = await heldRunFailure(on: runner)
            failure.withLock { $0 = found }
            done.signal()
        }
        done.wait()
        if let line = failure.withLock({ $0 }) {
            finish(line: line, status: failureStatus)
        }
        finish(line: ShellExitProbeContract.heldLine, status: successStatus)
    }

    /// Reads the record of the held run.
    ///
    /// - Parameter runner: The runner.
    /// - Returns: `nil` when the spawn of the held run ended with a child,
    ///   else the line that tells what happened.
    private static func heldRunFailure(on runner: ShellRunner) async -> String? {
        guard let record = await runner.state.record(commandID: heldToken) else {
            do {
                _ = try await heldRun.value
                return "THE HELD RUN HAS NO RECORD"
            } catch {
                return "THE HELD RUN THREW: \(error)"
            }
        }
        let process = await runner.state.runningProcess(commandID: heldToken)
        guard process != nil || record.status != .running else {
            return "THE HELD RUN DID NOT SPAWN BEFORE THE EXIT HANDLERS"
        }
        return nil
    }

    /// Runs one command after each exit handler, and ends the process with the
    /// result.
    ///
    /// - Parameter runner: The runner.
    private static func reportLateRun(on runner: ShellRunner) -> Never {
        do {
            let before = try OpenDescriptors.list().count
            let refusal = Mutex<String?>(nil)
            let done = DispatchSemaphore(value: 0)
            Task.detached {
                let result: String?
                do {
                    _ = try await runner.run(.init(command: command, completionToken: ToolContext.makeCompletionToken()))
                    result = nil
                } catch {
                    result = error is ShellExitGate.Refusal ? ShellExitProbeContract.refusedLine : "NOT REFUSED: \(error)"
                }
                refusal.withLock { $0 = result }
                done.signal()
            }
            done.wait()
            let after = try OpenDescriptors.list().count
            guard let line = refusal.withLock({ $0 }) else { finish(line: "RAN", status: failureStatus) }
            guard after == before else { finish(line: "\(line); descriptors \(before) -> \(after)", status: failureStatus) }
            finish(line: line, status: line == ShellExitProbeContract.refusedLine ? successStatus : failureStatus)
        } catch {
            finish(line: "\(error)", status: failureStatus)
        }
    }

    /// Writes `line`, and ends the process with `status` at once. No later
    /// `atexit` handler runs.
    ///
    /// - Parameters:
    ///   - line: The result line.
    ///   - status: The exit status.
    static func finish(line: String, status: Int32) -> Never {
        print(line)
        fflush(stdout)
        _exit(status)
    }
}

/// The entry is a `@main` type and not top-level code in `main.swift`, thus
/// a dead-code check sees the start of each call chain of the probe.
@main
enum ShellExitProbeMain {
    /// Registers the reporter, runs the steps before the exit, and returns:
    /// the return from `main` calls `exit`, which runs the `atexit` handlers.
    static func main() async {
        ShellExitProbe.registerReporter()
        do {
            if let failure = try await ShellExitProbe.runBeforeExit() {
                ShellExitProbe.finish(line: failure, status: ShellExitProbe.failureStatus)
            }
        } catch {
            ShellExitProbe.finish(line: "FAILED BEFORE THE EXIT: \(error)", status: ShellExitProbe.failureStatus)
        }
    }
}
