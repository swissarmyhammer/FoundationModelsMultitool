// `OwnedChildTests` — the test helper `OwnedChild` runs the program that a
// test names, and it sends a signal only to a child that it did not reap yet.

import Darwin
import Testing

@testable import MultitoolTestSupport

/// Tests for `OwnedChild`.
///
/// Each test spawns its own child. No test signals any other process, and no
/// test waits for a time: `finish()` returns on the end of the child.
@Suite("OwnedChildTests")
struct OwnedChildTests {

    /// The shell that runs the command of a test child.
    private static let shellPath = "/bin/sh"

    /// The exit code of the shell child.
    private static let shellExitCode: Int32 = 3

    /// The arguments that make the shell child exit with ``shellExitCode``.
    private static let exitArguments = ["-c", "exit \(shellExitCode)"]

    @Test("a child runs the program and the arguments of the test")
    func childRunsTheNamedProgram() throws {
        let child = try OwnedChild(program: Self.shellPath, arguments: Self.exitArguments)

        #expect(child.finish() == .exited(Self.shellExitCode))
    }

    @Test("a signal before the reap reaches the child")
    func signalBeforeTheReapReachesTheChild() throws {
        let child = try OwnedChild()

        child.send(SIGKILL)

        #expect(child.finish() == .signaled(SIGKILL))
    }

    @Test("a signal after the reap is not sent")
    func signalAfterTheReapIsNotSent() throws {
        let child = try OwnedChild()
        _ = child.finish()

        #expect(child.send(SIGKILL) == false)
    }

    /// A child that lives while a test holds a pipe with no `FD_CLOEXEC` mark
    /// must not keep that pipe open: other tests hold such a pipe while their
    /// own children start, and a child of this helper that lives for the whole
    /// test would hold each of them to its end. The end of the stream shows
    /// that no process holds a write end.
    @Test("a child that lives holds no pipe of the host but its standard input", arguments: [true, false])
    func childHoldsNoPipeOfTheHost(leadsGroup: Bool) throws {
        let streamOfAnotherChild = try InheritablePipe()
        let child = try OwnedChild(leadsGroup: leadsGroup)
        streamOfAnotherChild.closeWriteEnd()

        #expect(streamOfAnotherChild.endsWithinOneSecond())

        #expect(child.finish() == .exited(0))
    }
}
