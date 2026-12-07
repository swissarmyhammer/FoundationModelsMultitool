// `SendReportingTransport` — a transport double for the server end of an HTTP
// loopback, which reports when the server sent a message of one method.
//
// A question of an MCP server is on its way to the client when the `send(_:)`
// of the server transport returned. The sdk gives no sign of that event: the
// server only waits for the answer. A test that must do a step after the
// question went out, and before the client can read it, waits for the gate of
// this double.

import struct Foundation.Data
import Logging
import MCP
import MCPTestServer

/// Wraps the server transport of a `LoopbackHTTPServer`, and opens a gate
/// after the first send of a message of one method.
actor SendReportingTransport: WrappingTransport, HTTPContextProviding {
    /// The server transport that gets each operation.
    private let serverTransport: StatefulHTTPServerTransport

    var wrapped: any Transport { serverTransport }
    var wrappedReceiveStream: AsyncThrowingStream<Data, Swift.Error>?

    /// The method whose first send opens ``sent``.
    private let method: String

    /// The gate that opens after the first send of a message of ``method``.
    private let sent: TestGate

    /// The logger of this double — a no-op.
    nonisolated let logger = SendReportingTransport.noOpLogger(label: "mcp.transport.send-reporting")

    /// Wraps `serverTransport`.
    ///
    /// - Parameters:
    ///   - serverTransport: The server transport that gets each operation.
    ///   - method: The JSON-RPC method of the message to report.
    ///   - sent: The gate to open after the first send of such a message.
    init(wrapping serverTransport: StatefulHTTPServerTransport, reporting method: String, to sent: TestGate) {
        self.serverTransport = serverTransport
        self.method = method
        self.sent = sent
    }

    /// Delegates to the wrapped transport.
    ///
    /// - Throws: What the `connect()` of the wrapped transport throws.
    func connect() async throws {
        try await connectWrapped()
    }

    /// Delegates the send, and then opens ``sent`` when `data` is a message
    /// of ``method``.
    ///
    /// - Parameter data: The raw bytes to send.
    /// - Throws: What the `send(_:)` of the wrapped transport throws.
    func send(_ data: Data) async throws {
        try await wrapped.send(data)
        if data.range(of: Data(method.utf8)) != nil {
            sent.open()
        }
    }

    /// Delegates to the wrapped transport, thus the server sees the same
    /// HTTP context as with no wrapper.
    ///
    /// - Parameter id: The JSON-RPC id of a request of the client.
    /// - Returns: The HTTP request of `id`, or `nil`.
    func httpRequestContext(for id: ID) async -> HTTPRequest? {
        await serverTransport.httpRequestContext(for: id)
    }
}
