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
// - `trash mcp server` disconnects the server in the same way, and a later
//   call is refused with `MCP_SERVER_TRASHED`. The port marks the server: no
//   new connect connects it again, also when a new server gets its name,
//   until a restore of the same record of the Trash takes the mark off;
// - `enable mcp server`, and `restore mcp server` of a server that is on,
//   start a new connect in each session where the server is faulted or
//   disconnected, and the refresher puts the verbs back. A server whose
//   settings an edit took away gets no connect: its calls are refused with
//   `MCP_SERVER_EDITED`;
// - an edit of the transport or of a secret of a server gives each session
//   its new settings, through the maker of the host
//   (`init(logger:transports:)`): a server that is on connects again with
//   them, and a server that is off connects with them at its enable. With no
//   maker, the edit disconnects the server, a later call is refused with
//   `MCP_SERVER_EDITED`, and a new session has the server. No connection,
//   and no reference of the port, keeps the old settings;
// - a new secret value of a name takes the settings away from each trashed
//   server of the name, which can hold the old value: a restore of its
//   record does not connect it, and its calls are refused with
//   `MCP_SERVER_EDITED`.
//
// The port holds the servers and no copy of their state: each read asks the
// server. It keeps the task of each new connect, so that a disable and the
// detach of a session first end that connect: a connect that an enable
// started never runs after a later disable, or after the end of its session.

import Foundation
import Logging
import Synchronization
import ULID

/// The connected MCP servers of each running session of a host, as the port
/// that the registry reads and switches.
public final class MCPSessionConnections: MCPServerConnections {
    /// Makes the transport factory of a server from its entry: the factory
    /// that a connect of the server calls for each attempt. The host gives
    /// it, because the host resolves each `keychain:` reference of the
    /// entry.
    public typealias TransportFactoryMaker = @Sendable (MCPServerEntry) -> TransportFactory

    /// The connected servers of each session.
    ///
    /// Code takes this lock alone, or inside the lock of ``reconnects`` (the
    /// read of ``isAttached(_:)`` in the check of a new connect). Code that
    /// holds this lock takes no other lock.
    private let sessions = Mutex<[ULID: [MCPServer]]>([:])

    /// The task of the last new connect of each server that an enable
    /// started, by the identity of the server.
    private let reconnects = Mutex<[ObjectIdentifier: Task<Void, Never>]>([:])

    /// The servers that each trash disconnected, by the trash id of its
    /// record, and by their identity. A new connect never connects a marked
    /// server: only a restore of the same record
    /// (``restore(_:trashID:enabled:)``) takes its marks off. Thus a new
    /// server with the name, its enable, and a restore of another record of
    /// the name cannot connect the trashed server, its program or its secret
    /// again. A server leaves the marks when its session detaches or an
    /// attach replaces it, so no identity of a freed server stays here.
    ///
    /// A change takes this lock only inside the lock of ``reconnects``, so a
    /// trash and the start of a new connect cannot both win.
    private let trashMarks = Mutex<[String: Set<ObjectIdentifier>]>([:])

    /// The servers whose settings an edit took away, by their identity: a
    /// server of a session on a port with no maker, and a server that a
    /// trash marked when a secret value of its name changed
    /// (``secretsChanged(of:)``). A new connect never connects such a server: a
    /// later enable or restore refuses its calls with
    /// ``MCPServerDisabledRefusal/editedCode``, and a new session has the
    /// server. An edit through the maker takes the mark off. A server leaves
    /// the marks when its session detaches or an attach replaces it. A mark
    /// goes on inside the lock of ``reconnects``, and the check of a new
    /// connect reads the marks inside it, so a restore cannot start a
    /// connect between the mark and the end of the settings. Code that
    /// holds this lock takes no other lock.
    private let editMarks = Mutex<Set<ObjectIdentifier>>([])

    /// The subscribers of ``changes()``.
    private let subscribers = Mutex<[UUID: AsyncStream<String>.Continuation]>([:])

    /// Where a failed new connect is reported.
    private let logger: Logger

    /// What each task of a new connect awaits at its start and at its end.
    /// A test holds a task there; the default does nothing.
    struct ReconnectTaskHooks: Sendable {
        /// Awaited as the first step of each task.
        var start: @Sendable () async -> Void = {}

        /// Awaited as the last step of each task, also of a cancelled task.
        var end: @Sendable () async -> Void = {}
    }

    /// The hooks of each task of a new connect.
    private let hooks: ReconnectTaskHooks

    /// Makes the transport factory of a server from its entry after an
    /// edit, or `nil` when the host gave none.
    private let transports: TransportFactoryMaker?

