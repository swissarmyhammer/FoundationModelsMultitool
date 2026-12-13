// `StdioServerProcess` — this package owns the lifecycle of the subprocess a
// local (stdio) MCP server is. The sdk's `StdioTransport` only wraps two file
// descriptors and never spawns anything, so the spawn, the process group, the
// registry entry and the reap all stand here.
//
// A behavioral port of
// `../FoundationModelsMCP/Sources/FoundationModelsMCP/StdioServerProcess.swift`.
// eventplan.md § "Consolidation of the siblings" names this file as one piece
// of `Capabilities/MCP`.
//
// **Server subprocesses are infrastructure.** eventplan.md: "Server
// subprocesses are infrastructure. They have session lifetime, they are never
// runs, and they never get a `completionToken`." A spawned server is not a run
// on the run plane: the run plane does not track it, no `status()` lists it, and no
// `cancel(completionToken)` reaches it. `shutdown()` and `respawn()` are the
// host's own calls, and they stay as they are.
//
// **The registry is the SHARED `ProcessRegistry` of `FoundationModelsExtras`.**
// The source of this port carried a `ProcessRegistry.swift` of its own; that
// file is not ported. This package holds no copy of the type — see the
// `extrasDependencyName` comment in `Package.swift` — so every spawned server
// registers into the same table `ShellRunner` registers each shell child into,
// and one `atexit` sweep stands behind all of them.
//
// **The same discipline as `ShellRunner`, with one divergence.** Spawn into the
// child's OWN process group, so a server's own children die with it; register
// the pid; and backstop everything with the `atexit` sweep and its stated
// limit (a normal exit only, never `SIGKILL` or a crash). `ShellRunner` spawns
// through `Subprocess.run(...)`, a structured call that blocks until its child
// exits and reaps it on the way out. A stdio server is not like that: it lives
// across an open-ended span of connect, reconnect and disconnect calls, with
// nothing structurally awaiting it the whole time. So this type spawns through
// raw `posix_spawn` — `POSIX_SPAWN_SETPGROUP` sets the group as part of the
// spawn — and owns the reap itself: every teardown path below calls both
// `killpg` and `waitpid`, never just one. `waitpid` blocks the thread that
// calls it, thus each path reaps on a thread of its own (`DedicatedThread`),
// and never on a thread of the Swift cooperative pool. Each async path awaits
// that thread. `deinit`, which cannot `await`, starts that thread and returns
// at once.
//
// **Four teardown triggers, one idempotent funnel.** Each one takes the pid
// out of one lock-guarded slot — the async ones through
// `ProcessState.tearDown(taking:)`, by `terminateCurrent(ticket:)`, or by
// `terminateIfCurrent(pid:)` for a transport that tears down only its own
// pid — so a call to any of them, in any order, any number of times, is safe.
// Two async paths can run at the same time, for example two `disconnect()`
// calls of one transport. Only one of them takes the pid. Thus each async path
// also waits for each teardown that another path started before, and its
// return means that each pid taken before it is reaped:
//
//   1. Explicit `shutdown()` — a host tears the server down on purpose,
//      through the value or through its `ShutdownHandle`. This trigger, and
//      only this one, is final: it drops the env, thus a later `respawn()`
//      throws `shutDown`. The other three triggers keep the env.
//   2. Connection teardown — the vended transport's own `disconnect()`, which a
//      host's disconnect of the server built over it reaches, even when the
//      host never calls `shutdown()` directly. It tears down the pid of that
//      transport only, and never a newer pid that a later `respawn()` spawned.
//   3. The pre-spawn teardown of `respawn()` — each fresh spawn first tears
//      down whatever this instance fronted before, which is what reaps a
//      process that died on its own (the reconnect path after a mid-call
//      fault, where nothing calls `disconnect()` on the dead transport).
//   4. Owner teardown — `ProcessState.deinit`. The factory closure
//      `stdio.respawn` captures the shared class-backed state; once whatever
//      retains that closure is itself gone, with no other host-held reference
//      to the `StdioServerProcess` value, ARC drops the last strong reference
//      and `deinit` fires with no call from anyone.
//
// **The env stays private, and a shutdown drops it.** An env value can be a
// secret that a host resolved from the Keychain. Thus no public property
// gives the env, and one private object keeps it: each copy of the value
// keeps that object, because a respawn needs the env. The
// `ShutdownHandle` that a session pool keeps holds the process state and
// only a weak reference to the env. A shutdown, through the value or
// through the handle, drops the env, and a later respawn throws.
//
// **The host pipe ends close one time, at the teardown of the transport.**
// The process teardowns above end the child, and they do not touch the two
// pipe ends the host keeps. The vended transport owns them: its first
// `disconnect()` or `dispose()` closes them. A close while the sdk transport
// can still read or write them can let it use a later descriptor that took
// the same number, thus the close waits until no call into the sdk transport
// can use them. A transport that a host releases with no teardown closes
// them in its `deinit`: at once when the sdk transport never connected, else
// in a task that first disconnects the sdk transport. The process state keeps
// that task, and its next `shutdown()` or `respawn()` awaits it.
//
// **The transport logs through the logger of the library.** The sdk's
// `Transport` protocol requires `var logger: Logging.Logger`. `spawn` gives
// the inner `StdioTransport` the logger `MultitoolTelemetry.logger`, thus the
// records of the sdk transport have the label of the library. The private
// transport below hands on that same logger, and writes nothing of its own.
// The manifest declares the `swift-log` product — see `loggingPackage` in
// `Package.swift`.

import Foundation
import FoundationModelsExtras
import Logging
import MCP
import Synchronization
import System

/// Spawns a local MCP server as a subprocess, in its own process group, and
/// vends a `StdioTransport` wired to its stdio pipes.
///
/// A value type over a small class-backed process state: copies of one
/// `StdioServerProcess` share the same live subprocess bookkeeping, so a host
/// can pass `stdio.respawn` around as a plain function value — its use as a
/// transport factory — and ``shutdown()`` and the vended transport's
/// `disconnect()` still see and act on whichever process is live.
///
/// Nothing else in this package constructs this type: to spawn a process is a
/// decision only a host makes, by constructing this type itself and handing
/// its ``respawn()`` method to the server as its transport factory. A host
/// that connects through a transport of its own never constructs this type, so
/// neither the registry nor its `atexit` sweep is touched on that path.
///
/// **One live subprocess per value, never pooled or shared.** Each value owns
/// at most one live child at a time (see ``respawn()``, which tears down what
/// it fronted before it spawns again), and a host that wants two sessions to
/// each have their own server constructs two values. To share one child across
/// sessions couples their lifetimes and makes "session close" ambiguous.
/// A host that wants pooling can layer it on top of this type.
public struct StdioServerProcess: Sendable {
    /// One environment variable to layer onto the inherited environment of
    /// the spawned subprocess — a list of pairs, not a dictionary, so an
    /// order and a repeat both keep their meaning (see the `env` parameter of
    /// ``init(command:args:env:name:crashRecordDirectory:mode:)``).
    public struct EnvVariable: Sendable, Equatable, Hashable {
        /// The name of the variable.
        public var name: String

        /// The value of the variable.
        public var value: String

        /// Creates one environment variable entry.
        ///
        /// - Parameters:
        ///   - name: The name of the variable.
        ///   - value: The value of the variable.
        public init(name: String, value: String) {
            self.name = name
            self.value = value
        }
    }

    /// A step of one ``respawn()`` call, for a test that fixes the order of two
    /// calls.
    enum RespawnStep: Sendable {
        /// The call started, and tore nothing down.
        case started

        /// The call spawned its child, and did not record it.
        case spawned
    }

    /// Errors thrown while a ``StdioServerProcess`` is constructed or spawned.
    public enum StdioServerProcessError: Error, CustomStringConvertible, Equatable {
        /// ``init(command:args:env:name:crashRecordDirectory:mode:)`` was
        /// given a `command` that is not an absolute path.
        ///
        /// This package requires an absolute path and resolves nothing through
        /// `PATH`. A relative lookup must pick WHICH `PATH` — the
        /// spawning process's, a shell's, a host's configured one — and an
        /// absolute path removes the question. A caller that holds a bare
        /// command name resolves it itself before it constructs this type.
        case commandNotAbsolute(String)

