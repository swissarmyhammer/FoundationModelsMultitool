// `WireTransport` — a transport whose far end is the test: the test sends each
// frame and ends the connection, thus it fixes the order of the two.

import Foundation
import Logging
import MCP

/// A `Transport` that answers nothing by itself.
///
/// One instance can connect again: each ``connect()`` makes a new receive
/// stream, and the requests of each connect are in one list.
actor WireTransport: Transport {
    /// A request whose send fails.
    struct FailingSend: Sendable {
        /// The index of the request, in the order of arrival.
        let request: Int

        /// The error of the send.
        let error: any Error
    }

    /// The logger of this double — a no-op.
    nonisolated let logger = Logger(label: "mcp.transport.wire", factory: { _ in SwiftLogNoOpLogHandler() })

    /// A gate for each request that the test expects, in the order of arrival.
    nonisolated let requestArrivals: [TestGate]

    /// The request whose send fails, or `nil` when each send succeeds.
    private let failingSend: FailingSend?

    /// The ids of the requests, in the order of arrival.
    private var requestIDs: [MCP.ID] = []

    /// The receive stream of the last ``connect()``.
    private var received = AsyncThrowingStream<Data, any Error>.makeStream()

    /// Makes the double.
    ///
    /// - Parameters:
    ///   - expectedRequests: The number of requests that the test waits for.
    ///   - failingSend: The request whose send fails. Defaults to none.
    init(expectedRequests: Int, failingSend: FailingSend? = nil) {
        requestArrivals = (0..<expectedRequests).map { _ in TestGate() }
        self.failingSend = failingSend
    }

    /// Connects at once, with a new receive stream.
    func connect() async throws {
        received = AsyncThrowingStream<Data, any Error>.makeStream()
    }

    /// Ends the receive stream.
    func disconnect() async {
        finish()
    }

    /// Records a request, and opens its gate. Ignores each other frame.
    ///
    /// - Parameter data: The frame.
    /// - Throws: The error of a send that fails.
    func send(_ data: Data) async throws {
        guard let id = (try? JSONDecoder().decode(AnsweringTransport.Message.self, from: data))?.id else { return }
        let request = requestIDs.count
        requestIDs.append(id)
        if requestArrivals.indices.contains(request) {
            requestArrivals[request].open()
        }
        if let failingSend, failingSend.request == request {
            throw failingSend.error
        }
    }

    /// The receive stream of the last ``connect()``.
    ///
    /// - Returns: The stream.
    func receive() -> AsyncThrowingStream<Data, any Error> {
        received.stream
    }

    /// Sends one frame to the client.
    ///
    /// - Parameter frame: The frame.
    func deliver(_ frame: Data) {
        received.continuation.yield(frame)
    }

    /// Answers a request with an error.
    ///
    /// - Parameters:
    ///   - request: The index of the request.
    ///   - code: The JSON-RPC code.
    ///   - isBatched: Whether the answer is in a batch.
    /// - Throws: An encoding error.
    func refuse(_ request: Int, code: Int, isBatched: Bool = false) throws {
        deliver(try AnsweringTransport.errorFrame(code: code, id: requestIDs[request], isBatched: isBatched))
    }

    /// Answers an `initialize` request with a good result.
    ///
    /// - Parameter request: The index of the request.
    /// - Throws: An encoding error.
    func answerInitialize(_ request: Int) throws {
        deliver(try AnsweringTransport.initializeFrame(id: requestIDs[request]))
    }

    /// Answers a `tools/list` request with no tools.
    ///
    /// - Parameter request: The index of the request.
    /// - Throws: An encoding error.
    func answerToolsList(_ request: Int) throws {
        deliver(
            try JSONEncoder().encode(ListTools.response(id: requestIDs[request], result: ListTools.Result(tools: []))))
    }

    /// Ends the connection: a drop when the server did not close it.
    func finish() {
        received.continuation.finish()
    }
}
