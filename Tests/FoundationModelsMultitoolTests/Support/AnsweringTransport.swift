// `AnsweringTransport` — a transport whose server gives fixed answers: a
// JSON-RPC error, the end of the connection, or no answer.

import Foundation
import Logging
import MCP

/// A `Transport` with no wrapped transport and no scripted server. The bytes of
/// the answer go through the decoder of the MCP client, thus a test sees the
/// error that the client makes from the wire.
actor AnsweringTransport: Transport {
    /// The answer to each request.
    enum Answer: Sendable {
        /// A JSON-RPC error with a code.
        case error(code: Int)

        /// A batch: an array with one JSON-RPC error.
        case batchedError(code: Int)

        /// The end of the receive stream.
        case drop

        /// No answer.
        case silence

        /// A result for `initialize`, a JSON-RPC error with no id for each
        /// notification, and the end of the receive stream for each other
        /// request.
        case dropAfterInitialize(notificationErrorCode: Int)
    }

    /// The message of each error answer.
    static let errorMessage = "no"

    /// A request or a notification: only the fields that this double reads.
    struct Message: Decodable {
        /// The id of the request. A notification has none.
        let id: MCP.ID?

        /// The method.
        let method: String
    }

    /// An error answer.
    private struct ErrorAnswer: Encodable {
        /// The error of the answer.
        struct Failure: Encodable {
            /// The JSON-RPC code.
            let code: Int

            /// The message.
            let message: String
        }

        /// The version of the protocol.
        let jsonrpc = "2.0"

        /// The id of the request, or `nil` for an error with no request.
        let id: MCP.ID?

        /// The error.
        let error: Failure
    }

    /// The logger of this double — a no-op.
    nonisolated let logger = Logger(label: "mcp.transport.answering", factory: { _ in SwiftLogNoOpLogHandler() })

    /// The gate that the first request opens, after its answer.
    nonisolated let requestArrival = TestGate()

    /// Whether ``disconnect()`` was called.
    private(set) var isClosed = false

    /// The answer to each request.
    private let answer: Answer

    /// The receive stream and its continuation.
    private let received = AsyncThrowingStream<Data, Swift.Error>.makeStream()

    /// Makes the double.
    ///
    /// - Parameter answer: The answer to each request.
    init(answer: Answer) {
        self.answer = answer
    }

    /// Connects at once.
    func connect() async throws {}

    /// Ends the receive stream.
    func disconnect() async {
        isClosed = true
        received.continuation.finish()
    }

    /// Gives the answer to a request or a notification.
    ///
    /// - Parameter data: The frame.
    /// - Throws: An encoding error.
    func send(_ data: Data) async throws {
        let message = try JSONDecoder().decode(Message.self, from: data)
        guard let id = message.id else {
            if case .dropAfterInitialize(let code) = answer {
                received.continuation.yield(try Self.errorFrame(code: code, id: nil))
            }
            return
        }
        defer { requestArrival.open() }
        switch answer {
        case .silence:
            break
        case .drop:
            received.continuation.finish()
        case .error(let code):
            received.continuation.yield(try Self.errorFrame(code: code, id: id))
        case .batchedError(let code):
            received.continuation.yield(try Self.errorFrame(code: code, id: id, isBatched: true))
        case .dropAfterInitialize:
            guard message.method == Initialize.name else {
                received.continuation.finish()
                return
            }
            received.continuation.yield(try Self.initializeFrame(id: id))
        }
    }

    /// The bytes of an error answer.
    ///
    /// - Parameters:
    ///   - code: The JSON-RPC code.
    ///   - id: The id of the request, or `nil`.
    ///   - isBatched: Whether the answer is the one element of a batch.
    /// - Returns: The frame.
    /// - Throws: An encoding error.
    static func errorFrame(code: Int, id: MCP.ID?, isBatched: Bool = false) throws -> Data {
        let answer = ErrorAnswer(id: id, error: ErrorAnswer.Failure(code: code, message: errorMessage))
        return isBatched ? try JSONEncoder().encode([answer]) : try JSONEncoder().encode(answer)
    }

    /// The bytes of a good answer to `initialize`.
    ///
    /// - Parameter id: The id of the request.
    /// - Returns: The frame.
    /// - Throws: An encoding error.
    static func initializeFrame(id: MCP.ID) throws -> Data {
        try JSONEncoder().encode(
            Initialize.response(
                id: id,
                result: Initialize.Result(
                    protocolVersion: Version.latest, capabilities: Server.Capabilities(tools: .init()),
                    serverInfo: Server.Info(name: "answering-server", version: "1"))))
    }

    /// The receive stream.
    ///
    /// - Returns: The stream.
    func receive() -> AsyncThrowingStream<Data, Swift.Error> {
        received.stream
    }
}