        /// `pipe(_:)` failed for the stdin or the stdout pipe; carries the C
        /// `errno`.
        case pipeCreationFailed(errno: Int32)

        /// `posix_spawn` itself failed, or the call that makes one of its file
        /// actions or spawn attributes failed; carries the offending `command` path —
        /// which is what lets a host say WHICH server is misconfigured — and
        /// the error number the call returned directly (unlike most POSIX
        /// calls, these return the number instead of setting `errno`).
        ///
        /// Conforms to `NonRetryableConnectError` (see the extension below):
        /// `command`, `args` and `env` never change between two ``respawn()``
        /// calls of one value, so a `command` that fails to spawn one time
        /// fails the same way every time after. The exceptions are `EBADF`,
        /// `EMFILE` and `ENFILE`: they tell of too many open files, and not of
        /// a bad `command`, so a retry can succeed.
        case spawnFailed(command: String, errno: Int32)

        /// ``respawn()`` was called on a value in a tool mode that does not
        /// permit a child process; carries that mode.
        ///
        /// In ``ToolMode/sandboxed`` mode the App Sandbox does not let a
        /// process start a command, so ``respawn()`` throws this error before
        /// `posix_spawn`, and no process starts. The host must not start a
        /// stdio server in this mode; this error is the second, hard guard.
        ///
        /// Conforms to `NonRetryableConnectError` (see the extension below):
        /// the mode of a value never changes, so a retry gives the same error.
        case notAvailable(mode: ToolMode)

        /// ``respawn()`` was called after a shutdown ended the value for
        /// good; carries the `command` of the value.
        ///
        /// A shutdown (``shutdown()``, or the ``ShutdownHandle/shutdown()``
        /// that `MCPServerPool.shutdownAll()` calls) drops the env of the
        /// value. Thus a later ``respawn()`` cannot start the server with its
        /// env, and it throws this error before `posix_spawn`, and no process
        /// starts. To start the server again, a host makes a new value.
        ///
        /// Conforms to `NonRetryableConnectError` (see the extension below):
        /// a value that was shut down never spawns again.
        case shutDown(command: String)

        /// A human-readable description of this error.
        public var description: String {
            switch self {
            case .commandNotAbsolute(let command):
                return
                    "StdioServerProcess requires an absolute path to the executable; got \"\(command)\". Resolve it (e.g. against PATH) before constructing this type."
            case .pipeCreationFailed(let errno):
                return "StdioServerProcess failed to create a pipe: \(String(cString: strerror(errno)))"
            case .spawnFailed(let command, let errno):
                return
                    "StdioServerProcess failed to spawn \"\(command)\": \(String(cString: strerror(errno)))"
            case .notAvailable(let mode):
                return
                    "StdioServerProcess cannot start a child process in the \(mode.rawValue) tool mode. Connect the MCP server over HTTP, or use the \(ToolMode.open.rawValue) tool mode."
            case .shutDown(let command):
                return
                    "StdioServerProcess \"\(command)\" was shut down, and it does not start again. Make a new StdioServerProcess to start the server again."
            }
        }
    }

    /// The absolute path to the server executable — see
    /// ``StdioServerProcessError/commandNotAbsolute(_:)`` for why it is
    /// required and not resolved through `PATH`.
    public let command: String

    /// The arguments passed to ``command`` on every spawn.
    public let args: [String]

    /// The env of each spawn: the only object that keeps it. It is private,
    /// because an env value can be a secret that a host resolved from the
    /// Keychain.
    ///
    /// Each copy of this value, and thus the transport factory
    /// `stdio.respawn`, keeps it, because a respawn needs it. A
    /// ``ShutdownHandle`` keeps no strong reference to it. A shutdown empties
    /// it, and ARC frees it with the last copy of this value.
    private let environment: SpawnEnvironment

    /// The human-readable server name — the identity of the server a host
    /// builds over this process.
    public let name: String

    /// The tool mode of this value. In ``ToolMode/sandboxed`` mode,
    /// ``respawn()`` throws ``StdioServerProcessError/notAvailable(mode:)``
    /// and starts no process.
    public let mode: ToolMode

    /// The shared, class-backed process bookkeeping every copy of this value
    /// (and every transport it vends) refers to — see the header of this file
    /// for the four teardown paths this one piece of state serves.
    private let state: ProcessState

    /// Awaited at each step of a ``respawn()`` call. A no-op but in a test.
    private let onRespawnStep: @Sendable (RespawnStep) async -> Void

    /// Creates a ``StdioServerProcess`` that will spawn `command` on demand.
    ///
    /// No process is spawned yet — a spawn happens only when ``respawn()`` is
    /// called, never at construction. Each spawned pid registers into
    /// `ProcessRegistry.global`. In ``ToolMode/sandboxed`` mode, ``respawn()``
    /// spawns nothing and throws.
    ///
    /// - Parameters:
    ///   - command: The absolute path to the server executable.
    ///   - args: Arguments passed to `command` on every spawn. None by default.
    ///   - env: Environment variables layered onto (never in place of) the
    ///     inherited environment of the spawned subprocess. None by default.
    ///     **Augments, never replaces**, the parent environment: MCP servers
    ///     commonly need inherited variables (`PATH`, `HOME`, a locale, the
    ///     credential helpers a server shells out to) that an environment
    ///     built from nothing drops in silence. An entry here wins over
    ///     an inherited variable of the same name; when `env` itself repeats
    ///     a name, the later entry wins. The value keeps `env` privately for
    ///     each ``respawn()``, and a shutdown drops it.
    ///   - name: The human-readable server name.
    ///   - crashRecordDirectory: A directory for the record files of the
    ///     spawned servers, or `nil` for none. With a directory, each spawn
    ///     writes the pid and the start time of the server, and each teardown
    ///     removes them. This initializer kills the servers that a host left
    ///     when it crashed: it kills the process group of a record only when
    ///     the host of the record is not alive and a live process has the pid
    ///     AND the start time of the record. The `atexit` sweep does not run
    ///     on a crash, and a server is a program of another author that may
    ///     not exit on the end of its input.
    ///   - mode: The tool mode of the host. Defaults to `open`, which
    ///     spawns on each ``respawn()``. In `sandboxed` mode, ``respawn()``
    ///     throws ``StdioServerProcessError/notAvailable(mode:)``.
    /// - Throws: ``StdioServerProcessError/commandNotAbsolute(_:)`` when
    ///   `command` is not an absolute path.
    public init(
        command: String,
        args: [String] = [],
        env: [EnvVariable] = [],
        name: String,
        crashRecordDirectory: URL? = nil,
        mode: ToolMode = .open
    ) throws {
        try self.init(
            command: command, args: args, env: env, name: name,
            crashRecordDirectory: crashRecordDirectory, registry: .global, mode: mode)
    }

    /// The same as ``init(command:args:env:name:crashRecordDirectory:mode:)``,
    /// with the registry every spawned pid goes into as a parameter.
    ///
    /// A test gives a private `ProcessRegistry()` here, and never `.global` —
    /// see the doc comment of `ProcessRegistry.global` for the reason.
    ///
    /// - Parameters:
    ///   - command: The absolute path to the server executable.
    ///   - args: Arguments passed to `command` on every spawn.
    ///   - env: Environment variables layered onto the inherited environment.
    ///   - name: The human-readable server name.
    ///   - crashRecordDirectory: The directory of the record files, or `nil`
    ///     for none — see ``init(command:args:env:name:crashRecordDirectory:mode:)``.
    ///   - registry: The registry every spawned pid is registered into and
    ///     deregistered from.
    ///   - mode: The tool mode of the host. Defaults to `open`.
    ///   - didReap: Called after each teardown path reaped and deregistered
    ///     a pid, with that pid. A test waits for this event, and not for a
    ///     time. A no-op by default.
    ///   - onRespawnStep: Awaited at each step of a ``respawn()`` call. A test
    ///     holds a call there. A no-op by default.
    ///   - onTeardownJoin: Awaited when a teardown path waits for a teardown
    ///     that another path started. A test waits for this event, and not
    ///     for a time. A no-op by default.
    ///   - didReleaseEnvironment: Called when ARC frees the object that keeps
    ///     `env`: then no object holds it. A test waits for this event, and
    ///     not for a time. A no-op by default.
    /// - Throws: ``StdioServerProcessError/commandNotAbsolute(_:)`` when
    ///   `command` is not an absolute path.
    init(
        command: String,
        args: [String] = [],
        env: [EnvVariable] = [],
        name: String,
        crashRecordDirectory: URL? = nil,
        registry: ProcessRegistry,
        mode: ToolMode = .open,
        didReap: @escaping @Sendable (pid_t) -> Void = { _ in },
        onRespawnStep: @escaping @Sendable (RespawnStep) async -> Void = { _ in },
        onTeardownJoin: @escaping @Sendable () async -> Void = {},
        didReleaseEnvironment: @escaping @Sendable () -> Void = {}
    ) throws {
        guard command.hasPrefix("/") else {
            throw StdioServerProcessError.commandNotAbsolute(command)
        }
        self.command = command
        self.args = args
        self.environment = SpawnEnvironment(env, didRelease: didReleaseEnvironment)
        self.name = name
        self.mode = mode
        self.onRespawnStep = onRespawnStep
        let ledger = crashRecordDirectory.map { ProcessLedger(directory: $0) }
        ledger?.reapLeftovers()
        self.state = ProcessState(
            registry: registry, ledger: ledger, didReap: didReap, onTeardownJoin: onTeardownJoin)
    }

