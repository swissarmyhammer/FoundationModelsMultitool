// Who is a person, for each rule of this package that trusts one: only a person
// gives a secret value (card ^4x41j3j), and a person is not a caller of the
// `snapshots` endpoint (card ^8h11hhm).

import FoundationModelsExtras

extension Optional where Wrapped == GraphQLViewer {
    /// Tells if the client of a call is a person: a viewer of a device of the user
    /// (`GraphQLViewer.Trust.userDevice`). A call with no viewer (a model), a viewer with the trust `.external` (a
    /// client that is not a device of the user) and a trust that this package does not know are not a person (fail
    /// closed).
    ///
    /// Each rule that trusts a person rests on the trust `.userDevice`, and that trust is an open question of the
    /// user: a stdio connection with no header gets it, so a model with a shell can start the agent over stdio and
    /// act as a person.
    var isPerson: Bool {
        self?.trust == .userDevice
    }
}
