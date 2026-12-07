// `MCPServer+Connection` — connect, disconnect, reconnect, and the backoff
// retry loop of one `MCPServer`.
//
// A behavioral port of `connect(via:)` in its four forms, `disconnect()`,
// `reconnectAfterFault()`, `performConnectAttempt(factory:generation:timeout:)`,
// `applyConnect(via:generation:)`, `setupHandlers()` and the helpers of each
// of them, of `../FoundationModelsMCP/Sources/FoundationModelsMCP/MCPServer.swift`.
//
// **What `reconnect()` is.** The source reconnected from inside the call path,
// when a mid-call transport fault was noticed. The call path of this package
// never reconnects: a transport drop under an in-flight call fails that call
// as `MCPServerError.lost` (see `MCPServer+Call.swift`), and the reconnect
// itself — call the retained factory again, under the retained policy — is a
// host operation here, `reconnect()`.
//
// **What `setupHandlers(on:generation:)` registers.** Two notification handlers and one
// request handler, on each new client before its connect — each attempt has
// its own client, see `MCPServer+ClientLifecycle.swift`. The
// `tools/list_changed` handler routes to the coalesced re-list of
// `MCPServer+LiveCatalog.swift`; the `progress` handler routes to the
// in-flight call of `MCPServer+Call.swift` whose token the notification
// names; the `elicitation/create` request handler routes to
// `MCPServer+Elicitation.swift`. The `DropObservingTransport` of the attempt,
// not the client, relays `notifications/elicitation/complete` to
// `MCPServer+Elicitation.swift`.
//
// **A connect discovers before it is ready.** `applyConnect(via:generation:)`
// runs the paginated `tools/list` of `MCPServer+Discovery.swift` right after
// the `initialize` handshake, and only then moves to `.ready` and emits the
// first `catalogUpdates` snapshot — a discovery failure faults the connect the
// same as a handshake failure does.
//
// **The per-attempt timeout races, and never joins.** A `withThrowingTaskGroup`
// implicitly awaits every child before it returns, and `MCP.Client.connect(transport:)`
// never checks `Task.isCancelled`, so a `Transport.connect()` that never
// returns would make a group-based race block as long as an un-raced call. The
// attempt runs as an independent, un-joined `Task`, and the connect returns as
// soon as the attempt or the timeout resumes the shared `SingleResume` first;
// the loser keeps running on its own client, and the generation guard
// discards its late result.
//
// **A cancel is the third side of the race.** The task of the attempt is not
// the task of the caller, thus a cancel of the caller does not reach it on its
// own. The cancel handler of the caller resumes the shared `SingleResume` with
// `CancellationError`, thus no transport can hold the caller. The connect then
// closes each transport that it opened, also the transport of an attempt that
// timed out before, and only then throws. The connect reads the cancel of its
// task after each attempt and after each delay, not the error: a cancel that
// comes at the same time as a success, a failure or a timeout is a cancel.
//
// **A connect that was replaced stops.** A `disconnect()` and a newer connect
// move the generation on. Each connect reads the generation after each attempt
// and after each delay. When it moved, the connect makes no more attempts and
// throws `CancellationError`, whatever the attempt gave. Thus no loop connects
// again after a `disconnect()`, no loop takes the connection of a newer connect
// away, and a connect that returns with no error made the server ready itself.

import Logging
import MCP

extension MCPServer {
    /// The base of the exponential backoff of `backoffDelay(afterAttempt:policy:)`
    /// — each failed attempt doubles the prior delay.
    private static let exponentialBackoffMultiplier = 2.0

    /// What one attempt inside the retry loop of
    /// ``connect(via:backoffPolicy:)-(TransportFactory,_)`` learned, for that
    /// loop to act on with one flat `switch`.
    private enum ConnectAttemptOutcome {
        /// The attempt succeeded; the loop returns.
        case connected

        /// The attempt failed and attempts remain; the loop sleeps this long
        /// before it tries again.
        case retryAfter(Duration)

        /// The attempt failed and no attempts remain; carries the failure the
        /// loop reports once every attempt is spent.
        case exhausted(ConnectAttemptFailure)

        /// The attempt failed with a `NonRetryableConnectError`; the loop
        /// gives up at once — no further attempt, no backoff sleep.
        case permanentFailure(any Error)

        /// The task of the connect is cancelled; the loop closes what it
        /// opened and gives up, whatever the attempt gave.
        case cancelled

        /// A `disconnect()` or a newer connect replaced the connect; the loop
        /// gives up and touches nothing.
        case replaced
    }

    // MARK: - The public connect surface