    /// The pid of whichever subprocess ``respawn()`` most recently spawned and
    /// no teardown path has since torn down, or `nil` when nothing is live.
    ///
    /// Package-internal: a test asserts teardown "by pid, not by inference"
    /// through it. A host never needs it to use ``respawn()`` and
    /// ``shutdown()`` correctly.
    var currentPid: pid_t? { state.pid }

    /// What a host keeps to end this process at the end of a session: the
    /// handle that `MCPServerPool.add(process:)` takes.
    ///
    /// The handle keeps the pid bookkeeping that the teardown needs, and no
    /// command, no arguments and no env. Thus a pool that keeps it keeps no
    /// secret of the server.
    public var shutdownHandle: ShutdownHandle {
        ShutdownHandle(state: state, environment: environment)
    }

    /// Spawns a fresh server subprocess in its own process group and vends a
    /// transport wired to its stdio pipes, wrapped so that its own
    /// `disconnect()` also tears the subprocess down (teardown path 2 in the
    /// header of this file).
    ///
    /// Tears down (group-kills and reaps) whatever this value fronted before
    /// it spawns the new one (teardown path 3) — it kills nothing when
    /// nothing was recorded, and otherwise it is what reaps a process that
    /// died on its own between the last spawn and this one. In each case it
    /// spawns only after each teardown in flight ended, for example the reap
    /// of a transport that a host disconnected.
    ///
    /// When two calls overlap, the process of the call that started later
    /// stays, also when the older call ends later. The older call then tears
    /// down its own process, and gives a transport whose connect fails. A
    /// ``shutdown()`` that starts during a call has the same effect on it.
    ///
    /// The signature matches the transport factory a server connects through
    /// (`@Sendable () async throws -> any Transport`), so `stdio.respawn` goes
    /// to the server directly: to reconnect a stdio server is to respawn it,
    /// and this is what does that.
    ///
    /// In ``ToolMode/sandboxed`` mode it spawns nothing and tears nothing
    /// down: it throws before all other work. After a shutdown it spawns
    /// nothing and tears nothing down: the env is gone, and it throws.
    ///
    /// - Returns: A `Transport` wired to the freshly spawned subprocess.
    /// - Throws: ``StdioServerProcessError/notAvailable(mode:)`` when
    ///   ``mode`` is `sandboxed`.
    ///   ``StdioServerProcessError/shutDown(command:)`` when a shutdown ended
    ///   this value.
    ///   ``StdioServerProcessError/pipeCreationFailed(errno:)`` when a
    ///   pipe cannot be created, or
    ///   ``StdioServerProcessError/spawnFailed(command:errno:)`` when
    ///   `posix_spawn` or the preparation of its file actions or attributes
    ///   fails. `spawnFailed` of a bad `command` reports `isNonRetryable`
    ///   `true`, so a server that connects through this method fails at once
    ///   on a `command` that will never spawn. `pipeCreationFailed`, and
    ///   `spawnFailed` of too many open files, still take the normal retry
    ///   schedule.
    public func respawn() async throws -> any Transport {
        guard mode == .open else {
            throw StdioServerProcessError.notAvailable(mode: mode)
        }
        // The ticket comes before the read of the env, and a shutdown drops
        // the env before it takes its ticket. Thus a call that reads the env
        // has an earlier ticket than each shutdown that did not drop it yet,
        // and that shutdown tears down the process of the call.
        let ticket = state.takeTicket()
        guard let env = environment.variables else {
            throw StdioServerProcessError.shutDown(command: command)
        }
        await onRespawnStep(.started)
        await state.terminateCurrent(ticket: ticket)
        let spawned = try Self.spawn(command: command, args: args, env: env)
        await onRespawnStep(.spawned)
        await state.recordSpawn(spawned.pid, ticket: ticket)
        return StdioServerTransport(
            inner: spawned.transport, state: state, pid: spawned.pid,
            requestDescriptor: spawned.requestDescriptor, responseDescriptor: spawned.responseDescriptor)
    }

    /// Group-terminates and reaps whatever subprocess this value fronts
    /// (teardown path 1) — it kills nothing when nothing is live. In each
    /// case it returns only after each teardown in flight ended, for example
    /// the reap of a transport that a host disconnected. Thus, after the
    /// return, the pid that the slot held at the call is reaped, and so is
    /// each pid whose teardown started before the call.
    ///
    /// A host calls this once it is done with the server for good, beside or
    /// in place of a disconnect of the server built over it, so the
    /// subprocess goes away promptly instead of waiting for connection
    /// teardown or owner teardown to catch it.
    ///
    /// The shutdown is for good: it drops the env, and a later ``respawn()``
    /// throws ``StdioServerProcessError/shutDown(command:)``.
    public func shutdown() async {
        await shutdownHandle.shutdown()
    }

    /// What a host keeps to end one ``StdioServerProcess`` for good: the pid
    /// bookkeeping that a terminate and a reap need, and nothing that can
    /// hold a secret — no command, no arguments and no env.
    ///
    /// `MCPServerPool` keeps this handle, and not the value. Thus a resolved
    /// Keychain secret in the env of a server cannot be read from the pool.
    public struct ShutdownHandle: Sendable {
        /// The shared pid bookkeeping of the value.
        private let state: ProcessState

        /// The env of the value, which ``shutdown()`` drops. A weak
        /// reference: the handle does not keep the env alive.
        private weak var environment: SpawnEnvironment?

        /// Makes the handle of one value.
        ///
        /// - Parameters:
        ///   - state: The shared pid bookkeeping of the value.
        ///   - environment: The env of the value.
        fileprivate init(state: ProcessState, environment: SpawnEnvironment) {
            self.state = state
            self.environment = environment
        }

        /// Drops the env of the value, then group-terminates and reaps
        /// whatever subprocess the value fronts — it kills nothing when
        /// nothing is live. It returns only after each teardown in flight
        /// ended. After this call, ``respawn()`` of the value throws
        /// ``StdioServerProcessError/shutDown(command:)``.
        public func shutdown() async {
            environment?.drop()
            await state.terminateCurrent(ticket: state.takeTicket())
        }
    }

    // MARK: - Spawning

    /// One freshly spawned subprocess and the transport wired to it.
    private struct Spawned {
        /// The pid of the subprocess (equal to its process-group id).
        let pid: pid_t
        /// The transport wired to its stdio pipes.
        let transport: StdioTransport
        /// The write end of the stdin pipe of the subprocess: the descriptor
        /// `transport` writes each request to.
        let requestDescriptor: FileDescriptor
        /// The read end of the stdout pipe of the subprocess: the descriptor
        /// `transport` reads each response from.
        let responseDescriptor: FileDescriptor
    }

    /// The fd of the child that becomes its standard input.
    private static let childStdinFd: Int32 = 0

    /// The fd of the child that becomes its standard output.
    private static let childStdoutFd: Int32 = 1

    /// The fd of the child that is its standard error, redirected to
    /// `/dev/null` by `spawnChild` — `spawnChild` wires fd 0 and fd 1 by
    /// parameter, and this names the third.
    private static let childStderrFd: Int32 = 2

