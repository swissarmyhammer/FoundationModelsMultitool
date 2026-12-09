// The unknown-caller refusal of a package endpoint (the user's rule: the gate
// fails closed for what it cannot resolve; Extras SHARED-SURFACES, "UNKNOWN
// CALLER").
//
// The composed endpoint refuses such a call in its gate pre-pass. A host can
// also run a package endpoint alone, so each endpoint whose mutations change
// a store (`mcpServers`, `snapshots`, `files` and `sessions`) refuses the call
// itself, with the gate and the denial of Extras.

import FoundationModelsExtras
import GraphQL

extension GraphQLEndpoint {
    /// Gives the `UNKNOWN_CALLER` response of a document whose origin is not known, or `nil` when the document can
    /// run.
    ///
    /// A call with a viewer (a person) or in a `ToolContext` (a model run) has a known origin, and runs. For a call
    /// with neither, `GraphQLGate.check(…, refusesUnknownCaller: true)` decides: a mutation gives `UNKNOWN_CALLER`,
    /// and a query changes nothing and runs. This refusal applies only the unknown-caller rule. The other rules of
    /// the gate (the marks and the checks) stay with the gate of the host.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    ///   - nameHints: The name hints of the endpoint (``GroupNameHints/package``). Each caller of the gate states its
    ///     hints. The gate puts them in the correction of a wrong name, but this refusal gives only `UNKNOWN_CALLER`
    ///     and drops each other denial. So the hints do not go into the response here: the run of the endpoint gives
    ///     the correction of a wrong name, with the same hints.
    /// - Returns: The JSON response of the denial, or `nil`.
    /// - Throws: An error of the JSON encoder.
    func unknownCallerRefusal(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?,
        nameHints: [String: String]
    ) async throws -> String? {
        // A known origin has nothing to refuse here: the gate then needs no build of the schema.
        guard viewer == nil, ToolContext.current == nil,
            let denial = await GraphQLGate.check(
                query: query, variables: variables, operationName: operationName, endpoint: self, viewer: nil,
                checks: [], refusesUnknownCaller: true, nameHints: nameHints),
            denial.code == GraphQLFieldDenial.unknownCallerCode
        else {
            return nil
        }
        return try denial.responseJSON()
    }
}
