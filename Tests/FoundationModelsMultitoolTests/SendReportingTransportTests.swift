import struct Foundation.Data
import MCP
import MCPTestServer
import Testing

/// Tests of the wait of `SendReportingTransport` of the `MCPTestServer`
/// product.
///
/// The wait for the send of a message ends on the first of three events: the
/// send, the close of the transport (its disconnect, or the end of the
/// receive stream of the wrapped transport), or a cancel. Thus a send that
/// never comes makes the test of a consumer fail, and not hang. Each test
/// here starts a `StatefulHTTPServerTransport` with no client. That transport
/// keeps a notification that comes before a client stream, thus a send
/// returns with no client.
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

    @Test("a send of the method ends the wait, and the double reports the send")
    func aSendOfTheMethodEndsTheWait() async throws {
        let (double, _) = try await Self.connectedDouble()
        try await double.send(Self.notification(of: Self.reportedMethod))
        await double.waitUntilSent()
        #expect(await double.hasSent)
        await double.disconnect()
    }

    @Test("a send of another method is not a send of the method")
    func aSendOfAnotherMethodIsNotReported() async throws {
        let (double, _) = try await Self.connectedDouble()
        try await double.send(Self.notification(of: Self.otherMethod))
        await double.disconnect()
        await double.waitUntilSent()
        #expect(await !double.hasSent)
    }

    @Test("a disconnect ends the wait for a send that did not come")
    func aDisconnectEndsTheWait() async throws {
        let (double, _) = try await Self.connectedDouble()
        let wait = Task { await double.waitUntilSent() }
        await double.disconnect()
        await wait.value
        #expect(await !double.hasSent)
    }

    @Test("the end of the receive stream of the wrapped transport ends the wait")
    func theEndOfTheReceiveStreamEndsTheWait() async throws {
        let (double, serverTransport) = try await Self.connectedDouble()
        let stream = await double.receive()
        await serverTransport.disconnect()
        await double.waitUntilSent()
        #expect(await !double.hasSent)
        withExtendedLifetime(stream) {}
    }
}