    /// The path the standard error of the child goes to.
    private static let childStderrPath = "/dev/null"

    /// Spawns `command` with `args` in its own process group, pipes its
    /// stdin and stdout, and returns the pid plus a `StdioTransport` over
    /// those pipes.
    ///
    /// Raw `posix_spawn`, and not `Foundation.Process` (which exposes no
    /// public way to put a child in its own group before it execs), so that
    /// `POSIX_SPAWN_SETPGROUP` sets the group atomically as part of the spawn
    /// — no race against a fast-forking child, which a `setpgid` from the
    /// parent after the fact has. The stderr of the child goes to
    /// `/dev/null`.
    ///
    /// - Parameters:
    ///   - command: The absolute path to the executable.
    ///   - args: The arguments to pass.
    ///   - env: The environment variables to layer onto the inherited
    ///     environment (see the `env` parameter of
    ///     ``init(command:args:env:name:crashRecordDirectory:mode:)`` for the
    ///     augment-not-replace decision).
    /// - Returns: The spawned pid and its wired-up transport.
    /// - Throws: ``StdioServerProcessError/pipeCreationFailed(errno:)`` when a
    ///   pipe cannot be created, or
    ///   ``StdioServerProcessError/spawnFailed(command:errno:)`` when
    ///   `posix_spawn` or the preparation of its file actions or attributes
    ///   fails.
    private static func spawn(
        command: String, args: [String], env: [EnvVariable]
    ) throws -> Spawned {
        let (stdinReadFd, stdinWriteFd) = try createPipe()
        // The parent keeps this fd open for the life of the connection to
        // write requests to the child. If the child dies while this fd is
        // open, a later write hits a pipe with no reader, and the default
        // POSIX disposition for that is `SIGPIPE`, which terminates the WHOLE
        // host process. `F_SETNOSIGPIPE` makes a write to this one fd fail
        // with `EPIPE` instead, which `StdioTransport.send(_:)` turns into an
        // ordinary thrown error. Scoped to this fd, and not a process-wide
        // `signal(SIGPIPE, SIG_IGN)`, so the host's own sockets and pipes keep
        // whatever disposition they rely on.
        _ = fcntl(stdinWriteFd, F_SETNOSIGPIPE, 1)

        let (stdoutReadFd, stdoutWriteFd): (Int32, Int32)
        do {
            (stdoutReadFd, stdoutWriteFd) = try createPipe()
        } catch {
            closeAll([stdinReadFd, stdinWriteFd])
            throw error
        }

        // Each end of the two pipes closes on `exec`, thus no later child of
        // this process keeps one open — the host ends, and also the child
        // ends, which the host holds until the spawn returns. When the host
        // crashes, the kernel closes the host end of the stdin pipe, and the
        // server reads the end of its input only if no other process holds a
        // copy of that end. A server that exits on the end of its input then
        // leaves with the host. The stream of a server ends when it exits only
        // if no other child holds a copy of the write end of its stdout.
        setCloseOnExec([stdinReadFd, stdinWriteFd, stdoutReadFd, stdoutWriteFd])

        let pid: pid_t
        do {
            pid = try spawnChild(
                command: command, args: args, env: env,
                childStdin: stdinReadFd, childStdout: stdoutWriteFd,
                parentSideFdsToClose: [stdinWriteFd, stdoutReadFd])
        } catch {
            // `spawnChild` failed before any child inherited these fds
            // (`posix_spawn_file_actions` takes effect only inside a spawned
            // child), so all four fds this call created are still ours to
            // close — if this call does not close them, each one leaks on every
            // failed attempt.
            closeAll([stdinReadFd, stdinWriteFd, stdoutReadFd, stdoutWriteFd])
            throw error
        }

        // The parent's copies of the child's ends: `posix_spawn_file_actions`
        // closes fds inside the child only, never in this process, so these
        // must close here or every spawn leaks two fds.
        closeAll([stdinReadFd, stdoutWriteFd])

        let requestDescriptor = FileDescriptor(rawValue: stdinWriteFd)
        let responseDescriptor = FileDescriptor(rawValue: stdoutReadFd)
        let transport = StdioTransport(
            input: responseDescriptor,
            output: requestDescriptor,
            logger: MultitoolTelemetry.logger
        )
        return Spawned(
            pid: pid, transport: transport, requestDescriptor: requestDescriptor,
            responseDescriptor: responseDescriptor)
    }

    /// Applies one C call to each fd of `fds`. The loop over the fds is
    /// written here one time.
    ///
    /// - Parameters:
    ///   - fds: The fds to act on.
    ///   - operation: The call to make for each fd.
    private static func apply(toEach fds: [Int32], _ operation: (Int32) -> Void) {
        for fd in fds {
            operation(fd)
        }
    }

    /// Marks each fd of `fds` with `FD_CLOEXEC`.
    ///
    /// - Parameter fds: The fds that a later `exec` of this process must close.
    private static func setCloseOnExec(_ fds: [Int32]) {
        apply(toEach: fds) { _ = fcntl($0, F_SETFD, FD_CLOEXEC) }
    }

    /// Closes each fd of `fds` in this process, one time.
    ///
    /// This is the one per-list close of this file. `StdioServerTransport`
    /// also calls it, thus it is `fileprivate`.
    ///
    /// An error of `close` is not retried: Darwin releases the number also
    /// when `close` reports an error, and a second close can close a later
    /// descriptor that took the same number.
    ///
    /// - Parameter fds: The fds to close.
    fileprivate static func closeAll(_ fds: [Int32]) {
        apply(toEach: fds) { close($0) }
    }

    /// Creates a pipe, and returns its read end and its write end.
    ///
    /// `spawn` needs this twice (one time for stdin, one time for stdout), so
    /// the `pipe(_:)` call and its error translation stand here one time.
    ///
    /// - Returns: The `(readFd, writeFd)` pair `pipe(_:)` produced.
    /// - Throws: ``StdioServerProcessError/pipeCreationFailed(errno:)`` when
    ///   `pipe(_:)` fails.
    private static func createPipe() throws -> (readFd: Int32, writeFd: Int32) {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else {
            throw StdioServerProcessError.pipeCreationFailed(errno: errno)
        }
        return (fds[0], fds[1])
    }

    /// Throws when a `posix_spawn` call, or a call that makes one of its file
    /// actions or spawn attributes, did not return 0.
    ///
    /// - Parameters:
    ///   - result: The error number the call returned; 0 is success.
    ///   - command: The path of the executable, which the error names.
    /// - Throws: ``StdioServerProcessError/spawnFailed(command:errno:)`` when
    ///   `result` is not 0.
    private static func requireSpawnSuccess(_ result: Int32, command: String) throws {
        guard result == 0 else {
            throw StdioServerProcessError.spawnFailed(command: command, errno: result)
        }
    }

