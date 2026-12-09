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
// **One owner writes the state.** One connect or one `disconnect()` owns the
// state: the last one that started (`connectOwner`). Each attempt of a connect
// has a generation, and only the attempt of the current generation applies its
// result. `moveGeneration(to:)` is the one step that takes the state from the
// older work. It has no suspension. It moves the generation, ends each wait of
// an older connect with `CancellationError`, starts the close of the transport
// of each older attempt, and writes the new state. After each of its own waits,
// a connect reads if it is still the owner.
//
// The states and their changes:
//
// - A connect or an attempt starts: `.connecting`.
// - The attempt succeeds: `.ready`.
// - The attempt fails: its transport closes, and then `.faulted`.
// - The time limit ends, and attempts remain: the state stays `.connecting`.
//   A failure that came before the limit stays the cause.
//   The attempt is stale at once, and its transport closes before the delay.
// - The time limit of the last attempt ends: `.faulted`. Its transport closes,
//   and then the connect throws.
// - The task of the connect is cancelled: `.disconnected`, and the attempt is
//   stale in the same step. The transport that the connect opened closes, and
//   then the connect throws.
// - `disconnect()`: `.disconnected` at once. It returns after each close.
// - A newer connect or a `disconnect()` replaces a connect: the state belongs
//   to the new owner. The older connect throws `CancellationError` at once, in
//   each of its waits, and the server closes its transport.
//
// Thus, after each end of a connect, the state is `.connecting` only when a newer
// connect runs. Each transport stays in `openTransports` until it closed, thus no
// process has no owner.
//
// **What ends the wait for the old transport.** A connect calls its factory only
// after the transport of the current client closed. The built-in transports
// always close: a stdio transport sends `SIGKILL` to the process group and reaps
// the process, and the HTTP transport of the SDK invalidates its session and
// waits for no answer. A connect does not wait for the transport of an older
// attempt that did not become the current client.
//
// **The waits of a connect are races, and join no task.** A
// `withThrowingTaskGroup` awaits every child before it returns, and
// `MCP.Client.connect(transport:)` never checks `Task.isCancelled`. Thus a
// `Transport.connect()` that never returns would make a group wait with no end.
// The work runs as an un-joined `Task`, and the first event that takes the race
// out of `connectRaces` ends the wait: the end of the work, the time limit, a
// cancel, or a new owner. Each event does this on the actor, in the same step as
// its state change. Thus a success and a time limit cannot both win.

import FoundationModelsExtras
import Logging
import MCP

extension MCPServer {
    /// The base of the exponential backoff of `backoffDelay(afterAttempt:policy:)`
    /// — each failed attempt doubles the prior delay.
    private static let exponentialBackoffMultiplier = 2.0

    /// What the retry loop of
    /// ``connect(via:backoffPolicy:)-(TransportFactory,_)`` does after an
    /// attempt that failed.
    private enum FailedAttemptOutcome {
        /// Attempts remain; the loop sleeps this long before it tries again.
        case retryAfter(Duration)

        /// No attempts remain; the loop reports the failure.
        case exhausted

        /// The error is a `NonRetryableConnectError`; the loop gives up at
        /// once — no further attempt, no backoff sleep.
        case permanentFailure
    }

    // MARK: - The public connect surface

