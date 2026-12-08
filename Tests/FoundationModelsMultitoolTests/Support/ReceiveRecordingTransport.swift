// `ReceiveRecordingTransport` — a transport double for the client end, which
// records the `message` of each request of one method that the client
// receives, in the order of its receive stream.
//
// The `Client` of swift-sdk runs the handler of each request of the server in
// a task of its own (swift-sdk c81ddae). Thus two handlers run at the same
// time, and the order in which they start is not the order of their
// requests: a handler that records what it got cannot tell a request that is
// lost from a request whose task did not run yet. The receive stream of the
// client is one ordered stream, and the client reads it in that order. Thus
// a test that must know what reached the client, and in which order, reads
// it here.

import Foundation
import Logging
import MCP

/// Wraps a client transport, and records the `params.message` of each
/// received message of one method before the client reads it.
actor ReceiveRecordingTransport: WrappingTransport {
    /// The key of a JSON-RPC message that names its method.
    private static let methodKey = "method"

    /// The key of a JSON-RPC message that holds its parameters.
    private static let paramsKey = "params"

    /// The key of the parameters that holds the message of a question.
    private static let messageKey = "message"

    let wrapped: any Transport
    var wrappedReceiveStream: AsyncThrowingStream<Data, Swift.Error>?

    /// The method whose messages this double records.
    private let method: String

    /// The `params.message` of each received message of ``method``, in the
    /// order of the receive stream. Each entry is here before the client
    /// reads its message.
    private(set) var messages: [String] = []

    /// The logger of this double — a no-op.
    nonisolated let logger = ReceiveRecordingTransport.noOpLogger(label: "mcp.transport.receive-recording")

    /// Wraps `wrapped`.
    ///
    /// - Parameters:
    ///   - wrapped: The transport that gets each operation.
    ///   - method: The JSON-RPC method of the messages to record.
    init(wrapping wrapped: any Transport, recording method: String) {
        self.wrapped = wrapped
        self.method = method
    }

    /// Delegates to the wrapped transport.
    ///
    /// - Throws: What the `connect()` of the wrapped transport throws.
    func connect() async throws {
        try await connectWrapped()
    }

    /// The receive stream of the wrapped transport, through a relay that
    /// records each message of ``method`` and then gives it on.
    ///
    /// The relay ends when the wrapped stream ends — the disconnect of the
    /// wrapped transport ends it — or when the reader of this stream stops.
    ///
    /// - Returns: The relayed stream, or a finished empty stream when no
    ///   connect succeeded yet.
    func receive() -> AsyncThrowingStream<Data, Swift.Error> {
        guard let upstream = wrappedReceiveStream else {
            return AsyncThrowingStream { $0.finish() }
        }
        let (stream, continuation) = AsyncThrowingStream<Data, Swift.Error>.makeStream()
        let relay = Task {
            do {
                for try await data in upstream {
                    record(data)
                    continuation.yield(data)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in relay.cancel() }
        return stream
    }

    /// Appends the `params.message` of `data` to ``messages`` when `data`
    /// is a message of ``method``.
    ///
    /// - Parameter data: One received message.
    private func record(_ data: Data) {
        guard
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            object[Self.methodKey] as? String == method,
            let message = (object[Self.paramsKey] as? [String: Any])?[Self.messageKey] as? String
        else { return }
        messages.append(message)
    }
}