    /// Performs the `posix_spawn` call: wires `childStdin` and `childStdout`
    /// onto fd 0 and fd 1 of the child, sends fd 2 to `/dev/null`, and puts
    /// the child in its own process group.
    ///
    /// The result of each file action and of each spawn attribute is checked
    /// before the spawn. `posix_spawn` does not know of an action that was
    /// refused: it starts the child without that action, and the child then
    /// has the stdin or the stdout of the host. Darwin refuses a descriptor of
    /// `OPEN_MAX` or more with `EBADF`, also when the limit of the process
    /// permits it. Without the process group attribute, the child stays in
    /// the group of the host, and no group kill reaches it.
    ///
    /// - Parameters:
    ///   - command: The absolute path to the executable.
    ///   - args: The arguments to pass.
    ///   - env: The environment variables to layer onto the inherited environment.
    ///   - childStdin: The fd (the read end of the stdin pipe) that becomes fd 0 of the child.
    ///   - childStdout: The fd (the write end of the stdout pipe) that becomes fd 1 of the child.
    ///   - parentSideFdsToClose: The parent's own ends of the pipes, closed in
    ///     the child only — the caller still closes its own copies afterward,
    ///     because `posix_spawn_file_actions` never touches the fd table of the
    ///     calling process.
    /// - Returns: The spawned pid.
    /// - Throws: ``StdioServerProcessError/spawnFailed(command:errno:)`` when
    ///   `posix_spawn` or the preparation of its file actions or attributes
    ///   fails. No child started then, and the caller still owns each fd.
    static func spawnChild(
        command: String, args: [String], env: [EnvVariable],
        childStdin: Int32, childStdout: Int32, parentSideFdsToClose: [Int32]
    ) throws -> pid_t {
        var fileActions: posix_spawn_file_actions_t?
        try requireSpawnSuccess(posix_spawn_file_actions_init(&fileActions), command: command)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        try requireSpawnSuccess(
            posix_spawn_file_actions_adddup2(&fileActions, childStdin, childStdinFd), command: command)
        try requireSpawnSuccess(
            posix_spawn_file_actions_adddup2(&fileActions, childStdout, childStdoutFd), command: command)
        try requireSpawnSuccess(
            posix_spawn_file_actions_addopen(&fileActions, childStderrFd, childStderrPath, O_WRONLY, 0),
            command: command)
        // Close every pipe fd this parent owns inside the post-fork image of
        // the child — it inherited copies of all four, and only the two dup2
        // targets above may stay live.
        for fd in [childStdin, childStdout] + parentSideFdsToClose {
            try requireSpawnSuccess(
                posix_spawn_file_actions_addclose(&fileActions, fd), command: command)
        }

        var attr: posix_spawnattr_t?
        try requireSpawnSuccess(posix_spawnattr_init(&attr), command: command)
        defer { posix_spawnattr_destroy(&attr) }
        // `POSIX_SPAWN_CLOEXEC_DEFAULT`: the child keeps only the descriptors
        // that the file actions above place, thus it inherits no pipe end of
        // another spawn that the host holds open without `FD_CLOEXEC` at this
        // moment, which would keep the stream of that other child open.
        try requireSpawnSuccess(
            posix_spawnattr_setflags(
                &attr,
                Int16(
                    POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK
                        | POSIX_SPAWN_SETSIGDEF)),
            command: command)
        try requireSpawnSuccess(posix_spawnattr_setpgroup(&attr, 0), command: command)
        // The child starts with the default signal handling, not with the
        // signal state of the thread that spawns it: `posix_spawn` gives it
        // the signal mask of that thread and each ignored disposition of this
        // process. A server that started with `SIGTERM` blocked, or `SIGPIPE`
        // ignored, would not end on a `SIGTERM` from outside, and would not
        // see a broken pipe as its own code expects.
        var noSignals = sigset_t()
        sigemptyset(&noSignals)
        var allSignals = sigset_t()
        sigfillset(&allSignals)
        try requireSpawnSuccess(posix_spawnattr_setsigmask(&attr, &noSignals), command: command)
        try requireSpawnSuccess(posix_spawnattr_setsigdefault(&attr, &allSignals), command: command)

        let argv: [UnsafeMutablePointer<CChar>?] = ([command] + args).map { strdup($0) } + [nil]
        defer { Self.freePointers(argv) }

        let environment = Self.buildEnvironment(augmentingWith: env)
        defer { Self.freePointers(environment) }

        var pid: pid_t = 0
        try requireSpawnSuccess(
            posix_spawn(&pid, command, &fileActions, &attr, argv, environment), command: command)
        return pid
    }

    /// Builds a null-terminated `"KEY=VALUE"` environment array: the inherited
    /// environment of this process (`environ`) with `overrides` on top, the
    /// later entry winning on a name collision — the mechanics behind the
    /// augment-not-replace contract of the `env` parameter of
    /// ``init(command:args:env:name:crashRecordDirectory:mode:)``.
    ///
    /// - Parameter overrides: The variables to layer onto the inherited
    ///   environment.
    /// - Returns: A null-terminated array of `strdup`'d `"KEY=VALUE"` C
    ///   strings; the caller must `free` each non-nil entry once `posix_spawn`
    ///   returns.
    private static func buildEnvironment(
        augmentingWith overrides: [EnvVariable]
    ) -> [UnsafeMutablePointer<CChar>?] {
        var merged: [String: String] = [:]
        var order: [String] = []
        var index = 0
        while let entry = environ[index] {
            defer { index += 1 }
            let pair = String(cString: entry)
            guard let separator = pair.firstIndex(of: "=") else { continue }
            let key = String(pair[pair.startIndex..<separator])
            let value = String(pair[pair.index(after: separator)...])
            if merged.updateValue(value, forKey: key) == nil {
                order.append(key)
            }
        }
        for variable in overrides {
            if merged.updateValue(variable.value, forKey: variable.name) == nil {
                order.append(variable.name)
            }
        }
        return order.map { strdup("\($0)=\(merged[$0] ?? "")") } + [nil]
    }

    /// Frees every non-nil `strdup`'d C string in `pointers` — the cleanup the
    /// `argv` and `environment` `defer` blocks of `spawnChild` share.
    ///
    /// - Parameter pointers: The pointers to free; `nil` entries (the null
    ///   terminator) are skipped.
    private static func freePointers(_ pointers: [UnsafeMutablePointer<CChar>?]) {
        for case let pointer? in pointers {
            free(pointer)
        }
    }
}

/// `commandNotAbsolute`, `notAvailable` and the `spawnFailed` of a bad
/// `command` are permanent configuration failures, not flaky connections: a
/// bad `command` path never spawns, however often it is retried, and the tool
/// mode of a value never changes. `shutDown` is permanent too: a value that a
/// shutdown ended never spawns again. `pipeCreationFailed`, and `spawnFailed` with
/// an `errno` of too many open files, are left out on purpose — fd exhaustion
/// in THIS process or in the system is plausibly transient, unlike a `command`
/// that will never exist.
extension StdioServerProcess.StdioServerProcessError: NonRetryableConnectError {
    /// Each `errno` of a ``spawnFailed(command:errno:)`` that tells of too
    /// many open files, and not of a bad `command`. `EBADF` is one of them: a
    /// file action gives it for a descriptor of `OPEN_MAX` or more.
    private static let tooManyOpenFilesErrors: Set<Int32> = [EBADF, EMFILE, ENFILE]

    /// Whether this error is a permanent configuration failure
    /// (``commandNotAbsolute(_:)``, ``notAvailable(mode:)``,
    /// ``shutDown(command:)`` and the
    /// ``spawnFailed(command:errno:)`` of a bad `command`) or a transient,
    /// retryable condition (``pipeCreationFailed(errno:)`` and the
    /// ``spawnFailed(command:errno:)`` of too many open files).
    public var isNonRetryable: Bool {
        switch self {
        case .commandNotAbsolute, .notAvailable, .shutDown:
            return true
        case .spawnFailed(_, let errno):
            return !Self.tooManyOpenFilesErrors.contains(errno)
        case .pipeCreationFailed:
            return false
        }
    }
}

/// The env of the spawns of one `StdioServerProcess`, and the only object
/// that keeps it.
///
/// Each copy of the value keeps it, because each ``StdioServerProcess/respawn()``
/// reads it. A `StdioServerProcess.ShutdownHandle` keeps only a weak
/// reference, thus a pool that keeps the handle does not keep the env alive.
/// A shutdown empties it, and ARC frees it with the last copy of the value.
private final class SpawnEnvironment: Sendable {
    /// The env, or `nil` after a shutdown dropped it.
    private let storage: Mutex<[StdioServerProcess.EnvVariable]?>

    /// Called at the deinit: then no object holds the env.
    private let didRelease: @Sendable () -> Void

    /// Keeps `variables`.
    ///
    /// - Parameters:
    ///   - variables: The env of each spawn.
    ///   - didRelease: Called at the deinit.
    init(_ variables: [StdioServerProcess.EnvVariable], didRelease: @escaping @Sendable () -> Void) {
        storage = Mutex(variables)
        self.didRelease = didRelease
    }

    /// The env, or `nil` after a shutdown dropped it.
    var variables: [StdioServerProcess.EnvVariable]? {
        storage.withLock { $0 }
    }

    /// Drops the env for good.
    func drop() {
        storage.withLock { $0 = nil }
    }

    deinit {
        didRelease()
    }
}

/// The shared, class-backed bookkeeping behind one `StdioServerProcess` (and
/// every `StdioServerTransport` it vends): which pid, if any, is live, the
/// `ProcessRegistry` it is registered into, and each teardown in flight. Each
/// async teardown path waits for each teardown in flight — see
/// `tearDown(taking:)`.
///
/// A plain `final class` and not an actor, for the reason `ProcessRegistry`
/// itself gives: `deinit` cannot `await`, so the state it touches (a
/// `Mutex`-guarded slot with the optional pid) must be reachable without one.
private final class ProcessState: Sendable {
    /// The live pid, the call that owns it, the ticket counter, and each
    /// teardown in flight.
    private struct Slot {
        /// The live pid, or `nil` when nothing is fronted.
        var pid: pid_t?