    /// Connects the client to `transport`.
    ///
    /// A convenience over the factory-taking ``connect(via:)-(TransportFactory)``
    /// for a transport the host already constructed: `{ transport }` — a
    /// factory that always returns this same instance — is what is stored for
    /// a later ``reconnect()``.
    ///
    /// - Important: This overload gives one connect only, for each transport
    ///   of swift-sdk. A later ``reconnect()``, and a later connect of the
    ///   same instance, connect `transport` itself again, never a fresh one.
    ///   `HTTPClientTransport`, `StdioTransport` and `InMemoryTransport`
    ///   refuse a `connect()` after their `disconnect()`, thus that second
    ///   connect throws
    ///   ``MCPServerError/transportClosed(serverName:underlying:)``. Only a
    ///   transport of your own that connects again after its disconnect can
    ///   reconnect this way. When such a transport cannot connect again for a
    ///   short time, its `connect()` must throw an error that is not
    ///   `MCPError.connectionClosed`, for example `MCPError.transportError`:
    ///   the server reads `MCPError.connectionClosed` from an instance that
    ///   connected before as a closed instance. To reconnect, use the
    ///   factory-taking overload, with a factory that makes a new transport
    ///   for each attempt.
    ///
    /// - Parameter transport: The transport to connect over, constructed and
    ///   owned by the host.
    /// - Throws: One of these errors:
    ///   - ``MCPServerError/transportClosed(serverName:underlying:)``.
    ///     `transport` connected before, over this or another server of the
    ///     process, and a disconnect closed it.
    ///   - What `MCP.Client.connect(transport:)` throws.
    ///   - `CancellationError`, as ``connect(via:)-(TransportFactory)``
    ///     states.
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
    /// - Throws: One of these errors:
    ///   - ``MCPServerError/transportClosed(serverName:underlying:)``.
    ///     `factory` gave a transport instance that connected before, over
    ///     this or another server of the process, and a disconnect closed it.
    ///   - What `factory` throws.
    ///   - What `MCP.Client.connect(transport:)` throws.
    ///   - `CancellationError`. The calling task was cancelled, or a
    ///     `disconnect()` or a newer connect replaced this one.
    public func connect(via factory: @escaping TransportFactory) async throws {
        try Task.checkCancellation()
        transportFactory = factory
        let owner = takeOwnership()
        let generation = beginGeneration()
        let failure = await attemptFailure(factory: factory, generation: generation, timeout: nil)
        try await requireOwnership(owner, generation: generation)
        if let failure {
            throw transportClosedError(of: failure) ?? failure.error
        }
    }

    /// Connects to `transport` with automatic retry under `backoffPolicy`.
    ///
    /// A convenience over the factory-taking
    /// ``connect(via:backoffPolicy:)-(TransportFactory,_)`` for a transport
    /// the host already constructed: `{ transport }` is what is retried on
    /// every attempt, and stored for a later ``reconnect()``. Each transport of
    /// swift-sdk connects one time only, as ``connect(via:)-(any Transport)``
    /// states: after an attempt that connected `transport`, the next attempt
    /// (after its backoff delay) throws
    /// ``MCPServerError/transportClosed(serverName:underlying:)``. The connect
    /// then makes no other attempt and waits for no further backoff delay.
    ///
    /// - Parameters:
    ///   - transport: The transport to connect over, retried on every attempt.
    ///   - backoffPolicy: The per-attempt timeout, the delay schedule, and the
    ///     maximum number of attempts.
    /// - Throws: One of these errors:
    ///   - ``MCPServerError/backoffExhausted(serverName:attempts:lastError:stdioError:reason:)``.
    ///     Each attempt failed. It is never the raw error of the last attempt.
    ///   - ``MCPServerError/transportClosed(serverName:underlying:)``.
    ///     `transport` connected before, over this or another server of the
    ///     process, and a disconnect closed it.
    ///   - `CancellationError`, as
    ///     ``connect(via:backoffPolicy:)-(TransportFactory,_)`` states.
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
    /// A transport instance can connect before, over this or another server
    /// of the process, and then a disconnect can close it. When the
    /// `connect()` of such an instance throws `MCPError.connectionClosed`, the
    /// instance is closed for good. This then fails at once the same way, and
    /// throws ``MCPServerError/transportClosed(serverName:underlying:)``.
    ///
    /// An attempt that passes its time limit is over: a late success of the
    /// server is discarded, and its transport closes before the next attempt.
    /// After the last attempt, ``state`` is `.faulted`, also when the attempt
    /// passed its time limit.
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
    /// `disconnect()` waits for that. The connect also does not wait for the
    /// close of a connection that an earlier connect made. A task that is
    /// cancelled before the call changes nothing. When a newer connect replaced
    /// this one, the cancel does not touch the newer connection.
    ///
    /// A `disconnect()` and a newer connect replace this connect: it makes no
    /// more attempts, and it throws `CancellationError` at once, also during a
    /// delay. The server closes its transport. This is the one rule for each
    /// result of the attempt, and also when the newer connect succeeds. Thus a
    /// connect that returns with no error made the server ready through its own
    /// factory, and a replaced connect does not report the close of its
    /// transport as a failure of the server. The calling task is not cancelled
    /// then, so `Task.isCancelled` tells the two causes apart.
    ///
    /// - Parameters:
    ///   - factory: Builds a fresh `Transport` on demand — one call per
    ///     attempt.
    ///   - backoffPolicy: The per-attempt timeout, the delay schedule, and the
    ///     maximum number of attempts.
    /// - Throws: ``MCPServerError/backoffExhausted(serverName:attempts:lastError:stdioError:reason:)``
    ///   once every attempt failed, or
    ///   ``MCPServerError/connectConfigurationFailed(serverName:underlying:stdioError:)``
    ///   after one non-retryable failure,
    ///   ``MCPServerError/transportClosed(serverName:underlying:)`` for a
    ///   closed transport instance — never the raw error of an attempt — or
    ///   `CancellationError` when the calling task is cancelled, or when a
    ///   `disconnect()` or a newer connect replaced this one.
    public func connect(
        via factory: @escaping TransportFactory, backoffPolicy: BackoffPolicy
    ) async throws {
        try Task.checkCancellation()
        activeBackoffPolicy = backoffPolicy
        transportFactory = factory
        let owner = takeOwnership()
        var attempt = 1
        while true {
            let generation = beginGeneration()
            let failure = await attemptFailure(
                factory: factory, generation: generation, timeout: backoffPolicy.connectTimeout)
            try await requireOwnership(owner, generation: generation)
            guard let failure else {
                record(
                    .mcpConnectAttemptSucceeded, level: .info,
                    metadata: Self.attemptMetadata(attempt, policy: backoffPolicy))
                return
            }
            switch failedAttemptOutcome(failure, attempt: attempt, policy: backoffPolicy) {
            case .retryAfter(let delay):
                await waitAsConnect {
                    await self.waitForEnding(ofGeneration: generation)
                    try? await self.clock.sleep(for: delay)
                }
                try await requireOwnership(owner, generation: generation)
                attempt += 1
            case .exhausted:
                try await endFailedConnect(failure, owner: owner, generation: generation)
                throw backoffExhausted(failure, policy: backoffPolicy)
            case .permanentFailure:
                try await endFailedConnect(failure, owner: owner, generation: generation)
                throw permanentFailureError(of: failure)
            }
        }
    }

