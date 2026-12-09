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
// `FlakyConnectTransport` does this before it connected one time. So the server
// also records each instance that connected over it, in a
// `ConnectedTransportRecord`. An instance in that record that refuses its
// `connect()` with `MCPError.connectionClosed` connected before and is closed
// now. `DropObservingTransport.connect()` then throws this refusal.
//
// **Which instances it can find.** The record holds each instance that
// connected over the same server, with a weak reference. Thus:
//
// - A factory that makes a new transport for each attempt never gives an
//   instance of the record, and such a host gets no refusal.
// - An instance that connected over a different server is not in the record.
//   Its refusal stays `MCPError.connectionClosed`, and the connect retries it.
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

/// Each transport instance that connected over one `MCPServer` — see the
/// header of this file.
///
/// The record holds each instance weakly, thus it keeps no transport alive,
/// and a new instance at the same address does not match a released one. Each
/// write removes the entries of the released instances.
actor ConnectedTransportRecord {
    /// The storage of one weak reference.
    private struct Entry {
        /// The instance that connected, while it is alive.
        weak var transport: AnyObject?
    }

    /// The instances that connected, by the address of each.
    private var entries: [ObjectIdentifier: Entry] = [:]

    /// Records that `transport` connected.
    ///
    /// - Parameter transport: The instance whose `connect()` returned.
    func recordConnect(of transport: any Transport) {
        entries = entries.filter { $0.value.transport != nil }
        entries[ObjectIdentifier(transport)] = Entry(transport: transport)
    }

    /// Whether `transport` connected before over this server.
    ///
    /// - Parameter transport: The instance that a factory gave.
    /// - Returns: True when `transport` is in the record.
    func hasConnected(_ transport: any Transport) -> Bool {
        entries[ObjectIdentifier(transport)]?.transport === transport
    }
}