        /// The ticket of the latest call that tore down the process before it.
        /// Only that call can record a pid.
        var owner = 0

        /// The ticket that the last call took.
        var lastTicket = 0

        /// The teardown of each pid that a path took out of the slot, by the
        /// id of the teardown, until that teardown ended. A path that starts
        /// later reads it, and waits for each teardown in it — see
        /// `ProcessState.tearDown(taking:)`.
        ///
        /// The key is not the pid: after the reap, a new spawn can get the
        /// same pid, and its teardown must not replace this record.
        var teardowns: [Int: Task<Void, Never>] = [:]

        /// The id that the next teardown gets.
        var nextTeardownID = 0

        /// Takes the recorded pid out of the slot when `accepts` says so — the
        /// one "take and clear" that `terminateIfCurrent(pid:)` and `deinit`
        /// share, so the check and the clear cannot drift apart between them.
        ///
        /// The caller holds the lock, thus a pid that `accepts` approved is the
        /// pid the caller tears down, and no other caller can take it in
        /// between.
        ///
        /// - Parameter accepts: Whether the recorded pid is one to tear down.
        /// - Returns: The pid taken, or `nil` when nothing is recorded or when
        ///   `accepts` refuses the recorded pid.
        mutating func take(where accepts: (pid_t) -> Bool) -> pid_t? {
            guard let recorded = pid, accepts(recorded) else { return nil }
            pid = nil
            return recorded
        }
    }

    /// The live pid, the call that owns it, the ticket counter, and each
    /// teardown in flight, under one lock.
    private let slot = Mutex(Slot())

    /// The registry every recorded pid is registered into and deregistered
    /// from.
    private let registry: ProcessRegistry

    /// Called after each teardown path reaped and deregistered a pid, with
    /// that pid.
    private let didReap: @Sendable (pid_t) -> Void

    /// Awaited when a teardown path waits for a teardown that another path
    /// started. A test holds the other teardown, and waits for this event.
    private let onTeardownJoin: @Sendable () async -> Void

    /// The record files that let a later host kill a server this host left
    /// after a crash, or `nil` when the host asked for none.
    private let ledger: ProcessLedger?

    /// The descriptor closes that the `deinit` of a `StdioServerTransport`
    /// started and that no teardown awaited yet. See
    /// ``keepDeferredClose(_:)``.
    private let deferredCloses = Mutex<[Task<Void, Never>]>([])

    /// Creates process-state bookkeeping backed by `registry`.
    ///
    /// - Parameters:
    ///   - registry: The registry every spawned pid is registered into and
    ///     deregistered from.
    ///   - ledger: The record files of the spawned servers, or `nil` for none.
    ///   - didReap: Called after each teardown path reaped and deregistered
    ///     a pid, with that pid.
    ///   - onTeardownJoin: Awaited when a teardown path waits for a teardown
    ///     that another path started.
    init(
        registry: ProcessRegistry, ledger: ProcessLedger?,
        didReap: @escaping @Sendable (pid_t) -> Void,
        onTeardownJoin: @escaping @Sendable () async -> Void
    ) {
        self.registry = registry
        self.ledger = ledger
        self.didReap = didReap
        self.onTeardownJoin = onTeardownJoin
    }

    /// The name of the record file of the server with `pid`.
    ///
    /// - Parameter pid: The pid of the server.
    /// - Returns: The key for ``ProcessLedger``.
    private static func recordKey(of pid: pid_t) -> String {
        "stdio-\(pid)"
    }

    /// The live pid, or `nil` when nothing is fronted.
    var pid: pid_t? { slot.withLock { $0.pid } }

    /// Takes the ticket of a `respawn()` or a `shutdown()` call: the order of
    /// the calls. It is the first step of the call, before a suspension.
    ///
    /// - Returns: The ticket. A later call has a larger ticket.
    func takeTicket() -> Int {
        slot.withLock { current in
            current.lastTicket += 1
            return current.lastTicket
        }
    }

    /// Records `pid`, the child that the `respawn()` call of `ticket` spawned,
    /// as the live subprocess — unless a later call owns the slot: then this
    /// tears down `pid` itself. In each case it returns only after each
    /// teardown in flight ended — see ``tearDown(taking:)``.
    ///
    /// Two `respawn()` calls on one value can run at the same time: a server
    /// races a connect attempt against a timeout, and the factory call of an
    /// abandoned attempt is not cancelled, so it can still spawn when the call
    /// of a retry runs beside it. The end of the older call can come after the
    /// end of the newer call. The order of the calls decides, and not the order
    /// of their ends: the process of the newer call is the wanted one. For the
    /// same reason, a `respawn()` that a later `shutdown()` overtook leaves no
    /// process.
    ///
    /// No other pid can be in the slot of the call that owns it:
    /// ``terminateCurrent(ticket:)`` emptied the slot, and only a call with a
    /// later ticket takes it then.
    ///
    /// - Parameters:
    ///   - pid: The freshly spawned pid to record.
    ///   - ticket: The ticket of the call.
    func recordSpawn(_ pid: pid_t, ticket: Int) async {
        // The registry has the pid before another call can take it out of the
        // slot and deregister it.
        registry.register(pid)
        ledger?.recordProcess(key: Self.recordKey(of: pid), pid: pid)
        await tearDown { current in
            guard current.owner != ticket else {
                current.pid = pid
                return nil
            }
            return pid
        }
    }

    /// Makes the call of `ticket` the owner of the slot, group-kills and reaps
    /// the recorded pid, then deregisters it. It takes nothing when a later
    /// call owns the slot: its process is the wanted one. It also takes
    /// nothing, but becomes the owner, when nothing is recorded. In each case
    /// it returns only after each teardown in flight ended — see
    /// ``tearDown(taking:)``.
    ///
    /// Idempotent by construction (the "take and clear" inside the lock), so
    /// each of the four teardown triggers may run safely, in any order, any
    /// number of times, with no double kill and no double reap: `killpg` on a
    /// dead group is a harmless `ESRCH`, and `waitpid` runs exactly one time
    /// per pid, when a teardown took it out of the slot.
    ///
    /// First it awaits each deferred descriptor close (see
    /// ``keepDeferredClose(_:)``). Thus, when `shutdown()` or `respawn()`
    /// returns, each transport that a host released before it has closed its
    /// two host descriptors.
    ///
    /// - Parameter ticket: The ticket of the call.
    func terminateCurrent(ticket: Int) async {
        await awaitDeferredCloses()
        await tearDown { current in
            guard current.owner < ticket else { return nil }
            current.owner = ticket
            defer { current.pid = nil }
            return current.pid
        }
    }

    /// Keeps `close`, the descriptor close that the `deinit` of a connected
    /// `StdioServerTransport` started, until a teardown awaits it.
    ///
    /// `deinit` cannot `await`. Thus it starts the close in a task, and this
    /// state keeps the handle of that task: the task does not leak, and the
    /// next ``terminateCurrent(ticket:)`` awaits it. The task ends by itself, thus a
    /// host that never calls a teardown again loses nothing but the handle.
    ///
    /// - Parameter close: The task that disconnects the inner transport and
    ///   then closes the two host descriptors.
    func keepDeferredClose(_ close: Task<Void, Never>) {
        deferredCloses.withLock { $0.append(close) }
    }

    /// Takes each kept descriptor close out of ``deferredCloses`` and awaits
    /// it.
    private func awaitDeferredCloses() async {
        let closes = deferredCloses.withLock { kept -> [Task<Void, Never>] in
            let taken = kept
            kept = []
            return taken
        }
        for close in closes {
            await close.value
        }
    }

