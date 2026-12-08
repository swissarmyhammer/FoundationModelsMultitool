// `SessionAccessSource` — the sessions of a client, which a host gives.
//
// There is one kind of connection: a client with a valid token has full
// access, and sees each session. Thus no endpoint of this package reads a
// source now. The protocol stays only so that a host that gives one still
// compiles. It goes with the external client (step B of "The external client
// goes" in the `docs/SHARED-SURFACES.md` of FoundationModelsExtras).


/// Gives the sessions of a client as they are at the time of the call.
///
/// No endpoint of this package reads it: each client sees each session. It
/// goes with the external client (step B).
public protocol SessionAccessSource: Sendable {
    /// The sessions of a client now: those that it owns, and those that its
    /// connection started.
    ///
    /// - Parameter clientID: The `clientId` of a viewer.
    /// - Returns: The session ids, in the form of
    ///   `GraphQLViewer.ownedSessions`. A client that the host does not know,
    ///   or does not know any more, has the empty set.
    func sessions(ofClient clientID: String) -> Set<String>
}
