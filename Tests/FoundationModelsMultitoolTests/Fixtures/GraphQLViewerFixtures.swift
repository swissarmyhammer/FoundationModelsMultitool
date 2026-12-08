import FoundationModelsExtras

/// The client viewer that the GraphQL endpoint tests read with. There is one
/// kind of connection: a client with a valid token has full access, so the
/// viewer only identifies its client.
extension GraphQLViewer {

    /// The ID of the client of ``testClient``.
    static let testClientId = "client-test"

    /// A client of the tests. It identifies the client, for example as the
    /// sender of a message.
    static let testClient = GraphQLViewer(clientId: testClientId)
}
