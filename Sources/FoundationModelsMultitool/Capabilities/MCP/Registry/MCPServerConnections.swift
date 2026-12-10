// `MCPServerConnections` — the port through which the `mcpServers` tool and
// endpoint read the live connections of a server in the sessions of the host,
// start a new connect, disconnect a server that the user turned off or moved
// to the Trash, and give the new settings of an edited server. The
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
///
/// No requirement has a default. A disable, a trash and an edit each end a
/// connection that must not stay, and a restore decides if a trashed server
/// connects again. A port that compiles with no implementation of one of them
/// could keep a server connected that the user turned off or trashed, or
/// connected with its old address, program or secret.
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
    /// connection is faulted or disconnected. A server whose settings an
    /// edit took away (see ``edit(_:to:)``) gets no connect: a call of one of
    /// its tools is refused with ``MCPServerDisabledRefusal/editedCode``. The
    /// call does not wait for the connect.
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
    /// the refusal of a disable. A server whose settings a change of a secret
    /// value took away (``secretsChanged(of:)``), on or off, gets no connect:
    /// a call of one of its tools is refused with
    /// ``MCPServerDisabledRefusal/editedCode``.
    ///
    /// - Parameters:
    ///   - server: The name of the server.
    ///   - trashID: The trash id of the restored record.
    ///   - enabled: The switch of the server.
    func restore(_ server: String, trashID: String, enabled: Bool) async

    /// True when the port connects a server with its new settings after
    /// ``edit(_:to:)``; false when an edit can only disconnect the server in
    /// the live sessions, or when the port has no live session.
    var connectsWithNewSettings: Bool { get }

    /// Gives the new settings of one server to each live session that has
    /// it, after a change of its transport (the url, the headers, the
    /// command, the args or the env) or of the value of one of its secrets.
    ///
    /// The call returns when no connection of the server in a live session
    /// uses the old settings, and the port keeps no reference to them, for
    /// example to the old secret. When ``connectsWithNewSettings`` is true,
    /// a server whose `entry` is on connects again with the new settings,
    /// and a later enable of a server that is off connects it with them.
    /// When it is false, the server is disconnected in the live sessions,
    /// a call of one of its tools is refused with
    /// ``MCPServerDisabledRefusal/editedCode``, and a later ``reconnect(_:)``
    /// does not connect it: a new session has it.
    ///
    /// A server of the name that a trash took out of a live session loses
    /// its old settings too, and a later restore of its record does not
    /// connect it: its calls are refused with
    /// ``MCPServerDisabledRefusal/editedCode``, and a new session has it.
    ///
    /// - Parameters:
    ///   - server: The name of the server in the live sessions: its name
    ///     before the change.
    ///   - entry: The server after the change.
    func edit(_ server: String, to entry: MCPServerEntry) async

    /// Tells the port that a secret value of a name changes in the Keychain.
    /// The registry calls it before and after each write, so a restore that
    /// runs while a write waits finds the old settings gone. After the call,
    /// each `keychain:` reference of the name can give the new value. Each
    /// server of the name that a trash took out of a live session loses its
    /// settings, which can hold the old value, and a later restore of its
    /// record does not connect it: a call of one of its tools is refused with
    /// ``MCPServerDisabledRefusal/editedCode``, and a new session has the
    /// server. A server of the name in a live session does not change: an
    /// edit (``edit(_:to:)``) gives it its new settings.
    ///
    /// - Parameter server: The name whose secret values changed.
    func secretsChanged(of server: String) async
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

    /// Does nothing: no session has a connection.
    ///
    /// - Parameters:
    ///   - server: The name of the server.
    ///   - trashID: The trash id of the record of the trash.
    ///   - refusal: The refusal of a later call.
    public func trash(_ server: String, trashID: String, refusing refusal: MCPServerDisabledRefusal) async {}

    /// Does nothing: no session has a connection.
    ///
    /// - Parameters:
    ///   - server: The name of the server.
    ///   - trashID: The trash id of the restored record.
    ///   - enabled: The switch of the server.
    public func restore(_ server: String, trashID: String, enabled: Bool) async {}

    /// False: no session has a connection.
    public var connectsWithNewSettings: Bool {
        false
    }

    /// Does nothing: no session has a connection.
    ///
    /// - Parameters:
    ///   - server: The name of the server.
    ///   - entry: The server after the change.
    public func edit(_ server: String, to entry: MCPServerEntry) async {}

    /// Does nothing: no session has a connection.
    ///
    /// - Parameter server: The name whose secret values changed.
    public func secretsChanged(of server: String) async {}
}
