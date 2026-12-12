// `BackoffPolicy` — the retry schedule of a connect, the factory that builds
// the transport each attempt connects over, and the errors the connect path
// throws.
//
// A behavioral port of the `BackoffPolicy`, `TransportFactory` and
// `MCPServerError` declarations of
// `../FoundationModelsMCP/Sources/FoundationModelsMCP/MCPServer.swift`. The
// `callTimedOut` case of the source error is not ported: the run plane of
// FoundationModelsExtras bounds a call made under a context, and a bare call
// answers its timeout in band — see `MCPServer+Call.swift`. The `lost` case
// is new: it is what the call path throws for a transport drop under an
// in-flight request.
//
// **The types are `public`.** A host constructs a `BackoffPolicy` and hands
// it to `MCPServer.connect(via:backoffPolicy:)`, and it catches an
// `MCPServerError` from that call, so both cross the module boundary.

import FoundationModelsExtras
import MCP

/// Configuration for the connect-retry and reconnect backoff of `MCPServer`
/// — see `MCPServer.connect(via:backoffPolicy:)`.
///
/// A failed or timed-out connect attempt is retried with exponential backoff:
/// ``baseDelay`` after the first failure, twice the previous delay after every
/// failure after that, capped at ``maxDelay``, up to ``maxAttempts`` attempts
/// in total, each bounded by ``connectTimeout``. The caller hard-fails only
/// once every attempt is spent. A server reconnects with the same policy it
/// last connected with.
public struct BackoffPolicy: Sendable, Equatable {
    /// How many seconds ``defaultConnectTimeout`` lasts.
    ///
    /// **This value has no measurement.** It came with the port of this type,
    /// and no test of real servers gives it. A slow server that needs more
    /// time to start is not broken. The value is still here because a server
    /// that stays alive and never answers has no other end: the callers of
    /// today wait for the connect, and a connect with no time limit holds them
    /// with no end. A caller that owns its time cancels the task of the
    /// connect in place of this limit.
    private static let defaultConnectTimeoutSeconds = 10

    /// How many milliseconds ``defaultBackoffBaseDelay`` lasts.
    ///
    /// **This value, the 30 seconds of ``defaultBackoffMaxDelay`` and the 5
    /// attempts of ``defaultBackoffMaxAttempts`` have no measurement and no
    /// named source.** They came with the port of this type. They are still
    /// here because a host that gives no policy needs a schedule that ends.
    private static let defaultBackoffBaseDelayMilliseconds = 250

    /// How many seconds ``defaultBackoffMaxDelay`` lasts.
    private static let defaultBackoffMaxDelaySeconds = 30

    /// The default ``connectTimeout`` — see that property. The value has no
    /// measurement: give your own value when you know your server.
    public static let defaultConnectTimeout = Duration.seconds(defaultConnectTimeoutSeconds)

    /// The default ``baseDelay`` — see that property. The value has no
    /// measurement.
    public static let defaultBackoffBaseDelay = Duration.milliseconds(
        defaultBackoffBaseDelayMilliseconds)

    /// The default ``maxDelay`` — see that property. The value has no
    /// measurement.
    public static let defaultBackoffMaxDelay = Duration.seconds(defaultBackoffMaxDelaySeconds)

    /// The default ``maxAttempts`` — see that property. The value has no
    /// measurement.
    public static let defaultBackoffMaxAttempts = 5

    /// The maximum wall-clock time one connect attempt may take before it is
    /// abandoned in favor of the next retry. Defaults to 10 seconds, a value
    /// with no measurement — see ``defaultConnectTimeout``.
    public var connectTimeout: Duration

    /// The delay before the second attempt; every attempt after that doubles
    /// the previous delay, capped at ``maxDelay``. Defaults to 250
    /// milliseconds.
    public var baseDelay: Duration

    /// The maximum delay between attempts, however many attempts failed
    /// before. Defaults to 30 seconds.
    public var maxDelay: Duration

    /// The maximum number of connect attempts before the connect fails with
    /// ``MCPServerError/backoffExhausted(serverName:attempts:lastError:stdioError:reason:)``.
    /// Defaults to 5.
    public var maxAttempts: Int

    /// Creates a backoff policy.
    ///
    /// - Parameters:
    ///   - connectTimeout: The per-attempt timeout. Defaults to 10 seconds.
    ///   - baseDelay: The delay before the second attempt. Defaults to 250
    ///     milliseconds.
    ///   - maxDelay: The delay cap. Defaults to 30 seconds.
    ///   - maxAttempts: The maximum number of attempts. Defaults to 5.
    public init(
        connectTimeout: Duration = BackoffPolicy.defaultConnectTimeout,
        baseDelay: Duration = BackoffPolicy.defaultBackoffBaseDelay,
        maxDelay: Duration = BackoffPolicy.defaultBackoffMaxDelay,
        maxAttempts: Int = BackoffPolicy.defaultBackoffMaxAttempts
    ) {
        self.connectTimeout = connectTimeout
        self.baseDelay = baseDelay
        self.maxDelay = maxDelay
        self.maxAttempts = maxAttempts
    }

    /// The default policy: a 10-second per-attempt timeout, a 250 millisecond
    /// initial backoff that doubles up to a 30-second cap, and 5 attempts.
    public static let `default` = BackoffPolicy()
}

