// `ConnectFailureReason` — why the last attempt of a connect failed, as a
// typed value.
//
// `MCPServerError.backoffExhausted` gives the last failure as a text for a
// person. A host that must decide on the cause — a timeout, a process that
// ended, a server that refuses — reads this value and parses no text.
//
// **The facts of the wire decide, and then the thrown error.** The error that
// the client throws does not always tell the cause:
//
// - The decoder of `MCPError` in swift-sdk 0.12.1 (`Base/Error.swift`,
//   `init(from:)`) makes `.connectionClosed` from the JSON-RPC code -32000, and
//   `.transportError` from the code -32001. Such an error is the same as the
//   error of a connection that ended.
// - A drop tears the client down, and each request then throws the code -32603,
//   also when its answer is on its way to the client.
//
// Thus the `DropObservingTransport` of the attempt records the facts, and the
// cause is the first of these that exists, for each order of the events:
//
// 1. An error answer to a request of this connect. That file defines it.
// 2. A drop of the transport.
// 3. What the attempt threw, or the time limit of the attempt.

import Foundation
import MCP
import System

/// The failure of one connect attempt, with its typed reason. The connect
/// takes it apart again: a host never gets this type.
struct ConnectAttemptFailure: Error {
    /// The cause: the error answer, the drop, or what the factory, the
    /// transport or the client threw.
    let error: any Error

    /// Why the attempt failed.
    let reason: ConnectFailureReason

    /// Makes the failure of an attempt. The header of this file gives the rule.
    ///
    /// - Parameters:
    ///   - thrown: What the attempt threw, or the error of its time limit.
    ///   - facts: What the transport of the attempt saw, or `nil` when the
    ///     attempt has no transport.
    init(_ thrown: any Error, facts: DropObservingTransport.ConnectFacts?) {
        if let refusal = facts?.refusal {
            error = refusal
            reason = .protocolError(code: refusal.code)
        } else {
            error = facts?.isDropped == true ? MCPError.connectionClosed : thrown
            reason = ConnectFailureReason(of: error)
        }
    }

    /// The failure of an attempt from what the wait for the attempt threw.
    ///
    /// - Parameter thrown: A ``ConnectAttemptFailure``, or a cancel.
    init(thrown: any Error) {
        self = thrown as? ConnectAttemptFailure ?? ConnectAttemptFailure(thrown, facts: nil)
    }
}

/// Why the last attempt of an `MCPServer.connect(via:backoffPolicy:)` call
/// failed — see
/// ``MCPServerError/backoffExhausted(serverName:attempts:lastError:stdioError:reason:)``.
public enum ConnectFailureReason: Sendable, Equatable {
    /// The attempt took longer than ``BackoffPolicy/connectTimeout``, or the
    /// transport itself gave a timeout.
    case timedOut

    /// `StdioServerProcess` could not start the process of the server. The
    /// `stdioError` of the error gives the cause.
    case processNotStarted

    /// The far end closed the connection before the server was ready: the
    /// process of a stdio server ended, or the peer of another transport
    /// went away.
    case connectionEnded

    /// No server listens at the address: the host refused the connection.
    case connectionRefused

    /// The connection was there, and the server or the MCP client gave an
    /// error of the protocol, with this JSON-RPC code. An HTTP transport
    /// also gives an HTTP error status this way, with the code of an internal
    /// error.
    case protocolError(code: Int)

    /// Each other cause. The `lastError` of the error describes it.
    case other

    /// Finds the reason of `error`, the failure of one connect attempt in
    /// which the server gave no error answer.
    ///
    /// - Parameter error: What the attempt threw.
    init(of error: any Error) {
        switch error {
        case MCPServerError.connectAttemptTimedOut:
            self = .timedOut
        case is StdioServerProcess.StdioServerProcessError:
            self = .processNotStarted
        case let error as MCPError:
            self.init(ofMCPError: error)
        case let error as URLError:
            self = Self.reasonsOfURLErrors[error.code] ?? .other
        case let error as Errno:
            self = Self.reasonsOfSystemErrors[error] ?? .other
        default:
            self = .other
        }
    }

    /// Finds the reason of an error of the MCP client or of its transport.
    ///
    /// - Parameter error: The error.
    private init(ofMCPError error: MCPError) {
        switch error {
        case .connectionClosed:
            self = .connectionEnded
        case .transportError(let underlying):
            self.init(of: underlying)
        case .parseError, .invalidRequest, .methodNotFound, .invalidParams, .internalError, .serverError,
            .urlElicitationRequired:
            self = .protocolError(code: error.code)
        }
    }

    /// The reason of each URL loading error that has one: the errors of an
    /// HTTP transport.
    private static let reasonsOfURLErrors: [URLError.Code: ConnectFailureReason] = [
        .timedOut: .timedOut,
        .networkConnectionLost: .connectionEnded,
        .cannotConnectToHost: .connectionRefused,
    ]

    /// The reason of each system error that has one: the errors of a
    /// transport over a file descriptor. A write to a process that ended
    /// gives a broken pipe.
    private static let reasonsOfSystemErrors: [Errno: ConnectFailureReason] = [
        .timedOut: .timedOut,
        .brokenPipe: .connectionEnded,
        .connectionReset: .connectionEnded,
        .socketNotConnected: .connectionEnded,
        .connectionRefused: .connectionRefused,
    ]
}
