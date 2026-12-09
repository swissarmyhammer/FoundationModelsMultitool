// `MCPServerConnections` — the port through which the `mcpServers` tool and
// endpoint read the live connections of a server in the sessions of the host,
// start a new connect, and disconnect a server that the user turned off. The
// host supplies it: each session of ACPAgent connects its own servers.
// `MCPSessionConnections` is the live port of this package, to which a host
// attaches the servers of each session. `NoMCPServerConnections` is the port
// of a host with no live session, for example a test or a host that gives no
// port.

import Foundation
import ULID

/// One live connection of an MCP server in one session of the host.
public struct MCPServerConnection: Equatable, Sendable {
    /// The session that has the connection.
    public let sessionID: ULID

    /// The state of the connection.
    public let state: MCPServerState

    /// Makes a connection.
    ///
    /// - Parameters:
    ///   - sessionID: The session that has the connection.
    ///   - state: The state of the connection.
    public init(sessionID: ULID, state: MCPServerState) {
        self.sessionID = sessionID
        self.state = state
    }
}

/// The live connections of the MCP servers in the sessions of the host.
public protocol MCPServerConnections: Sendable {
    /// The connections of one server, one for each live session that has it.
    ///
    /// - Parameter server: The name of the server.
    /// - Returns: The connections.
    func connections(of server: String) async -> [MCPServerConnection]

    /// The names of the servers whose connections change: a new state that
    /// the port sees, a new session that connects the server, or a session
    /// that ends.
    ///
    /// - Returns: A stream of server names.
    func changes() -> AsyncStream<String>

    /// Starts a new connect of one server in each live session where its
    /// connection is faulted or disconnected. The call does not wait for the
    /// connect.
    ///
    /// - Parameter server: The name of the server.
    func reconnect(_ server: String) async

    /// Ends the connection of one server in each live session that has it,
    /// because the user turned the server off or moved it to the Trash.
    ///
    /// The call returns when each connection is closed: the program of a
    /// stdio server ended, and the connection of an http server is closed.
    /// A call of a tool of the server is then refused with `refusal`, and
    /// each session loses the tools of the server at its next submission
    /// boundary.
    ///
    /// - Parameters:
    ///   - server: The name of the server in the live sessions: its name
    ///     before the change.
    ///   - refusal: The refusal of a later call, which names the server by
    ///     its name after the change.
    func disconnect(_ server: String, refusing refusal: MCPServerDisabledRefusal) async

    /// Ends the connection of one server in each live session that has it,
    /// because the user moved the server to the Trash, as
    /// ``disconnect(_:refusing:)`` does. A port that keeps the servers of
    /// each trash connects none of them again until a restore of the same
    /// record (``restore(_:trashID:enabled:)``).
    ///
    /// - Parameters:
    ///   - server: The name of the server in the live sessions.
    ///   - trashID: The trash id of the record of the trash.
    ///   - refusal: The refusal of a later call.
    func trash(_ server: String, trashID: String, refusing refusal: MCPServerDisabledRefusal) async

    /// Puts back the servers that the trash of one record disconnected in the
    /// live sessions, after a restore of that record. A server that is on
    /// starts a new connect, and a server that is off stays disconnected with
    /// the refusal of a disable.
    ///
    /// - Parameters:
    ///   - server: The name of the server.
    ///   - trashID: The trash id of the restored record.
    ///   - enabled: The switch of the server.
    func restore(_ server: String, trashID: String, enabled: Bool) async
}

extension MCPServerConnections {
    /// Disconnects the server as a disable does. A port that keeps no
    /// servers of a trash gets this.
    ///
    /// - Parameters:
    ///   - server: The name of the server in the live sessions.
    ///   - trashID: The trash id of the record of the trash.
    ///   - refusal: The refusal of a later call.
    public func trash(_ server: String, trashID: String, refusing refusal: MCPServerDisabledRefusal) async {
        await disconnect(server, refusing: refusal)
    }

    /// Puts back one server after a restore: a new connect when it is on,
    /// and the disconnect of a disable when it is off. A port that keeps no
    /// servers of a trash gets this.
    ///
    /// - Parameters:
    ///   - server: The name of the server.
    ///   - trashID: The trash id of the restored record.
    ///   - enabled: The switch of the server.
    public func restore(_ server: String, trashID: String, enabled: Bool) async {
        if enabled {
            await reconnect(server)
        } else {
            await disconnect(server, refusing: MCPServerDisabledRefusal(server: server))
        }
    }
}

/// The port of a host with no live session: no connection, no change.
public struct NoMCPServerConnections: MCPServerConnections {
    /// Makes the port.
    public init() {}

    /// Gives no connection.
    ///
    /// - Parameter server: The name of the server.
    /// - Returns: An empty list.
    public func connections(of server: String) async -> [MCPServerConnection] {
        []
    }

    /// Gives a stream that ends at once.
    ///
    /// - Returns: An empty stream.
    public func changes() -> AsyncStream<String> {
        AsyncStream { $0.finish() }
    }

    /// Does nothing: no session has a connection.
    ///
    /// - Parameter server: The name of the server.
    public func reconnect(_ server: String) async {}

    /// Does nothing: no session has a connection.
    ///
    /// - Parameters:
    ///   - server: The name of the server.
    ///   - refusal: The refusal of a later call.
    public func disconnect(_ server: String, refusing refusal: MCPServerDisabledRefusal) async {}
}
