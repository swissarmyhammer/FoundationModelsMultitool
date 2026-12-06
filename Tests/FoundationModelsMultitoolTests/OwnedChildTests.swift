// `OwnedChildTests` — the test helper `OwnedChild` runs the program that a
// test names, and it sends a signal only to a child that it did not reap yet.

import Darwin
import Testing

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
}
