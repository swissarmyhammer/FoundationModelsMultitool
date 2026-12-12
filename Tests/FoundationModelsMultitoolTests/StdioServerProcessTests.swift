import Foundation
import FoundationModelsExtras
import MCP
import MCPTestServer
import Synchronization
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for `StdioServerProcess` — real children, spawned in their
/// own process group, registered into a `ProcessRegistry`, and torn down by
/// each of the four teardown paths the header of `StdioServerProcess.swift`
/// names.
///
/// A port of `../FoundationModelsMCP/Tests/FoundationModelsMCPTests/StdioServerProcessTests.swift`.
/// The registry assertions of the source went against its own private
/// `ProcessRegistry`; here they go against the shared
/// `FoundationModelsExtras.ProcessRegistry`, which this package takes in place
/// of a copy.
///
/// **Two cases of the source drive the `mcp-test-server` executable over a
/// raw `MCP.Client`** — the handshake-and-tool-call case, and the external
/// kill case reduced to the claim `F_SETNOSIGPIPE` makes. The source drove
/// both over an `MCPServer`.
///
/// **Three cases drive an `MCPServer` over `respawn()` as its transport
/// factory:** the spawn failure that burns no backoff attempt, the name that
/// flows into the identity, and the reconnect after an external kill. The
/// source healed that kill through a faulting call; this package does not
/// port the call path, so the test heals it through `MCPServer.reconnect()`,
/// the host operation that replaced the fault-driven reconnect, and asserts
/// the healed `.ready` state and the fresh pid the source asserted.
///
/// Each test constructs its own PRIVATE registry, and never `.global`, so a
/// group-kill cannot reach a process another suite owns. One test reads
/// `.global` and sweeps nothing: it proves the public initializer registers
/// there. The suite runs `.serialized`, thus the leak check each test ends
/// with — `sharedRegistry` empty — can never race a sibling still in flight.
/// That shared registry, checked empty at the end of every test, is the "no
/// stray pid survives the suite" coverage: a pid one test leaves behind fails
/// the NEXT test at its own final check.
@Suite(.serialized)
struct StdioServerProcessTests {
    /// Shared across every test of this suite — see the type-level doc for
    /// why one shared registry, asserted empty at the end of every test,
    /// proves more than "this one test cleaned up after itself."
    private static let sharedRegistry = ProcessRegistry()

    /// The absolute path of the long-lived child most tests spawn. The child
    /// reads ``holdFIFO``, and no one writes to that FIFO. Thus the open of
    /// the FIFO blocks, and the child lives until a kill ends it. No time
    /// sets how long it lives.
    private static let holdCommand = "/bin/cat"

    /// The FIFO that each long-lived child of this test reads, and that no
    /// one writes. Its `deinit` removes the FIFO when the test ends.
    private let holdFIFO: ShellCommandGate

    /// The arguments of the long-lived child: the path of ``holdFIFO``.
    private var holdArguments: [String] {
        [holdFIFO.path]
    }

    /// A shell fragment that starts one long-lived child: a `cat` of
    /// ``holdFIFO``, which blocks until a kill ends it.
    private var holdShellCommand: String {
        "\(Self.holdCommand) '\(holdFIFO.path)'"
    }

    /// Makes the FIFO of this test.
    ///
    /// - Throws: What `ShellCommandGate.init()` throws.
    init() throws {
        holdFIFO = try ShellCommandGate()
    }

    /// The absolute path of the shell the tests that need a script spawn.
    private static let shellCommand = "/bin/sh"

    /// The flag that makes the shell read its script from the next argument.
    private static let shellScriptFlag = "-c"

    /// A well-formed (absolute) path that no file system holds, so that
    /// `posix_spawn` itself fails.
    private static let absentCommand = "/nonexistent/binary-that-does-not-exist"

    /// A command that is not an absolute path, which the initializer refuses.
    private static let relativeCommand = "cat"

    /// How many children the group-kill script forks: two backgrounded
    /// `cat`s of ``holdFIFO``.
    private static let forkedChildCount = 2

    /// How many times the leak test makes a spawn fail.
    private static let failedSpawnCount = 50

    /// How many file descriptors one spawn creates before `posix_spawn` runs:
    /// the two ends of the stdin pipe, and the two ends of the stdout pipe.
    private static let pipeFdsPerSpawn = 4

    /// The server name the `mcp-test-server` executable reports at
    /// `initialize` — `serverName` in its `main.swift`.
    private static let testServerReportedName = "mcp-test-server"

    /// The value `fcntl` with `F_GETNOSIGPIPE` gives back for a descriptor
    /// that carries `F_SETNOSIGPIPE`.
    private static let flagIsSet: Int32 = 1

    /// The text the handshake test sends through the echo tool.
    private static let echoedText = "hello"

    /// A per-attempt timeout no attempt of the backoff test reaches.
    private static let generousConnectTimeout = Duration.seconds(10)

    /// The base delay of the backoff test — arbitrary, because the test
    /// asserts that no delay was slept at all.
    private static let backoffBaseDelay = Duration.milliseconds(10)

    /// The delay cap of the backoff test.
    private static let backoffMaxDelay = Duration.seconds(1)

    /// The attempt budget of the backoff test — generous, so a regression
    /// that retried after all shows as a non-empty sleep list.
    private static let backoffMaxAttempts = 5

    /// A `MCPServer` named `name`, connected through the `respawn()` of
    /// `stdio` under `policy`.
    ///
    /// The connect-attempt timeout of the server sleeps on a clock that no
    /// test opens. Thus a slow spawn never times the connect or the reconnect
    /// out — see ``MCPTestSupport/makeServer(name:clock:connectAttemptClock:callTimeoutClock:callTimeout:userPresence:logger:)``.
    ///
    /// - Parameters:
    ///   - stdio: The process whose `respawn()` is the transport factory.
    ///   - name: The name of the server.
    ///   - policy: The retry policy of the connect.
    /// - Returns: The connected server.
    /// - Throws: What `MCPServer.connect(via:backoffPolicy:)` throws.
    private static func connectServer(
        through stdio: StdioServerProcess, named name: String, policy: BackoffPolicy = .default
    ) async throws -> MCPServer {
        let server = MCPTestSupport.makeServer(name: name)
        try await server.connect(via: stdio.respawn, backoffPolicy: policy)
        return server
    }

    /// A `StdioServerProcess` over the `mcp-test-server` executable in
    /// `mode`, registered into `sharedRegistry`.
    ///
    /// - Parameters:
    ///   - mode: The tool set the executable registers.
    ///   - name: The server name of the process.
    /// - Returns: The process, not yet spawned.
    /// - Throws: What `TestServerLocator.executableURL()` or
    ///   `StdioServerProcess.init` throws.
    private static func makeTestServer(mode: ServerMode, named name: String) throws -> StdioServerProcess {
        try StdioServerProcess(
            command: TestServerLocator.executableURL().path,
            args: [ServerMode.flagName, mode.rawValue],
            name: name,
            registry: sharedRegistry)
    }

    /// Spawns `stdio` and completes an MCP `initialize` over the vended
    /// transport with a fresh client.
    ///
    /// - Parameters:
    ///   - stdio: The process to spawn.
    ///   - clientName: The client name to log under.
    /// - Returns: The connected client and the result of `initialize`.
    /// - Throws: What `respawn()` or `Client.connect(transport:)` throws.
    private static func connectClient(
        to stdio: StdioServerProcess, clientName: String
    ) async throws -> (client: Client, initialized: Initialize.Result) {
        let transport = try await stdio.respawn()
        let client = MCPTestSupport.makeClient(name: clientName)
        let initialized = try await client.connect(transport: transport)
        return (client, initialized)
    }

    /// Confirms `sharedRegistry` holds nothing — called at the end of every
    /// test in this suite.
    private static func confirmNoLeaks() {
        #expect(Self.sharedRegistry.registeredPids.isEmpty)
    }

