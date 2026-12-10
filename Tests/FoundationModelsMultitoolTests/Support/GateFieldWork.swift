// `GateFieldWork` — the operations that `GraphQLGate` gives the check for the
// one root field of a document. The suites of the input-dependent marks
// (`MCPServersUpdateMarksTests`, `SessionsUpdateMarksTests`) use it.
//
// The gate reads the schema and the marks of the endpoint and runs no field.

import FoundationModelsExtras
import Testing

/// The work that the gate gives the check for a document.
enum GateFieldWork {
    /// Gives the operations that the gate gives the check for the one root
    /// field of a document.
    ///
    /// - Parameters:
    ///   - document: The document, with one root field.
    ///   - endpoint: The endpoint.
    /// - Returns: The operations of the work of the field.
    /// - Throws: An error when the gate denies the document, or gives the
    ///   check no field.
    static func operations(of document: String, on endpoint: any GraphQLEndpoint) async throws
        -> [GraphQLFieldOperation]
    {
        let check = ComposedGraphQLPrePassTests.RecordingCheck()
        let denial = await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: endpoint,
            schema: GraphQLGateSchema(endpoint: endpoint), viewer: nil, checks: [check],
            isChildRun: false, refusesUnknownCaller: false, nameHints: [:])
        try #require(denial == nil)
        return try #require(check.works.first).operations
    }
}
