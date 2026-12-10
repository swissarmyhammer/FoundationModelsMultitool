// `DropObservingTransport` — the transport `MCPServer` connects its client
// over: it delegates every operation to the transport the factory built, and
// it reports the end of the receive stream of that transport.
//
// **Why the server watches the transport itself.** swift-sdk 0.12.1's
// `MCP.Client` resumes a pending request in two places only: `disconnect()`
// and `cancelRequest(_:reason:)`. When the transport drops under the client,
// its message loop catches the error of the receive stream, logs it and
// stops, and every pending `tools/call` waits forever. Nothing on the client
// says the connection is gone. This wrapper is where the server learns it:
// the receive stream the client iterates is a mirror of the wrapped one, and
// the task that relays it reports the end of the wrapped stream — finished or
// thrown — to `MCPServer.handleTransportDrop(generation:transportID:)`, which fails every
// in-flight call as `.lost`.
//
// **A disconnect the host asked for is not a drop.** `MCP.Client.disconnect()`
// and the teardown of `MCPServer` call the `disconnect()` of this wrapper, and
// the wrapped stream ends as a result. That end is the host's own doing, and
// it is not reported. It still ends the mirror with an error — see below.
//
// **The close is reported.** When the `disconnect()` of the wrapped transport
// returns, the transport is closed: a stdio transport killed and reaped its
// subprocess. This wrapper then reports the close to
// `MCPServer.closeOpenTransport(_:)`. A connect attempt and `disconnect()`
// of the server wait for that report, and never for the end of the
// `disconnect()` of the client, which can hang on a suspended server-to-client
// handler — see `MCPServer+ClientLifecycle.swift`.
//
// **Every end of the mirror throws.** The message loop of `MCP.Client` is
// `repeat { for try await data in await connection.receive() } while true`. It
// leaves that loop when its task is cancelled, or when the stream ends with a
// THROW, which its `catch` breaks on. A stream that ends with no error sends
// the loop straight back to `receive()`, and the loop then spins hot on one
// cooperative-pool thread until its task is cancelled. After a drop, nothing
// cancels that task: `handleTransportDrop(generation:transportID:)` fails the calls in
// flight and leaves the client where it is. After a disconnect of this
// wrapper, the loop can still run too: the teardown of `MCPServer` stops the
// loop of the client before it calls the `disconnect()` of this wrapper
// itself, but a client whose connect was still on its way can start its loop
// after that stop. So each end throws:
//
// - A drop ends the mirror with the error of the wrapped stream, or with
//   `MCPError.connectionClosed` when the wrapped stream threw nothing.
// - A disconnect of this wrapper ends the mirror with
//   `DropObservingTransport.Disconnected`.
// - Each `receive()` after the end gives a stream that throws the same error
//   at once. The stream of a wrapper that never connected throws too.
//
// **The relay reads one notification before the client.** This wrapper reads
// each frame before it yields the frame to the client. For a
// `notifications/elicitation/complete`, it awaits ``onElicitationComplete``
// first, and it yields the frame after. Thus the frame order stays as the
// server sent it: a drop after the completion reaches the server only after
// the completion did. The swift-sdk client runs each `elicitation/create`
// handler in a task of its own, thus its loop could read this notification
// too; the relay keeps the completion in order with the other frames.
//
// **This wrapper records the facts of the connect.** The error that the client
// throws does not tell the cause. The client decodes two JSON-RPC error codes to
// the errors of a lost connection, and a teardown can end a request before the
// client reads its answer. Thus this wrapper records the error answer and the
// drop itself, before the client gets them, and the attempt reads these facts —
// see `ConnectFailureReason.swift`.
//
// Each attempt has its own wrapper. An error answer of the connect is an answer
// that came through the wrapper of this attempt, after this wrapper sent the
// request with the same id, and before another answer to that request. The
// requests of the connect are `initialize` and each `tools/list` of
// ``MCPServer/discoverAllTools(on:)`` in ``listingToolsOfConnect(_:)``. They
// are in flight one after the other, thus one id is sufficient. These are not
// answers of the connect:
//
// - An answer to a request of an older connect, also over the same transport
//   instance. Its id is not the id of the request in flight, because the SDK
//   makes a random id for each request. With an equal id, an answer that came
//   before the request does not count. An answer with an equal id that comes
//   after the request is the answer, also for the client: nothing on the wire
//   tells the two apart.
// - An answer to another request of this client: the re-list that a
//   `tools/list_changed` starts during the connect.
// - An error with no id, with which a server can refuse a notification.
//
// **This wrapper finds a closed instance.** Before the `connect()` of the wrapped
// transport, this wrapper reads if that instance connected before, over a
// server of the process. Such an instance whose `connect()` throws
// `MCPError.connectionClosed` is closed for good, and this wrapper throws a
// `ClosedTransportRefusal` in place of that error. When the `connect()`
// returns, this wrapper records the instance — see
// `ClosedTransportRefusal.swift`.
//
// **`import Logging` names ONE type, and logs nothing.** The sdk's `Transport`
// protocol requires `var logger: Logging.Logger`, so this actor names the
// type to conform, as `StdioServerProcess.swift` does. It writes nothing
// through it.

