// `ConnectFailureReason` — why the last attempt of a connect failed, as a
// typed value.
//
// `MCPServerError.backoffExhausted` gives the last failure as a text for a
// person. A host that must decide on the cause — a timeout, a process that
// ended, a server that refuses — reads this value and parses no text.

import Foundation
import MCP
import System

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

    /// Finds the reason of `error`, the failure of one connect attempt.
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
