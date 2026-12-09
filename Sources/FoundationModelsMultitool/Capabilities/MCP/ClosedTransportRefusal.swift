// `ClosedTransportRefusal` — the refusal of a transport instance that connected
// before and that a disconnect closed (card ^t939ret).
//
// **What a transport of swift-sdk does.** `HTTPClientTransport`,
// `StdioTransport` and `InMemoryTransport` connect one time only. After their
// `disconnect()`, their `connect()` throws `MCPError.connectionClosed`
// (swift-sdk 7a21046). A retry or a `MCPServer.reconnect()` over ONE such
// instance thus cannot succeed.
//
// **How a server finds a closed instance.** The error alone does not tell it.
// Other transports also throw `MCPError.connectionClosed` from `connect()`
// for a failure that a retry can correct. The test transport
// `FlakyConnectTransport` does this before it connected one time. So each
// server also records each instance that connected over it, in
// `ConnectedTransportRecord.shared`. An instance in that record that refuses
// its `connect()` with `MCPError.connectionClosed` connected before and is
// closed now. `DropObservingTransport.connect()` then throws this refusal.
//
// **One record for the process (card ^ztp2d25).** Each `MCPServer` of the
// process writes and reads the same record. Thus a server also finds an
// instance that connected over a different server, and that a host then gave
// to this server. The record cannot be a mark on the transport. A mark needs a
// change to the `Transport` protocol of swift-sdk, or to the types of the
// host. This package owns neither.
//
// **Which instances it can find.** The record holds each instance that
// connected over a server of the process, with a weak reference, by the
// identity of the object. The `Transport` protocol requires an actor. Thus
// each transport is an object with an identity, and the record can hold each
// transport. Thus:
//
// - A factory that makes a new transport for each attempt never gives an
//   instance of the record, and such a host gets no refusal.
// - An instance that connected over a different server is in the record. Its
//   refusal is this refusal, and the connect does not retry it.
// - A transport of your own that connects again after its disconnect gets no
//   refusal: its `connect()` does not throw. When such a transport cannot
//   connect again for a short time, its `connect()` must throw an error that
//   is not `MCPError.connectionClosed`, for example `MCPError.transportError`.
//   Otherwise the server reads that error as a closed instance, and does not
//   retry it.

import MCP

/// The refusal of a transport instance that connected before, and whose
/// `connect()` then threw `MCPError.connectionClosed` — see the header of this
/// file.
///
/// The connect of `MCPServer` does not retry it: the same instance cannot give
/// a different result. It gives a host
/// ``MCPServerError/transportClosed(serverName:underlying:)``, with
/// ``description`` as its text.
struct ClosedTransportRefusal: NonRetryableConnectError, CustomStringConvertible {
    /// The text for a person: the cause and the fix. Each refusal has the same
    /// text.
    var description: String {
        "The transport instance connected before, and a disconnect closed it. "
            + "It refused to connect again. A transport of swift-sdk connects one time only. "
            + "Give MCPServer.connect(via:) a factory that makes a new transport for each attempt."
    }
}

/// Each transport instance that connected over an `MCPServer` — see the
/// header of this file.
///
/// The record holds each instance weakly, thus it keeps no transport alive,
/// and a new instance at the same address does not match a released one. Each
/// ``hasConnected(_:)`` and each ``recordConnect(of:)`` removes the entries of
/// the released instances. Thus the record does not grow without end.
actor ConnectedTransportRecord {
    /// The one record of the process. Each `MCPServer` reads and writes it,
    /// thus a server finds an instance that connected over a different server.
    static let shared = ConnectedTransportRecord()

    /// The storage of one weak reference.
    private struct Entry {
        /// The instance that connected, while it is alive.
        weak var transport: AnyObject?
    }

    /// The instances that connected, by the address of each.
    private var entries: [ObjectIdentifier: Entry] = [:]

    /// The number of entries. An entry whose instance is gone stays in this
    /// number until the next ``hasConnected(_:)`` or ``recordConnect(of:)``.
    /// This property removes no entry.
    var count: Int {
        entries.count
    }

    /// Records that `transport` connected.
    ///
    /// - Parameter transport: The instance whose `connect()` returned.
    func recordConnect(of transport: any Transport) {
        removeReleasedEntries()
        entries[ObjectIdentifier(transport)] = Entry(transport: transport)
    }

    /// Whether `transport` connected before over a server that writes this
    /// record.
    ///
    /// - Parameter transport: The instance that a factory gave.
    /// - Returns: True when `transport` is in the record.
    func hasConnected(_ transport: any Transport) -> Bool {
        removeReleasedEntries()
        return entries[ObjectIdentifier(transport)]?.transport === transport
    }

    /// Removes each entry whose instance is gone.
    private func removeReleasedEntries() {
        entries = entries.filter { $0.value.transport != nil }
    }
}