    /// Connects the client to `transport`.
    ///
    /// A convenience over the factory-taking ``connect(via:)-(TransportFactory)``
    /// for a transport the host already constructed: `{ transport }` — a
    /// factory that always returns this same instance — is what is stored for
    /// a later ``reconnect()``.
    ///
    /// - Important: This overload does not support a stdio reconnect. A later
    ///   ``reconnect()`` retries `transport` itself, never a fresh one — safe
    ///   for a transport that re-establishes itself when reused, and useless
    ///   for a `StdioTransport` over a dead subprocess. Use the factory-taking
    ///   overload for a transport that must be freshly constructed.
    ///
    /// - Parameter transport: The transport to connect over, constructed and
    ///   owned by the host.
    /// - Throws: What `MCP.Client.connect(transport:)` throws, or
    ///   `CancellationError` as ``connect(via:)-(TransportFactory)`` states.
    public func connect(via transport: any Transport) async throws {
        try await connect(via: { transport })
    }

    /// Connects the client to a transport built by `factory`.
    ///
    /// Calls `factory` one time here, and retains it so that a later
    /// ``reconnect()`` calls it again for a FRESH transport. Resets ``state``
    /// to `.connecting` at the start, advances it to `.ready` once the
    /// `initialize` handshake succeeds, and establishes ``identity`` on the
    /// first such success. On failure ``state`` becomes `.faulted`,
    /// ``identity`` stays as it was, and the error is rethrown.
    ///
    /// A cancel of the calling task ends the connect at once, and a
    /// `disconnect()` or a newer connect replaces this one, as
    /// ``connect(via:backoffPolicy:)-(TransportFactory,_)`` states.
    ///
    /// - Parameter factory: Builds (and, for a subprocess-backed transport,
    ///   spawns) a fresh `Transport` on demand.
    /// - Throws: What `factory` throws, what `MCP.Client.connect(transport:)`
    ///   throws, or `CancellationError` when the calling task is cancelled, or
    ///   when a `disconnect()` or a newer connect replaced this one.
    public func connect(via factory: @escaping TransportFactory) async throws {
        try Task.checkCancellation()
        transportFactory = factory
        // The generation moves first, thus an attempt still in flight is
        // stale before the current client is torn down. The factory runs
        // only after the transport of the current client closed.
        let generation = beginGeneration()
        var failure: (any Error)?
        do {
            try await performConnectAttempt(factory: factory, generation: generation, timeout: nil)
        } catch {
            failure = ConnectAttemptFailure(thrown: error).error
        }
        if Task.isCancelled {
            try await failCancelledConnect(ofGeneration: generation)
        }
        guard generation == connectGeneration else { throw CancellationError() }
        if let failure {
            throw failure
        }
    }

    /// Connects to `transport` with automatic retry under `backoffPolicy`.
    ///
    /// A convenience over the factory-taking
    /// ``connect(via:backoffPolicy:)-(TransportFactory,_)`` for a transport
    /// the host already constructed: `{ transport }` is what is retried on
    /// every attempt, and stored for a later ``reconnect()`` — with the stdio
    /// limitation ``connect(via:)-(any Transport)`` states.
    ///
    /// - Parameters:
    ///   - transport: The transport to connect over, retried on every attempt.
    ///   - backoffPolicy: The per-attempt timeout, the delay schedule, and the
    ///     maximum number of attempts.
    /// - Throws: ``MCPServerError/backoffExhausted(serverName:attempts:lastError:stdioError:reason:)``
    ///   once every attempt failed — never the raw error of the last attempt —
    ///   or `CancellationError` as
    ///   ``connect(via:backoffPolicy:)-(TransportFactory,_)`` states.
    public func connect(via transport: any Transport, backoffPolicy: BackoffPolicy) async throws {
        try await connect(via: { transport }, backoffPolicy: backoffPolicy)
    }