import struct Foundation.Data
import class Foundation.JSONDecoder
import Logging
import MCP
import Synchronization

/// A `Transport` that delegates to the transport it wraps and reports the
/// end of that transport's receive stream — see the header of this file.
actor DropObservingTransport: Transport {
    /// The label of the no-op logger of this wrapper.
    private static let loggerLabel = "mcp.transport.drop-observing"

    /// The error the mirror ends with when the wrapped receive stream ended
    /// under a connected client and threw nothing of its own, and the error the
    /// stream of a wrapper that never connected ends with.
    ///
    /// The end has to carry an error, or the message loop of `MCP.Client` spins
    /// — see the header of this file. `MCPError.connectionClosed` is what the
    /// sdk's own `InMemoryTransport` ends a peer's stream with on a
    /// disconnection, and `MCPServer` already reads it as the loss of a call.
    private static let dropError = MCPError.connectionClosed

    /// The error the mirror ends with after a ``disconnect()`` of this
    /// wrapper, and the error each later ``receive()`` stream ends with.
    ///
    /// The host asked for this end, thus it is not a drop, and nothing is
    /// reported. The end still has to carry an error, or the message loop of
    /// `MCP.Client` spins — see the header of this file. A type of its own
    /// keeps this end apart from ``dropError``.
    struct Disconnected: Error {}

    /// The transport every operation delegates to.
    private let wrapped: any Transport

    /// What the relay task calls once the wrapped receive stream ended
    /// without a ``disconnect()`` of this wrapper — the drop report.
    private let onDrop: @Sendable () async -> Void

    /// What ``disconnect()`` calls once the `disconnect()` of the wrapped
    /// transport returned — the report that the transport is closed.
    private let onClose: @Sendable () async -> Void

    /// What the relay task awaits for each
    /// `notifications/elicitation/complete` frame, with the wire
    /// `elicitationId` of the frame, before it yields that frame to the client.
    /// The relay yields no later frame until this call returns, thus the frame
    /// order stays as the server sent it.
    ///
    /// The swift-sdk client runs each request handler in a task of its own,
    /// thus a held `elicitation/create` handler does not stop its loop. This
    /// hook still reads the notification before the loop, so that the
    /// completion is in order with the other frames of the connection.
    private let onElicitationComplete: @Sendable (String) async -> Void

    /// Each instance that connected over a server that writes this record.
    /// The server of this wrapper gives the record of the process. The
    /// wrapper reads it before the `connect()` of the wrapped transport, and
    /// writes it when that `connect()` returned — see
    /// `ClosedTransportRefusal.swift`.
    private let connectedTransports: ConnectedTransportRecord

    /// The mirror of the wrapped receive stream, built by ``connect()``.
    ///
    /// `Transport.receive()` is not `async`, so this actor cannot fetch the
    /// stream of `wrapped` on demand; ``connect()`` fetches it and builds the
    /// mirror, and ``receive()`` returns the mirror.
    private var mirroredReceiveStream: AsyncThrowingStream<Data, Swift.Error>?

    /// The error the mirror ended with, or `nil` while the mirror did not
    /// end. Set by ``end(_:after:)`` before it ends the mirror, and cleared
    /// by ``connect()`` when it builds a new mirror.
    ///
    /// A stream that ended gives no error to a second reader, thus
    /// ``receive()`` gives a new stream that throws this error.
    private var endError: (any Swift.Error)?

    /// Whether ``disconnect()`` ran on this wrapper — read by the relay task
    /// once the wrapped stream ended, to tell the host's disconnect from a
    /// drop.
    private var wasDisconnected = false

    /// What this wrapper saw of the connect: the error answer and the drop.
    struct ConnectFacts {
        /// Whether the connect still runs. Nothing is recorded after it.
        var isConnecting = true

        /// The id of the request of the connect that waits for its answer, or
        /// `nil` when none waits.
        var requestID: MCP.ID?

        /// The error answer to a request of the connect, as the client decodes
        /// it, or `nil` when none came.
        var refusal: MCPError?

        /// Whether the wrapped receive stream ended without a ``disconnect()``
        /// of this wrapper.
        var isDropped = false
    }

    /// The facts of the connect. Each write comes before the client gets the
    /// frame or the end of the stream.
    private let facts = Mutex(ConnectFacts())

    /// What this wrapper saw of the connect until now.
    nonisolated var connectFacts: ConnectFacts {
        facts.withLock { $0 }
    }

    /// Forgets the facts of the connect, and records no more: the server is
    /// ready, and the relay decodes no answer to a tool call.
    nonisolated func endConnect() {
        facts.withLock { $0 = ConnectFacts(isConnecting: false) }
    }

    /// Whether the current task lists the tools for the connect.
    @TaskLocal private static var isListingToolsOfConnect = false

    /// Runs `list`, whose `tools/list` requests are requests of the connect.
    /// Without this, a `tools/list` is the re-list of a
    /// `tools/list_changed`.
    ///
    /// The client sends each request from a task that it makes in the call of
    /// `list`, thus that task has the value too. Its message loop started
    /// before, and does not have it.
    ///
    /// - Parameter list: The paginated round trip of the connect.
    /// - Returns: What `list` returns.
    /// - Throws: What `list` throws.
    static func listingToolsOfConnect<Tools>(
        isolation: isolated (any Actor)? = #isolation, _ list: () async throws -> Tools
    ) async rethrows -> Tools {
        try await $isListingToolsOfConnect.withValue(true, operation: list, isolation: isolation)
    }

    /// The logger of this wrapper — a no-op. `Transport.logger` is a
    /// `nonisolated` requirement that cannot be read off the wrapped
    /// transport (an existential actor reference) without an actor hop.
    nonisolated let logger = Logging.Logger(
        label: DropObservingTransport.loggerLabel,
        factory: { _ in SwiftLogNoOpLogHandler() }
    )

    /// Wraps `wrapped`.
    ///
    /// - Parameters:
    ///   - wrapped: The transport to delegate to.
    ///   - onDrop: Called one time, after the receive stream of `wrapped`
    ///     ended without a ``disconnect()`` of this wrapper.
    ///   - onClose: Called at the end of each ``disconnect()``, once the
    ///     `disconnect()` of the wrapped transport returned. Defaults to no
    ///     report.
    ///   - onElicitationComplete: Awaited with the wire `elicitationId` of
    ///     each `notifications/elicitation/complete` frame, before the relay
    ///     yields that frame. Defaults to no relay.
    ///   - connectedTransports: The record of the server: each instance that
    ///     connected over a server that writes it. `MCPServer` gives the record
    ///     of the process. Defaults to a record of this wrapper only.
    init(
        wrapping wrapped: any Transport,
        onDrop: @escaping @Sendable () async -> Void,
        onClose: @escaping @Sendable () async -> Void = {},
        onElicitationComplete: @escaping @Sendable (String) async -> Void = { _ in },
        connectedTransports: ConnectedTransportRecord = ConnectedTransportRecord()
    ) {
        self.wrapped = wrapped
        self.onDrop = onDrop
        self.onClose = onClose
        self.onElicitationComplete = onElicitationComplete
        self.connectedTransports = connectedTransports
    }

    /// The one close of this wrapper: the `disconnect()` of the wrapped
    /// transport, then the report through ``onClose``. Made by the first
    /// ``disconnect()``; each later ``disconnect()`` waits for the same close.
    private var close: Task<Void, Never>?

    /// Delegates to the wrapped transport, then builds the mirror of its
    /// receive stream for ``receive()``.
    ///
    /// A wrapper that was closed never connects: the teardown of the server
    /// can close it before its client calls this method. When the close comes
    /// while the `connect()` of the wrapped transport runs, and that
    /// `connect()` then succeeds, this method closes the wrapped transport
    /// again and throws. Thus no transport stays open after its close.
    ///
    /// A wrapped instance that connected before, and whose `connect()` now
    /// throws `MCPError.connectionClosed`, is closed for good: this method then
    /// throws a ``ClosedTransportRefusal``.
    ///
    /// - Throws: `MCPError.connectionClosed` when this wrapper was closed; a
    ///   ``ClosedTransportRefusal`` for a closed instance; otherwise what the
    ///   `connect()` of the wrapped transport throws.
    func connect() async throws {
        guard !wasDisconnected else {
            throw Self.dropError
        }
        let connectedBefore = await connectedTransports.hasConnected(wrapped)
        // A `disconnect()` can come during the read of the record.
        guard !wasDisconnected else {
            throw Self.dropError
        }
        do {
            try await wrapped.connect()
        } catch MCPError.connectionClosed where connectedBefore {
            throw ClosedTransportRefusal()
        }
        await connectedTransports.recordConnect(of: wrapped)
        guard !wasDisconnected else {
            await wrapped.disconnect()
            throw Self.dropError
        }
        endError = nil
        mirroredReceiveStream = mirror(await wrapped.receive())
    }

    /// Records the disconnect, so the end of the wrapped stream it causes
    /// is not reported as a drop, delegates to the wrapped transport, and
    /// then reports the close through ``onClose``.
    ///
    /// The client of the attempt and the teardown of the server can both
    /// call this method. The wrapped transport closes one time, and each
    /// call returns once that close ended.
    func disconnect() async {
        wasDisconnected = true
        if close == nil {
            let wrapped = wrapped
            let onClose = onClose
            close = Task {
                await wrapped.disconnect()
                await onClose()
            }
        }
        await close?.value
    }

    /// Delegates to the wrapped transport, while the mirror did not end and
    /// no ``disconnect()`` ran.
    ///
    /// After a drop or a disconnect, no answer can arrive. Thus a send then
    /// throws at once, with the error the mirror ended with. A request that
    /// `MCP.Client` records after its own teardown then fails, and does not
    /// wait with no end.
    ///
    /// - Parameter data: The raw bytes to send.
    /// - Throws: The error the mirror ended with, ``dropError`` after a
    ///   disconnect, or what the `send(_:)` of the wrapped transport throws.
    func send(_ data: Data) async throws {
        if let endError {
            throw endError
        }
        guard !wasDisconnected else {
            throw Self.dropError
        }
        recordRequest(in: data)
        try await wrapped.send(data)
    }

    /// The mirror of the wrapped receive stream, built by the most recent
    /// ``connect()``, while that mirror did not end. Otherwise a stream that
    /// throws at once: the error the mirror ended with, or ``dropError`` when
    /// no `connect()` ran. Each end carries an error for the reason the header
    /// of this file states.
    func receive() -> AsyncThrowingStream<Data, Swift.Error> {
        if endError == nil, let mirroredReceiveStream {
            return mirroredReceiveStream
        }
        let failure = endError ?? Self.dropError
        return AsyncThrowingStream { $0.finish(throwing: failure) }
    }

    /// Builds the stream the client iterates: every element of `inner`, and an
    /// end that ``end(_:after:)`` classifies.
    ///
    /// For a `notifications/elicitation/complete` frame, the relay awaits
    /// ``onElicitationComplete`` before it yields the frame. The client has
    /// no handler for that notification, thus the yield does nothing more.
    ///
    /// - Parameter inner: The receive stream of the wrapped transport.
    /// - Returns: The mirror.
    private func mirror(
        _ inner: AsyncThrowingStream<Data, Swift.Error>
    ) -> AsyncThrowingStream<Data, Swift.Error> {
        let onElicitationComplete = onElicitationComplete
        return AsyncThrowingStream { continuation in
            let relay = Task {
                var failure: (any Swift.Error)?
                do {
                    for try await data in inner {
                        self.recordAnswers(in: data)
                        if let elicitationId = Self.completedElicitationId(in: data) {
                            await onElicitationComplete(elicitationId)
                        }
                        continuation.yield(data)
                    }
                } catch {
                    failure = error
                }
                await self.end(continuation, after: failure)
            }
            continuation.onTermination = { _ in relay.cancel() }
        }
    }

    /// The wire shape of a request or an answer: only the fields that this
    /// wrapper reads.
    private struct MessageFrame: Decodable {
        /// The id of the request. A notification has none.
        let id: MCP.ID?

        /// The method. An answer has none.
        let method: String?

        /// The error of an error answer.
        let error: MCPError?
    }

    /// Records the id of `frame` when the connect still runs and `frame` is a
    /// request of the connect.
    ///
    /// - Parameter frame: One frame that the client sends.
    private nonisolated func recordRequest(in frame: Data) {
        guard connectFacts.isConnecting,
            let message = try? JSONDecoder().decode(MessageFrame.self, from: frame),
            let id = message.id,
            message.method == Initialize.name
                || (message.method == ListTools.name && Self.isListingToolsOfConnect)
        else {
            return
        }
        facts.withLock { facts in
            if facts.isConnecting {
                facts.requestID = id
            }
        }
    }

    /// Records the answer in `frame` to the request of the connect that waits
    /// for it. A batch is an array of answers.
    ///
    /// - Parameter frame: One frame of the wrapped receive stream.
    private nonisolated func recordAnswers(in frame: Data) {
        guard let requestID = connectFacts.requestID else { return }
        let decoder = JSONDecoder()
        let messages =
            (try? decoder.decode(MessageFrame.self, from: frame)).map { [$0] }
            ?? (try? decoder.decode([MessageFrame].self, from: frame)) ?? []
        guard let answer = messages.first(where: { $0.method == nil && $0.id == requestID }) else { return }
        facts.withLock { facts in
            if facts.requestID == requestID {
                facts.requestID = nil
                facts.refusal = answer.error
            }
        }
    }

    /// The wire shape of a `notifications/elicitation/complete` frame: only
    /// the fields that the relay reads.
    private struct CompletionFrame: Decodable {
        /// The method of the frame.
        let method: String

        /// The params of the frame.
        let params: ElicitationCompleteNotification.Parameters
    }

    /// The UTF-8 bytes of the method name of the completion notification. A
    /// frame that does not hold them is not decoded.
    private static let completionMethodBytes = Data(ElicitationCompleteNotification.name.utf8)

    /// The wire `elicitationId` of `frame` when `frame` is one
    /// `notifications/elicitation/complete` notification.
    ///
    /// A frame that does not hold the method name is not decoded, thus the
    /// relay decodes no tool result.
    ///
    /// - Parameter frame: One frame of the wrapped receive stream.
    /// - Returns: The wire id, or `nil` for each other frame.
    static func completedElicitationId(in frame: Data) -> String? {
        guard frame.range(of: completionMethodBytes) != nil,
            let decoded = try? JSONDecoder().decode(CompletionFrame.self, from: frame),
            decoded.method == ElicitationCompleteNotification.name
        else {
            return nil
        }
        return decoded.params.elicitationId
    }

    /// Ends `continuation` and reports a drop — the one place the end of the
    /// wrapped stream is classified.
    ///
    /// When a ``disconnect()`` of this wrapper caused this end, the end
    /// carries ``Disconnected``, and nothing is reported. Otherwise the end is
    /// a drop: it carries what the wrapped stream threw, or ``dropError`` when
    /// the wrapped stream threw nothing, and ``onDrop`` is called. Each end
    /// throws, for the reason the header of this file states.
    ///
    /// The error goes into ``endError``, and a drop goes into
    /// ``connectFacts``, before the mirror ends. Thus a reader that saw the end
    /// and then calls ``receive()`` gets the same error, and an attempt that
    /// the drop ended finds the drop.
    ///
    /// - Parameters:
    ///   - continuation: The continuation of the mirror.
    ///   - failure: What the wrapped stream threw, or `nil` when it ended with
    ///     no error.
    private func end(
        _ continuation: AsyncThrowingStream<Data, Swift.Error>.Continuation,
        after failure: (any Swift.Error)?
    ) async {
        let isDrop = !wasDisconnected
        if isDrop {
            facts.withLock { $0.isDropped = $0.isConnecting }
        }
        let endedWith: any Swift.Error = isDrop ? failure ?? Self.dropError : Disconnected()
        endError = endedWith
        continuation.finish(throwing: endedWith)
        guard isDrop else { return }
        await onDrop()
    }
}
