// `SecondConnectTests` — a second connect over one transport instance
// (card ^t939ret).
//
// A retry and a `reconnect()` of a server that got one transport instance, and
// not a factory, connect that same instance again after its disconnect. Each
// transport of swift-sdk (a8a0126) refuses a `connect()` after its
// `disconnect()` with `MCPError.connectionClosed`. So the second connect must
// end with `MCPServerError.transportClosed` at once, and the process must not
// stop. Before that version an HTTP transport could stop the process with an
// exception of Foundation, so each case over a kind of transport runs in a
// process of its own: a stop fails only that case.
//
// The other cases use only the in-memory transport, which cannot stop the
// process. They run in the test process. They read the attempts and the delays
// of a retry, a connect with no retry, an instance that connected before
// another, and an attempt that connected its instance and then failed.
//
// The clocks of `MCPTestSupport.makeServer` hold the time limit of an attempt
// closed and end each delay at once, so no case depends on time.

import Foundation
import MCP
import MCPTestServer
import System
import Testing

@testable import FoundationModelsMultitool

/// The tests of a second connect over one transport instance.
///
/// The suite has a time limit of one minute, the limit of the other suites
/// that have one: a case whose connect does not end fails at the limit and
/// does not hang.
@Suite("SecondConnectTests", .timeLimit(.minutes(1)))
struct SecondConnectTests {
    /// The name of the server of each case.
    static let serverName = "second-connect"

    /// A policy with a retry: the second attempt connects the same instance.
    static let twoAttempts = BackoffPolicy(maxAttempts: 2)

    /// A policy with two retries: more attempts than the instance can use.
    static let threeAttempts = BackoffPolicy(maxAttempts: 3)

    /// The version of the server that refuses `initialize`.
    static let refusingServerVersion = "1.0.0"

    /// The error of each second connect over one closed instance.
    static let transportClosed = MCPServerError.transportClosed(
        serverName: serverName, underlying: ClosedTransportRefusal().description)

    /// The kinds of transport of swift-sdk that a host can give as one instance.
    enum Kind {
        /// `HTTPClientTransport` at a loopback server.
        case http

        /// `StdioTransport` over two pipes.
        case stdio

        /// One end of an `InMemoryTransport` pair.
        case inMemory
    }

    /// The scripted server of a case and the client transport of one kind,
    /// connected to it.
    ///
    /// The HTTP and the in-memory transport come from
    /// `MCPTestSupport.clientTransport(serving:over:)`. The `disconnect()` of
    /// the HTTP transport stops its `LoopbackHTTPServer`, thus the first
    /// disconnect of each case stops it. `MCPTransportKind` has no stdio
    /// kind, thus the stdio case makes its own two pipes.
    ///
    /// - Parameter kind: The kind of the transport.
    /// - Returns: The server, which the caller keeps alive, and the transport.
    /// - Throws: What the start of the server throws.
    static func transport(of kind: Kind) async throws -> (ScriptedServer, any Transport) {
        let scripted = ScriptedServer()
        switch kind {
        case .http:
            return (scripted, try await MCPTestSupport.clientTransport(serving: scripted, over: .http))
        case .stdio:
            let toServer = try FileDescriptor.pipe()
            let toClient = try FileDescriptor.pipe()
            try await scripted.start(transport: StdioTransport(input: toServer.readEnd, output: toClient.writeEnd))
            return (scripted, StdioTransport(input: toClient.readEnd, output: toServer.writeEnd))
        case .inMemory:
            return (scripted, try await MCPTestSupport.clientTransport(serving: scripted, over: .inMemory))
        }
    }

    /// Connects a server over one instance, and then connects it again with a
    /// retry over that instance.
    ///
    /// - Parameter kind: The kind of the transport.
    /// - Returns: The error of the second connect, or `nil` when it succeeded.
    /// - Throws: What the first connect throws.
    static func retryOverOneInstance(of kind: Kind) async throws -> (any Error)? {
        let (scripted, transport) = try await transport(of: kind)
        let server = MCPTestSupport.makeServer(name: serverName)
        try await server.connect(via: transport)
        await server.disconnect()
        defer { withExtendedLifetime(scripted) {} }
        do {
            try await server.connect(via: transport, backoffPolicy: twoAttempts)
            return nil
        } catch {
            return error
        }
    }

    /// Connects a server over one instance, and then calls `reconnect()`.
    ///
    /// - Parameter kind: The kind of the transport.
    /// - Returns: The error of the reconnect, or `nil` when it succeeded.
    /// - Throws: What the first connect throws.
    static func reconnectOverOneInstance(of kind: Kind) async throws -> (any Error)? {
        let (scripted, transport) = try await transport(of: kind)
        let server = MCPTestSupport.makeServer(name: serverName)
        try await server.connect(via: transport)
        defer { withExtendedLifetime(scripted) {} }
        do {
            try await server.reconnect()
            return nil
        } catch {
            return error
        }
    }

    /// Whether an error is the refusal of a closed transport instance, for
    /// the server of each case.
    ///
    /// - Parameter error: The error.
    /// - Returns: True for ``transportClosed``.
    static func isTransportClosed(_ error: (any Error)?) -> Bool {
        error as? MCPServerError == transportClosed
    }

