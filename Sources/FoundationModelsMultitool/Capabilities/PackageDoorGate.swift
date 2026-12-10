// The gate at the door of a package endpoint (the user's rule: the gate fails
// closed for what it cannot resolve; Extras SHARED-SURFACES, "UNKNOWN
// CALLER"; /tmp/sah-shared/direct-endpoint-gate.md, point 4; card
// 01M9EG7APNDA2ADK17W0DVABQS).
//
// The composed endpoint runs the gate in its pre-pass. A host can also run a
// package endpoint alone, so each GraphQL endpoint of this package
// (`mcpServers`, `snapshots`, `files`, `sessions`, `git` and `environment`)
// runs the gate of Extras at each of its doors (`execute` and `subscribe`),
// for each call. A denial is final: the door gives the response of the gate
// for each code, and the document never goes on to the engine.

import FoundationModelsExtras
import GraphQL

extension GraphQLEndpoint {
    /// Gives the response of the gate for a document that the gate denies at the door of this endpoint, or `nil`
    /// when the document can run.
    ///
    /// The door runs `GraphQLGate.check(…, refusesUnknownCaller: true)` for each call, with the viewer of the call
    /// and no field check: the checks of a host stay with the gate of the host. The door states `isChildRun` from the
    /// `ToolContext` of the call, as the `graphql` tool of Extras and the composed surface do: a call in a run with a
    /// parent session is a child run. Each denial is final, whatever its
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
            checks: [], isChildRun: ToolContext.current?.parentSessionID != nil, refusesUnknownCaller: true,
            nameHints: nameHints
        )?.responseJSON()
    }

    /// Runs a document through the gate at the door, then through the engine when the gate lets it run
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:)``).
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    ///   - nameHints: The name hints of the endpoint.
    ///   - run: Runs the document on the engine of the endpoint.
    /// - Returns: The response of the gate for a denied document, else the response of `run`.
    /// - Throws: An error of the JSON encoder, or the error of `run`.
    func gatedRun(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?,
        nameHints: [String: String], run: () async throws -> String
    ) async throws -> String {
        try await gated(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: nameHints,
            refused: { refusal in refusal }, run: run)
    }

    /// Starts a subscription through the gate at the door, then through the engine when the gate lets it run
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:)``). A denied document gives a stream with the
    /// one response of the gate, which then ends.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    ///   - nameHints: The name hints of the endpoint.
    ///   - run: Starts the subscription on the engine of the endpoint.
    /// - Returns: The stream of the gate for a denied document, else the stream of `run`.
    /// - Throws: An error of the JSON encoder, or the error of `run`.
    func gatedFeed(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?,
        nameHints: [String: String], run: () async throws -> AsyncThrowingStream<String, Error>
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await gated(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: nameHints,
            refused: { refusal in .single(refusal) }, run: run)
    }

    /// Runs the gate at the door, and then `run` only when the gate lets the document run.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    ///   - nameHints: The name hints of the endpoint.
    ///   - refused: Gives the result of the door from the response of the gate.
    ///   - run: Runs the document on the engine of the endpoint.
    /// - Returns: The result of `refused` for a denied document, else the result of `run`.
    /// - Throws: An error of the JSON encoder, or the error of `run`.
    private func gated<Result>(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?,
        nameHints: [String: String], refused: (String) -> Result, run: () async throws -> Result
    ) async throws -> Result {
        if let refusal = try await gateRefusal(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: nameHints)
        {
            return refused(refusal)
        }
        return try await run()
    }
}