    /// The logger ``init(logger:)`` takes when the host supplies none: a new
    /// swift-log logger with the label of the library, read each time, as
    /// `SurfaceRefresher.defaultLogger` is.
    public static var defaultLogger: Logger {
        MultitoolTelemetry.logger
    }

    /// Makes a port with no session.
    ///
    /// - Parameter logger: Where a failed new connect after an enable is
    ///   reported. Defaults to ``defaultLogger``.
    public convenience init(logger: Logger = MCPSessionConnections.defaultLogger) {
        self.init(logger: logger, hooks: ReconnectTaskHooks())
    }

    /// Makes a port with no session, which connects a server with its new
    /// settings after an edit.
    ///
    /// - Parameters:
    ///   - logger: Where a failed new connect is reported. Defaults to
    ///     ``defaultLogger``.
    ///   - transports: Makes the transport factory of a server from its
    ///     entry after an edit.
    public convenience init(
        logger: Logger = MCPSessionConnections.defaultLogger, transports: @escaping TransportFactoryMaker
    ) {
        self.init(logger: logger, hooks: ReconnectTaskHooks(), transports: transports)
    }

    /// Makes a port with no session, with the hooks of a test.
    ///
    /// - Parameters:
    ///   - logger: Where a failed new connect after an enable is reported.
    ///   - hooks: What each task of a new connect awaits at its start and at
    ///     its end.
    ///   - transports: Makes the transport factory of a server from its
    ///     entry after an edit, or `nil`. The default is `nil`.
    init(logger: Logger, hooks: ReconnectTaskHooks, transports: TransportFactoryMaker? = nil) {
        self.logger = logger
        self.hooks = hooks
        self.transports = transports
    }

    /// Attaches the connected servers of one session. The servers replace
    /// the servers that the session had before.
    ///
    /// - Parameters:
    ///   - servers: The servers that the session connected.
    ///   - session: The session.
    public func attach(_ servers: [MCPServer], to session: ULID) {
        let old = sessions.withLock { sessions in sessions.updateValue(servers, forKey: session) ?? [] }
        let kept = Set(servers.map(ObjectIdentifier.init))
        forget(old.map(ObjectIdentifier.init).filter { !kept.contains($0) })
        publish(namesOf: old + servers)
    }

    /// Detaches each server of one session, at the end of the session, and
    /// first ends each new connect of those servers that an enable started.
    /// The call does not disconnect the servers: the host closes them, for
    /// example with `MCPServerPool.shutdownAll()`.
    ///
    /// - Parameter session: The session.
    public func detach(session: ULID) async {
        let old = sessions.withLock { sessions in sessions.removeValue(forKey: session) ?? [] }
        forget(old.map(ObjectIdentifier.init))
        for server in old {
            await endReconnect(of: server)
        }
        publish(namesOf: old)
    }