    /// An sdk `Server` that refuses `initialize` with an error answer, and
    /// the client end of an in-memory pair to it. The client end connects
    /// before the refusal, thus the attempt fails after its instance
    /// connected.
    ///
    /// - Returns: The server, which the caller keeps alive, and the client end.
    /// - Throws: What the start of the server throws.
    static func refusingInitialize() async throws -> (MCP.Server, any Transport) {
        let (clientEnd, serverEnd) = await InMemoryTransport.createConnectedPair()
        let server = MCP.Server(name: serverName, version: refusingServerVersion)
        try await server.start(transport: serverEnd) { _, _ in
            throw MCPError.invalidRequest(nil)
        }
        return (server, clientEnd)
    }

    @Test("a retry over one HTTP transport instance gives transportClosed, and the process does not stop")
    func aRetryOverOneHTTPInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.retryOverOneInstance(of: .http)
            #expect(SecondConnectTests.isTransportClosed(error), "error: \(String(describing: error))")
        }
    }

    @Test("a retry over one stdio transport instance gives transportClosed, and the process does not stop")
    func aRetryOverOneStdioInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.retryOverOneInstance(of: .stdio)
            #expect(SecondConnectTests.isTransportClosed(error), "error: \(String(describing: error))")
        }
    }

    @Test("a retry over one in-memory transport instance gives transportClosed, and the process does not stop")
    func aRetryOverOneInMemoryInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.retryOverOneInstance(of: .inMemory)
            #expect(SecondConnectTests.isTransportClosed(error), "error: \(String(describing: error))")
        }
    }

    @Test("a reconnect over one HTTP transport instance gives transportClosed, and the process does not stop")
    func aReconnectOverOneHTTPInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.reconnectOverOneInstance(of: .http)
            #expect(SecondConnectTests.isTransportClosed(error), "error: \(String(describing: error))")
        }
    }

    @Test("a reconnect over one stdio transport instance gives transportClosed, and the process does not stop")
    func aReconnectOverOneStdioInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.reconnectOverOneInstance(of: .stdio)
            #expect(SecondConnectTests.isTransportClosed(error), "error: \(String(describing: error))")
        }
    }

    @Test("a reconnect over one in-memory transport instance gives transportClosed, and the process does not stop")
    func aReconnectOverOneInMemoryInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.reconnectOverOneInstance(of: .inMemory)
            #expect(SecondConnectTests.isTransportClosed(error), "error: \(String(describing: error))")
        }
    }

    @Test("a retry over one closed in-memory instance makes no second attempt")
    func aRetryOverOneClosedInstanceMakesNoSecondAttempt() async throws {
        let (scripted, transport) = try await SecondConnectTests.transport(of: .inMemory)
        let server = MCPTestSupport.makeServer(name: SecondConnectTests.serverName)
        try await server.connect(via: transport)
        await server.disconnect()
        let attempts = CallCounter()

        await #expect(throws: SecondConnectTests.transportClosed) {
            try await server.connect(
                via: {
                    attempts.increment()
                    return transport
                }, backoffPolicy: SecondConnectTests.twoAttempts)
        }

        #expect(attempts.count == 1)
        withExtendedLifetime(scripted) {}
    }

    @Test("a retry over one closed in-memory instance waits for no delay")
    func aRetryOverOneClosedInstanceWaitsForNoDelay() async throws {
        let (scripted, transport) = try await SecondConnectTests.transport(of: .inMemory)
        let clock = ManualClock()
        let server = MCPTestSupport.makeServer(name: SecondConnectTests.serverName, clock: clock)
        try await server.connect(via: transport)
        await server.disconnect()

        await #expect(throws: SecondConnectTests.transportClosed) {
            try await server.connect(via: transport, backoffPolicy: SecondConnectTests.twoAttempts)
        }

        #expect(clock.recordedSleeps.isEmpty)
        withExtendedLifetime(scripted) {}
    }

    @Test("a second connect with no retry over one closed in-memory instance gives transportClosed")
    func aSecondConnectWithNoRetryGivesTransportClosed() async throws {
        let (scripted, transport) = try await SecondConnectTests.transport(of: .inMemory)
        let server = MCPTestSupport.makeServer(name: SecondConnectTests.serverName)
        try await server.connect(via: transport)
        await server.disconnect()

        await #expect(throws: SecondConnectTests.transportClosed) {
            try await server.connect(via: transport)
        }

        withExtendedLifetime(scripted) {}
    }

    @Test("an instance that connected before another instance still gives transportClosed")
    func anInstanceThatConnectedBeforeAnotherGivesTransportClosed() async throws {
        let (firstScripted, first) = try await SecondConnectTests.transport(of: .inMemory)
        let (secondScripted, second) = try await SecondConnectTests.transport(of: .inMemory)
        let server = MCPTestSupport.makeServer(name: SecondConnectTests.serverName)
        try await server.connect(via: first)
        await server.disconnect()
        try await server.connect(via: second)
        await server.disconnect()

        await #expect(throws: SecondConnectTests.transportClosed) {
            try await server.connect(via: first)
        }

        withExtendedLifetime((firstScripted, secondScripted)) {}
    }

    @Test("an attempt that connected its instance and then failed makes the retry give transportClosed")
    func anAttemptThatConnectedAndFailedMakesTheRetryGiveTransportClosed() async throws {
        let (refusing, transport) = try await SecondConnectTests.refusingInitialize()
        let clock = ManualClock()
        let server = MCPTestSupport.makeServer(name: SecondConnectTests.serverName, clock: clock)

        await #expect(throws: SecondConnectTests.transportClosed) {
            try await server.connect(via: transport, backoffPolicy: SecondConnectTests.threeAttempts)
        }

        #expect(clock.recordedSleeps.count == 1)
        #expect(await server.state == .faulted(ClosedTransportRefusal().description))
        withExtendedLifetime(refusing) {}
    }
}