    /// Group-kills and reaps `pid`, but only when `pid` is still the recorded
    /// one — the slot stays untouched when a DIFFERENT pid is current,
    /// whether because `pid` was evicted by a fresher spawn or was never
    /// current at all. In each case this returns only after each teardown in
    /// flight ended, thus also after a teardown of `pid` that another path
    /// started — see ``tearDown(taking:)``.
    ///
    /// Exists for `StdioServerTransport.dispose()` and
    /// `StdioServerTransport.disconnect()`: a transport whose own spawn lost
    /// the race (its pid killed and reaped by a fresher call, or by its own
    /// `recordSpawn`) must have its `dispose()` and its `disconnect()` kill
    /// nothing, and never reach for whatever pid is current NOW — which can be
    /// that fresher, wanted spawn. `terminateCurrent(ticket:)` cannot express that:
    /// it only knows "whatever is current", never "whether the pid a caller
    /// has in mind is still that".
    ///
    /// - Parameter pid: The pid to terminate, only when the slot holds it.
    func terminateIfCurrent(pid: pid_t) async {
        await tearDown { current in
            current.take(where: { $0 == pid })
        }
    }

    /// Takes the pid that `take` gives out of the slot, group-kills and reaps
    /// it, deregisters it, and returns only when each teardown that runs now
    /// ended: its own, and each one that another path started before.
    ///
    /// Two paths can tear down at the same time. For example, a transport can
    /// get a second `disconnect()` while the first one reaps its pid:
    /// `DropObservingTransport` closes its transport again when a close came
    /// during its connect. The second call finds an empty slot. If it returns
    /// at once, a server that waits for that close can see the process before
    /// its reap. Thus each path waits for each teardown in
    /// flight, and the return of a path means that each pid taken before it
    /// is reaped.
    ///
    /// The take, the start of the teardown and the read of the teardowns in
    /// flight occur in one lock hold. Thus no path can take a pid between
    /// them, and no teardown that started before is missed.
    ///
    /// - Parameter take: Takes the pid to tear down out of the slot, or gives
    ///   `nil`. It runs inside the lock.
    private func tearDown(taking take: (inout Slot) -> pid_t?) async {
        let (joined, started) = slot.withLock { current -> ([Task<Void, Never>], Task<Void, Never>?) in
            let inFlight = Array(current.teardowns.values)
            return (inFlight, take(&current).map { startTeardown(of: $0, in: &current) })
        }
        if !joined.isEmpty {
            await onTeardownJoin()
        }
        for teardown in joined + [started].compactMap({ $0 }) {
            await teardown.value
        }
    }

    /// Starts the teardown of `pid`, and records it in `current` until it
    /// ended.
    ///
    /// `waitpid` blocks the thread that calls it until the kernel ends the
    /// child. Thus the teardown runs on a thread of its own
    /// (``DedicatedThread``), and each caller that waits for it suspends and
    /// holds no thread of the Swift cooperative pool.
    ///
    /// The task holds this state weakly. When ARC frees the state during the
    /// teardown, no record stays to clear.
    ///
    /// - Parameters:
    ///   - pid: The pid to group-kill, reap, and deregister.
    ///   - current: The slot, under the lock of the caller.
    /// - Returns: The task of the teardown.
    private func startTeardown(of pid: pid_t, in current: inout Slot) -> Task<Void, Never> {
        let body = teardown(of: pid)
        let teardownID = current.nextTeardownID
        current.nextTeardownID += 1
        let started = Task { [weak self] in
            await DedicatedThread.run(body)
            self?.slot.withLock { $0.teardowns[teardownID] = nil }
        }
        current.teardowns[teardownID] = started
        return started
    }

    /// The teardown of `pid` that each path gives to a thread of its own:
    /// group-kill and reap `pid`, deregister it, and then call `didReap`.
    ///
    /// The closure captures the registry and the observer, and not `self`.
    /// Thus `deinit` can give it to a thread that runs after this state is
    /// gone.
    ///
    /// - Parameter pid: The pid to group-kill, reap, and deregister.
    /// - Returns: The teardown. It blocks the thread that runs it.
    private func teardown(of pid: pid_t) -> @Sendable () -> Void {
        let registry = registry
        let didReap = didReap
        let ledger = ledger
        return {
            Self.killAndReap(pid)
            ledger?.remove(key: Self.recordKey(of: pid))
            registry.deregister(pid)
            didReap(pid)
        }
    }

    /// Group-kills `pid` with `SIGKILL`, and waits until the kernel ends it
    /// and reaps it. This blocks the calling thread.
    ///
    /// - Parameter pid: The pid to group-kill and reap.
    private static func killAndReap(_ pid: pid_t) {
        _ = killpg(pid, SIGKILL)
        var status: Int32 = 0
        _ = waitpid(pid, &status, 0)
    }

    /// Owner teardown (path 4 in the header of this file): once nothing
    /// retains this state, ARC runs this — the same idempotent take as every
    /// other trigger, so it is safe even after an explicit `shutdown()`
    /// already ran.
    ///
    /// `deinit` cannot `await`. Thus it starts the teardown on a thread of
    /// its own (``DedicatedThread/start(_:)``) and returns at once. The last
    /// release, which can run on a thread of the Swift cooperative pool, does
    /// not wait for the child. The reap ends after `deinit` returned. A caller
    /// that must see the end of the reap waits for the `didReap` event.
    deinit {
        guard let taken = slot.withLock({ $0.take(where: { _ in true }) }) else { return }
        DedicatedThread.start(teardown(of: taken))
    }
}

