// `OwnedChild` — a child process that a test spawns itself, for a test that
// checks who a kill reached.
//
// The child is `/bin/cat` on a pipe by default, or the program that the test
// names, with the pipe as its standard input. It leads its own process group.
// The default child lives until its standard input closes or a kill ends it.
// A test closes the pipe at the end and reads HOW the child ended: a signal
// means that a kill reached it, and an exit with code 0 means that no kill
// did. The test needs no timer for this, because `waitpid` returns on the end
// of the child.
//
// A test only signals a child that it spawned itself. This type has no way to
// signal any other pid. This process is the only reaper of the child: only
// `finish()` calls `waitpid`, and `send(_:)` sends no signal after that reap.
// Until the reap the kernel keeps the pid for the child, also when the child
// already exited. Thus a signal of this type cannot reach a process that got
// the same pid later.
//
// A test of a kill that reaches a process without a group of its own asks for
// a child that stays in the group of the test process. That child is not a
// target for a group kill: the test process would be in the group.

import Darwin

/// One child of a test, `/bin/cat` by default, in its own process group by
/// default. This process reaps it, in ``finish()`` only.
final class OwnedChild {
    /// How the child ended.
    enum Ending: Equatable {
        /// A signal ended the child.
        case signaled(Int32)
        /// The child exited by itself, with this code.
        case exited(Int32)
    }

    /// The path of the default child program. It exits when its standard
    /// input ends.
    private static let defaultProgram = "/bin/cat"

    /// The number of descriptors that `pipe` fills.
    private static let pipeEndCount = 2

    /// The process-group id that makes `posix_spawn` put the child in a new
    /// group with the pid of the child as the id.
    private static let newGroupOfOwnPid: pid_t = 0

    /// The bits of a wait status that hold the signal that ended the child.
    private static let signalMask: Int32 = 0x7f

    /// The number of bits that the exit code is above in a wait status.
    private static let exitCodeShift: Int32 = 8

    /// The bits of the shifted wait status that hold the exit code.
    private static let exitCodeMask: Int32 = 0xff

    /// The signal bits of a wait status of a child that exited by itself.
    private static let noSignal: Int32 = 0

    /// The pid of the child. It is also the id of its process group when the
    /// child leads its group.
    let pid: pid_t

    /// The write end of the standard input of the child, or `nil` after
    /// ``finish()`` closed it.
    private var stdinWriteDescriptor: Int32?

    /// The ending of the child, once ``finish()`` read it.
    private var ending: Ending?

    /// Spawns the child.
    ///
    /// - Parameters:
    ///   - program: The path of the program to run. The default is
    ///     `/bin/cat`, which exits when its standard input ends.
    ///   - arguments: The arguments of the program, after the program path.
    ///   - leadsGroup: `true`, the default, puts the child in its own process
    ///     group. `false` leaves it in the group of the test process.
    /// - Throws: ``SpawnError`` when the pipe or the spawn fails.
    init(program: String = defaultProgram, arguments: [String] = [], leadsGroup: Bool = true) throws {
        var descriptors = [Int32](repeating: 0, count: Self.pipeEndCount)
        guard pipe(&descriptors) == 0 else { throw SpawnError.pipe(errno) }
        let (readEnd, writeEnd) = (descriptors[0], descriptors[1])
        defer { close(readEnd) }
        // The child must not hold the write end, or it never sees the end of
        // its input.
        _ = fcntl(writeEnd, F_SETFD, FD_CLOEXEC)

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, readEnd, STDIN_FILENO)
        // With `POSIX_SPAWN_CLOEXEC_DEFAULT` below, the child keeps its output
        // and its error stream of the test process only when they are named.
        posix_spawn_file_actions_addinherit_np(&actions, STDOUT_FILENO)
        posix_spawn_file_actions_addinherit_np(&actions, STDERR_FILENO)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // The child keeps only the descriptors that the file actions name:
        // each other descriptor of this process closes at its exec, also a
        // pipe with no `FD_CLOEXEC` mark that another test holds at that
        // moment. A child that lives for a whole test would else keep such a
        // pipe open until it ends.
        // It also starts with the default signal handling, not with the
        // signal mask of the spawning thread or the ignored dispositions of
        // this process.
        var noSignals = sigset_t()
        sigemptyset(&noSignals)
        var allSignals = sigset_t()
        sigfillset(&allSignals)
        posix_spawnattr_setsigmask(&attributes, &noSignals)
        posix_spawnattr_setsigdefault(&attributes, &allSignals)
        var flags = Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF)
        if leadsGroup {
            flags |= Int16(POSIX_SPAWN_SETPGROUP)
            posix_spawnattr_setpgroup(&attributes, Self.newGroupOfOwnPid)
        }
        posix_spawnattr_setflags(&attributes, flags)

        var childPid: pid_t = 0
        let argumentVector = ([program] + arguments).map { strdup($0) } + [nil]
        defer {
            for argument in argumentVector {
                free(argument)
            }
        }
        let result = posix_spawn(&childPid, program, &actions, &attributes, argumentVector, environ)
        guard result == 0 else {
            close(writeEnd)
            throw SpawnError.spawn(result)
        }
        pid = childPid
        stdinWriteDescriptor = writeEnd
    }

    /// Why the spawn of the child failed.
    enum SpawnError: Error {
        /// `pipe` failed with this errno.
        case pipe(Int32)
        /// `posix_spawn` failed with this error number.
        case spawn(Int32)
    }

    /// Sends `signal` to the child, but only before ``finish()`` reaped it.
    ///
    /// A child that exited and is not reaped yet is a zombie: the kernel keeps
    /// its pid, and the signal does nothing. After the reap the pid is free,
    /// thus this method sends no signal then.
    ///
    /// - Parameter signal: The signal to send.
    /// - Returns: `true` when the signal went to the child, `false` when the
    ///   child was reaped already or `kill` failed.
    @discardableResult
    func send(_ signal: Int32) -> Bool {
        guard ending == nil else { return false }
        return kill(pid, signal) == 0
    }

    /// Closes the standard input of the child and does not wait. A child that
    /// reads its standard input to the end then exits by itself. A second
    /// call does nothing.
    func closeInput() {
        guard let stdinWriteDescriptor else { return }
        close(stdinWriteDescriptor)
        self.stdinWriteDescriptor = nil
    }

    /// Closes the standard input of the child and waits for its end.
    ///
    /// The wait returns when the child ended, by a kill that came before, or
    /// by the end of its input. A second call returns the same ending.
    ///
    /// - Returns: How the child ended.
    func finish() -> Ending {
        if let ending { return ending }
        closeInput()
        var status: Int32 = 0
        waitpid(pid, &status, 0)
        let read = Self.read(status: status)
        ending = read
        return read
    }

    /// Translates a wait status into an ``Ending``.
    ///
    /// - Parameter status: The status `waitpid` gave.
    /// - Returns: The signal that ended the child, or its exit code.
    private static func read(status: Int32) -> Ending {
        let signal = status & signalMask
        if signal == noSignal { return .exited((status >> exitCodeShift) & exitCodeMask) }
        return .signaled(signal)
    }

    deinit {
        // This process spawned the child and is its only reaper, thus the pid
        // is not reused before the wait below. The kill reaches our own child
        // only, and `send(_:)` sends nothing after a reap.
        guard ending == nil else { return }
        send(SIGKILL)
        _ = finish()
    }
}