    /// A `StdioServerProcess` over ``holdCommand`` with ``holdArguments``,
    /// registered into `sharedRegistry`: a child that lives until a kill
    /// ends it.
    ///
    /// - Parameters:
    ///   - name: The server name of the process.
    ///   - env: The env of each spawn. None by default.
    ///   - didReap: Called after each teardown reaped and deregistered a
    ///     pid. A no-op by default.
    ///   - onRespawnStep: Awaited at each step of a `respawn()` call. A
    ///     no-op by default.
    ///   - onTeardownJoin: Awaited when a teardown path waits for a teardown
    ///     that another path started. A no-op by default.
    ///   - didReleaseEnvironment: Called when no object holds the env any
    ///     more. A no-op by default.
    /// - Returns: The process, not yet spawned.
    /// - Throws: What `StdioServerProcess.init` throws.
    private func makeHeldChild(
        named name: String, env: [StdioServerProcess.EnvVariable] = [],
        didReap: @escaping @Sendable (pid_t) -> Void = { _ in },
        onRespawnStep: @escaping @Sendable (StdioServerProcess.RespawnStep) async -> Void = { _ in },
        onTeardownJoin: @escaping @Sendable () async -> Void = {},
        didReleaseEnvironment: @escaping @Sendable () -> Void = {}
    ) throws -> StdioServerProcess {
        try StdioServerProcess(
            command: Self.holdCommand, args: holdArguments, env: env, name: name, registry: Self.sharedRegistry,
            didReap: didReap, onRespawnStep: onRespawnStep, onTeardownJoin: onTeardownJoin,
            didReleaseEnvironment: didReleaseEnvironment)
    }

    /// Whether `pid` names no live process and no zombie — see
    /// ``ProcessLiveness/isGone(_:)``.
    ///
    /// - Parameter pid: The pid to probe.
    /// - Returns: `true` when the pid is gone.
    private static func isGone(_ pid: pid_t) -> Bool {
        ProcessLiveness.isGone(pid)
    }