    /// Connects through `factory` with automatic retry under `backoffPolicy`,
    /// calling `factory` for a fresh transport on the first attempt and on
    /// every retry alike.
    ///
    /// Attempts up to `backoffPolicy.maxAttempts` times, each bounded by
    /// `backoffPolicy.connectTimeout`, and sleeps on the injected clock for an
    /// exponentially growing delay between failed attempts. A `factory` that
    /// throws fails that attempt like a transport whose own `connect()`
    /// throws — unless the error conforms to `NonRetryableConnectError`, in
    /// which case this fails at once after that one attempt, with no backoff
    /// delay, and throws
    /// ``MCPServerError/connectConfigurationFailed(serverName:underlying:stdioError:)``.
    ///
    /// Records `factory` and `backoffPolicy` up front, so a later
    /// ``reconnect()`` calls `factory` again under this same policy.
    ///
    /// A cancel of the calling task ends the connect at once: during an
    /// attempt, between two attempts, and also when it comes at the same time
    /// as the success. The connect then closes each transport that it opened,
    /// moves ``state`` to `.disconnected`, and throws `CancellationError`. A
    /// stdio transport kills and reaps its process in its close, thus no
    /// process stays behind. Only a factory that did not return is not waited
    /// for: the server releases its transport when it returns, and a
    /// `disconnect()` waits for that. A task that is cancelled before the call
    /// changes nothing. When a newer connect replaced this one, the cancel
    /// does not touch the newer connection.
    ///
    /// A `disconnect()` and a newer connect replace this connect: it makes no
    /// more attempts, and it throws `CancellationError` at the end of its current
    /// attempt or delay. This is the one rule for each result of the attempt, and
    /// also when the newer connect succeeds. Thus a connect that returns with no
    /// error made the server ready through its own factory, and a replaced
    /// connect does not report the close of its transport as a failure of the
    /// server. The calling task is not cancelled then, so `Task.isCancelled`
    /// tells the two causes apart.
    ///
    /// - Parameters:
    ///   - factory: Builds a fresh `Transport` on demand — one call per
    ///     attempt.
    ///   - backoffPolicy: The per-attempt timeout, the delay schedule, and the
    ///     maximum number of attempts.
    /// - Throws: ``MCPServerError/backoffExhausted(serverName:attempts:lastError:stdioError:reason:)``
    ///   once every attempt failed, or
    ///   ``MCPServerError/connectConfigurationFailed(serverName:underlying:stdioError:)``
    ///   after one non-retryable failure — never the raw error of an attempt —
    ///   or `CancellationError` when the calling task is cancelled, or when a
    ///   `disconnect()` or a newer connect replaced this one.
    public func connect(
        via factory: @escaping TransportFactory, backoffPolicy: BackoffPolicy
    ) async throws {
        try Task.checkCancellation()
        activeBackoffPolicy = backoffPolicy
        transportFactory = factory
        var lastFailure = ConnectAttemptFailure(MCPServerError.notReady(.connecting), answeredCode: nil)

        for attempt in 1...backoffPolicy.maxAttempts {
            let generation = beginGeneration()
            let outcome = await attemptConnectionWithLogging(
                factory: factory, generation: generation, attempt: attempt, policy: backoffPolicy)
            switch outcome {
            case .connected:
                return
            case .retryAfter(let delay):
                // Only a cancel ends this sleep early, and the check reads it.
                try? await clock.sleep(for: delay)
                if Task.isCancelled {
                    try await failCancelledConnect(ofGeneration: generation)
                }
                guard generation == connectGeneration else { throw CancellationError() }
            case .cancelled:
                try await failCancelledConnect(ofGeneration: generation)
            case .replaced:
                throw CancellationError()
            case .exhausted(let failure):
                lastFailure = failure
                // The final attempt may still be running in the background (it
                // lost the race against its own `connectTimeout`) — bump the
                // generation here too, so its late resolution is discarded
                // instead of mutating the state after the caller was told the
                // connect failed. The generation is the one of this attempt: a
                // connect that was replaced gives `.replaced`, because a bump
                // would discard the newer connect.
                connectGeneration += 1
            case .permanentFailure(let error):
                // No generation bump here, unlike the exhausted path below:
                // the factory of THIS attempt already ran to completion, and
                // `beginGeneration()` bumped the generation at its start.
                throw MCPServerError.connectConfigurationFailed(
                    serverName: identityNameForDiagnostics, underlying: String(describing: error),
                    stdioError: error as? StdioServerProcess.StdioServerProcessError)
            }
        }

        record(
            .mcpConnectBackoffExhausted, level: .error,
            metadata: Self.attemptLimitMetadata(backoffPolicy)
                .merging(MultitoolTelemetry.errorMetadata(of: lastFailure.error)) { limit, _ in limit })
        throw MCPServerError.backoffExhausted(
            serverName: identityNameForDiagnostics,
            attempts: backoffPolicy.maxAttempts,
            lastError: String(describing: lastFailure.error),
            stdioError: lastFailure.error as? StdioServerProcess.StdioServerProcessError,
            reason: lastFailure.reason)
    }

