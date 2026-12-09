// The gate at the door of a package endpoint (the user's rule: the gate fails
// closed for what it cannot resolve; Extras SHARED-SURFACES, "UNKNOWN
// CALLER"; /tmp/sah-shared/direct-endpoint-gate.md, point 4; card
// 01M9EG7APNDA2ADK17W0DVABQS).
//
// The composed endpoint runs the gate in its pre-pass. A host can also run a
// package endpoint alone, so each endpoint whose mutations change a store
// (`mcpServers`, `snapshots`, `files` and `sessions`) runs the gate of Extras
// at its own door, for each call. A denial is final: the door gives the
// response of the gate for each code, and the document never goes on to the
// engine.

import FoundationModelsExtras
import GraphQL

extension GraphQLEndpoint {
    /// Gives the response of the gate for a document that the gate denies at the door of this endpoint, or `nil`
    /// when the document can run.
    ///
    /// The door runs `GraphQLGate.check(…, refusesUnknownCaller: true)` for each call, with the viewer of the call
    /// and no field check: the checks of a host stay with the gate of the host. Each denial is final, whatever its
    /// code: a mutation of a call with no viewer and no `ToolContext` gives `UNKNOWN_CALLER`, a document that does
    /// not parse gives `GRAPHQL_PARSE_FAILED`, a document that does not validate gives `GRAPHQL_VALIDATION_FAILED`
    /// (with the correction of a wrong name), and a document that cannot run gives `GATE_CANNOT_CHECK`. The door
    /// never sends a denied document on to the engine, because that is fail open.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    ///   - nameHints: The name hints of the endpoint (``GroupNameHints/package``), for the correction of a wrong
    ///     name.
    /// - Returns: The JSON response of the denial, or `nil`.
    /// - Throws: An error of the JSON encoder.
    func gateRefusal(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?,
        nameHints: [String: String]
    ) async throws -> String? {
        try await GraphQLGate.check(
            query: query, variables: variables, operationName: operationName, endpoint: self, viewer: viewer,
            checks: [], refusesUnknownCaller: true, nameHints: nameHints
        )?.responseJSON()
    }
}