/// A closure that produces a fresh `Transport` on demand, called by
/// `MCPServer` one time per connect attempt — the first attempt, every
/// backoff retry, and every later `MCPServer.reconnect()`.
///
/// This is what makes a reconnect work for a transport like `StdioTransport`,
/// whose two file descriptors belong to a subprocess: the sdk's
/// `StdioTransport` wraps file descriptors and never spawns a process, so a
/// dead stdio server comes back only when something respawns it. A retry of
/// `connect()` on the same, already-dead instance can never succeed for such a
/// transport. A factory closes that gap: for stdio, `StdioServerProcess.respawn`
/// spawns a fresh subprocess on every call.
///
/// A factory makes a NEW transport on each call. No transport of swift-sdk
/// connects again after its `disconnect()`: `HTTPClientTransport`,
/// `StdioTransport` and `InMemoryTransport` refuse that `connect()`. Thus a
/// factory that gives the same such instance again makes the second attempt
/// fail with ``MCPServerError/transportClosed(serverName:underlying:)``. Only a
/// transport of your own that connects again after its disconnect can be given
/// again. When such a transport cannot connect again for a short time, its
/// `connect()` must throw an error that is not `MCPError.connectionClosed`,
/// for example `MCPError.transportError`. The server reads
/// `MCPError.connectionClosed` from an instance that connected before as a
/// closed instance, and does not retry it.
///
/// `MCPServer` never constructs a `Transport` itself outside of this closure.
public typealias TransportFactory = @Sendable () async throws -> any Transport

/// Errors thrown by the own operations of `MCPServer`, distinct from what the
/// wrapped `MCP.Client` or its transport throws.
///
/// **Why the whole type is a `LostRunError`.** The `ToolRun` of
/// FoundationModelsExtras settles a run as `.lost` when the error its tool
/// threw conforms to that marker, and a conformance is per type, never per
/// case. The one case a run can meet is
/// ``lost(serverName:toolName:underlying:)``: `MCPServer.call(name:arguments:)`
/// throws no other case, and answers a server that is not ready in band.
/// Every other case is thrown by a host operation — a connect, a reconnect, a
/// `waitUntilReady()` — outside any run, where no `ToolRun` reads it.
public enum MCPServerError: Error, Sendable, Equatable, LostRunError {
    /// A caller asked for a ready server — `MCPServer.waitUntilReady()` — and
    /// the state can no longer reach `MCPServerState.ready` without a new
    /// connect: it is `faulted` or `disconnected`. Carries the state at the
    /// time of the call for diagnostics.
    case notReady(MCPServerState)

    /// Every attempt of one `MCPServer.connect(via:backoffPolicy:)` call
    /// failed — carries the name of the server, how many attempts were made,
    /// and a human-readable description of the last underlying failure.
    ///
    /// `stdioError` is that last failure as a typed value when a
    /// `StdioServerProcess` threw it, and `nil` for each other failure. Thus a
    /// host identifies a spawn failure, and reads its `errno`, with no parse
    /// of a string.
    ///
    /// `reason` is the cause of that last failure as a typed value: a timeout,
    /// a process that did not start, a connection that ended, a refused
    /// connection, or an error of the protocol.
    case backoffExhausted(
        serverName: String, attempts: Int, lastError: String,
        stdioError: StdioServerProcess.StdioServerProcessError?, reason: ConnectFailureReason)

    /// A `MCPServer.connect(via:backoffPolicy:)` factory call failed with an
    /// error whose `NonRetryableConnectError` conformance answers
    /// `isNonRetryable == true` — a stdio server's absent or non-executable
    /// `command` path, say — a permanent configuration problem, not a flaky
    /// connection. Carries the name of the server and a human-readable
    /// description of the underlying failure.
    ///
    /// Unlike ``backoffExhausted(serverName:attempts:lastError:stdioError:reason:)``, this fires
    /// after exactly one attempt: the connect never retries, and never sleeps
    /// between attempts for, an error classified this way.
    ///
    /// `stdioError` is the underlying failure as a typed value when a
    /// `StdioServerProcess` threw it, and `nil` for each other failure.
    case connectConfigurationFailed(
        serverName: String, underlying: String,
        stdioError: StdioServerProcess.StdioServerProcessError?)

    /// One single connect attempt inside the retry loop of
    /// `MCPServer.connect(via:backoffPolicy:)` exceeded its
    /// ``BackoffPolicy/connectTimeout``.
    case connectAttemptTimedOut

    /// A connect gave a transport instance that connected before, over this
    /// or another server of the process, and that a disconnect closed. That
    /// transport refused to connect again. Carries the name of the server and, as `underlying`,
    /// a text for a person that gives the cause and the fix. Each such refusal
    /// has the same text.
    ///
    /// Each transport of swift-sdk connects one time only:
    /// `HTTPClientTransport`, `StdioTransport` and `InMemoryTransport` refuse
    /// a `connect()` after their `disconnect()`. Thus a retry or a
    /// `MCPServer.reconnect()` over ONE such instance cannot succeed. After
    /// this refusal, the connect makes no other attempt and waits for no
    /// further backoff delay.
    /// To connect again, give `MCPServer.connect(via:)` a ``TransportFactory``
    /// that makes a new transport for each attempt.
    case transportClosed(serverName: String, underlying: String)

    /// `MCPServer.reconnect()` was called on a server that no `connect(via:)`
    /// call ever gave a transport factory to, so there is nothing to
    /// reconnect through.
    case neverConnected

    /// The transport dropped under an in-flight `tools/call` of
    /// `MCPServer.call(name:arguments:)`. The only channel the result was
    /// ever going to arrive on is gone, so the outcome is unknowable — never
    /// a reported failure, and never retried by this package. Carries the
    /// name of the server, the name of the tool the request named, and a
    /// human-readable description of what ended the connection.
    ///
    /// eventplan.md § "Consolidation of the siblings": "A transport drop is
    /// `.lost`." The `ToolRun` of FoundationModelsExtras reads the
    /// `LostRunError` conformance of this type and settles the calling run
    /// that way.
    case lost(serverName: String, toolName: String, underlying: String)
}
