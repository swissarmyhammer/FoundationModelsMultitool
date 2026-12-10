import struct Foundation.Data
import MCP
import MCPTestServer
import Testing

/// Tests of the wait of `SendReportingTransport` of the `MCPTestServer`
/// product.
///
/// The wait for the send of a message ends on the first of three events: the
/// send, the close of the transport, or a cancel. The transport closes on the
/// disconnect of the double, on the end of the receive stream of the wrapped
/// transport, or when the reader of the relayed stream stops. Thus a send
/// that never comes makes the test of a consumer fail, and not hang.
///
/// Each test of an event first waits until the wait is stored, thus the test
/// shows that the event ends a wait that waits, and not a wait that ended at
/// once. Each test of a wait that must end at once races that wait against
/// its store, thus a wrong store makes the test fail and not hang. Each test
/// starts a `StatefulHTTPServerTransport` with no client.
/// That transport keeps a notification that comes before a client stream,
/// thus a send returns with no client.
@Suite("SendReportingTransport")
struct SendReportingTransportTests {
    /// The method whose send each test reports.
    private static let reportedMethod = CreateElicitation.name

    /// A method that is not ``reportedMethod``.
    private static let otherMethod = ToolListChangedNotification.name

    /// A JSON-RPC notification of `method`, with no parameters.
    ///
    /// - Parameter method: The method of the notification.
    /// - Returns: The raw bytes of the notification.
    private static func notification(of method: String) -> Data {
        Data(#"{"jsonrpc":"2.0","method":"\#(method)"}"#.utf8)
    }

    /// Makes a connected double over a new server transport.
    ///
    /// - Returns: The double, and the server transport that it wraps.
    /// - Throws: What the connect throws.
    private static func connectedDouble() async throws -> (
        double: SendReportingTransport, serverTransport: StatefulHTTPServerTransport
    ) {
        let serverTransport = StatefulHTTPServerTransport()
        let double = SendReportingTransport(wrapping: serverTransport, reporting: reportedMethod)
        try await double.connect()
        return (double, serverTransport)
    }

    /// Starts a wait for the send on `double`, and returns when the wait is
    /// stored. The test fails at once when the wait ended with no store.
    ///
    /// - Parameter double: The double to wait on.
    /// - Returns: The started wait.
    /// - Throws: When the wait ended before it was stored.
    private static func storedWait(on double: SendReportingTransport) async throws -> EventRace.Watched<Void> {
        let stored = TestGate()
        return try await EventRace.watch(
            { await double.waitUntilSent(afterStoring: { stored.open() }) }, untilOpen: stored,
            orFail: "the wait for a send ended before it waited")
    }

    /// Waits on `double`, and fails the test unless the wait ended at once,
    /// with no store.
    ///
    /// The wait races the gate that its store opens. Thus a wait that is
    /// stored by mistake does not make the test hang: the store ends the
    /// race, a disconnect of `double` then ends the wait, and the test
    /// fails.
    ///
    /// - Parameter double: The double to wait on.
    /// - Throws: When the wait was stored, or when the task is cancelled
    ///   before the first event.
    private static func requireWaitEndsAtOnce(on double: SendReportingTransport) async throws {
        let stored = TestGate()
        let wait = EventRace.watch { await double.waitUntilSent(afterStoring: { stored.open() }) }
        try await EventRace.firstOf({ await wait.waitForEnd() }, or: { try? await stored.wait() })
        let didWait = stored.isOpen
        if didWait {
            await double.disconnect()
        }
        try await wait.task.value
        try #require(!didWait, "the wait for a send waited, and did not end at once")
    }

    @Test("a send of the method ends a wait that waits, and the double reports the send")
    func aSendEndsAWaitThatWaits() async throws {
        let (double, _) = try await Self.connectedDouble()
        let wait = try await Self.storedWait(on: double)
        try await double.send(Self.notification(of: Self.reportedMethod))
        try await wait.task.value
        #expect(await double.hasSent)
        await double.disconnect()
    }

    @Test("a wait after the send of the method ends at once")
    func aWaitAfterTheSendEndsAtOnce() async throws {
        let (double, _) = try await Self.connectedDouble()
        try await double.send(Self.notification(of: Self.reportedMethod))
        try await Self.requireWaitEndsAtOnce(on: double)
        #expect(await double.hasSent)
        await double.disconnect()
    }

    @Test("a send of another method is not a send of the method")
    func aSendOfAnotherMethodIsNotReported() async throws {
        let (double, _) = try await Self.connectedDouble()
        try await double.send(Self.notification(of: Self.otherMethod))
        await double.disconnect()
        try await Self.requireWaitEndsAtOnce(on: double)
        #expect(await !double.hasSent)
    }

    @Test("a disconnect of the double ends a wait that waits")
    func aDisconnectEndsAWaitThatWaits() async throws {
        let (double, _) = try await Self.connectedDouble()
        let wait = try await Self.storedWait(on: double)
        await double.disconnect()
        try await wait.task.value
        #expect(await !double.hasSent)
    }

    @Test("the end of the receive stream of the wrapped transport ends a wait that waits")
    func theEndOfTheReceiveStreamEndsAWaitThatWaits() async throws {
        let (double, serverTransport) = try await Self.connectedDouble()
        let stream = await double.receive()
        let wait = try await Self.storedWait(on: double)
        await serverTransport.disconnect()
        try await wait.task.value
        #expect(await !double.hasSent)
        withExtendedLifetime(stream) {}
    }

    @Test("a stop of the reader of the relayed stream ends a wait that waits")
    func aStopOfTheReaderEndsAWaitThatWaits() async throws {
        let (double, _) = try await Self.connectedDouble()
        let stream = await double.receive()
        let reader = Task {
            for try await _ in stream {}
        }
        let wait = try await Self.storedWait(on: double)
        reader.cancel()
        try await wait.task.value
        #expect(await !double.hasSent)
        await double.disconnect()
    }

    @Test("a cancel of the task of the caller ends a wait that waits")
    func aCancelEndsAWaitThatWaits() async throws {
        let (double, _) = try await Self.connectedDouble()
        let wait = try await Self.storedWait(on: double)
        wait.task.cancel()
        try await wait.task.value
        #expect(await !double.hasSent)
        await double.disconnect()
    }
}