    /// Reconnects through the factory and under the policy of the most recent
    /// connect — for a host that noticed the connection is gone.
    ///
    /// Calls the retained ``transportFactory`` again for a fresh transport,
    /// which is what heals a dead stdio subprocess for real, and retries it
    /// under ``activeBackoffPolicy``. A server that only ever called the
    /// single-attempt `connect(via:)` reconnects under
    /// ``BackoffPolicy/default``.
    ///
    /// - Throws: ``MCPServerError/neverConnected`` when no `connect(via:)`
    ///   call ever ran, otherwise what
    ///   ``connect(via:backoffPolicy:)-(TransportFactory,_)`` throws.
    public func reconnect() async throws {
        guard let transportFactory else {
            throw MCPServerError.neverConnected
        }
        try await connect(via: transportFactory, backoffPolicy: activeBackoffPolicy)
        record(.mcpReconnected, level: .info)
    }

    /// Disconnects the client and moves ``state`` to `.disconnected`, without
    /// altering ``identity``.
    ///
    /// Waits first for every `notifications/cancelled` a cancelled calling
    /// `Task` started, so the advisory cancel is on the wire before the
    /// transport closes — eventplan.md § "Background tools and the completion
    /// token". Then bumps the generation, so a connect attempt still in
    /// flight when this runs is discarded instead of moving the state back to
    /// `.ready`, and cancels a `tools/list_changed` watcher still waiting out
    /// its coalesce window, so it re-lists nothing against the disconnected
    /// client. Every call still in flight ends as `MCPServerError.lost`: the
    /// answer it waited for can no longer arrive. For the same reason, each
    /// URL-mode accept that the host's handler gave and this actor holds, and
    /// each open URL-mode question of a bound context of an older generation,
    /// ends with a cancel that gives `connectionEndedReason`. A later
    /// `connect(via:)` is what drives the next transition.
    ///
    /// This method returns when the transport that the client used is
    /// closed, or when the client had no transport to close. No clock bounds
    /// this wait. Thus a transport whose own `disconnect()` never returns
    /// makes this method, and the next connect attempt, wait for it. Such a
    /// transport has a defect. The built-in stdio and in-memory transports
    /// return from `disconnect()`.
    ///
    /// A connect attempt that started before this call and still runs is
    /// ended too. This method first stops the message loop of the client of
    /// each such attempt: it starts the teardown of that client, and waits
    /// until the teardown returned or the transport closed. Then it calls the
    /// `disconnect()` of the transport of the attempt itself, also when the
    /// `connect()` of that transport did not return, and waits until the
    /// transport closed. For an attempt whose factory did not return yet,
    /// this method waits until the factory returned: the attempt is stale,
    /// thus it releases that transport at once and never connects it. Thus
    /// no transport and no stdio subprocess of this server stays or appears
    /// after this method returns.
    ///
    /// A factory that never returns makes this method wait for it. Such a
    /// factory has a defect, the same as a transport whose `disconnect()`
    /// never returns.
    public func disconnect() async {
        await cancellationNotices.drain()
        connectGeneration += 1
        let teardownGeneration = connectGeneration
        await releaseConnection()
        await endAttempts(before: teardownGeneration)
        transition(to: .disconnected)
        // After the state moved: a wait of a connection test hook that
        // started during the teardown ends here, and a later one sees the
        // state and ends at once.
        endConnectionHookWaits()
    }

    // MARK: - The retry loop

    /// Makes one attempt inside the retry loop, logs its result, and decides
    /// whether the loop retries, gives up, or returns.
    ///
    /// - Parameters:
    ///   - factory: Builds the fresh transport to connect over.
    ///   - generation: The generation of this attempt.
    ///   - attempt: The 1-based number of this attempt.
    ///   - policy: The policy of the loop.
    /// - Returns: What the loop does next.
    private func attemptConnectionWithLogging(
        factory: @escaping TransportFactory, generation: Int, attempt: Int, policy: BackoffPolicy
    ) async -> ConnectAttemptOutcome {
        do {
            try await performConnectAttempt(
                factory: factory, generation: generation, timeout: policy.connectTimeout)
            guard !Task.isCancelled else { return .cancelled }
            guard generation == connectGeneration else { return .replaced }
            record(
                .mcpConnectAttemptSucceeded, level: .info,
                metadata: Self.attemptMetadata(attempt, policy: policy))
            return .connected
        } catch {
            guard !Task.isCancelled else { return .cancelled }
            guard generation == connectGeneration else { return .replaced }
            return failedAttemptOutcome(ConnectAttemptFailure(thrown: error), attempt: attempt, policy: policy)
        }
    }