    /// The connections of one server, one for each session that has it, in
    /// the order of the session ids.
    ///
    /// - Parameter server: The name of the server.
    /// - Returns: The connections.
    public func connections(of server: String) async -> [MCPServerConnection] {
        let attached = attached(named: server).flatMap { session, servers in servers.map { (session, $0) } }
        return await withTaskGroup(of: (Int, MCPServerConnection).self) { group in
            for (index, (session, connected)) in attached.enumerated() {
                group.addTask { (index, MCPServerConnection(sessionID: session, state: await connected.state)) }
            }
            return await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// The names of the servers whose connections this port changed or saw
    /// change: an attach, a detach, the start and the end of a new connect,
    /// and the end of a disconnect. A change of state that a server makes
    /// alone, for example a fault after its transport dropped, gives no name.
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
    /// faulted or disconnected, and where no trash marked it. A server whose
    /// settings an edit took away gets no connect: its calls are refused
    /// with ``MCPServerDisabledRefusal/editedCode``. The call does not wait
    /// for the connect. The start and the end of each connect give
    /// the name of the server on
    /// ``changes()``. A connect that fails is reported to the logger, and
    /// the server keeps the state of the failure, which
    /// ``connections(of:)`` gives.
    ///
    /// - Parameter server: The name of the server.
    public func reconnect(_ server: String) async {
        await reconnect(attached(named: server).flatMap(\.servers), named: server)
    }

    /// Starts a new connect of each server that is faulted or disconnected,
    /// and that no trash marked. A server whose settings an edit took away
    /// (``editMarks``) gets no connect: its calls are refused with
    /// ``MCPServerDisabledRefusal/editedCode``.
    ///
    /// - Parameters:
    ///   - servers: The servers.
    ///   - name: The name of the servers.
    private func reconnect(_ servers: [MCPServer], named name: String) async {
        for connected in servers {
            guard await !refusedAfterEdit(connected, named: name) else {
                continue
            }
            switch await connected.state {
            case .faulted, .disconnected:
                startReconnect(of: connected, named: name)
            case .connecting, .ready:
                continue
            }
        }
    }

    /// Disconnects one server in each session that has it, because the user
    /// turned it off, and returns when each connection is closed (see
    /// `MCPServer.disconnect(refusing:)`). A new connect of the server that
    /// an enable started ends first, so it cannot connect the server again
    /// after this call. A server that a trash marked does not change: it
    /// keeps the refusal of its trash.
    ///
    /// - Parameters:
    ///   - server: The name of the server in the sessions.
    ///   - refusal: The refusal of a later call of a tool of the server.
    public func disconnect(_ server: String, refusing refusal: MCPServerDisabledRefusal) async {
        await disconnect(unmarked(named: server), refusing: refusal)
        publish(names: [server])
    }

    /// The servers with a name in each session that no trash marked.
    ///
    /// - Parameter name: The name of the servers.
    /// - Returns: The servers.
    private func unmarked(named name: String) -> [MCPServer] {
        let marked = reconnects.withLock { _ in trashMarks.withLock { Self.marked(in: $0) } }
        return attached(named: name).flatMap(\.servers).filter { !marked.contains(ObjectIdentifier($0)) }
    }

    /// Disconnects each server: first ends its new connect, then closes its
    /// connection with `refusal`.
    ///
    /// - Parameters:
    ///   - servers: The servers.
    ///   - refusal: The refusal of a later call of a tool of the servers.
    private func disconnect(_ servers: [MCPServer], refusing refusal: MCPServerDisabledRefusal) async {
        for connected in servers {
            await endReconnect(of: connected)
            await connected.disconnect(refusing: refusal)
        }
    }

    /// Disconnects one server in each session that has it, because the user
    /// moved it to the Trash, as ``disconnect(_:refusing:)`` does: it marks
    /// each server of the name that no earlier trash marked with the trash
    /// id of the record, and disconnects the servers that it marked. A
    /// server that an earlier trash marked keeps the refusal of that trash.
    /// No new connect connects a marked server, until a restore of the same
    /// record.
    ///
    /// - Parameters:
    ///   - server: The name of the server in the sessions.
    ///   - trashID: The trash id of the record of the trash.
    ///   - refusal: The refusal of a later call of a tool of the server.
    public func trash(_ server: String, trashID: String, refusing refusal: MCPServerDisabledRefusal) async {
        let servers = attached(named: server).flatMap(\.servers)
        let newlyMarked = reconnects.withLock { _ in
            trashMarks.withLock { marks -> Set<ObjectIdentifier> in
                let ids = Set(servers.map(ObjectIdentifier.init)).subtracting(Self.marked(in: marks))
                marks[trashID, default: []].formUnion(ids)
                return ids
            }
        }
        await disconnect(servers.filter { newlyMarked.contains(ObjectIdentifier($0)) }, refusing: refusal)
        publish(names: [server])
    }

    /// Puts back the servers that the trash of one record disconnected, after
    /// a restore of that record: it takes their marks off. Then a server that
    /// is on starts a new connect, and a server that is off stays
    /// disconnected; a later call of one of its tools is refused with the
    /// refusal of a disable, with no new teardown. A server whose settings a
    /// change of a secret value took away (``secretsChanged(of:)``) gets no
    /// connect, and is on or off: its calls are refused with
    /// ``MCPServerDisabledRefusal/editedCode``. A server that another trash
    /// marked does not change.
    ///
    /// - Parameters:
    ///   - server: The name of the server.
    ///   - trashID: The trash id of the restored record.
    ///   - enabled: The switch of the server.
    public func restore(_ server: String, trashID: String, enabled: Bool) async {
        let ids = reconnects.withLock { _ in trashMarks.withLock { $0.removeValue(forKey: trashID) ?? [] } }
        let servers = attached(named: server).flatMap(\.servers).filter { ids.contains(ObjectIdentifier($0)) }
        guard !enabled else {
            await reconnect(servers, named: server)
            return
        }
        for connected in servers {
            guard await !refusedAfterEdit(connected, named: server) else {
                continue
            }
            await connected.replaceOffRefusal(with: MCPServerDisabledRefusal(server: server))
        }
    }

    /// True when the host gave the maker of a transport factory
    /// (``init(logger:transports:)``), so that an edit connects a server with
    /// its new settings.
    public var connectsWithNewSettings: Bool {
        transports != nil
    }

    /// Gives the new settings of one server to each session that has it,
    /// after an edit of its transport or of a secret, and returns when no
    /// connection with the old settings is open.
    ///
    /// For each server: a new connect that an enable started ends first.
    /// Then a server that the user did not turn off is disconnected, and the
    /// call waits until its old connection, and each connect of the host
    /// that still runs, is closed. Then:
    ///
    /// - With the maker of the host (``init(logger:transports:)``), the server
    ///   gets the factory of `entry` in place of its old factory. When
    ///   `entry` is on, a new connect starts with it. When `entry` is off,
    ///   a later enable connects with it.
    /// - With no maker, the port cannot connect with the new settings. The
    ///   server loses its factory, and a call of one of its tools is refused
    ///   with ``MCPServerDisabledRefusal/editedCode``; its verbs leave the
    ///   surface at the next submission boundary. A later enable does not
    ///   connect it: a new session has it.
    ///
    /// The switch of `entry`, and not the state of the server, tells if the
    /// server is on: a server whose connect a fault or a cancel ended
    /// connects again too.
    ///
    /// A server that a trash marked does not change: it keeps the settings
    /// of its record. A change of a secret value of the name takes them away
    /// (``secretsChanged(of:)``).
    ///
    /// - Parameters:
    ///   - server: The name of the server in the sessions.
    ///   - entry: The server after the change.
    public func edit(_ server: String, to entry: MCPServerEntry) async {
        for connected in unmarked(named: server) {
            await endReconnect(of: connected)
            guard let transports else {
                await refuseAfterEdit(connected, named: server)
                continue
            }
            if await !connected.isTurnedOff {
                await connected.disconnect()
            }
            await connected.replaceTransportFactory(with: transports(entry))
            _ = editMarks.withLock { $0.remove(ObjectIdentifier(connected)) }
            if entry.enabled {
                startReconnect(of: connected, named: server)
            }
        }
        publish(names: [server])
    }

    /// Marks one server (see ``editMarks``), and then takes its factory
    /// away: no new connect connects it again.
    ///
    /// - Parameter connected: The server.
    private func forgetTheSettings(of connected: MCPServer) async {
        _ = reconnects.withLock { _ in editMarks.withLock { $0.insert(ObjectIdentifier(connected)) } }
        await connected.replaceTransportFactory(with: nil)
    }

    /// Takes the settings away from each server of the name that a trash
    /// marked, before and after each write of a secret value of the name:
    /// its factory can hold the old value. The server gets the mark of an edit
    /// (``editMarks``), so a restore of its record does not connect it. A
    /// server that no trash marked does not change.
    ///
    /// - Parameter server: The name whose secret values change.
    public func secretsChanged(of server: String) async {
        let servers = attached(named: server).flatMap(\.servers)
        let trashed = reconnects.withLock { _ in
            let marked = trashMarks.withLock { Self.marked(in: $0) }
            let trashed = servers.filter { marked.contains(ObjectIdentifier($0)) }
            editMarks.withLock { $0.formUnion(trashed.map(ObjectIdentifier.init)) }
            return trashed
        }
        for connected in trashed {
            await connected.replaceTransportFactory(with: nil)
        }
    }

    /// Whether an edit took the settings of the server away (``editMarks``).
    ///
    /// - Parameter connected: The server.
    /// - Returns: True when the server has the mark of an edit.
    private func isEdited(_ connected: MCPServer) -> Bool {
        editMarks.withLock { $0.contains(ObjectIdentifier(connected)) }
    }

    /// Refuses the calls of a server whose settings an edit took away, with
    /// the refusal of an edit, and tells if it did.
    ///
    /// - Parameters:
    ///   - connected: The server.
    ///   - name: The name of the server.
    /// - Returns: True when the server has the mark of an edit.
    private func refusedAfterEdit(_ connected: MCPServer, named name: String) async -> Bool {
        guard isEdited(connected) else {
            return false
        }
        await refuseAfterEdit(connected, named: name)
        return true
    }

    /// Ends one server after an edit on a port with no maker: a server that
    /// the user did not turn off is disconnected with the refusal of an
    /// edit, a server that is off gets that refusal in place of its own, and
    /// the server loses its factory.
    ///
    /// - Parameters:
    ///   - connected: The server.
    ///   - name: The name of the server.
    private func refuseAfterEdit(_ connected: MCPServer, named name: String) async {
        let refusal = MCPServerDisabledRefusal(server: name, cause: .edited)
        if await connected.isTurnedOff {
            await connected.replaceOffRefusal(with: refusal)
        } else {
            await connected.disconnect(refusing: refusal)
        }
        await forgetTheSettings(of: connected)
    }

    /// The servers that a trash marked, of each record.
    ///
    /// - Parameter marks: The marks of each record.
    /// - Returns: The identities of the servers.
    private static func marked(in marks: [String: Set<ObjectIdentifier>]) -> Set<ObjectIdentifier> {
        marks.values.reduce(into: Set()) { $0.formUnion($1) }
    }

    /// Takes each mark off servers that leave the port: the marks of each
    /// trash and the marks of an edit.
    ///
    /// - Parameter ids: The identities of the servers.
    private func forget(_ ids: [ObjectIdentifier]) {
        unmark(ids)
        editMarks.withLock { $0.subtract(ids) }
    }

    /// Takes the marks of each trash off some servers, and drops a record
    /// with no server left.
    ///
    /// - Parameter ids: The identities of the servers.
    private func unmark(_ ids: [ObjectIdentifier]) {
        guard !ids.isEmpty else { return }
        reconnects.withLock { _ in
            trashMarks.withLock { marks in
                for trashID in Array(marks.keys) {
                    marks[trashID]?.subtract(ids)
                    if marks[trashID]?.isEmpty == true {
                        marks[trashID] = nil
                    }
                }
            }
        }
    }

    /// Starts and keeps the task of a new connect of one server. The task
    /// does nothing when it is cancelled before it starts.
    ///
    /// A server that a trash marked gets no task, and a server that no
    /// session has now gets no task: a detach that ran during the work of
    /// the caller has already ended each task of the server.
    ///
    /// The new task replaces the task of an earlier enable. It cancels that
    /// task and waits for its end first, so the one kept task stands for
    /// each connect of the server: a disable or a detach that ends it ends
    /// each of them.
    ///
    /// - Parameters:
    ///   - connected: The server.
    ///   - name: The name of the server, for ``changes()`` and the log.
    private func startReconnect(of connected: MCPServer, named name: String) {
        let hooks = hooks
        let started = reconnects.withLock { tasks -> Bool in
            // Under the lock of the tasks: a trash marks the server before it
            // ends the task, or after this task is kept and the trash ends it.
            let isMarked = trashMarks.withLock { Self.marked(in: $0).contains(ObjectIdentifier(connected)) }
            guard !isMarked, !isEdited(connected), isAttached(connected) else { return false }
            let earlier = tasks[ObjectIdentifier(connected)]
            earlier?.cancel()
            tasks[ObjectIdentifier(connected)] = Task {
                await hooks.start()
                await self.connectAgain(connected, named: name, after: earlier)
                await hooks.end()
            }
            return true
        }
        if started {
            publish(names: [name])
        }
    }

    /// The work of one task of a new connect: waits for the end of the task
    /// of an earlier enable, and then connects the server again, unless the
    /// task is cancelled.
    ///
    /// - Parameters:
    ///   - connected: The server.
    ///   - name: The name of the server, for ``changes()`` and the log.
    ///   - earlier: The task of an earlier enable, which is cancelled, or
    ///     `nil`.
    private func connectAgain(_ connected: MCPServer, named name: String, after earlier: Task<Void, Never>?) async {
        await earlier?.value
        guard !Task.isCancelled else { return }
        do {
            try await connected.reconnect()
        } catch is CancellationError {
            // A disable, a detach or the host ended the connect: no failure to report.
        } catch where Task.isCancelled {
            // A disable or a detach ended the connect: no failure to report.
        } catch {
            logger.log(
                .mcpReconnectAfterEnableFailed, level: .warning,
                metadata: MultitoolTelemetry.serverNameMetadata(name)
                    .merging(MultitoolTelemetry.errorMetadata(of: error)) { $1 })
        }
        publish(names: [name])
    }

    /// Cancels the new connect of one server that an enable started, and
    /// waits until it ended.
    ///
    /// - Parameter connected: The server.
    private func endReconnect(of connected: MCPServer) async {
        guard let task = reconnects.withLock({ $0.removeValue(forKey: ObjectIdentifier(connected)) }) else {
            return
        }
        task.cancel()
        await task.value
    }

    /// Whether a session has the server now.
    ///
    /// - Parameter connected: The server.
    /// - Returns: True when a session has it.
    private func isAttached(_ connected: MCPServer) -> Bool {
        sessions.withLock { sessions in sessions.values.contains { $0.contains { $0 === connected } } }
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
