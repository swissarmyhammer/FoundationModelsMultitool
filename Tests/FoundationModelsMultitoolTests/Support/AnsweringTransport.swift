// `AnsweringTransport` — a transport whose server gives one fixed answer to each
// request: a JSON-RPC error, or the end of the connection.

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

        /// The end of the receive stream.
        case drop
    }

    /// The message of each error answer.
    static let errorMessage = "no"

    /// A request: only the field that this double reads.
    private struct Request: Decodable {
        /// The id of the request.
        let id: MCP.ID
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

        /// The id of the request.
        let id: MCP.ID

        /// The error.
        let error: Failure
    }

    /// The logger of this double — a no-op.
    nonisolated let logger = Logger(label: "mcp.transport.answering", factory: { _ in SwiftLogNoOpLogHandler() })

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
        received.continuation.finish()
    }

    /// Gives the answer to a request. A notification gets none.
    ///
    /// - Parameter data: The frame.
    /// - Throws: An encoding error.
    func send(_ data: Data) async throws {
        guard let request = try? JSONDecoder().decode(Request.self, from: data) else { return }
        switch answer {
        case .drop:
            received.continuation.finish()
        case .error(let code):
            let failure = ErrorAnswer.Failure(code: code, message: Self.errorMessage)
            received.continuation.yield(try JSONEncoder().encode(ErrorAnswer(id: request.id, error: failure)))
        }
    }

    /// The receive stream.
    ///
    /// - Returns: The stream.
    func receive() -> AsyncThrowingStream<Data, Swift.Error> {
        received.stream
    }
}
