// `SecondConnectTests` — a second connect over one transport instance
// (card ^t939ret).
//
// A retry and a `reconnect()` of a server that got one transport instance, and
// not a factory, connect that same instance again after its disconnect. Each
// transport of swift-sdk (a8a0126) refuses a `connect()` after its
// `disconnect()` with `MCPError.connectionClosed`. So the second connect must
// end with a typed error, and the process must not stop. Before that version an
// HTTP transport could stop the process with an exception of Foundation, so
// each case runs in a process of its own: a stop fails only that case.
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

    /// Whether an error is a typed error of this package or of swift-sdk.
    ///
    /// - Parameter error: The error.
    /// - Returns: True for an `MCPServerError` and an `MCPError`.
    static func isTyped(_ error: (any Error)?) -> Bool {
        error is MCPServerError || error is MCPError
    }

    @Test("a retry over one HTTP transport instance gives a typed error, and the process does not stop")
    func aRetryOverOneHTTPInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.retryOverOneInstance(of: .http)
            #expect(SecondConnectTests.isTyped(error), "error: \(String(describing: error))")
        }
    }

    @Test("a retry over one stdio transport instance gives a typed error, and the process does not stop")
    func aRetryOverOneStdioInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.retryOverOneInstance(of: .stdio)
            #expect(SecondConnectTests.isTyped(error), "error: \(String(describing: error))")
        }
    }

    @Test("a retry over one in-memory transport instance gives a typed error, and the process does not stop")
    func aRetryOverOneInMemoryInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.retryOverOneInstance(of: .inMemory)
            #expect(SecondConnectTests.isTyped(error), "error: \(String(describing: error))")
        }
    }

    @Test("a reconnect over one HTTP transport instance gives a typed error, and the process does not stop")
    func aReconnectOverOneHTTPInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.reconnectOverOneInstance(of: .http)
            #expect(SecondConnectTests.isTyped(error), "error: \(String(describing: error))")
        }
    }

    @Test("a reconnect over one stdio transport instance gives a typed error, and the process does not stop")
    func aReconnectOverOneStdioInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.reconnectOverOneInstance(of: .stdio)
            #expect(SecondConnectTests.isTyped(error), "error: \(String(describing: error))")
        }
    }

    @Test("a reconnect over one in-memory transport instance gives a typed error, and the process does not stop")
    func aReconnectOverOneInMemoryInstance() async {
        await #expect(processExitsWith: .success) {
            let error = try await SecondConnectTests.reconnectOverOneInstance(of: .inMemory)
            #expect(SecondConnectTests.isTyped(error), "error: \(String(describing: error))")
        }
    }
}