/// Wraps a real `StdioTransport` so that a disconnect of it also tears down
/// the subprocess it is wired to (teardown path 2 in the header of this file)
/// — the path a host's disconnect of the server built over this transport
/// reaches, without a call to `StdioServerProcess.shutdown()`.
///
/// This actor owns the two host pipe ends of its spawn. The sdk's
/// `StdioTransport.disconnect()` does not close its descriptors, thus the
/// first teardown of this actor (`disconnect()` or `dispose()`) closes them,
/// one time. When no teardown ran, the `deinit` of this actor closes them.
/// If this actor does not close them, each spawn leaks two descriptors for
/// the life of the host.
///
/// Internal and not private, thus a test can read ``requestDescriptor`` and
/// ``responseDescriptor``.
actor StdioServerTransport: ChildProcessTransport, DisposableTransport {
    /// The real transport this actor delegates every protocol operation to.
    private let inner: StdioTransport

    /// The shared process bookkeeping this transport's `disconnect()` tears
    /// down.
    private let state: ProcessState

    /// The pid of the specific subprocess `respawn()` spawned to produce THIS
    /// transport — captured at construction, never re-derived from
    /// `state.pid` later.
    ///
    /// This is what lets `dispose()` tell "my own spawn" from "whatever
    /// `state` holds now": see `ProcessState.terminateIfCurrent(pid:)`.
    private let pid: pid_t

    /// The logger of this transport — the one of `inner`, handed on. `spawn`
    /// gives `inner` the logger of the library, thus the records of the
    /// transport have the label `MultitoolTelemetry.logLabel`. This actor
    /// writes nothing of its own through it.
    nonisolated let logger: Logging.Logger

    /// The write end of the stdin pipe of the subprocess: the descriptor
    /// `inner` writes each request to. `spawn` sets `F_SETNOSIGPIPE` on it,
    /// thus a write after the subprocess died fails with `EPIPE`, and no
    /// `SIGPIPE` reaches the host process. The first teardown of this
    /// transport closes it.
    nonisolated let requestDescriptor: FileDescriptor

    /// The read end of the stdout pipe of the subprocess: the descriptor
    /// `inner` reads each response from. The first teardown of this
    /// transport closes it.
    nonisolated let responseDescriptor: FileDescriptor

    /// The receive stream of `inner`, cached by `connect()` — `receive()` is
    /// not `async` in the protocol, so it cannot fetch the stream of `inner`
    /// on demand and returns what `connect()` cached here instead.
    private var cachedReceiveStream: AsyncThrowingStream<Data, Swift.Error>?

    /// The lifecycle of ``requestDescriptor`` and ``responseDescriptor``.
    private enum DescriptorLifecycle {
        /// The descriptors are open, and `inner` can use them.
        case open
        /// A teardown ran. The descriptors close when no call that can use
        /// them is in flight.
        case retired
        /// The descriptors are closed. A later open in this process can own
        /// their numbers.
        case closed
    }

    /// Where the two host descriptors are in their lifecycle.
    private var descriptorLifecycle = DescriptorLifecycle.open

    /// Whether a `connect()` of `inner` succeeded. After that, the read loop
    /// of `inner` can read ``responseDescriptor`` until `inner` disconnects,
    /// also after this actor is gone: the loop holds `inner`, and not this
    /// actor.
    private var innerConnected = false

    /// The count of calls into `inner` in flight that can read or write the
    /// two host descriptors: each `connect()` and each `send(_:)`.
    ///
    /// A `send` of `inner` that waits in its sleep on `EAGAIN` writes again
    /// when it resumes, and it does not examine whether `inner` is still
    /// connected. A `connect` of `inner` that a teardown overtakes starts a
    /// read loop after that teardown. Thus the descriptors close only when
    /// this count is zero.
    private var descriptorUsers = 0

    /// The error of a `connect()` or a `send(_:)` after a teardown: the
    /// same error that `StdioTransport.send(_:)` gives when it is not
    /// connected.
    private static var notConnectedError: MCPError {
        MCPError.transportError(Errno(rawValue: ENOTCONN))
    }

    /// Wraps `inner`, tying its lifetime to `state`.
    ///
    /// - Parameters:
    ///   - inner: The real transport to delegate to.
    ///   - state: The shared process bookkeeping to tear down on `disconnect()`.
    ///   - pid: The pid of the subprocess spawned for this transport.
    ///   - requestDescriptor: The descriptor `inner` writes each request to.
    ///   - responseDescriptor: The descriptor `inner` reads each response from.
    fileprivate init(
        inner: StdioTransport, state: ProcessState, pid: pid_t, requestDescriptor: FileDescriptor,
        responseDescriptor: FileDescriptor
    ) {
        self.inner = inner
        self.state = state
        self.pid = pid
        self.requestDescriptor = requestDescriptor
        self.responseDescriptor = responseDescriptor
        self.logger = inner.logger
    }

    /// Delegates to `inner`, and caches its receive stream for `receive()`.
    ///
    /// - Throws: What `inner` throws, or `MCPError.transportError` with
    ///   `ENOTCONN` when a teardown of this transport ran before or during
    ///   this call.
    func connect() async throws {
        try await usingDescriptors {
            try await inner.connect()
            innerConnected = true
            // A teardown that ran during `inner.connect()` can reach `inner`
            // first. Then `inner` started its read loop after that teardown.
            // Stop the loop again before the descriptors close.
            guard descriptorLifecycle == .open else {
                await inner.disconnect()
                throw Self.notConnectedError
            }
        }
        cachedReceiveStream = await inner.receive()
    }

    /// Delegates to `inner`, then group-kills and reaps the subprocess this
    /// transport is wired to — `pid`, and only while `state` still holds it
    /// as current — and then closes the two host descriptors.
    ///
    /// It returns only after each teardown in flight of `state` ended. Thus a
    /// second call that comes while the first one reaps `pid` (for example
    /// the second close that `DropObservingTransport.connect()` sends when a
    /// close came during its connect) finds an empty slot, and still returns
    /// only after that reap.
    ///
    /// `MCPServer` makes a new client for each connect attempt, and tears an
    /// old client down in a task of its own. Thus the `disconnect()` of an
    /// old transport can come after a newer `respawn()` spawned the current
    /// process. If a teardown kills the pid that is current at that time, it
    /// kills that wanted process. This transport tears down only its own
    /// `pid`. The pid of this transport was already killed and reaped when
    /// the newer spawn evicted it, thus nothing stays alive.
    ///
    /// The read loop of `inner` reads only while `inner` is connected, and it
    /// examines that after each suspension. Thus, once `inner.disconnect()`
    /// returned, the loop cannot read again, and a close cannot let it read a
    /// later descriptor with the same number. See ``retireDescriptors()``.
    func disconnect() async {
        await inner.disconnect()
        await state.terminateIfCurrent(pid: pid)
        retireDescriptors()
    }

    /// Delegates to `inner`.
    ///
    /// - Parameter data: The message to send.
    /// - Throws: What `inner` throws, or `MCPError.transportError` with
    ///   `ENOTCONN` after a teardown of this transport.
    func send(_ data: Data) async throws {
        try await usingDescriptors {
            try await inner.send(data)
        }
    }

    /// Runs `operation`, a call into `inner` that can read or write the two
    /// host descriptors, and counts it in ``descriptorUsers`` while it runs.
    ///
    /// When the last such call ends after a teardown, this closes the
    /// descriptors.
    ///
    /// - Parameter operation: The call into `inner`.
    /// - Throws: `MCPError.transportError` with `ENOTCONN` when a teardown
    ///   ran before this call, else what `operation` throws.
    private func usingDescriptors(_ operation: () async throws -> Void) async throws {
        guard descriptorLifecycle == .open else {
            throw Self.notConnectedError
        }
        descriptorUsers += 1
        defer {
            descriptorUsers -= 1
            closeDescriptorsWhenIdle()
        }
        try await operation()
    }

    /// Marks the two host descriptors as no longer needed, and closes them
    /// when no call that can use them is in flight.
    ///
    /// Each teardown of this transport (`disconnect()` and `dispose()`) calls
    /// this. Only the first call changes the state, thus the descriptors
    /// close one time.
    private func retireDescriptors() {
        guard descriptorLifecycle == .open else { return }
        descriptorLifecycle = .retired
        closeDescriptorsWhenIdle()
    }

    /// Closes the two host descriptors when a teardown retired them and no
    /// call that can use them is in flight. A no-op otherwise.
    ///
    /// The state goes to `.closed` before the close, thus no path closes a
    /// descriptor two times. A second close can close a later descriptor
    /// that took the same number.
    private func closeDescriptorsWhenIdle() {
        guard descriptorLifecycle == .retired, descriptorUsers == 0 else { return }
        descriptorLifecycle = .closed
        StdioServerProcess.closeAll([requestDescriptor.rawValue, responseDescriptor.rawValue])
    }

    /// Closes the two host descriptors when no teardown closed them.
    ///
    /// No `connect()` and no `send(_:)` can be in flight here: each one holds
    /// this actor. Thus the lifecycle is `.open` (no teardown ran) or
    /// `.closed`. It is never `.retired`.
    ///
    /// When `inner` never connected, no read loop can read the descriptors,
    /// and this closes them at once. Else the read loop of `inner` can still
    /// read, and the close must come after `inner.disconnect()` returned.
    /// `deinit` cannot `await`. Thus it starts a task that does the two
    /// steps, and gives the handle to `state` (see
    /// `ProcessState.keepDeferredClose(_:)`). The task does not capture this
    /// actor.
    deinit {
        guard descriptorLifecycle == .open else { return }
        let descriptors = [requestDescriptor.rawValue, responseDescriptor.rawValue]
        guard innerConnected else {
            StdioServerProcess.closeAll(descriptors)
            return
        }
        let inner = inner
        state.keepDeferredClose(
            Task {
                await inner.disconnect()
                StdioServerProcess.closeAll(descriptors)
            })
    }

    /// The `DisposableTransport` conformance: group-kills and reaps the
    /// subprocess this transport is wired to, given that `connect()` never
    /// ran on this instance — but only when that subprocess (`pid`) is still
    /// the one `state` holds as current. It returns only after each teardown
    /// in flight of `state` ended.
    ///
    /// A `respawn()` that lost the race against a newer connect attempt has
    /// already spawned a real child by the time it returns. While its pid is
    /// current, no other path tears it down until a later `respawn()` or
    /// `shutdown()` evicts it. This calls `terminateIfCurrent(pid:)` — a compare
    /// and clear on this transport's own `pid` — and not the unconditional
    /// `terminateCurrent(ticket:)`: a fresher concurrent `respawn()` can already have
    /// evicted this pid and installed its own, wanted pid as current. If a
    /// teardown kills the pid that is current at that time, it kills that live
    /// process in place of the dead one this instance owns.
    ///
    /// Then it closes the two host descriptors. `inner` never connected, thus
    /// no read loop of `inner` can read them.
    func dispose() async {
        await state.terminateIfCurrent(pid: pid)
        retireDescriptors()
    }

    /// The receive stream of `inner`, cached by the most recent `connect()` —
    /// or a finished empty stream when no `connect()` ran yet.
    func receive() -> AsyncThrowingStream<Data, Swift.Error> {
        guard let cachedReceiveStream else {
            return AsyncThrowingStream { $0.finish() }
        }
        return cachedReceiveStream
    }
}