    /// Waits until the child `pid` exited and is a zombie, and does not reap
    /// it.
    ///
    /// `waitid` with `WNOWAIT` ends when the child can be reaped, thus when
    /// the exit of the kernel closed each file descriptor of the child. The
    /// child stays a zombie, thus its pid stays its own until the product
    /// reaps it. A kqueue exit event is not enough here: the kernel can send
    /// it before it closed the descriptors.
    ///
    /// `waitid` with no `WNOHANG` blocks its thread until the child exits.
    /// Thus it runs on a thread of its own (``DedicatedThread``), and the
    /// test suspends and holds no thread of the Swift cooperative pool.
    ///
    /// - Parameter pid: A child of this process.
    private static func waitUntilZombie(_ pid: pid_t) async {
        await DedicatedThread.run {
            var info = siginfo_t()
            _ = waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT)
        }
    }

    /// Whether `pid` names a live process (or a zombie) — see
    /// ``ProcessLiveness/isAlive(_:)``.
    ///
    /// - Parameter pid: The pid to probe.
    /// - Returns: `true` when `kill(pid, 0)` succeeds.
    private static func isAlive(_ pid: pid_t) -> Bool {
        ProcessLiveness.isAlive(pid)
    }

    // MARK: - Absolute-path requirement

    @Test func initRejectsANonAbsoluteCommand() {
        #expect(throws: StdioServerProcess.StdioServerProcessError.self) {
            _ = try StdioServerProcess(
                command: Self.relativeCommand, args: holdArguments, name: "relative-path-test",
                registry: Self.sharedRegistry)
        }
    }

    @Test func initAcceptsAnAbsoluteCommand() throws {
        let stdio = try makeHeldChild(named: "absolute-path-test")
        #expect(stdio.command == Self.holdCommand)
        Self.confirmNoLeaks()
    }

    // MARK: - The transport logs through the logger of the library

    @Test("respawn vends a transport whose logger has the label of the library")
    func respawnVendsATransportWithTheLibraryLogger() async throws {
        let stdio = try makeHeldChild(named: "logger-label-test")
        try await ensuring({ await stdio.shutdown() }) {
            let transport = try await stdio.respawn()
            let label = await transport.logger.label

            #expect(label == MultitoolTelemetry.logLabel)
            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    // MARK: - A failed spawn attempt does not leak the pipe fds it created

    /// `respawn()` against a well-formed but absent executable must fail with
    /// `spawnFailed` — which proves the test reaches the failure path of
    /// `posix_spawn` itself — and must not leak the stdin/stdout pipe fds
    /// that the spawn created before that call failed.
    ///
    /// The fd count is process-wide, and the suites of this target run in
    /// parallel: another suite can open a descriptor for good between the two
    /// readings, so an exact comparison is a race. The spawn fails
    /// `failedSpawnCount` times instead, and the test asserts that the count
    /// grew by less than the leak of those spawns together if each one leaks. A leak
    /// is `pipeFdsPerSpawn` descriptors on every attempt, and no sibling
    /// suite opens that many in the same instant.
    @Test func respawnFailingToSpawnDoesNotLeakPipeFileDescriptors() async throws {
        let stdio = try StdioServerProcess(
            command: Self.absentCommand, name: "spawn-failure-test", registry: Self.sharedRegistry)

        let before = try Self.openFileDescriptorCount()
        for _ in 0..<Self.failedSpawnCount {
            await #expect(throws: StdioServerProcess.StdioServerProcessError.self) {
                _ = try await stdio.respawn()
            }
        }
        let growth = try Self.openFileDescriptorCount() - before

        #expect(
            growth < Self.pipeFdsPerSpawn * Self.failedSpawnCount,
            "expected no file descriptors leaked by a failed spawn attempt; the count grew by \(growth)")
        Self.confirmNoLeaks()
    }

    /// `spawnFailed` must name the offending path, thus a host can say WHICH
    /// server is misconfigured.
    @Test func respawnFailingToSpawnNamesTheOffendingCommandPath() async throws {
        let stdio = try StdioServerProcess(
            command: Self.absentCommand, name: "spawn-failure-naming-test", registry: Self.sharedRegistry)

        do {
            _ = try await stdio.respawn()
            Issue.record("expected respawn() to throw")
        } catch let error as StdioServerProcess.StdioServerProcessError {
            guard case .spawnFailed(let command, _) = error else {
                Issue.record("expected .spawnFailed, got \(error)")
                return
            }
            #expect(command == Self.absentCommand)
            #expect(error.description.contains(Self.absentCommand))
        }
        Self.confirmNoLeaks()
    }

    /// A `command` that fails to spawn is a permanent configuration error,
    /// not a flaky connection: as the transport factory of an `MCPServer`,
    /// it fails after exactly one attempt, and burns none of the remaining
    /// attempts of `BackoffPolicy` and none of its backoff delay.
    @Test func respawnFailingToSpawnDoesNotBurnBackoffAttemptsWhenUsedAsMCPServerFactory()
        async throws
    {
        let stdio = try StdioServerProcess(
            command: Self.absentCommand, name: "spawn-failure-backoff-test", registry: Self.sharedRegistry)
        let clock = ManualClock()
        let server = MCPTestSupport.makeServer(name: "spawn-failure-backoff-test", clock: clock)
        let policy = BackoffPolicy(
            connectTimeout: Self.generousConnectTimeout, baseDelay: Self.backoffBaseDelay,
            maxDelay: Self.backoffMaxDelay, maxAttempts: Self.backoffMaxAttempts)

        do {
            try await server.connect(via: stdio.respawn, backoffPolicy: policy)
            Issue.record("expected connect(via:backoffPolicy:) to throw")
        } catch let error as MCPServerError {
            guard case .connectConfigurationFailed(_, _, let stdioError) = error else {
                Issue.record("expected .connectConfigurationFailed, got \(error)")
                return
            }
            // The host reads the cause as a typed value, and parses no string.
            #expect(stdioError == .spawnFailed(command: Self.absentCommand, errno: ENOENT))
        }

        // No backoff delay was slept: the spawn failure was classified as
        // permanent on the first attempt.
        #expect(clock.recordedSleeps.isEmpty)
        Self.confirmNoLeaks()
    }

    /// The child reads a FIFO that no one writes, thus it never answers the
    /// `initialize` request, and only a kill ends it. The clock of the time
    /// limit opens after the cancel. Thus a connect that does not read the
    /// cancel ends with a timeout, and the test fails and does not hang.
    ///
    /// The cancel comes after the attempt called the `connect()` of the
    /// transport. Thus the server owns the transport, and the connect waits for
    /// its close. A cancel during the factory is a case of `ConnectCancelTests`:
    /// the connect then does not wait for the close.
    ///
    /// The close of a stdio transport reaps its process, thus the `didReap`
    /// event of the pid came before the end of the connect. The test checks
    /// the event at that end, and does not wait for it: a wait also passes
    /// when the connect ends before the reap.
    @Test func aCancelledConnectKillsAndReapsTheProcess() async throws {
        let reaped = Mutex<[pid_t]>([])
        let stdio = try makeHeldChild(
            named: "cancelled-connect-test", didReap: { pid in reaped.withLock { $0.append(pid) } })
        let attemptClock = GatedClock()
        let server = MCPTestSupport.makeServer(name: "cancelled-connect-test", connectAttemptClock: attemptClock)

        try await ensuring({
            await server.disconnect()
            await stdio.shutdown()
        }) {
            let spy = DisposableSpyTransport(wrapping: try await stdio.respawn())
            let pid = try #require(stdio.currentPid)
            let connecting = try await EventRace.watch(
                { try await server.connect(via: { spy }, backoffPolicy: BackoffPolicy(maxAttempts: 1)) },
                untilOpen: spy.connectArrival, orFail: "the connect ended before it connected its transport"
            ).task
            connecting.cancel()
            attemptClock.open()
            let outcome = await connecting.result

            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(reaped.withLock { $0 } == [pid], "the connect ended before the reap of its process")
            #expect(Self.isGone(pid))
        }
        Self.confirmNoLeaks()
    }

    /// A teardown path that comes while the `disconnect()` of a transport
    /// reaps the pid finds an empty slot. It must still return only after
    /// that teardown ended.
    ///
    /// - A second `disconnect()` of the same transport:
    ///   `DropObservingTransport` closes its transport again when a close came
    ///   during its connect. Else a server that waits for the close of its
    ///   transport sees the process before its reap — the cause of a failure
    ///   of `aCancelledConnectKillsAndReapsTheProcess()` in a full run.
    /// - A `shutdown()`: a host that shut the process down must not see it.
    ///
    /// `didReap` holds the teardown of the first `disconnect()`. The test
    /// releases it only after it checked that the second path waits and did
    /// not end.
    ///
    /// - Parameter second: The teardown path that comes second.
    @Test(
        "a teardown path returns only after the teardown in flight of a disconnect ended",
        arguments: SecondTeardown.allCases)
    func aTeardownPathReturnsOnlyAfterTheTeardownInFlightEnded(_ second: SecondTeardown) async throws {
        let reap = HeldReap()
        let joined = TestGate()
        let stdio = try makeHeldChild(
            named: "teardown-join-test", didReap: reap.hold, onTeardownJoin: { joined.open() })

        try await ensuring({
            reap.release()
            await stdio.shutdown()
        }) {
            let transport = try await stdio.respawn()
            let pid = try #require(stdio.currentPid)
            let first = try await EventRace.watch(
                { await transport.disconnect() }, untilOpen: reap.arrival,
                orFail: "the first disconnect ended before its reap")
            let secondCall = try await EventRace.watch(
                { await second.tearDown(stdio, transport: transport) }, untilOpen: joined,
                orFail: "the second teardown path did not wait for the teardown of the disconnect")
            // The reap is held, thus a second path that waits for it cannot
            // have ended.
            #expect(
                !secondCall.ended.isOpen,
                "the second teardown path returned before the teardown of the disconnect ended")
            reap.release()
            _ = await secondCall.task.result
            _ = await first.task.result

            #expect(Self.isGone(pid))
        }
        Self.confirmNoLeaks()
    }

    /// The teardown path that comes while the `disconnect()` of a transport
    /// reaps the pid.
    enum SecondTeardown: CaseIterable, Sendable {
        /// A second `disconnect()` of the same transport.
        case disconnect

        /// The `shutdown()` of the value.
        case shutdown

        /// Starts this teardown path.
        ///
        /// - Parameters:
        ///   - stdio: The process of `transport`.
        ///   - transport: The transport whose first `disconnect()` reaps.
        func tearDown(_ stdio: StdioServerProcess, transport: any Transport) async {
            switch self {
            case .disconnect:
                await transport.disconnect()
            case .shutdown:
                await stdio.shutdown()
            }
        }
    }

    /// A pure classification test, with no spawn: `commandNotAbsolute` is
    /// permanent, but `pipeCreationFailed` stays retryable — fd exhaustion in
    /// this process is plausibly transient.
    @Test func stdioServerProcessErrorClassifiesOnlyPathFailuresAsNonRetryable() {
        #expect(StdioServerProcess.StdioServerProcessError.commandNotAbsolute(Self.relativeCommand).isNonRetryable)
        #expect(!StdioServerProcess.StdioServerProcessError.pipeCreationFailed(errno: EMFILE).isNonRetryable)
    }

    /// A `spawnFailed` whose `errno` tells of a bad `command` is permanent: a
    /// bad path never spawns, however often it is retried.
    ///
    /// - Parameter errorNumber: The `errno` of the spawn failure.
    @Test(arguments: [ENOENT, EACCES, ENOEXEC])
    func spawnFailureOfABadCommandIsNonRetryable(errorNumber: Int32) {
        #expect(
            StdioServerProcess.StdioServerProcessError.spawnFailed(
                command: Self.absentCommand, errno: errorNumber
            ).isNonRetryable)
    }

    /// A `spawnFailed` whose `errno` tells of too many open files is
    /// retryable: this process, or the system, can close files later.
    ///
    /// - Parameter errorNumber: The `errno` of the spawn failure.
    @Test(arguments: [EBADF, EMFILE, ENFILE])
    func spawnFailureOfTooManyOpenFilesIsRetryable(errorNumber: Int32) {
        #expect(
            !StdioServerProcess.StdioServerProcessError.spawnFailed(
                command: Self.holdCommand, errno: errorNumber
            ).isNonRetryable)
    }

    // MARK: - A file action that fails starts no child

    /// A posix_spawn file action refuses a descriptor of `OPEN_MAX` or more
    /// with `EBADF`. `respawn()` must then throw that `errno`, start no child
    /// (such a child has the stdin and the stdout of the host), and close
    /// each pipe descriptor.
    ///
    /// The descriptor limit and the open descriptors belong to the whole
    /// process. Thus the body is an exit test: it runs in a process of its
    /// own, and no other test sees the changes.
    @Test(.enabled(if: Self.hardDescriptorLimit >= Self.highDescriptorLimit))
    func respawnWithARefusedFileActionThrowsAndStartsNoChild() async {
        await #expect(processExitsWith: .success) {
            let highest = try StdioServerProcessTests.occupyDescriptorsBelowOpenMax()
            let command = StdioServerProcessTests.holdCommand
            let stdio = try StdioServerProcess(
                command: command, name: "refused-file-action-test", registry: ProcessRegistry())

            await #expect(
                throws: StdioServerProcess.StdioServerProcessError.spawnFailed(command: command, errno: EBADF)
            ) {
                _ = try await stdio.respawn()
            }

            // This process started no other child, thus `waitpid` finds none.
            let waited = waitpid(-1, nil, WNOHANG)
            let waitError = errno
            #expect(waited == -1)
            #expect(waitError == ECHILD)
            // The pipes took the numbers directly above `highest`.
            for offset in 1...Int32(StdioServerProcessTests.pipeFdsPerSpawn) {
                #expect(fcntl(highest + offset, F_GETFD) == -1, "a pipe descriptor stayed open")
            }
        }
    }

    // MARK: - respawn() spawns in its own process group and registers the pid

    @Test func respawnSpawnsInItsOwnProcessGroupAndRegistersThePid() async throws {
        let stdio = try makeHeldChild(named: "own-group-test")
        try await ensuring({ await stdio.shutdown() }) {
            _ = try await stdio.respawn()

            guard let pid = stdio.currentPid else {
                Issue.record("expected respawn() to record a pid")
                return
            }
            // Alive, and its own process-group leader (pgid == pid) — the shape
            // every group-kill in this suite depends on.
            #expect(Self.isAlive(pid))
            #expect(getpgid(pid) == pid)
            #expect(Self.sharedRegistry.registeredPids.contains(pid))

            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    /// The public initializer registers into `ProcessRegistry.global`, thus
    /// the `atexit` sweep behind it reaches a server a host forgot. This test
    /// reads the global registry and sweeps nothing.
    @Test func publicInitRegistersIntoTheGlobalRegistryWhileTheProcessRuns() async throws {
        let stdio = try StdioServerProcess(
            command: Self.holdCommand, args: holdArguments, name: "global-registry-test")
        try await ensuring({ await stdio.shutdown() }) {
            _ = try await stdio.respawn()

            guard let pid = stdio.currentPid else {
                Issue.record("expected respawn() to record a pid")
                return
            }
            #expect(ProcessRegistry.global.registeredPids.contains(pid))

            await stdio.shutdown()

            #expect(!ProcessRegistry.global.registeredPids.contains(pid))
            #expect(Self.isGone(pid))
        }
    }

    // MARK: - respawn() vends a working transport: a real handshake and tool call

    /// `respawn()` vends a working `StdioTransport` wired to a real
    /// subprocess — the `mcp-test-server` executable in echo mode — and a
    /// full MCP `initialize` plus one `tools/call` go through it, not only
    /// raw bytes through a pipe pair.
    @Test func respawnVendsAWorkingTransportThatCompletesAnMCPHandshakeAndToolCall() async throws {
        let stdio = try Self.makeTestServer(mode: .echo, named: "handshake-test")
        try await ensuring({ await stdio.shutdown() }) {
            let (client, initialized) = try await Self.connectClient(
                to: stdio, clientName: "StdioServerProcessTestClient")
            try await MCPTestSupport.withConnection(of: client) {
                #expect(initialized.serverInfo.name == Self.testServerReportedName)

                let (content, isError) = try await client.callTool(
                    name: ScriptedServer.echoToolName,
                    arguments: [ScriptedServer.echoTextArgument: .string(Self.echoedText)])
                #expect(isError != true)
                #expect(content == [.text(text: Self.echoedText, annotations: nil, _meta: nil)])
            }
            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    // MARK: - Killing the child externally surfaces as a thrown error, never a signal

    /// An unscripted death of the child — `SIGKILL` from outside, never
    /// `shutdown()` — must reach the caller as an ordinary thrown error on
    /// the next call, and never as a `SIGPIPE` that ends the host process.
    ///
    /// The test changes no process-wide state: a change of the `SIGPIPE`
    /// disposition reaches each test that runs at the same time. The
    /// per-descriptor mitigation that keeps the `SIGPIPE` away
    /// (`F_SETNOSIGPIPE`) has its own check in
    /// `theRequestPipeOfTheChildRaisesNoSIGPIPE`, which reads the flag of
    /// the descriptor.
    ///
    /// The reconnect through a fresh spawn that the source went on to prove
    /// stands in `killingTheChildExternallyIsHealedByAReconnectThroughRespawn`.
    @Test func killingTheChildExternallySurfacesAsAThrownErrorAndNotASignal() async throws {
        let stdio = try Self.makeTestServer(mode: .echo, named: "external-kill-test")
        try await ensuring({ await stdio.shutdown() }) {
            let (client, _) = try await Self.connectClient(to: stdio, clientName: "ExternalKillTestClient")
            // The teardown below disconnects the client before the shutdown,
            // and the check after the shutdown reads that order. Thus the
            // explicit disconnect stays in the body.
            try await MCPTestSupport.withConnection(of: client) {
                guard let pid = stdio.currentPid else {
                    Issue.record("expected respawn() to record a pid")
                    return
                }

                // A real, unscripted death. The test waits until the child is a
                // zombie, thus the fds of the child are closed before the call below
                // writes to them. It does NOT reap the child: the product owns the
                // reap. If the test reaps the child, the teardown below
                // (`disconnect()`, `shutdown()`) sends `killpg` and `waitpid` to a
                // pid that the kernel can give to an unrelated process.
                // The wait below ends only on the exit of the child. Thus the
                // test first makes sure that the signal went to the child;
                // when it did not, the test fails here and does not wait.
                try #require(kill(pid, SIGKILL) == 0)
                await Self.waitUntilZombie(pid)

                // The child is dead, thus the write of the request to its
                // stdin pipe fails, and the transport throws
                // `MCPError.transportError`.
                await MCPTestSupport.expectMCPError(
                    named: "MCPError.transportError",
                    from: {
                        _ = try await client.callTool(
                            name: ScriptedServer.echoToolName,
                            arguments: [ScriptedServer.echoTextArgument: .string(Self.echoedText)])
                    },
                    matching: { error in
                        guard case .transportError = error else { return false }
                        return true
                    })

                await client.disconnect()
                await stdio.shutdown()
                #expect(Self.isGone(pid))
                Self.confirmNoLeaks()
            }
        }
    }

    // MARK: - The request pipe of the child raises no SIGPIPE

    /// The write end of the stdin pipe of the child carries `F_SETNOSIGPIPE`.
    /// Thus a write after the child died fails with `EPIPE`, and no `SIGPIPE`
    /// reaches the host process, whatever the process-wide disposition is.
    ///
    /// The test reads the flag of that one descriptor with
    /// `F_GETNOSIGPIPE`. It changes no process-wide state, thus it is safe
    /// while other tests run.
    @Test func theRequestPipeOfTheChildRaisesNoSIGPIPE() async throws {
        let stdio = try makeHeldChild(named: "no-sigpipe-test")
        try await ensuring({ await stdio.shutdown() }) {
            let transport = try await stdio.respawn()
            let vended = try #require(transport as? StdioServerTransport)

            #expect(fcntl(vended.requestDescriptor.rawValue, F_GETNOSIGPIPE) == Self.flagIsSet)

            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    /// The host keeps the write end of the stdin pipe of the child. When the
    /// host crashes, the kernel closes that end, and the child reads the end
    /// of its input — but only when no other process holds a copy. A child
    /// that the host spawns later inherits each descriptor that is not marked
    /// `FD_CLOEXEC`, and it then keeps the pipe of an older server open. The
    /// test reads the mark on the descriptor of the host.
    @Test func theRequestPipeOfTheHostClosesOnExec() async throws {
        let stdio = try makeHeldChild(named: "cloexec-test")
        try await ensuring({ await stdio.shutdown() }) {
            let transport = try await stdio.respawn()
            let vended = try #require(transport as? StdioServerTransport)

            let flags = fcntl(vended.requestDescriptor.rawValue, F_GETFD)

            #expect(flags & FD_CLOEXEC == FD_CLOEXEC)

            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    /// The host keeps the read end of the stdout pipe of the child too. A
    /// child that the host spawns later must not inherit it, thus it carries
    /// the same `FD_CLOEXEC` mark as the write end of the stdin pipe.
    @Test func theResponsePipeOfTheHostClosesOnExec() async throws {
        let stdio = try makeHeldChild(named: "cloexec-response-test")
        try await ensuring({ await stdio.shutdown() }) {
            let transport = try await stdio.respawn()
            let vended = try #require(transport as? StdioServerTransport)

            let flags = fcntl(vended.responseDescriptor.rawValue, F_GETFD)

            #expect(flags & FD_CLOEXEC == FD_CLOEXEC)

            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    /// Server A ends, and the stream of its stdout must end with it. It ends
    /// only when no process holds a copy of the write end of that pipe. The
    /// host holds a copy of that end between its `pipe(2)` and its `close(2)`,
    /// with no `FD_CLOEXEC` mark on it, and a server B that the host starts in
    /// that window inherits the copy and keeps the stream of A open for as
    /// long as B lives. The test holds such an end itself, with no race, then
    /// starts the long-lived server B, and then ends the end of the host: the
    /// stream must end within one second, and B must not hold it.
    @Test func aServerSpawnedWhileAnotherPipeIsOpenDoesNotKeepThatPipeOpen() async throws {
        let streamOfA = try InheritablePipe()
        let stdio = try makeHeldChild(named: "inherit-test")
        try await ensuring({ await stdio.shutdown() }) {
            _ = try await stdio.respawn()
            streamOfA.closeWriteEnd()

            #expect(streamOfA.endsWithinOneSecond())

            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    // MARK: - An external kill is healed by a reconnect through a fresh spawn

    /// After an unscripted death of the child, `MCPServer.reconnect()` calls
    /// `respawn()` again — the retained transport factory — and heals the
    /// connection with a fresh process: the state is `.ready` again, and the
    /// pid is a new one.
    @Test func killingTheChildExternallyIsHealedByAReconnectThroughRespawn() async throws {
        let stdio = try Self.makeTestServer(mode: .echo, named: "external-kill-reconnect-test")
        try await ensuring({ await stdio.shutdown() }) {
            let server = try await Self.connectServer(through: stdio, named: "external-kill-reconnect-test")
            // The teardown below disconnects the server before the shutdown,
            // and the check after the shutdown reads that order. Thus the
            // explicit disconnect stays in the body.
            try await MCPTestSupport.withConnection(of: server) {
                #expect(await server.state == .ready)
                guard let firstPid = stdio.currentPid else {
                    Issue.record("expected respawn() to record a pid")
                    return
                }

                // The test waits until the child is a zombie and does NOT reap it:
                // the teardown of `respawn()` reaps it. If the test reaps the child,
                // that teardown sends `killpg` and `waitpid` to a pid that the kernel
                // can give to an unrelated process.
                // The wait below ends only on the exit of the child. Thus the
                // test first makes sure that the signal went to the child;
                // when it did not, the test fails here and does not wait.
                try #require(kill(firstPid, SIGKILL) == 0)
                await Self.waitUntilZombie(firstPid)

                try await server.reconnect()

                #expect(await server.state == .ready)
                guard let secondPid = stdio.currentPid else {
                    Issue.record("expected the reconnect to have spawned a fresh process")
                    return
                }
                #expect(secondPid != firstPid)
                #expect(Self.isAlive(secondPid))

                await server.disconnect()
                await stdio.shutdown()
                #expect(Self.isGone(secondPid))
                Self.confirmNoLeaks()
            }
        }
    }

    // MARK: - name flows into ServerIdentity

    @Test func nameFlowsIntoServerIdentityOnceConnected() async throws {
        let serverName = "stdio-server-process-identity-test"
        let stdio = try Self.makeTestServer(mode: .echo, named: serverName)
        try await ensuring({ await stdio.shutdown() }) {
            let server = try await Self.connectServer(through: stdio, named: serverName)
            try await MCPTestSupport.withConnection(of: server) {
                #expect(await server.identity == ServerIdentity(name: serverName))
            }
            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    // MARK: - Explicit shutdown group-kills and reaps, asserted by pid

    @Test func shutdownGroupKillsAndReapsAssertedByPid() async throws {
        let stdio = try makeHeldChild(named: "shutdown-test")
        try await ensuring({ await stdio.shutdown() }) {
            _ = try await stdio.respawn()
            guard let pid = stdio.currentPid else {
                Issue.record("expected respawn() to record a pid")
                return
            }
            #expect(Self.isAlive(pid))

            await stdio.shutdown()

            #expect(Self.isGone(pid))
            #expect(!Self.sharedRegistry.registeredPids.contains(pid))
            Self.confirmNoLeaks()
        }
    }

    // MARK: - respawn() tears down whatever it was fronting before spawning fresh

    @Test func respawnTerminatesAndReapsThePreviousProcessBeforeSpawningAFreshOne() async throws {
        let stdio = try makeHeldChild(named: "respawn-test")
        try await ensuring({ await stdio.shutdown() }) {
            _ = try await stdio.respawn()
            guard let firstPid = stdio.currentPid else {
                Issue.record("expected first respawn() to record a pid")
                return
            }
            #expect(Self.isAlive(firstPid))

            _ = try await stdio.respawn()
            guard let secondPid = stdio.currentPid else {
                Issue.record("expected second respawn() to record a pid")
                return
            }
            #expect(secondPid != firstPid)
            #expect(Self.isGone(firstPid))
            #expect(Self.isAlive(secondPid))
            #expect(!Self.sharedRegistry.registeredPids.contains(firstPid))
            #expect(Self.sharedRegistry.registeredPids.contains(secondPid))

            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    // MARK: - Concurrent respawn() calls never orphan the losing pid

    /// Two `respawn()` calls on one instance can run at the same time — a
    /// connect attempt that a timeout abandoned is not cancelled, so a retry
    /// can spawn beside it. Whichever `recordSpawn` runs second must not
    /// overwrite the first pid in silence: that leaves a live child
    /// registered but unreachable by every teardown path of the type.
    @Test func concurrentRespawnCallsNeverOrphanTheLosingPid() async throws {
        let stdio = try makeHeldChild(named: "concurrent-respawn-test")
        try await ensuring({ await stdio.shutdown() }) {
            async let first = stdio.respawn()
            async let second = stdio.respawn()
            _ = try await (first, second)

            guard let survivingPid = stdio.currentPid else {
                Issue.record("expected one of the two concurrent respawn() calls to leave a pid recorded")
                return
            }
            // Exactly one process may stay alive and registered — the one that
            // lost the race must be torn down, not orphaned.
            #expect(Self.isAlive(survivingPid))
            #expect(Self.sharedRegistry.registeredPids == [survivingPid])

            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    /// Holds the first `respawn()` call that comes to one step, until the test
    /// releases it. Each other call goes on.
    private final class RespawnHold: Sendable {
        /// The step that holds the first call.
        private let step: StdioServerProcess.RespawnStep

        /// Whether a call came to the step.
        private let isTaken = Mutex(false)

        /// The gate that the first call opens at the step.
        let arrival = TestGate()

        /// The gate that ends the hold.
        let release = TestGate()

        /// Makes a hold.
        ///
        /// - Parameter step: The step that holds the first call.
        init(at step: StdioServerProcess.RespawnStep) {
            self.step = step
        }

        /// Holds the caller when it is the first call at the step.
        ///
        /// - Parameter step: The step of the call.
        func pass(_ step: StdioServerProcess.RespawnStep) async {
            guard step == self.step else { return }
            let isFirst = isTaken.withLock { taken in
                defer { taken = true }
                return !taken
            }
            guard isFirst else { return }
            arrival.open()
            try? await release.wait()
        }
    }

    /// What comes while an older `respawn()` call is held.
    enum LaterCall: CaseIterable, Sendable {
        /// A newer `respawn()`.
        case respawn

        /// A `shutdown()`.
        case shutdown
    }

    /// The older call ends after the later call ended. The later call decides:
    /// the process of a newer `respawn()` stays, and after a `shutdown()` no
    /// process stays.
    @Test(
        "an older respawn() that ends last does not touch the result of a later call",
        arguments: [StdioServerProcess.RespawnStep.started, .spawned], LaterCall.allCases)
    func anOlderRespawnLeavesTheResultOfALaterCall(
        _ step: StdioServerProcess.RespawnStep, _ laterCall: LaterCall
    ) async throws {
        let hold = RespawnHold(at: step)
        let stdio = try makeHeldChild(
            named: "overlapped-respawn-test", onRespawnStep: { await hold.pass($0) })
        try await ensuring({
            hold.release.open()
            await stdio.shutdown()
        }) {
            let older = try await EventRace.watch(
                { try await stdio.respawn() }, untilOpen: hold.arrival,
                orFail: "the older respawn() ended before its step")
            switch laterCall {
            case .respawn: _ = try await stdio.respawn()
            case .shutdown: await stdio.shutdown()
            }
            let expected = stdio.currentPid
            #expect((expected == nil) == (laterCall == .shutdown))
            hold.release.open()
            _ = try await older.task.value

            #expect(stdio.currentPid == expected)
            #expect(Self.sharedRegistry.registeredPids == Set([expected].compactMap(\.self)))
            #expect(expected.map(Self.isAlive) ?? true)
        }
        Self.confirmNoLeaks()
    }

    // MARK: - Process-group kill also terminates a child the spawned process forked

    /// A server that forks a child of its own must have that child killed too
    /// when this package tears the server down — the reason the spawn goes
    /// into its own process group instead of a kill of the one known pid.
    ///
    /// The script prints the pid of each backgrounded `cat` of ``holdFIFO``,
    /// so the test asserts by pid and not by a count of a process listing.
    ///
    /// A killed grandchild is not a child of this process, thus this process
    /// cannot reap it. The test waits on the exit event of each grandchild
    /// (``ProcessExitWait/waitUntilGone(_:)``), and not on time.
    @Test func groupKillAlsoTerminatesAChildTheSpawnedProcessForkedItself() async throws {
        let stdio = try StdioServerProcess(
            command: Self.shellCommand,
            args: [
                Self.shellScriptFlag,
                "\(holdShellCommand) & echo $!; \(holdShellCommand) & echo $!; wait",
            ],
            name: "group-kill-test",
            registry: Self.sharedRegistry
        )
        let transport = try await stdio.respawn()
        try await ensuring({ await transport.disconnect() }) {
            try await transport.connect()
            guard let pid = stdio.currentPid else {
                Issue.record("expected respawn() to record a pid")
                return
            }

            let childPids = try await Self.readPids(count: Self.forkedChildCount, from: transport)
            #expect(childPids.count == Self.forkedChildCount)
            for child in childPids {
                #expect(Self.isAlive(child))
                #expect(getpgid(child) == pid)
            }

            await stdio.shutdown()

            // A killed grandchild is reaped by the system, not by this process.
            // The wait ends on the exit event of the kernel, or on a reading that
            // shows the exit. The end of the wait is the result, thus no state is
            // read again after it. A child that the group kill missed never exits,
            // and that wait is the failure of the test.
            for child in childPids {
                await ProcessExitWait.waitUntilGone(child)
            }
            #expect(Self.isGone(pid))
            Self.confirmNoLeaks()
        }
    }

    // MARK: - Connection teardown (the vended transport's disconnect()) also group-kills and reaps

    @Test func disconnectingTheVendedTransportGroupKillsAndReapsTheProcess() async throws {
        let stdio = try makeHeldChild(named: "connection-teardown-test")
        let transport = try await stdio.respawn()
        try await ensuring({ await transport.disconnect() }) {
            guard let pid = stdio.currentPid else {
                Issue.record("expected respawn() to record a pid")
                return
            }
            #expect(Self.isAlive(pid))

            // What a host's disconnect of the server built over this transport
            // reaches, with no explicit `stdio.shutdown()` call at all.
            await transport.disconnect()

            #expect(Self.isGone(pid))
            #expect(!Self.sharedRegistry.registeredPids.contains(pid))
            Self.confirmNoLeaks()
        }
    }

    // MARK: - Each teardown of the vended transport closes the two host descriptors

    /// The host keeps two pipe ends for each spawn: the write end of the stdin
    /// pipe of the child and the read end of its stdout pipe. The
    /// `disconnect()` of the connected transport must close both. Else each
    /// spawn leaks two descriptors for the life of the host.
    ///
    /// The suites of this target run in parallel, thus a later open in a
    /// sibling suite can take a closed descriptor number. The test thus reads
    /// the identity of the file of each descriptor before the disconnect, and
    /// after it requires that the descriptor is closed or names a different
    /// file.
    @Test func disconnectClosesBothHostDescriptorsOfTheSpawn() async throws {
        let stdio = try makeHeldChild(named: "disconnect-closes-descriptors-test")
        try await ensuring({ await stdio.shutdown() }) {
            let vended = try #require(try await stdio.respawn() as? StdioServerTransport)
            try await vended.connect()
            let held = try Self.hostDescriptors(of: vended)

            await vended.disconnect()

            #expect(held.allSatisfy(Self.isReleased), "the host descriptors of the spawn must close")
            Self.confirmNoLeaks()
        }
    }

    /// `dispose()` is the teardown of a transport that never connected. It
    /// must close the two host descriptors too.
    @Test func disposeClosesBothHostDescriptorsOfANeverConnectedSpawn() async throws {
        let stdio = try makeHeldChild(named: "dispose-closes-descriptors-test")
        try await ensuring({ await stdio.shutdown() }) {
            let vended = try #require(try await stdio.respawn() as? StdioServerTransport)
            let held = try Self.hostDescriptors(of: vended)

            await vended.dispose()

            #expect(held.allSatisfy(Self.isReleased), "the host descriptors of the spawn must close")
            Self.confirmNoLeaks()
        }
    }

    /// After a teardown closed the descriptors, a `connect()` must fail. It
    /// must not give the closed descriptor numbers to the inner transport: a
    /// later open can own those numbers.
    @Test func connectAfterDisconnectThrows() async throws {
        let stdio = try makeHeldChild(named: "connect-after-disconnect-test")
        try await ensuring({ await stdio.shutdown() }) {
            let transport = try await stdio.respawn()
            await transport.disconnect()

            await #expect(throws: MCPError.self) {
                try await transport.connect()
            }
            Self.confirmNoLeaks()
        }
    }

    // MARK: - The last release of a transport with no teardown closes the two host descriptors

    /// A host can release a vended transport that never connected, with no
    /// `disconnect()` and no `dispose()`. The last release must close the two
    /// host descriptors at once. Else each such spawn leaks two descriptors
    /// for the life of the host.
    @Test func releasingANeverConnectedTransportClosesBothHostDescriptors() async throws {
        let stdio = try makeHeldChild(named: "release-never-connected-test")
        try await ensuring({ await stdio.shutdown() }) {
            let held = try await Self.hostDescriptorsOfAReleasedSpawn(of: stdio, connecting: false)

            #expect(held.allSatisfy(Self.isReleased), "the host descriptors of the spawn must close")
            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    /// A host can release a connected transport with no `disconnect()`. The
    /// read loop of the inner transport can still read at that time, thus
    /// the close comes after the inner transport disconnected, in a task
    /// that the process state keeps. `shutdown()` awaits that task, thus the
    /// test reads the descriptors after `shutdown()` with no time wait.
    @Test func releasingAConnectedTransportClosesBothHostDescriptorsByShutdown() async throws {
        let stdio = try makeHeldChild(named: "release-connected-test")
        try await ensuring({ await stdio.shutdown() }) {
            let held = try await Self.hostDescriptorsOfAReleasedSpawn(of: stdio, connecting: true)

            await stdio.shutdown()

            #expect(held.allSatisfy(Self.isReleased), "the host descriptors of the spawn must close")
            Self.confirmNoLeaks()
        }
    }

    /// Spawns `stdio`, connects the vended transport when `connecting` is
    /// `true`, reads its two host descriptors, and releases the transport
    /// with no teardown: no reference to it escapes into the scope of the
    /// caller.
    ///
    /// - Parameters:
    ///   - stdio: The process to spawn.
    ///   - connecting: Whether to connect the transport before the release.
    /// - Returns: The two host descriptors of the released transport, each
    ///   with the identity of its file before the release.
    /// - Throws: What `respawn()` or `connect()` throws, or when the vended
    ///   transport is not a `StdioServerTransport`.
    private static func hostDescriptorsOfAReleasedSpawn(
        of stdio: StdioServerProcess, connecting: Bool
    ) async throws -> [HeldDescriptor] {
        let vended = try #require(try await stdio.respawn() as? StdioServerTransport)
        if connecting {
            try await vended.connect()
        }
        return try hostDescriptors(of: vended)
    }

    // MARK: - DisposableTransport conformance: dispose() reaps a never-connected spawn

    /// A `respawn()` that lost the race against a newer connect attempt has
    /// already spawned a real child by the time it returns. While its pid is
    /// current, no other path tears that child down until a later `respawn()`
    /// or `shutdown()` evicts it. `dispose()` on the never-connected
    /// transport must release it.
    @Test func disposeTerminatesAndReapsANeverConnectedSpawn() async throws {
        let stdio = try makeHeldChild(named: "dispose-test")
        try await ensuring({ await stdio.shutdown() }) {
            let transport = try await stdio.respawn()
            guard let pid = stdio.currentPid else {
                Issue.record("expected respawn() to record a pid")
                return
            }
            #expect(Self.isAlive(pid))

            guard let disposable = transport as? DisposableTransport else {
                Issue.record("expected respawn()'s vended transport to conform to DisposableTransport")
                return
            }
            // Disposed without a `connect()` — the one circumstance `dispose()`
            // exists for.
            await disposable.dispose()

            #expect(Self.isGone(pid))
            #expect(!Self.sharedRegistry.registeredPids.contains(pid))
            Self.confirmNoLeaks()
        }
    }

    /// Whichever `recordSpawn` runs second evicts the first pid. A `dispose()`
    /// on the STALE transport — whose own pid already lost that race — must
    /// be a no-op with respect to the fresher, live process.
    @Test func disposeNeverKillsAFresherConcurrentSpawnThatAlreadyWonTheRace() async throws {
        let stdio = try makeHeldChild(named: "dispose-race-test")
        try await ensuring({ await stdio.shutdown() }) {
            let staleTransport = try await stdio.respawn()
            guard let firstPid = stdio.currentPid else {
                Issue.record("expected first respawn() to record a pid")
                return
            }

            // The second respawn() supersedes the first: it evicts firstPid and
            // becomes the current pid — the documented eviction, reproduced in
            // sequence for a deterministic test.
            _ = try await stdio.respawn()
            guard let secondPid = stdio.currentPid else {
                Issue.record("expected second respawn() to record a pid")
                return
            }
            #expect(secondPid != firstPid)
            #expect(Self.isGone(firstPid))
            #expect(Self.isAlive(secondPid))

            guard let disposable = staleTransport as? DisposableTransport else {
                Issue.record("expected respawn()'s vended transport to conform to DisposableTransport")
                return
            }
            await disposable.dispose()

            #expect(
                Self.isAlive(secondPid),
                "dispose() on a stale transport must never kill a fresher, currently-live process")
            #expect(Self.sharedRegistry.registeredPids == [secondPid])

            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    // MARK: - Owner teardown: releasing every reference reaps via deinit

    /// When nothing holds the `StdioServerProcess` value or the transport it
    /// vended, the spawned process must still be group-killed and reaped,
    /// with no explicit call from anyone: ARC runs the `deinit` of the shared
    /// process state.
    ///
    /// `deinit` cannot `await`. Thus it gives the kill and the reap to a
    /// thread of its own, and the last release does not wait for the child.
    /// The test waits for the reap event of the process, not for a time. The
    /// event also tells that the reap ran with no current task, thus not on
    /// the task that released the last reference.
    @Test func releasingEveryReferenceReapsTheProcessViaOwnerTeardown() async throws {
        let (reaps, reapsContinuation) = AsyncStream.makeStream(of: OwnerTeardownReap.self)
        var stdio: StdioServerProcess? = try makeHeldChild(named: "owner-teardown-test") { pid in
            reapsContinuation.yield(
                OwnerTeardownReap(pid: pid, ranInATask: withUnsafeCurrentTask { $0 != nil }))
        }

        // The value is unwrapped, spawned and read inside this helper, and the
        // vended transport is discarded there — nothing is bound in this
        // scope. Once it returns, `stdio` (nilled below) is the only remaining
        // strong reference to the shared state.
        let pid = try #require(try await Self.respawnAndReadPid(stdio))
        #expect(Self.isAlive(pid))

        stdio = nil

        var iterator = reaps.makeAsyncIterator()
        let reap = try #require(await iterator.next())
        #expect(reap.pid == pid)
        #expect(!reap.ranInATask)
        #expect(Self.isGone(pid))
        #expect(!Self.sharedRegistry.registeredPids.contains(pid))
        Self.confirmNoLeaks()
    }

    /// One reap event of the owner-teardown test: the pid that the teardown
    /// reaped and deregistered, and whether the event ran with a current
    /// task.
    private struct OwnerTeardownReap: Sendable {
        /// The pid that the teardown reaped and deregistered.
        let pid: pid_t

        /// Whether the event ran with a current task.
        let ranInATask: Bool
    }

    /// Spawns `stdio`, discards the vended transport, and returns the pid it
    /// recorded — so no copy of the value and no reference to the transport
    /// escapes into the scope of the caller.
    ///
    /// - Parameter stdio: The process to spawn, or `nil` for none.
    /// - Returns: The recorded pid, or `nil` when there is no process or no
    ///   pid.
    /// - Throws: What `respawn()` throws.
    private static func respawnAndReadPid(_ stdio: StdioServerProcess?) async throws -> pid_t? {
        guard let stdio else { return nil }
        _ = try await stdio.respawn()
        return stdio.currentPid
    }

    // MARK: - env augments (never replaces) the inherited environment

    @Test func envAugmentsRatherThanReplacesTheInheritedEnvironment() async throws {
        let overrideName = "STDIOSERVERPROCESS_TEST_OVERRIDE"
        setenv(overrideName, "parent-value", 1)
        defer { unsetenv(overrideName) }

        let stdio = try StdioServerProcess(
            command: Self.shellCommand,
            args: [
                Self.shellScriptFlag,
                "printf '%s|%s\\n' \"$\(overrideName)\" \"$HOME\"; \(holdShellCommand)",
            ],
            env: [StdioServerProcess.EnvVariable(name: overrideName, value: "child-value")],
            name: "env-augment-test",
            registry: Self.sharedRegistry
        )
        let transport = try await stdio.respawn()
        try await ensuring({ await transport.disconnect() }) {
            try await transport.connect()

            guard let line = try await Self.readLines(count: 1, from: transport).first else {
                Issue.record("expected one line of output from the spawned shell")
                await stdio.shutdown()
                return
            }
            let parts = line.split(separator: "|", maxSplits: 1).map(String.init)

            // The explicit override wins over the inherited parent value...
            #expect(parts.first == "child-value")
            // ...but $HOME (absent from `env`) is still visible, which proves an
            // augmented environment and not a replacement.
            #expect(parts.count == 2 && !parts[1].isEmpty)

            await stdio.shutdown()
            Self.confirmNoLeaks()
        }
    }

    // MARK: - The pool keeps a shutdown handle, and no env

    /// The env variable of the tests of the shutdown handle: a stand-in for
    /// a secret that a host resolved from the Keychain.
    private static let secretEnv = StdioServerProcess.EnvVariable(
        name: "STDIOSERVERPROCESS_TEST_TOKEN", value: "resolved-secret-value")

    /// After a pool that holds only the shutdown handle of a process takes
    /// it, and the host releases the process, no object that the pool
    /// reaches holds the env: the object that holds it is freed. Its deinit
    /// opens a gate, and the test waits for the gate, not for a time.
    @Test(
        "after add(process:), no object that a pool of shutdown handles reaches holds the env",
        .timeLimit(.minutes(1)))
    func noObjectThatThePoolReachesHoldsTheEnv() async throws {
        let envReleased = TestGate()
        let pool = MCPServerPool()
        try await ensuring({ await pool.shutdownAll() }) {
            try await Self.spawnIntoPool(
                makeHeldChild(
                    named: "pool-env-test", env: [Self.secretEnv], didReleaseEnvironment: { envReleased.open() }),
                pool: pool)

            try await envReleased.wait()

            #expect(await pool.processCount == 1)
        }
        Self.confirmNoLeaks()
    }

    /// `shutdownAll()` ends the process of a shutdown handle. The test waits
    /// for the reap event of the pid, not for a time.
    @Test("shutdownAll ends and reaps the process of a shutdown handle", .timeLimit(.minutes(1)))
    func shutdownAllReapsTheProcessOfAShutdownHandle() async throws {
        let (reaps, reapsContinuation) = AsyncStream.makeStream(of: pid_t.self)
        let stdio = try makeHeldChild(named: "pool-reap-test", didReap: { reapsContinuation.yield($0) })
        let pool = MCPServerPool()
        try await ensuring({ await stdio.shutdown() }) {
            _ = try await stdio.respawn()
            let pid = try #require(stdio.currentPid)
            await pool.add(process: stdio.shutdownHandle)

            await pool.shutdownAll()
            var iterator = reaps.makeAsyncIterator()
            let reaped = await iterator.next()

            #expect(reaped == pid)
        }
        Self.confirmNoLeaks()
    }

    /// A respawn after the pool took the shutdown handle still gets the env:
    /// the second spawn, which tore the first one down, prints the value.
    @Test("a respawn after add(process:) still gets the env", .timeLimit(.minutes(1)))
    func aRespawnStillGetsTheEnv() async throws {
        let stdio = try StdioServerProcess(
            command: Self.shellCommand,
            args: [Self.shellScriptFlag, "printf '%s\\n' \"$\(Self.secretEnv.name)\"; \(holdShellCommand)"],
            env: [Self.secretEnv], name: "respawn-env-test", registry: Self.sharedRegistry)
        let pool = MCPServerPool()
        await pool.add(process: stdio.shutdownHandle)
        try await ensuring({ await pool.shutdownAll() }) {
            _ = try await stdio.respawn()
            let transport = try await stdio.respawn()
            try await ensuring({ await transport.disconnect() }) {
                try await transport.connect()

                let lines = try await Self.readLines(count: 1, from: transport)

                #expect(lines == [Self.secretEnv.value])
            }
        }
        Self.confirmNoLeaks()
    }

    /// How a test ends a process for good.
    enum FinalShutdown: CaseIterable, Sendable {
        /// The `shutdown()` of the value.
        case value

        /// The `shutdownAll()` of a pool that holds the shutdown handle.
        case pool

        /// Ends `stdio` for good on this path.
        ///
        /// - Parameter stdio: The process to end.
        func end(_ stdio: StdioServerProcess) async {
            switch self {
            case .value:
                await stdio.shutdown()
            case .pool:
                let pool = MCPServerPool()
                await pool.add(process: stdio.shutdownHandle)
                await pool.shutdownAll()
            }
        }
    }

    /// A shutdown drops the env. Thus a later `respawn()` spawns nothing, and
    /// it does not start the server with no env: it throws `shutDown`.
    ///
    /// - Parameter shutdown: How the test ends the process.
    @Test("after a shutdown, respawn() throws shutDown", arguments: FinalShutdown.allCases)
    func aRespawnAfterAShutdownThrows(_ shutdown: FinalShutdown) async throws {
        let stdio = try makeHeldChild(named: "shutdown-env-test", env: [Self.secretEnv])
        _ = try await stdio.respawn()
        await shutdown.end(stdio)

        await #expect(throws: StdioServerProcess.StdioServerProcessError.shutDown(command: Self.holdCommand)) {
            _ = try await stdio.respawn()
        }
        Self.confirmNoLeaks()
    }

    /// `shutDown` is permanent: a value that was shut down never spawns
    /// again, however often a server retries it.
    @Test func aShutDownErrorIsNonRetryable() {
        #expect(StdioServerProcess.StdioServerProcessError.shutDown(command: Self.holdCommand).isNonRetryable)
    }

    /// Spawns `stdio`, gives its shutdown handle to `pool`, and discards the
    /// value and the vended transport, thus no copy of either escapes into
    /// the scope of the caller.
    ///
    /// - Parameters:
    ///   - stdio: The process to spawn.
    ///   - pool: The pool that takes the shutdown handle.
    /// - Throws: What `respawn()` throws.
    private static func spawnIntoPool(_ stdio: StdioServerProcess, pool: MCPServerPool) async throws {
        _ = try await stdio.respawn()
        await pool.add(process: stdio.shutdownHandle)
    }

    // MARK: - Reading helpers

    /// Reads `count` lines from the receive stream of `transport`.
    ///
    /// - Parameters:
    ///   - count: How many lines to read.
    ///   - transport: The connected transport to read.
    /// - Returns: The lines, fewer than `count` when the stream ends first.
    /// - Throws: What the receive stream throws.
    private static func readLines(count: Int, from transport: any Transport) async throws -> [String] {
        var lines: [String] = []
        var iterator = await transport.receive().makeAsyncIterator()
        while lines.count < count, let data = try await iterator.next() {
            lines.append(String(decoding: data, as: UTF8.self))
        }
        return lines
    }

    /// Reads `count` pids, one per line, from the receive stream of
    /// `transport`.
    ///
    /// - Parameters:
    ///   - count: How many pids to read.
    ///   - transport: The connected transport to read.
    /// - Returns: The pids each line parsed to.
    /// - Throws: What the receive stream throws.
    private static func readPids(count: Int, from transport: any Transport) async throws -> [pid_t] {
        try await readLines(count: count, from: transport).compactMap {
            pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// The number of file descriptors open in this process, through a
    /// `/dev/fd` listing — Darwin exposes exactly one entry per open
    /// descriptor.
    ///
    /// - Returns: The count.
    /// - Throws: What the listing of `/dev/fd` throws. A listing that fails
    ///   fails the test, and it never counts as a count.
    private static func openFileDescriptorCount() throws -> Int {
        try FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count
    }

    /// How many descriptors above `OPEN_MAX` the limit of the refused file
    /// action test permits: more than the pipes of one spawn need.
    private static let descriptorHeadroom: rlim_t = 256

    /// The soft descriptor limit that the refused file action test needs.
    private static let highDescriptorLimit = rlim_t(OPEN_MAX) + descriptorHeadroom

    /// The hard descriptor limit of this process, or 0 when `getrlimit`
    /// fails.
    private static var hardDescriptorLimit: rlim_t {
        var limit = rlimit()
        return getrlimit(RLIMIT_NOFILE, &limit) == 0 ? limit.rlim_max : 0
    }

    /// Raises the soft descriptor limit of this process, and opens
    /// `/dev/null` until each descriptor number below `OPEN_MAX` is in use.
    ///
    /// Call this only in an exit test: it changes the whole process, and it
    /// restores nothing.
    ///
    /// - Returns: The last descriptor it opened, which is `OPEN_MAX` or more.
    ///   The next descriptor of this process gets a higher number.
    /// - Throws: When the limit does not change or an open fails.
    private static func occupyDescriptorsBelowOpenMax() throws -> Int32 {
        var limit = rlimit(rlim_cur: highDescriptorLimit, rlim_max: hardDescriptorLimit)
        try #require(setrlimit(RLIMIT_NOFILE, &limit) == 0)

        var descriptor: Int32 = 0
        while descriptor < OPEN_MAX {
            descriptor = open("/dev/null", O_RDONLY)
            try #require(descriptor >= 0)
        }
        return descriptor
    }

    /// One host descriptor of a spawn, and the identity of the file it names
    /// at the time of the reading.
    private struct HeldDescriptor {
        /// The descriptor number.
        let descriptor: Int32
        /// The device of the file the descriptor names.
        let device: dev_t
        /// The inode of the file the descriptor names. Each pipe end on
        /// Darwin has an inode of its own.
        let inode: ino_t
    }

    /// The identity of the file `descriptor` names, or `nil` when it names
    /// no file.
    ///
    /// - Parameter descriptor: The descriptor to read.
    /// - Returns: The descriptor and its identity, or `nil` when `fstat`
    ///   fails.
    private static func heldDescriptor(_ descriptor: Int32) -> HeldDescriptor? {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { return nil }
        return HeldDescriptor(descriptor: descriptor, device: info.st_dev, inode: info.st_ino)
    }

    /// The two host descriptors of `transport`, each with the identity of its
    /// file.
    ///
    /// - Parameter transport: The vended transport.
    /// - Returns: The request descriptor and the response descriptor.
    /// - Throws: When a descriptor names no file.
    private static func hostDescriptors(of transport: StdioServerTransport) throws -> [HeldDescriptor] {
        try [transport.requestDescriptor, transport.responseDescriptor].map {
            try #require(heldDescriptor($0.rawValue), "a host descriptor of a live spawn must be open")
        }
    }

    /// Whether `held` no longer names its file: the descriptor is closed, or
    /// a later open took its number for a different file.
    ///
    /// - Parameter held: The descriptor and the identity read before.
    /// - Returns: `true` when the descriptor of the spawn was released.
    private static func isReleased(_ held: HeldDescriptor) -> Bool {
        guard let now = heldDescriptor(held.descriptor) else { return errno == EBADF }
        return now.device != held.device || now.inode != held.inode
    }
}

/// Holds a teardown at its `didReap` event until the test releases it. The
/// pid is then reaped, and the teardown has not ended.
///
/// `didReap` runs on a thread of its own (`DedicatedThread`), and not on a
/// thread of the Swift cooperative pool. Thus the hold blocks that thread
/// only.
private final class HeldReap: Sendable {
    /// The gate that each `didReap` event opens.
    let arrival = TestGate()

    /// What holds the thread of the teardown until ``release()``.
    private let held = DispatchSemaphore(value: 0)

    /// The `didReap` event: opens ``arrival``, and holds the thread until
    /// ``release()``.
    ///
    /// - Parameter pid: The reaped pid.
    func hold(_ pid: pid_t) {
        arrival.open()
        held.wait()
    }

    /// Lets the held teardown continue. A second call lets a later `didReap`
    /// event pass at once.
    func release() {
        held.signal()
    }
}
