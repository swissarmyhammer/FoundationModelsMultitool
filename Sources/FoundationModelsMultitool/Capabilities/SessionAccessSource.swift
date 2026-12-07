// `SessionAccessSource` — the sessions that a client can see now, which the
// host gives.
//
// A `GraphQLViewer` is a value: the host makes it at the start of a call, and
// it does not change after that. A query ends soon, so the value is correct
// for it. A subscription can run for hours, and a different client can take a
// session during that time. Thus a subscription of the `sessions` endpoint and
// of the `snapshots` endpoint asks the host again, through this protocol.

import FoundationModelsExtras

/// Gives the sessions of a client as they are at the time of the call.
///
/// A host gives one to ``SessionsTool``, to ``SessionsGraph`` and to
/// ``SnapshotsGraph``. Each subscription of an external client then reads the
/// sessions of the client again at each event. The source gives only ids: the
/// id and the trust of the client are those of the start of the subscription,
/// thus a source cannot give a client more trust.
public protocol SessionAccessSource: Sendable {
    /// The sessions of a client now: those that it owns, and those that its
    /// connection started.
    ///
    /// The endpoint calls it for each event of each subscription of an
    /// external client, so the call must be fast. The call must not read the
    /// endpoint.
    ///
    /// - Parameter clientID: The `clientId` of the viewer that started the
    ///   subscription.
    /// - Returns: The session ids, in the form of
    ///   `GraphQLViewer.ownedSessions`. A client that the host does not know,
    ///   or does not know any more, has the empty set.
    func sessions(ofClient clientID: String) -> Set<String>
}

/// The client of one call or one subscription.
struct GraphQLClient: Sendable {
    /// The client at the start, or `nil` for the agent.
    let start: GraphQLViewer?

    /// The source of the sessions of the client, or `nil` to keep the
    /// sessions of the start.
    var accessSource: (any SessionAccessSource)?

    /// The client with the sessions that it has now, or `nil` for the agent.
    ///
    /// The agent and a device of the user see each session, so the source is
    /// read only for an external client. The sessions go into
    /// `startedSessions`: they make a session visible, and they do not say
    /// that the client owns it.
    var viewer: GraphQLViewer? {
        guard let client = start?.externalClient, let accessSource else {
            return start
        }
        return GraphQLViewer(
            clientId: client.clientId, trust: client.trust,
            startedSessions: accessSource.sessions(ofClient: client.clientId))
    }
}
