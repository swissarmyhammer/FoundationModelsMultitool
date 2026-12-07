import Foundation
import Testing

@testable import FoundationModelsMultitool

/// Tests of ``ShellCommandGate``: each release ends on the first of its
/// events, and never on a time.
///
/// The tests of ``ShellCommandGate/release(whileAlive:)`` start a real child
/// (`OwnedChild`), which this process reaps itself. No test waits on a clock:
/// the release ends when the child opens the FIFO, or on the kqueue exit event
/// of the child. The tests of
/// ``ShellCommandGate/release(commandIn:orEndOf:)`` drive a `ShellState` and a
/// ``CallEnd`` in a fixed order.
@Suite("ShellCommandGateTests", .ownsTemporaryDirectories)
struct ShellCommandGateTests {

    /// The name prefix of the store folder of each `ShellState` of a test.
    private static let storeDirectoryPrefix = "multitool-gate-call"

    /// The shell each test child runs under.
    private static let shellPath = "/bin/sh"

    /// The program that reads its standard input until the end of the file.
    private static let catPath = "/bin/cat"

    /// Starts `executable` as a child, gives the child to `body`, and ends and
    /// reaps the child when `body` returns or throws.
    ///
    /// A child that waits on a gate stays blocked when a step of the test
    /// throws before the release, or when a release does not reach it. Thus
    /// at the end of `body` this function kills the child with `SIGKILL` and
    /// then reaps it (``OwnedChild/finish()``). `SIGKILL` cannot be caught,
    /// thus the reap returns. A child that exited already is a zombie until
    /// that reap, and the signal does nothing to it.
    ///
    /// This process is the only reaper of the child, and the kill comes before
    /// the reap. Thus the kernel keeps the pid for the child while the signal
    /// goes, and the signal cannot reach a process that got the same pid
    /// later.
    ///
    /// - Parameters:
    ///   - executable: The path of the program to start.
    ///   - arguments: The arguments of the program.
    ///   - body: The steps of the test while the child runs. The standard
    ///     input of the child is a pipe; ``OwnedChild/closeInput()`` closes it.
    /// - Returns: What `body` returned.
    /// - Throws: What the spawn throws, or what `body` threw, after the reap
    ///   of the child.
    private static func withChild<Result>(
        _ executable: String, arguments: [String] = [], _ body: (OwnedChild) async throws -> Result
    ) async throws -> Result {
        let child = try OwnedChild(program: executable, arguments: arguments)
        defer {
            child.send(SIGKILL)
            _ = child.finish()
        }
        return try await body(child)
    }

    /// A child that waits on the gate gets the line, and the release gives
    /// ``ShellCommandGate/Release/reached``.
    @Test("a release reaches a command that waits on the gate")
    func releaseReachesACommandThatWaitsOnTheGate() async throws {
        let gate = try ShellCommandGate()
        try await Self.withChild(Self.shellPath, arguments: ["-c", gate.waitCommand]) { child in
            // The result of the release is the event: `.reached` comes only after
            // the child opened the FIFO and the write of the line succeeded. The
            // child then reads the line and exits, and `withChild` reaps it.
            let release = try await gate.release(whileAlive: child.pid)

            #expect(release == .reached)
        }
    }