    /// Classifies the failure of one attempt: permanent, exhausted, or a
    /// retry after the backoff delay — and logs each.
    ///
    /// - Parameters:
    ///   - attemptFailure: The failure of the attempt.
    ///   - attempt: The 1-based number of the attempt that failed.
    ///   - policy: The policy of the loop.
    /// - Returns: What the loop does next.
    private func failedAttemptOutcome(
        _ attemptFailure: ConnectAttemptFailure, attempt: Int, policy: BackoffPolicy
    ) -> ConnectAttemptOutcome {
        let error = attemptFailure.error
        let failure = Self.attemptMetadata(attempt, policy: policy)
            .merging(MultitoolTelemetry.errorMetadata(of: error)) { attemptValue, _ in attemptValue }
        if let nonRetryable = error as? NonRetryableConnectError, nonRetryable.isNonRetryable {
            record(.mcpConnectAttemptRefused, level: .error, metadata: failure)
            return .permanentFailure(error)
        }
        record(.mcpConnectAttemptFailed, level: .warning, metadata: failure)
        guard attempt < policy.maxAttempts else { return .exhausted(attemptFailure) }
        let delay = Self.backoffDelay(afterAttempt: attempt, policy: policy)
        record(
            .mcpConnectRetryScheduled, level: .info,
            metadata: MultitoolTelemetry.durationMetadata(of: delay))
        return .retryAfter(delay)
    }

    /// The metadata of the attempt limit of `policy`.
    ///
    /// - Parameter policy: The policy of the retry loop.
    /// - Returns: `policy.maxAttempts` under
    ///   `MultitoolTelemetry.LogMetadataKey.connectAttemptLimit`.
    private static func attemptLimitMetadata(_ policy: BackoffPolicy) -> Logger.Metadata {
        [MultitoolTelemetry.LogMetadataKey.connectAttemptLimit.rawValue: "\(policy.maxAttempts)"]
    }

    /// The metadata of one attempt of the retry loop: its number and the
    /// attempt limit of `policy`.
    ///
    /// - Parameters:
    ///   - attempt: The 1-based number of the attempt.
    ///   - policy: The policy of the retry loop.
    /// - Returns: The number under
    ///   `MultitoolTelemetry.LogMetadataKey.connectAttempt`, and the limit.
    private static func attemptMetadata(_ attempt: Int, policy: BackoffPolicy) -> Logger.Metadata {
        var metadata = attemptLimitMetadata(policy)
        metadata[MultitoolTelemetry.LogMetadataKey.connectAttempt.rawValue] = "\(attempt)"
        return metadata
    }

    /// The exponential backoff delay for the retry after `attempt`.
    ///
    /// - Parameters:
    ///   - attempt: The 1-based attempt number that just failed.
    ///   - policy: The policy that supplies `baseDelay` and `maxDelay`.
    /// - Returns: `baseDelay * 2^(attempt - 1)`, capped at `maxDelay` — the
    ///   delay after the first failure is `baseDelay`, after the second
    ///   `baseDelay * 2`, after the third `baseDelay * 4`, and so on.
    private static func backoffDelay(afterAttempt attempt: Int, policy: BackoffPolicy) -> Duration {
        var delay = policy.baseDelay
        for _ in 1..<attempt {
            delay = delay * Self.exponentialBackoffMultiplier
        }
        return min(delay, policy.maxDelay)
    }

    // MARK: - One attempt

    /// The wait of one connect for the result of its current attempt.
    struct ConnectRace {
        /// The task that makes the attempt.
        let attempt: Task<Void, Never>

        /// The task that waits for the time limit, or `nil` for no limit.
        let timeout: Task<Void, Never>?

        /// The resumption that the attempt, its timeout and a cancel share.
        let resume: SingleResume<Void, any Error>
    }

    /// Starts a connect attempt: records it, and makes each older attempt
    /// stale.
    ///
    /// - Returns: The ``connectGeneration`` of the new attempt.
    private func beginGeneration() -> Int {
        recordConnectStart()
        connectGeneration += 1
        return connectGeneration
    }

    /// Makes one connect attempt. With a `timeout`, the attempt is bounded by
    /// it on ``connectAttemptClock`` — the real clock for a host — and never
    /// on ``clock``, which is for the delay BETWEEN attempts.
    ///
    /// The current client is torn down before the race, and the race starts
    /// only after its transport closed. An earlier attempt that still runs
    /// is not waited for: it has its own client.
    ///
    /// - Parameters:
    ///   - factory: Builds the fresh transport to connect over.
    ///   - generation: The generation that `beginGeneration()` gave.
    ///   - timeout: The maximum real wall-clock time this attempt may take, or
    ///     `nil` for no limit.
    /// - Throws: A ``ConnectAttemptFailure`` with what `factory` or the
    ///   handshake throws, ``MCPServerError/connectAttemptTimedOut`` when `timeout` elapses
    ///   first, or `CancellationError` when the task is cancelled first. The
    ///   caller then ends the connect with
    ///   `failCancelledConnect(ofGeneration:)`.
    private func performConnectAttempt(
        factory: @escaping TransportFactory, generation: Int, timeout: Duration?
    ) async throws {
        await retireCurrentClient()
        // The end of the race ends the timer too. Thus no timer keeps this
        // server for the rest of the time limit.
        defer { connectRaces.removeValue(forKey: generation)?.timeout?.cancel() }
        try await withTaskCancellationHandler {
            try await raceConnectAttempt(factory: factory, generation: generation, timeout: timeout)
        } onCancel: {
            Task { await self.cancelConnectRace(ofGeneration: generation) }
        }
    }

