// `WrappingTransport` — the delegation that each transport double shares.
//
// The source of these doubles (`GatedConnectTransport`,
// `GatedDisconnectTransport` and `DisposableSpyTransport` of
// `../FoundationModelsMCP/Tests/FoundationModelsMCPTests/Support/`) carried
// the same `send`, `disconnect` and `receive` delegation, and the same cached
// receive stream, three times. Here the delegation stands one time, in an
// `Actor`-constrained protocol extension, so each method runs on the isolation
// of the conforming double. A double overrides the one operation it scripts.
//
// Test support — see the header of `ScriptedServer.swift`. The protocol is
// public, because the unit test target of this package and the tests of other
// packages (ACPAgent) write their own doubles over it. `SendReportingTransport`
// and `ReceiveRecordingTransport` of this target conform to it too.
//
// **`import Logging` names ONE type, and logs nothing.** The sdk's `Transport`
// protocol requires `var logger: Logging.Logger`, so a double names the type
// to conform. This target declares no `swift-log` product; the transitive one
// the sdk brings satisfies the import — see `mcpPackage` in `Package.swift`.

import struct Foundation.Data
import Logging
import MCP

/// A transport double that wraps a real, connectible transport and delegates
/// every operation it does not script to it.
///
/// `Transport.receive()` is not `async`, so a wrapper cannot cross into the
/// wrapped actor inside `receive()`. ``connectWrapped()`` fetches and caches
/// the receive stream of the wrapped transport right after it delegates the
/// connect, which mirrors how every real caller sequences `connect()` before
/// `receive()`, and ``receive()`` returns the cached stream.
public protocol WrappingTransport: Actor, Transport {
    /// The transport every unscripted operation delegates to.
    var wrapped: any Transport { get }

    /// The receive stream of ``wrapped``, cached by the most recent
    /// successful ``connectWrapped()``.
    var wrappedReceiveStream: AsyncThrowingStream<Data, Swift.Error>? { get set }
}

extension WrappingTransport {
    /// Delegates the connect to the wrapped transport and caches its receive
    /// stream for ``receive()``.
    ///
    /// - Throws: What the `connect()` of the wrapped transport throws.
    public func connectWrapped() async throws {
        try await wrapped.connect()
        wrappedReceiveStream = await wrapped.receive()
    }

    /// Delegates the disconnect to the wrapped transport.
    public func disconnect() async {
        await wrapped.disconnect()
    }

    /// Delegates the send to the wrapped transport.
    ///
    /// - Parameter data: The raw bytes to send.
    /// - Throws: What the `send(_:)` of the wrapped transport throws.
    public func send(_ data: Data) async throws {
        try await wrapped.send(data)
    }

    /// Returns the receive stream of the wrapped transport, cached by the
    /// most recent successful ``connectWrapped()``.
    ///
    /// - Returns: The cached stream, or a finished empty stream when no
    ///   connect succeeded yet.
    public func receive() -> AsyncThrowingStream<Data, Swift.Error> {
        guard let wrappedReceiveStream else {
            return AsyncThrowingStream { $0.finish() }
        }
        return wrappedReceiveStream
    }

    /// A no-op logger for a double — `Transport.logger` is a `nonisolated`
    /// requirement that cannot be read off the wrapped transport (an
    /// existential actor reference) without an actor hop.
    ///
    /// - Parameter label: The label of the logger.
    /// - Returns: A logger that writes nothing.
    public static func noOpLogger(label: String) -> Logger {
        Logger(label: label, factory: { _ in SwiftLogNoOpLogHandler() })
    }

    /// The receive stream of the wrapped transport, through a relay that
    /// gives each message to `observe` and then gives it on.
    ///
    /// The relay ends on the first of two events: the wrapped stream ends —
    /// the disconnect of the wrapped transport ends it — or the reader of
    /// this stream stops. In each case the relay then calls `end`. Thus a
    /// double that must know of the close of the wrapped transport knows of
    /// it, also when a caller disconnects the wrapped transport and not the
    /// double.
    ///
    /// - Parameters:
    ///   - observe: Gets each message, before the reader of the stream gets
    ///     it.
    ///   - end: Called one time, after the relay ended.
    /// - Returns: The relayed stream, or a finished empty stream when no
    ///   connect succeeded yet. That stream calls neither closure.
    func relayWrappedReceive(
        observing observe: @escaping @Sendable (Data) async -> Void,
        ending end: @escaping @Sendable () async -> Void
    ) -> AsyncThrowingStream<Data, Swift.Error> {
        guard let upstream = wrappedReceiveStream else {
            return AsyncThrowingStream { $0.finish() }
        }
        let (stream, continuation) = AsyncThrowingStream<Data, Swift.Error>.makeStream()
        let relay = Task {
            do {
                for try await data in upstream {
                    await observe(data)
                    continuation.yield(data)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
            await end()
        }
        continuation.onTermination = { _ in relay.cancel() }
        return stream
    }
}
