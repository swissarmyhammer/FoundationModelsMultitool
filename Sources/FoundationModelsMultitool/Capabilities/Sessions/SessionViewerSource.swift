// `SessionViewerSource` — the sessions that a client can see now, which the
// host gives.
//
// A `GraphQLViewer` is a value: the host makes it at the start of a call, and
// it does not change after that. A query ends soon, so the value is correct
// for it. A subscription can run for hours, and a different client can take a
// session during that time. Thus a subscription of the `sessions` endpoint
// asks the host again, through this protocol.

import FoundationModelsExtras

/// Gives the viewer of a client as it is at the time of the call.
///
/// A host gives one to ``SessionsGraph/readViewers(from:)``. Each
/// subscription of an external client then reads the sessions of the client
/// again at each event.
public protocol SessionViewerSource: Sendable {
    /// The viewer of a client now: the sessions that it owns, and the
    /// sessions that its connection started.
    ///
    /// The endpoint calls it for each event of each subscription of an
    /// external client, so the call must be fast. The call must not read the
    /// endpoint.
    ///
    /// - Parameter clientID: The `clientId` of the viewer that started the
    ///   subscription.
    /// - Returns: The viewer. A client that the host does not know any more
    ///   has no sessions.
    func viewer(ofClient clientID: String) -> GraphQLViewer
}
