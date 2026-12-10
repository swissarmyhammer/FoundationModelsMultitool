// `SendReportingTransport` — a transport double for the server end of an HTTP
// loopback, which reports when the server sent a message of one method.
//
// A question of an MCP server is on its way to the client when the `send(_:)`
// of the server transport returned. The sdk gives no sign of that event: the
// server only waits for the answer. A test that must do a step after the
// question went out, and before the client can read it, waits for the send
// here.
//
// The wait also ends when the transport closes, or when the task of the
// caller is cancelled. A send that does not come, for example after a change
// of the sdk, thus makes the test fail and not hang.
//
// Test support — see the header of `ScriptedServer.swift`. It is public, for
// the unit test target of this package and for the tests of other packages
// (ACPAgent).

import struct Foundation.Data
import Logging
import MCP
import TestConcurrency

/// Wraps the server transport of a ``LoopbackHTTPServer``, and reports the
/// first send of a message of one method.
public actor SendReportingTransport: WrappingTransport, HTTPContextProviding {
    /// The server transport that gets each operation.
    private let serverTransport: StatefulHTTPServerTransport

    /// The transport that gets each operation — the server transport.
    public var wrapped: any Transport { serverTransport }

    /// The receive stream of ``wrapped``, cached by the most recent
    /// successful connect.
    public var wrappedReceiveStream: AsyncThrowingStream<Data, Swift.Error>?

    /// The method whose first send this double reports.
    private let method: String

    /// Whether a send of a message of the method returned.
    public private(set) var hasSent = false

    /// Whether the transport closed: the disconnect of this double, or the
    /// end of the receive stream of the wrapped transport.
    private var isClosed = false

    /// Each caller of ``waitUntilSent()`` that waits for the send.
    private let sendWaiters = WaitList<Void>()

    /// The logger of this double — a no-op.
    public nonisolated let logger = SendReportingTransport.noOpLogger(label: "mcp.transport.send-reporting")

    /// Wraps `serverTransport`.
    ///
    /// - Parameters:
    ///   - serverTransport: The server transport that gets each operation.
    ///   - method: The JSON-RPC method of the message to report.
    public init(wrapping serverTransport: StatefulHTTPServerTransport, reporting method: String) {
        self.serverTransport = serverTransport
        self.method = method
    }

    /// Waits until a send of a message of the method returned.
    ///
    /// Returns at once when ``hasSent`` is already `true`. The wait also
    /// ends on the first of two other events: the transport closed, or the
    /// task of the caller is cancelled. Thus a send that never comes does
    /// not make the wait stay. The caller reads ``hasSent`` when it must
    /// know which event came.
    public func waitUntilSent() async {
        await sendWaiters.wait(for: (), unless: { hasSent || isClosed })
    }

    /// Delegates to the wrapped transport.
    ///
    /// - Throws: What the `connect()` of the wrapped transport throws.
    public func connect() async throws {
        try await connectWrapped()
    }

    /// Delegates the disconnect, and then ends each wait of
    /// ``waitUntilSent()``.
    public func disconnect() async {
        await wrapped.disconnect()
        close()
    }

    /// Delegates the send, and then reports it when `data` is a message of
    /// the method.
    ///
    /// - Parameter data: The raw bytes to send.
    /// - Throws: What the `send(_:)` of the wrapped transport throws. A send
    ///   that throws is not reported.
    public func send(_ data: Data) async throws {
        try await wrapped.send(data)
        guard !hasSent, data.range(of: Data(method.utf8)) != nil else { return }
        hasSent = true
        sendWaiters.resumeAll()
    }

    /// The receive stream of the wrapped transport, through a relay that
    /// ends each wait of ``waitUntilSent()`` when the wrapped stream ends.
    ///
    /// - Returns: The relayed stream, or a finished empty stream when no
    ///   connect succeeded yet.
    public func receive() -> AsyncThrowingStream<Data, Swift.Error> {
        relayWrappedReceive(observing: { _ in }, ending: { await self.close() })
    }

    /// Delegates to the wrapped transport, thus the server sees the same
    /// HTTP context as with no wrapper.
    ///
    /// - Parameter id: The JSON-RPC id of a request of the client.
    /// - Returns: The HTTP request of `id`, or `nil`.
    public func httpRequestContext(for id: ID) async -> HTTPRequest? {
        await serverTransport.httpRequestContext(for: id)
    }

    /// Records that the transport closed, and ends each wait of
    /// ``waitUntilSent()``: no send comes after the close.
    private func close() {
        isClosed = true
        sendWaiters.endAll()
    }
}