    /// Reconnects through the factory and under the policy of the most recent
    /// connect — for a host that noticed the connection is gone.
    ///
    /// Calls the retained ``transportFactory`` again for a fresh transport,
    /// which is what heals a dead stdio subprocess for real, and retries it
    /// under ``activeBackoffPolicy``. After a connect over one transport
    /// instance, the retained factory gives that instance again: a transport
    /// of swift-sdk then throws
    /// ``MCPServerError/transportClosed(serverName:underlying:)``, as
    /// ``connect(via:)-(any Transport)`` states. A server that only ever called the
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
    /// token". Then moves ``state`` to `.disconnected` and replaces each
    /// connect that still runs, in one step: that connect throws
    /// `CancellationError`. This method writes no state after that step, thus a
    /// connect that starts during the teardown keeps its own state. In the
    /// same step it cancels a `tools/list_changed` watcher and clears its
    /// state, so it re-lists nothing against the disconnected client. Every
    /// call still in flight ends as `MCPServerError.lost`: the answer it waited
    /// for can no longer arrive. For the same reason, each URL-mode accept that
    /// the host's handler gave and this actor holds, and each open URL-mode
    /// question of a bound context of an older generation, ends with a cancel
    /// that gives `connectionEndedReason`. A later `connect(via:)` is what
    /// drives the next transition.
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
    ///
    /// This disconnect emits no ``catalogUpdates`` snapshot: a host that
    /// disconnects on purpose knows. It also clears the refusal of an earlier
    /// ``disconnect(refusing:)``.
    public func disconnect() async {
        await disconnect(withRefusal: nil)
    }