    /// One gate releases one wait. A second release of one gate throws, and it
    /// writes no line.
    ///
    /// The cause: a release closes its write end only after its write. In
    /// that interval a command that waits two times on one gate can read the
    /// line and open the same FIFO for its second wait. That open ends at once
    /// on the write end of the first release, and the close of that write end
    /// gives the second `read` the end of the file. The second wait then ends
    /// with no release.
    ///
    /// The order is fixed. The first release reaches a first child. Only
    /// after that does a second child wait on the same gate, and the second
    /// release must throw. A release that does not throw reaches the second
    /// child and gives ``ShellCommandGate/Release/reached``: a failed check,
    /// and no wait for all time. `withChild` then kills the second child, and
    /// it reaps that child.
    @Test("a second release of one gate throws and writes no line")
    func aSecondReleaseOfOneGateThrows() async throws {
        let gate = try ShellCommandGate()
        let waitArguments = ["-c", gate.waitCommand]
        try await Self.withChild(Self.shellPath, arguments: waitArguments) { first in
            let release = try await gate.release(whileAlive: first.pid)
            #expect(release == .reached)
        }

        try await Self.withChild(Self.shellPath, arguments: waitArguments) { second in
            let secondPid = second.pid
            await #expect(throws: ShellCommandGate.Failure.self) {
                _ = try await gate.release(whileAlive: secondPid)
            }
        }
    }

    /// A child that exits and never opens the FIFO cannot make the release
    /// wait for all time: the release ends on the exit event of the child and
    /// gives ``ShellCommandGate/Release/commandExited``.
    ///
    /// The child is `cat` on a pipe. The test closes the write end of the
    /// pipe, thus `cat` reads the end of the file and exits. The release can
    /// start before or after that exit; both orders give the same result.
    /// The exited child stays a zombie until `withChild` reaps it, and the
    /// release counts a zombie as an exit.
    @Test("a release ends when the command exits before it opens the gate")
    func releaseEndsWhenTheCommandExitsBeforeItOpensTheGate() async throws {
        let gate = try ShellCommandGate()
        try await Self.withChild(Self.catPath) { child in
            let pid = child.pid

            let release = Task { try await gate.release(whileAlive: pid) }
            child.closeInput()

            let released = try await release.value

            #expect(released == .commandExited)
        }
    }

    /// What the call of ``releaseEndsWhenTheCallEndsBeforeTheCommandStarts()``
    /// returned. It never calls `execute`.
    private static let returnedWithNoExecute = "returned with no execute"

    /// The completion token of the command that starts after the call ended.
    private static let laterCommandID = "later-command"

    /// A call that ends and never starts the command cannot make the release
    /// wait for all time: the release ends on the end of the call, and gives
    /// ``ShellCommandGate/CommandRelease/callEndedFirst(returned:)``.
    ///
    /// The order is fixed. The call ends first, and only after that does a
    /// different command that holds the path of the FIFO start, and end with
    /// no process. ``CallEnd/record(_:)`` ends the race of the release in the
    /// record itself, or the release sees the end at once when it starts
    /// later. Thus the release gives the end of the call, before or after
    /// the later command. A release that does not see the end of the call
    /// waits for the later command, and gives
    /// ``ShellCommandGate/CommandRelease/released(_:commandID:)`` for it: a
    /// failed check, and no wait for all time.
    @Test("a release ends when the call that must start the command ends first")
    func releaseEndsWhenTheCallEndsBeforeTheCommandStarts() async throws {
        let gate = try ShellCommandGate()
        let state = try ShellState(
            preferredDirectory: TestSupport.makeTemporaryDirectory(named: Self.storeDirectoryPrefix))
        let call = CallEnd()

        async let released = gate.release(commandIn: state, orEndOf: call)
        call.record(Self.returnedWithNoExecute)
        try await state.startCommand(gate.waitCommand, commandID: Self.laterCommandID)
        await state.completeCommand(commandID: Self.laterCommandID)

        #expect(try await released == .callEndedFirst(returned: Self.returnedWithNoExecute))
    }

    /// When the command starts before the call ends, the release goes on to
    /// the process of that command. A record that is final with no process
    /// gives ``ShellCommandGate/Release/commandExited``, and the end of the
    /// call that comes later changes nothing.
    @Test("a release that sees the command start ignores a later end of the call")
    func releaseThatSeesTheCommandIgnoresALaterEndOfTheCall() async throws {
        let gate = try ShellCommandGate()
        let state = try ShellState(
            preferredDirectory: TestSupport.makeTemporaryDirectory(named: Self.storeDirectoryPrefix))
        let call = CallEnd()
        try await state.startCommand(gate.waitCommand, commandID: Self.laterCommandID)
        await state.completeCommand(commandID: Self.laterCommandID)

        let released = try await gate.release(commandIn: state, orEndOf: call)
        call.record(Self.returnedWithNoExecute)

        #expect(released == .released(.commandExited, commandID: Self.laterCommandID))
    }
}