    /// Races the attempt against `timeout` and against a cancel, and returns
    /// when the first of them ended.
    ///
    /// See the header of this file for why this races un-joined tasks instead
    /// of a task group. `factory` runs inside the same race as the handshake
    /// it feeds: a factory that spawns a subprocess and hangs is as bounded by
    /// `timeout` as a transport whose own `connect()` hangs.
    ///
    /// A cancel that came before this call starts no attempt. A later cancel
    /// finds the race in ``connectRaces``, because the race goes in with no
    /// suspension after the check.
    ///
    /// - Parameters:
    ///   - factory: Builds the fresh transport to connect over.
    ///   - generation: The generation of the attempt.
    ///   - timeout: The time limit of the attempt, or `nil` for no limit.
    /// - Throws: What `performConnectAttempt(factory:generation:timeout:)`
    ///   throws.
    private func raceConnectAttempt(
        factory: @escaping TransportFactory, generation: Int, timeout: Duration?
    ) async throws {
        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, any Error>) in
            let resume = SingleResume(continuation)
            guard !Task.isCancelled else {
                resume.resume(with: .failure(CancellationError()))
                return
            }
            let attempt = Task {
                await self.applyConnectResuming(
                    factory: factory, generation: generation, resume: resume)
            }
            let timer = timeout.map { limit in
                Task { await self.failConnectAttemptAfterTimeout(limit, resume: resume) }
            }
            connectRaces[generation] = ConnectRace(attempt: attempt, timeout: timer, resume: resume)
        }
    }

    // MARK: - A cancel

    /// Ends the wait of the connect for the attempt of `generation`, and
    /// cancels the task of that attempt, so that a factory and a transport
    /// that read a cancel end too. A no-op when the wait ended before.
    ///
    /// - Parameter generation: The generation of the attempt.
    private func cancelConnectRace(ofGeneration generation: Int) {
        guard let race = connectRaces[generation] else { return }
        race.resume.resume(with: .failure(CancellationError()))
        race.attempt.cancel()
    }

    /// Ends a connect whose task is cancelled: closes each transport of the
    /// connect, and throws `CancellationError`.
    ///
    /// When `generation` is still current, the server also moves to
    /// `.disconnected`, and a connection that the attempt made at the same
    /// time as the cancel closes. When a newer connect or a `disconnect()`
    /// moved the generation on, its state and its connection stay.
    ///
    /// This method waits until each of those transports closed: a stdio
    /// transport killed and reaped its process. It does not wait for a factory
    /// that did not return, thus no code of a host can hold the cancel there.
    /// The attempt of that factory is stale, and it releases the transport
    /// when the factory returns.
    ///
    /// - Parameter generation: The generation of the last attempt of the
    ///   connect.
    /// - Throws: `CancellationError`, always.
    private func failCancelledConnect(ofGeneration generation: Int) async throws -> Never {
        let isCurrent = generation == connectGeneration
        if isCurrent {
            connectGeneration += 1
            transition(to: .disconnected)
            // After the state moved, for the reason that `disconnect()` gives.
            endConnectionHookWaits()
        }
        record(.mcpConnectCancelled, level: .info)
        if isCurrent {
            await releaseConnection()
        }
        await endAttempts(before: generation + 1, waitingForFactories: false)
        throw CancellationError()
    }

    /// Ends the work on the current connection, and starts the teardown of its
    /// client: the part that `disconnect()` and a cancelled connect share. The
    /// caller moved the generation on before.
    private func releaseConnection() async {
        let retired = currentClient
        coalescingTask?.cancel()
        failInFlightCalls(underlying: Self.hostDisconnectedDescription)
        endHeldHostElicitations()
        await endOldContextElicitations()
        // The teardown of the current client starts here. `endAttempts`
        // waits until that teardown stopped the message loop of the client,
        // and only then closes the transport of the client itself.
        if let retired {
            dropAttemptClient(retired)
        }
    }

    // MARK: - The two sides of the race

    /// One side of the race of `performConnectAttempt(factory:generation:timeout:)`:
    /// makes the attempt and resumes `resume` with its outcome.
    ///
    /// - Parameters:
    ///   - factory: Builds the fresh transport to connect over.
    ///   - generation: The ``connectGeneration`` this attempt was launched
    ///     under.
    ///   - resume: The shared resumption both sides resume at most one time.
    private func applyConnectResuming(
        factory: @escaping TransportFactory, generation: Int,
        resume: SingleResume<Void, any Error>
    ) async {
        do {
            try await applyConnect(via: factory, generation: generation)
            resume.resume(with: .success(()))
        } catch {
            resume.resume(with: .failure(error))
        }
    }

    /// The other side of the race: sleeps for `timeout` on
    /// ``connectAttemptClock``, then resumes `resume` with
    /// ``MCPServerError/connectAttemptTimedOut`` — a no-op when the attempt
    /// already won. The end of the race cancels the sleep.
    ///
    /// - Parameters:
    ///   - timeout: How long to wait before this attempt is timed out.
    ///   - resume: The shared resumption both sides resume at most one time.
    private func failConnectAttemptAfterTimeout(
        _ timeout: Duration, resume: SingleResume<Void, any Error>
    ) async {
        try? await connectAttemptClock.sleep(for: timeout)
        resume.resume(with: .failure(MCPServerError.connectAttemptTimedOut))
    }

    /// The connection work shared by the single-attempt and the retried
    /// connects: calls `factory` for a fresh transport, makes a new client
    /// and connects it over that transport, then discovers every tool through
    /// the paginated `tools/list` — and mutates ``state``, ``identity``,
    /// ``currentClient`` and ``discoveredTools`` only when `generation` still
    /// matches ``connectGeneration`` at the moment it would apply its result.
    /// A success and a failure after a prior success each emit one
    /// ``catalogUpdates`` snapshot.
    ///
    /// A fresh, non-racing `connect(via:)` always passes its own
    /// just-incremented generation, so the guard is satisfied there. For an
    /// abandoned attempt that lost its race against `connectTimeout` and
    /// finishes later, a newer attempt (or the loop giving up) moved the
    /// generation on, so the stale result is logged and discarded, and the
    /// attempt tears its own client down: it is never installed, and its
    /// transport closes.
    ///
    /// A failed attempt whose generation is still current tears its client
    /// down and waits until its transport closed, and only then throws. Thus
    /// the next attempt of the retry loop spawns its transport only after
    /// the transport of the failed attempt closed.
    ///
    /// - Parameters:
    ///   - factory: Builds the fresh transport to connect over.
    ///   - generation: The ``connectGeneration`` this attempt was launched
    ///     under.
    /// - Throws: A ``ConnectAttemptFailure`` with what `factory`,
    ///   `MCP.Client.connect(transport:)` or `discoverAllTools(on:)` throws —
    ///   also when `generation` turns out to be stale, so the detached task of
    ///   `performConnectAttempt(factory:generation:timeout:)` still observes
    ///   failure against success correctly.
    private func applyConnect(via factory: TransportFactory, generation: Int) async throws {
        guard
            isCurrentGeneration(
                generation, orDiscard: .mcpStaleAttemptSkipped)
        else {
            return
        }
        transition(to: .connecting)
        // The attempt is in the set before its factory runs, thus a teardown
        // that starts now waits until the factory returned.
        let transportID = beginAttempt(generation: generation)
        // Each end of the attempt forgets its handshake drop, also a stale
        // end. A failure reads the record first, in its `catch`.
        defer { _ = takeHandshakeDrop(ofAttempt: transportID) }
        var attempt: AttemptClient?
        do {
            let transport: any Transport
            do {
                transport = try await factory()
            } catch {
                closeOpenTransport(transportID)
                throw error
            }
            if transport is any ChildProcessTransport {
                connectsOverChildProcess = true
            }
            guard
                let made = await makeAttemptClient(
                    over: transport, transportID: transportID, generation: generation)
            else {
                return
            }
            attempt = made
            let initialized = try await made.client.connect(transport: made.transport)
            guard isCurrentGeneration(generation, orDiscard: .mcpStaleSuccessDiscarded) else {
                dropAttemptClient(made)
                return
            }
            // A fresh connection: the drop of the previous one, if any, is
            // over. Cleared before discovery, so a drop under discovery is
            // recorded against this connection and not lost to the reset.
            currentClient = made
            isTransportDropped = false
            let tools = try await discoverAllTools(on: made.client)
            guard isCurrentGeneration(generation, orDiscard: .mcpStaleSuccessDiscarded) else {
                dropAttemptClient(made)
                return
            }
            made.transport.endConnect()
            discoveredTools = tools
            establishIdentityIfAbsent()
            transition(to: .ready)
            emitCatalogSnapshot()
            record(
                .mcpServerInitialized, level: .debug,
                metadata: [
                    MultitoolTelemetry.LogMetadataKey.peerServerName.rawValue: "\(initialized.serverInfo.name)",
                    MultitoolTelemetry.LogMetadataKey.itemCount.rawValue: "\(tools.count)",
                ])
        } catch let thrown {
            // A drop during the handshake tore the client down. The error of
            // that teardown names the teardown, so the attempt names the
            // drop.
            let error = takeHandshakeDrop(ofAttempt: transportID) ? MCPError.connectionClosed : thrown
            let failure = ConnectAttemptFailure(error, answeredCode: attempt?.transport.answeredErrorCode)
            guard
                isCurrentGeneration(
                    generation,
                    orDiscard: .mcpStaleFailureDiscarded,
                    error: error)
            else {
                if let attempt {
                    dropAttemptClient(attempt)
                }
                throw failure
            }
            if let attempt {
                dropAttemptClient(attempt)
                await waitUntilTransportClosed(attempt.transportID)
                // A cancel, a `disconnect()` or a newer connect can come
                // during the close. The state then belongs to it.
                guard isCurrentGeneration(generation, orDiscard: .mcpStaleFailureDiscarded, error: error) else {
                    throw failure
                }
            }
            transition(to: .faulted(String(describing: error)))
            emitCatalogSnapshot()
            throw failure
        }
    }

    /// Reports whether `generation` still matches ``connectGeneration``, and
    /// logs the discard otherwise — the one comparison behind every "stale
    /// generation" guard of a connect attempt.
    ///
    /// - Parameters:
    ///   - generation: The ``connectGeneration`` the attempt was launched
    ///     under.
    ///   - message: The constant message of the record that names what the
    ///     caller discards when the generation is stale.
    ///   - error: The error being discarded, when there is one. The record
    ///     holds its type and its code only.
    /// - Returns: `true` when `generation` is current and the caller
    ///   proceeds; `false` when it was logged and discarded as stale.
    func isCurrentGeneration(
        _ generation: Int, orDiscard message: MultitoolTelemetry.LogMessage, error: (any Error)? = nil
    ) -> Bool {
        guard generation == connectGeneration else {
            record(message, level: .warning, metadata: error.map(MultitoolTelemetry.errorMetadata(of:)) ?? [:])
            return false
        }
        return true
    }

    // MARK: - The handlers registered on each new client

    /// Registers every handler this actor needs on `client`, a new client of
    /// one connect attempt, before its connect.
    ///
    /// Each attempt makes its own client, thus each registration runs one
    /// time for each client: `MCP.Client.onNotification(_:handler:)` appends
    /// a handler to the list of the client, and that list starts empty.
    ///
    /// The client gets no handler for `notifications/elicitation/complete`.
    /// The `DropObservingTransport` of the attempt relays that notification
    /// before the client loop reads it, thus one completion makes one
    /// record — see `makeAttemptClient(over:transportID:generation:)`.
    ///
    /// - Parameters:
    ///   - client: The new client of the attempt.
    ///   - generation: The ``connectGeneration`` of the attempt. The
    ///     `elicitation/create` handler gives it with each question of
    ///     `client` — see `registerElicitationHandler(on:generation:)`.
    func setupHandlers(on client: MCP.Client, generation: Int) async {
        await registerNotificationHandler(ToolListChangedNotification.self, on: client) { server, _ in
            await server.handleToolListChangedNotification()
        }
        await registerNotificationHandler(ProgressNotification.self, on: client) { server, message in
            await server.handleProgressNotification(parameters: message.params)
        }
        await registerElicitationHandler(on: client, generation: generation)
    }

    /// Registers `client.onNotification(_:handler:)` for `type`, guarding
    /// against `self` having been deallocated by the time a notification
    /// arrives.
    ///
    /// - Parameters:
    ///   - type: The notification type to register a handler for.
    ///   - client: The client to register the handler on.
    ///   - handler: Invoked with `self` and the received message once `self`
    ///     is confirmed still alive.
    private func registerNotificationHandler<N: Notification>(
        _ type: N.Type, on client: MCP.Client,
        handler: @escaping @Sendable (MCPServer, Message<N>) async -> Void
    ) async {
        await client.onNotification(type) { [weak self] message in
            guard let self else { return }
            await handler(self, message)
        }
    }
}