    /// Disconnects the server because the user turned it off, and keeps the
    /// server off until a new connect.
    ///
    /// The teardown is the teardown of ``disconnect()``. Then:
    ///
    /// - Each call still in flight ends as
    ///   ``MCPServerError/lost(serverName:toolName:underlying:)`` with the
    ///   message of `refusal` as the reason. The answer of the call can no
    ///   longer arrive, and the server can have done the work.
    /// - Each later call, while the state stays `.disconnected`, answers in
    ///   band with an `isError` result whose text is the
    ///   `CodedError.toolAnswer` of `refusal`.
    /// - The server emits one ``catalogUpdates`` snapshot with the state
    ///   `.disconnected`, after the teardown. Thus a `SurfaceRefresher`
    ///   stages a registry with no verb of this server, and the session swaps
    ///   it in at its next submission boundary. When a connect started
    ///   during the teardown, that connect owns the state, the server is no
    ///   longer off, and no snapshot comes from this call.
    ///
    /// A ``reconnect()`` connects the server again, and its new generation
    /// ends the off state. Its snapshot of `.ready` puts the verbs back on
    /// the surface.
    ///
    /// - Parameter refusal: The refusal that each later call gets, for
    ///   example ``MCPServerDisabledRefusal``.
    public func disconnect(refusing refusal: any CodedError) async {
        let teardownGeneration = await disconnect(withRefusal: refusal)
        guard connectGeneration == teardownGeneration, isTurnedOff else { return }
        emitCatalogSnapshot()
    }

    /// Replaces the refusal of a server that the user turned off, with no new
    /// teardown and no snapshot: for example the refusal of a trash with the
    /// refusal of a disable, when a restore puts back a server that is off.
    /// A server that is not turned off does not change.
    ///
    /// - Parameter refusal: The refusal that each later call gets.
    func replaceOffRefusal(with refusal: any CodedError) {
        guard isTurnedOff else { return }
        offRefusal = refusal
    }

    /// Replaces the factory that a later ``reconnect()`` calls, with no
    /// connect and no teardown: for example after an edit of the settings of
    /// the server. The stored reference to the old factory goes, and with it
    /// the reference of this actor to each object that the factory holds,
    /// for example an old secret. A connect that still runs keeps its own
    /// reference until it ends, so a caller that must free the old factory
    /// calls ``disconnect()`` first.
    ///
    /// - Parameter factory: The new factory, or `nil` for none: a later
    ///   ``reconnect()`` then throws ``MCPServerError/neverConnected``.
    func replaceTransportFactory(with factory: TransportFactory?) {
        transportFactory = factory
    }

    /// Whether this server has a factory for a ``reconnect()``.
    var hasTransportFactory: Bool {
        transportFactory != nil
    }

    /// Whether the user turned this server off: it is `.disconnected` by a
    /// ``disconnect(refusing:)``, and no connect started after it.
    var isTurnedOff: Bool {
        state == .disconnected && offRefusal != nil
    }

    /// The work of ``disconnect()`` and ``disconnect(refusing:)``.
    ///
    /// - Parameter refusal: The refusal of each later call, or `nil` for the
    ///   in-band answer of a server that is not ready.
    /// - Returns: The generation of the teardown. A connect that started
    ///   during the teardown has a later one.
    @discardableResult
    private func disconnect(withRefusal refusal: (any CodedError)?) async -> Int {
        offRefusal = refusal
        await cancellationNotices.drain()
        _ = takeOwnership()
        moveGeneration(to: .disconnected)
        let teardownGeneration = connectGeneration
        // After the state moved: a later wait of a connection test hook sees
        // the state and ends at once.
        endConnectionHookWaits()
        await releaseConnection(underlying: refusal?.message ?? Self.hostDisconnectedDescription)
        await endAttempts(before: teardownGeneration)
        return teardownGeneration
    }

