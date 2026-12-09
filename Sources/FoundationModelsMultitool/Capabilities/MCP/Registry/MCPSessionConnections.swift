// `MCPSessionConnections` — the live `MCPServerConnections` port of a host: the
// connected servers of each running session, which the registry reads and
// switches.
//
// A host makes one of these, gives it to `MCPServerRegistry` as its
// `connections`, attaches the connected servers of each session when the
// session starts, and detaches them when the session ends. Then:
//
// - `show mcp server` and the endpoint give the state of the server in each
//   session;
// - `disable mcp server` disconnects the server in each session: the program
//   of a stdio server ends, the connection of an http server closes, a later
//   call of one of its tools is refused with `MCP_SERVER_DISABLED`, and the
//   `SurfaceRefresher` of the session takes its verbs off the surface at the
//   next submission boundary;
// - `enable mcp server` starts a new connect in each session where the
//   server is faulted or disconnected, and the refresher puts the verbs back.
//
// The port holds the servers and no copy of their state: each read asks the
// server.

import Foundation
import Synchronization
import ULID

/// The connected MCP servers of each running session of a host, as the port
/// that the registry reads and switches.
public final class MCPSessionConnections: MCPServerConnections {
    /// The connected servers of each session.
    private let sessions = Mutex<[ULID: [MCPServer]]>([:])

    /// The subscribers of ``changes()``.
    private let subscribers = Mutex<[UUID: AsyncStream<String>.Continuation]>([:])

    /// Makes a port with no session.
    public init() {}

    /// Attaches the connected servers of one session. The servers replace
    /// the servers that the session had before.
    ///
    /// - Parameters:
    ///   - servers: The servers that the session connected.
    ///   - session: The session.
    public func attach(_ servers: [MCPServer], to session: ULID) {
        let old = sessions.withLock { sessions in sessions.updateValue(servers, forKey: session) ?? [] }
        publish(namesOf: old + servers)
    }

    /// Detaches each server of one session, at the end of the session. The
    /// call does not disconnect the servers: the host closes them, for
    /// example with `MCPServerPool.shutdownAll()`.
    ///
    /// - Parameter session: The session.
    public func detach(session: ULID) {
        let old = sessions.withLock { sessions in sessions.removeValue(forKey: session) ?? [] }
        publish(namesOf: old)
    }

    /// The connections of one server, one for each session that has it, in
    /// the order of the session ids.
    ///
    /// - Parameter server: The name of the server.
    /// - Returns: The connections.
    public func connections(of server: String) async -> [MCPServerConnection] {
        var connections: [MCPServerConnection] = []
        for (session, servers) in attached(named: server) {
            for connected in servers {
                connections.append(MCPServerConnection(sessionID: session, state: await connected.state))
            }
        }
        return connections
    }

    /// The names of the servers whose connections this port changed: an
    /// attach, a detach, the end of a disconnect, and the end of a new
    /// connect. A change of state that a server makes alone, for example a
    /// fault after its transport dropped, gives no name.
    ///
    /// - Returns: A stream of server names. It ends when the subscriber
    ///   stops it.
    public func changes() -> AsyncStream<String> {
        let (stream, continuation) = AsyncStream.makeStream(of: String.self)
        let id = UUID()
        subscribers.withLock { $0[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            _ = self?.subscribers.withLock { $0.removeValue(forKey: id) }
        }
        return stream
    }

    /// Starts a new connect of one server in each session where it is
    /// faulted or disconnected. The call does not wait for the connect. The
    /// end of each connect gives the name of the server on ``changes()``.
    ///
    /// - Parameter server: The name of the server.
    public func reconnect(_ server: String) async {
        for connected in attached(named: server).flatMap(\.servers) {
            switch await connected.state {
            case .faulted, .disconnected:
                Task {
                    // A connect that fails leaves the server faulted, with
                    // the reason in its state, which `connections(of:)` gives.
                    try? await connected.reconnect()
                    self.publish(names: [server])
                }
            case .connecting, .ready:
                continue
            }
        }
    }

    /// Disconnects one server in each session that has it, because the user
    /// turned it off, and returns when each connection is closed (see
    /// `MCPServer.disconnect(refusing:)`).
    ///
    /// - Parameter server: The name of the server.
    public func disconnect(_ server: String) async {
        for connected in attached(named: server).flatMap(\.servers) {
            await connected.disconnect(refusing: MCPServerDisabledRefusal(server: server))
        }
        publish(names: [server])
    }

    /// The servers with a name in each session, in the order of the session
    /// ids. A session with no such server is left out.
    ///
    /// - Parameter name: The name of the server.
    /// - Returns: The session and its servers with the name.
    private func attached(named name: String) -> [(session: ULID, servers: [MCPServer])] {
        sessions.withLock { sessions in
            sessions.sorted { $0.key.ulidString < $1.key.ulidString }.compactMap { session, servers in
                let named = servers.filter { $0.name == name }
                return named.isEmpty ? nil : (session, named)
            }
        }
    }

    /// Gives the distinct name of each server to each subscriber of
    /// ``changes()``.
    ///
    /// - Parameter servers: The servers.
    private func publish(namesOf servers: [MCPServer]) {
        publish(names: servers.map(\.name))
    }

    /// Gives each distinct name to each subscriber of ``changes()``, in the
    /// order of the names.
    ///
    /// - Parameter names: The names.
    private func publish(names: [String]) {
        var seen = Set<String>()
        let distinct = names.filter { seen.insert($0).inserted }
        for continuation in subscribers.withLock({ Array($0.values) }) {
            for name in distinct {
                continuation.yield(name)
            }
        }
    }
}
