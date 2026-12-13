// `CleanSpawnSignalsTests` — a child that this process starts with `posix_spawn`
// has the default signal handling, not the signal state of the thread or of the
// process that started it.
//
// `posix_spawn` gives the child the signal mask of the calling thread and each
// ignored disposition of the process. A host that has `SIGTERM` blocked on the
// thread that spawns a person's MCP server, or `SIGUSR1` ignored, would start a
// server that no such signal from outside ends.
//
// Each test reads the CAUSE of the end of the child, with no timer. The child
// is `/bin/cat`: it ends on its own with code 0 when its standard input ends.
// The test sends the signal first, and closes the standard input after it, then
// reads how the child ended. A child with the default handling dies of the
// signal, because the signal is pending before `cat` can end by itself. A child
// that kept the blocked mask or the ignored disposition ends with code 0.

import Darwin
import Dispatch
import Foundation
import Testing

@testable import FoundationModelsMultitool

@Suite("CleanSpawnSignalsTests", .serialized)
struct CleanSpawnSignalsTests {
    /// A child of `StdioServerProcess.spawnChild`, with the write end of its
    /// standard input, which this process reaps itself.
    private struct ServerChild {
        /// The pid of the child.
        let pid: pid_t
        /// The write end of the standard input of the child.
        let stdinWriteEnd: Int32
        /// The read end of the standard output of the child.
        let stdoutReadEnd: Int32
    }

    /// Runs `body` on a thread whose signal mask blocks `SIGTERM`, and returns
    /// what `body` returned.
    ///
    /// - Parameter body: The work to run on that thread.
    /// - Returns: The result of `body`.
    /// - Throws: What `body` threw.
    private static func onThreadBlockingSIGTERM<T>(_ body: @escaping () throws -> T) throws -> T {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var outcome: Result<T, any Error>?
        nonisolated(unsafe) let work = body
        let thread = Thread {
            var blocked = sigset_t()
            sigemptyset(&blocked)
            sigaddset(&blocked, SIGTERM)
            pthread_sigmask(SIG_BLOCK, &blocked, nil)
            outcome = Result { try work() }
            done.signal()
        }
        thread.start()
        done.wait()
        return try outcome!.get()
    }

    /// Runs `body` while this process ignores `signal`, and restores the old
    /// disposition afterwards.
    ///
    /// - Parameters:
    ///   - signal: The signal to ignore.
    ///   - body: The work to run.
    /// - Returns: The result of `body`.
    /// - Throws: What `body` threw.
    private static func ignoring<T>(_ signal: Int32, _ body: () throws -> T) rethrows -> T {
        let previous = Darwin.signal(signal, SIG_IGN)
        defer { _ = Darwin.signal(signal, previous) }
        return try body()
    }

    /// Spawns a `cat` through `StdioServerProcess.spawnChild`, with pipes that
    /// no other spawn inherits.
    ///
    /// - Returns: The child.
    /// - Throws: What the spawn throws.
    private static func spawnServer() throws -> ServerChild {
        var stdinPipe: [Int32] = [0, 0]
        var stdoutPipe: [Int32] = [0, 0]
        guard pipe(&stdinPipe) == 0 else { throw POSIXError(.EIO) }
        guard pipe(&stdoutPipe) == 0 else {
            close(stdinPipe[0])
            close(stdinPipe[1])
            throw POSIXError(.EIO)
        }
        for descriptor in stdinPipe + stdoutPipe { _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC) }
        defer {
            close(stdinPipe[0])
            close(stdoutPipe[1])
        }
        let pid = try StdioServerProcess.spawnChild(
            command: "/bin/cat", args: [], env: [],
            childStdin: stdinPipe[0], childStdout: stdoutPipe[1],
            parentSideFdsToClose: [stdinPipe[1], stdoutPipe[0]])
        return ServerChild(pid: pid, stdinWriteEnd: stdinPipe[1], stdoutReadEnd: stdoutPipe[0])
    }

    /// Sends `signal` to the server child, ends its standard input, reaps it,
    /// and closes the pipes of this process.
    ///
    /// - Parameters:
    ///   - signal: The signal to send before the end of the input.
    ///   - child: The child.
    /// - Returns: The signal that ended the child, or `nil` when it exited by
    ///   itself.
    private static func endedBySignal(_ signal: Int32, sentTo child: ServerChild) -> Int32? {
        kill(child.pid, signal)
        close(child.stdinWriteEnd)
        var status: Int32 = 0
        waitpid(child.pid, &status, 0)
        close(child.stdoutReadEnd)
        let signalBits = status & 0x7f
        return signalBits == 0 ? nil : signalBits
    }

    @Test("a server that StdioServerProcess spawns from a thread that blocks SIGTERM dies of a SIGTERM")
    func serverSpawnedWithSIGTERMBlockedDiesOfSIGTERM() throws {
        let child = try Self.onThreadBlockingSIGTERM { try Self.spawnServer() }

        #expect(Self.endedBySignal(SIGTERM, sentTo: child) == SIGTERM)
    }

    @Test("a server that StdioServerProcess spawns while SIGUSR1 is ignored dies of a SIGUSR1")
    func serverSpawnedWithSIGUSR1IgnoredDiesOfSIGUSR1() throws {
        let child = try Self.ignoring(SIGUSR1) { try Self.spawnServer() }

        #expect(Self.endedBySignal(SIGUSR1, sentTo: child) == SIGUSR1)
    }

    @Test("a child of OwnedChild spawned from a thread that blocks SIGTERM dies of a SIGTERM")
    func ownedChildSpawnedWithSIGTERMBlockedDiesOfSIGTERM() throws {
        let child = try Self.onThreadBlockingSIGTERM { try OwnedChild() }

        child.send(SIGTERM)

        #expect(child.finish() == .signaled(SIGTERM))
    }

    @Test("a child of OwnedChild spawned while SIGUSR1 is ignored dies of a SIGUSR1")
    func ownedChildSpawnedWithSIGUSR1IgnoredDiesOfSIGUSR1() throws {
        let child = try Self.ignoring(SIGUSR1) { try OwnedChild() }

        child.send(SIGUSR1)

        #expect(child.finish() == .signaled(SIGUSR1))
    }
}