    // MARK: - The retry loop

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
    ) -> FailedAttemptOutcome {
        let error = attemptFailure.error
        let failure = Self.attemptMetadata(attempt, policy: policy)
            .merging(MultitoolTelemetry.errorMetadata(of: error)) { attemptValue, _ in attemptValue }
        if let nonRetryable = error as? NonRetryableConnectError, nonRetryable.isNonRetryable {
            record(.mcpConnectAttemptRefused, level: .error, metadata: failure)
            return .permanentFailure
        }
        record(.mcpConnectAttemptFailed, level: .warning, metadata: failure)
        guard attempt < policy.maxAttempts else { return .exhausted }
        let delay = Self.backoffDelay(afterAttempt: attempt, policy: policy)
        record(
            .mcpConnectRetryScheduled, level: .info,
            metadata: MultitoolTelemetry.durationMetadata(of: delay))
        return .retryAfter(delay)
    }

    /// Writes the state of a connect whose last attempt failed, and waits until
    /// the transport of that attempt closed.
    ///
    /// An attempt that failed wrote its state itself. An attempt that passed its
    /// time limit wrote none, because the connect could continue.
    ///
    /// - Parameters:
    ///   - failure: The failure of the last attempt.
    ///   - owner: The ``connectOwner`` of the connect.
    ///   - generation: The generation of the last attempt.
    /// - Throws: `CancellationError` when the connect was cancelled or replaced
    ///   during the wait.
    private func endFailedConnect(_ failure: ConnectAttemptFailure, owner: Int, generation: Int) async throws {
        if state == .connecting {
            transition(to: .faulted(String(describing: failure.error)))
            emitCatalogSnapshot()
        }
        await waitAsConnect { await self.waitForEnding(ofGeneration: generation) }
        try await requireOwnership(owner, generation: generation)
    }

    /// The error of a connect whose attempt failed with a permanent failure.
    ///
    /// - Parameter failure: The failure of the attempt.
    /// - Returns: ``MCPServerError/transportClosed(serverName:underlying:)``
    ///   for a closed transport instance, otherwise
    ///   ``MCPServerError/connectConfigurationFailed(serverName:underlying:stdioError:)``.
    private func permanentFailureError(of failure: ConnectAttemptFailure) -> MCPServerError {
        transportClosedError(of: failure)
            ?? .connectConfigurationFailed(
                serverName: identityNameForDiagnostics, underlying: String(describing: failure.error),
                stdioError: failure.error as? StdioServerProcess.StdioServerProcessError)
    }

    /// The error of a connect whose attempt met a closed transport instance.
    ///
    /// - Parameter failure: The failure of the attempt.
    /// - Returns: ``MCPServerError/transportClosed(serverName:underlying:)``
    ///   when the failure is a ``ClosedTransportRefusal``, otherwise `nil`.
    private func transportClosedError(of failure: ConnectAttemptFailure) -> MCPServerError? {
        guard let refusal = failure.error as? ClosedTransportRefusal else { return nil }
        return .transportClosed(serverName: identityNameForDiagnostics, underlying: refusal.description)
    }

    /// Records that no attempt remains, and makes the error of the connect.
    ///
    /// - Parameters:
    ///   - failure: The failure of the last attempt.
    ///   - policy: The policy of the loop.
    /// - Returns: The error.
    private func backoffExhausted(_ failure: ConnectAttemptFailure, policy: BackoffPolicy) -> MCPServerError {
        record(
            .mcpConnectBackoffExhausted, level: .error,
            metadata: Self.attemptLimitMetadata(policy)
                .merging(MultitoolTelemetry.errorMetadata(of: failure.error)) { limit, _ in limit })
        return .backoffExhausted(
            serverName: identityNameForDiagnostics,
            attempts: policy.maxAttempts,
            lastError: String(describing: failure.error),
            stdioError: failure.error as? StdioServerProcess.StdioServerProcessError,
            reason: failure.reason)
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

    // MARK: - The owner of the state

    /// Makes the caller the owner of the state. The caller then calls
    /// `moveGeneration(to:)` with no suspension between.
    ///
    /// - Returns: The ``connectOwner`` of the caller.
    private func takeOwnership() -> Int {
        connectOwner += 1
        return connectOwner
    }

    /// Takes the state from each older attempt — see the header of this file.
    /// This is one step: it has no suspension.
    ///
    /// This does not cancel the task of an older attempt: the close of its
    /// transport ends it. A cancel could end the hold of a transport that then
    /// opens after its close.
    ///
    /// The connection of the current client stays. The caller ends it, because
    /// its calls and its elicitations end first.
    ///
    /// - Parameter newState: The state of the new generation.
    private func moveGeneration(to newState: MCPServerState) {
        connectGeneration += 1
        for raceID in Array(connectRaces.keys) {
            endRace(raceID, with: .failure(CancellationError()))
        }
        startEndingStaleAttempts()
        transition(to: newState)
    }

    /// Starts a connect attempt: records it, and makes each older attempt
    /// stale.
    ///
    /// - Returns: The ``connectGeneration`` of the new attempt.
    private func beginGeneration() -> Int {
        recordConnectStart()
        // A new connect ends the off state of `disconnect(refusing:)`.
        offRefusal = nil
        moveGeneration(to: .connecting)
        return connectGeneration
    }

    /// Returns when the connect `owner` can continue after a wait: its task is
    /// not cancelled, and nothing replaced it.
    ///
    /// - Parameters:
    ///   - owner: The ``connectOwner`` of the connect.
    ///   - generation: The generation of the last attempt of the connect.
    /// - Throws: `CancellationError` when the connect must stop.
    private func requireOwnership(_ owner: Int, generation: Int) async throws {
        if Task.isCancelled {
            await endCancelledConnect(ofOwner: owner, generation: generation)
            throw CancellationError()
        }
        guard owner == connectOwner else { throw CancellationError() }
    }

    /// Ends a connect whose task is cancelled: closes the transport of its last
    /// attempt. The transports of its earlier attempts closed before.
    ///
    /// When the connect is still the owner, the server also moves to
    /// `.disconnected`, and a connection that the attempt made at the same
    /// time as the cancel closes. When a newer connect or a `disconnect()`
    /// is the owner, its state and its connection stay.
    ///
    /// This method waits until the transport of the attempt closed: a stdio
    /// transport killed and reaped its process. It does not wait for a factory
    /// that did not return, thus no code of a host can hold the cancel there.
    /// The attempt of that factory is stale, and it releases the transport
    /// when the factory returns. It also does not wait for a connection that
    /// an earlier connect made.
    ///
    /// - Parameters:
    ///   - owner: The ``connectOwner`` of the connect.
    ///   - generation: The generation of the last attempt of the connect.
    private func endCancelledConnect(ofOwner owner: Int, generation: Int) async {
        let isOwner = owner == connectOwner
        if isOwner {
            moveGeneration(to: .disconnected)
            // After the state moved, for the reason that `disconnect()` gives.
            endConnectionHookWaits()
        }
        record(.mcpConnectCancelled, level: .info)
        if isOwner {
            await releaseConnection()
        }
        await waitForEnding(ofGeneration: generation)
    }

    // MARK: - The waits of a connect

    /// One wait of a connect: for its attempt, or for what comes after it.
    struct ConnectRace {
        /// The task that the connect waits for.
        let work: Task<Void, Never>

        /// Whether the end of the race cancels ``work``. An attempt continues
        /// after its race: it releases what its factory gives.
        let endsWork: Bool

        /// The task that waits for the time limit, or `nil` for no limit.
        var timer: Task<Void, Never>?

        /// The transport of the attempt that the connect waits for, or `nil`
        /// while there is none.
        var transport: DropObservingTransport?

        /// The failure of the attempt that the connect waits for, while its
        /// transport closes. `nil` before the failure.
        var failure: ConnectAttemptFailure?

        /// The wait of the connect.
        let waiter: CheckedContinuation<Void, any Error>
    }

    /// Runs `work` in a task, and waits until the first event takes the race
    /// out of ``connectRaces``.
    ///
    /// A cancel that came before this call starts no work. A later cancel and
    /// a new owner find the race, because the race goes in with no suspension
    /// after the check.
    ///
    /// - Parameters:
    ///   - endsWork: Whether the end of the race cancels `work`.
    ///   - work: The work, with the id of the race. It ends the race with
    ///     `endRace(_:with:)`.
    /// - Throws: The error that ended the race: `CancellationError` for a
    ///   cancel and for a new owner.
    private func race(
        endingWork endsWork: Bool, _ work: @escaping @Sendable (_ raceID: Int) async -> Void
    ) async throws {
        let raceID = nextConnectRaceID
        nextConnectRaceID += 1
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, any Error>) in
                guard !Task.isCancelled else {
                    waiter.resume(throwing: CancellationError())
                    return
                }
                connectRaces[raceID] = ConnectRace(
                    work: Task { await work(raceID) }, endsWork: endsWork, waiter: waiter)
            }
        } onCancel: {
            Task { await self.cancelRace(raceID) }
        }
    }

    /// Ends the race `raceID`: the connect continues with `result`.
    ///
    /// - Parameters:
    ///   - raceID: The id of the race.
    ///   - result: The result.
    /// - Returns: The race, or `nil` when an earlier event ended it.
    @discardableResult
    private func endRace(_ raceID: Int, with result: Result<Void, any Error>) -> ConnectRace? {
        guard let race = connectRaces.removeValue(forKey: raceID) else { return nil }
        // Thus no timer keeps this server for the rest of the time limit.
        race.timer?.cancel()
        if race.endsWork {
            race.work.cancel()
        }
        race.waiter.resume(with: result)
        return race
    }

    /// Ends the race `raceID` with `CancellationError`, cancels its work, so
    /// that a factory and a transport that read a cancel end too, and moves the
    /// server to `.disconnected`. This is one step: no success of the attempt
    /// can come after the cancel and move the server to `.ready`. The connect
    /// then releases its connection in `endCancelledConnect(ofOwner:generation:)`.
    /// A no-op when the race ended before.
    ///
    /// The race exists only while its connect is the owner, thus the state
    /// belongs to that connect.
    ///
    /// Internal, for `@testable import`: only the cancel of a race calls this.
    ///
    /// - Parameter raceID: The id of the race.
    func cancelRace(_ raceID: Int) {
        guard let race = endRace(raceID, with: .failure(CancellationError())) else { return }
        race.work.cancel()
        moveGeneration(to: .disconnected)
        // After the state moved, for the reason that `disconnect()` gives.
        endConnectionHookWaits()
    }

    /// Waits until `work` returned, until a cancel of the calling task, or
    /// until the connect is replaced. The caller then calls
    /// `requireOwnership(_:generation:)`.
    ///
    /// - Parameter work: The work of the wait.
    private func waitAsConnect(_ work: @escaping @Sendable () async -> Void) async {
        try? await race(endingWork: true) { raceID in
            await work()
            await self.endRace(raceID, with: .success(()))
        }
    }

    // MARK: - One attempt

    /// Makes one connect attempt. With a `timeout`, the attempt is bounded by
    /// it on ``connectAttemptClock`` — the real clock for a host — and never
    /// on ``clock``, which is for the delay BETWEEN attempts.
    ///
    /// The attempt first tears the current client down, and calls `factory`
    /// only after the transport of that client closed. The time limit starts
    /// after that close. `factory` runs inside the limit: a factory that spawns
    /// a subprocess and hangs is as bounded as a transport whose own
    /// `connect()` hangs. An earlier attempt that still runs is not waited for:
    /// it has its own client.
    ///
    /// - Parameters:
    ///   - factory: Builds the fresh transport to connect over.
    ///   - generation: The generation that `beginGeneration()` gave.
    ///   - timeout: The maximum real wall-clock time this attempt may take, or
    ///     `nil` for no limit.
    /// - Returns: The failure, or `nil` for a success. The caller calls
    ///   `requireOwnership(_:generation:)` before it uses this value.
    private func attemptFailure(
        factory: @escaping TransportFactory, generation: Int, timeout: Duration?
    ) async -> ConnectAttemptFailure? {
        do {
            try await race(endingWork: false) { raceID in
                await self.runAttempt(factory: factory, generation: generation, timeout: timeout, raceID: raceID)
            }
            return nil
        } catch {
            return ConnectAttemptFailure(thrown: error)
        }
    }

    /// The work of the race of one attempt.
    ///
    /// - Parameters:
    ///   - factory: Builds the fresh transport to connect over.
    ///   - generation: The generation of the attempt.
    ///   - timeout: The time limit of the attempt, or `nil` for no limit.
    ///   - raceID: The id of the race.
    private func runAttempt(
        factory: @escaping TransportFactory, generation: Int, timeout: Duration?, raceID: Int
    ) async {
        await retireCurrentClient(forGeneration: generation)
        if let timeout, connectRaces[raceID] != nil {
            connectRaces[raceID]?.timer = Task { await self.expireAttempt(after: timeout, raceID: raceID) }
        }
        // The end of `applyConnect` and the end of the race are one step: no
        // suspension is between them.
        do {
            try await applyConnect(via: factory, generation: generation, raceID: raceID)
            endRace(raceID, with: .success(()))
        } catch {
            endRace(raceID, with: .failure(error))
        }
    }

    /// Sleeps for `timeout` on ``connectAttemptClock``, and then ends the
    /// attempt.
    ///
    /// - Parameters:
    ///   - timeout: The time limit of the attempt.
    ///   - raceID: The id of the race of the attempt.
    private func expireAttempt(after timeout: Duration, raceID: Int) async {
        try? await connectAttemptClock.sleep(for: timeout)
        expireRace(raceID)
    }

    /// Ends the attempt of the race `raceID`, which passed its time limit, in
    /// one step: the connect gets the failure, the attempt is stale, and its
    /// transport closes. A no-op when the race of the attempt ended before.
    ///
    /// The failure is ``MCPServerError/connectAttemptTimedOut`` only when no
    /// cause came before the limit. An attempt that already failed can wait for
    /// the close of its transport, and an error answer or a drop can be on its
    /// way to the client.
    ///
    /// The race exists only while its attempt is current. Thus the current
    /// client, when there is one, is the client of this attempt.
    ///
    /// Internal, for `@testable import`: only the time limit calls this.
    ///
    /// - Parameter raceID: The id of the race of the attempt.
    func expireRace(_ raceID: Int) {
        guard let race = connectRaces[raceID] else { return }
        let failure =
            race.failure
            ?? ConnectAttemptFailure(MCPServerError.connectAttemptTimedOut, facts: race.transport?.connectFacts)
        endRace(raceID, with: .failure(failure))
        if let currentClient {
            dropAttemptClient(currentClient)
        }
        moveGeneration(to: .connecting)
    }

    /// Ends the work on the current connection, and starts the teardown of its
    /// client: the part that `disconnect()` and a cancelled connect share. The
    /// caller moved the generation on before.
    ///
    /// - Parameter underlying: The reason that each call still in flight
    ///   ends with. The default tells that the host disconnected the server.
    private func releaseConnection(underlying: String = MCPServer.hostDisconnectedDescription) async {
        let retired = currentClient
        endCoalescing()
        failInFlightCalls(underlying: underlying)
        endHeldHostElicitations()
        await endOldContextElicitations()
        // The teardown of the current client starts here. `endAttempts`
        // waits until that teardown stopped the message loop of the client,
        // and only then closes the transport of the client itself.
        if let retired {
            dropAttemptClient(retired)
            startEndingStaleAttempts()
        }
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
    /// finishes later, the end of the time limit moved the generation on, so
    /// the stale result is logged and discarded, and the attempt tears its own
    /// client down: it is never installed, and its transport closes.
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
    ///   - raceID: The id of the race of the attempt. It gets the transport and
    ///     the failure of the attempt, for `expireRace(_:)`.
    /// - Throws: A ``ConnectAttemptFailure`` with the cause: an error answer, a
    ///   drop, or what `factory`, `MCP.Client.connect(transport:)` or
    ///   `discoverAllTools(on:)` throws — also when `generation` turns out to be
    ///   stale, so the detached task of
    ///   `attemptFailure(factory:generation:timeout:)` still observes
    ///   failure against success correctly.
    private func applyConnect(via factory: TransportFactory, generation: Int, raceID: Int) async throws {
        guard
            isCurrentGeneration(
                generation, orDiscard: .mcpStaleAttemptSkipped)
        else {
            return
        }
        // The attempt is in the set before its factory runs, thus a teardown
        // that starts now waits until the factory returned.
        let transportID = beginAttempt(generation: generation)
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
            connectRaces[raceID]?.transport = made.transport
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
            let tools = try await DropObservingTransport.listingToolsOfConnect {
                try await discoverAllTools(on: made.client)
            }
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
            let failure = ConnectAttemptFailure(thrown, facts: attempt?.transport.connectFacts)
            let error = failure.error
            connectRaces[raceID]?.failure = failure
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
