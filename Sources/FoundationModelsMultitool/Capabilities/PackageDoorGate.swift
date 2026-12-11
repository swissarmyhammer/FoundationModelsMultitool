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
// for each code, and the document never goes on to the engine. Before the
// gate, the door refuses a secret value of a model or of an `.external`
// viewer (`ModelSecretValueCheck`). Before each of them, it refuses a document
// over a limit (`GraphQLDocumentLimits`): the gate and the engine parse it.

import FoundationModelsExtras
import GraphQL
import Graphiti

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
    ///   - gateSchema: The schema of the endpoint, which the endpoint built one time at its init: the gate builds
    ///     no schema for a call.
    /// - Returns: The JSON response of the denial, or `nil`.
    /// - Throws: An error of the JSON encoder.
    func gateRefusal(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?,
        nameHints: [String: String], gateSchema: GraphQLGateSchema
    ) async throws -> String? {
        try await GraphQLGate.check(
            query: query, variables: variables, operationName: operationName, endpoint: self, schema: gateSchema,
            viewer: viewer, checks: [], isChildRun: ToolContext.current?.parentSessionID != nil,
            refusesUnknownCaller: true, nameHints: nameHints
        )?.responseJSON()
    }

    /// Runs a document through the gate at the door, then through the engine when the gate lets it run
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:gateSchema:)``).
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    ///   - nameHints: The name hints of the endpoint.
    ///   - gateSchema: The schema of the endpoint, built one time.
    ///   - run: Runs the document on the engine of the endpoint.
    /// - Returns: The response of the gate for a denied document, else the response of `run`.
    /// - Throws: An error of the JSON encoder, or the error of `run`.
    func gatedRun(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?,
        nameHints: [String: String], gateSchema: GraphQLGateSchema, run: () async throws -> String
    ) async throws -> String {
        try await gated(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: nameHints,
            gateSchema: gateSchema, refused: { refusal in refusal }, run: run)
    }

    /// Starts a subscription through the gate at the door, then through the engine when the gate lets it run
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:gateSchema:)``). A denied document gives a
    /// stream with the one response of the gate, which then ends.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    ///   - nameHints: The name hints of the endpoint.
    ///   - gateSchema: The schema of the endpoint, built one time.
    ///   - run: Starts the subscription on the engine of the endpoint.
    /// - Returns: The stream of the gate for a denied document, else the stream of `run`.
    /// - Throws: An error of the JSON encoder, or the error of `run`.
    func gatedFeed(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?,
        nameHints: [String: String], gateSchema: GraphQLGateSchema,
        run: () async throws -> AsyncThrowingStream<String, Error>
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await gated(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: nameHints,
            gateSchema: gateSchema, refused: { refusal in .single(refusal) }, run: run)
    }

    /// Runs the check of the limits of the document (``GraphQLDocumentLimits``), the check of a secret value of a
    /// model or of an `.external` viewer (``ModelSecretValueCheck``) and the gate at the door, and then `run` only
    /// when each of them lets the document run.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    ///   - nameHints: The name hints of the endpoint.
    ///   - gateSchema: The schema of the endpoint, built one time.
    ///   - refused: Gives the result of the door from the response of the gate.
    ///   - run: Runs the document on the engine of the endpoint.
    /// - Returns: The result of `refused` for a denied document, else the result of `run`.
    /// - Throws: An error of the JSON encoder, or the error of `run`.
    private func gated<Result>(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?,
        nameHints: [String: String], gateSchema: GraphQLGateSchema, refused: (String) -> Result,
        run: () async throws -> Result
    ) async throws -> Result {
        // First of all: each step below parses the document. A document in each limit that the gate cannot judge
        // goes on to the check of a secret value, whose refusal comes first.
        let limit = GraphQLDocumentLimits.refusal(
            query: query, variables: variables, operationName: operationName, on: self)
        if let limit, !limit.isOfTheGate {
            return refused(try limit.responseJSON())
        }
        // A secret value of a model is refused before the gate gives the arguments to the checks of the host, and
        // before the engine can show a value in an error text.
        if let secretRefusal = ModelSecretValueCheck.refusal(query: query, variables: variables, viewer: viewer) {
            return refused(try secretRefusal.responseJSON())
        }
        if let limit {
            return refused(try limit.responseJSON())
        }
        if let refusal = try await gateRefusal(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: nameHints,
            gateSchema: gateSchema)
        {
            return refused(refusal)
        }
        return try await run()
    }
}

extension GraphQLGateSchema {
    /// Gives the gate schema of a package endpoint of this package from the schema that the process built one time
    /// for the type of the endpoint (its `builtSchema`). The gate then builds no schema for a call, and the endpoint
    /// does not print its schema and parse it again.
    ///
    /// A schema that did not build gives the schema of an endpoint with no SDL, which does not build either. So the
    /// gate refuses each call with `GATE_CANNOT_CHECK`: it fails closed.
    ///
    /// - Parameters:
    ///   - name: The name of the endpoint, which the denial of a schema that did not build names.
    ///   - built: The schema that the process built for the type of the endpoint, or the error of the build.
    /// - Returns: The gate schema.
    static func package<Resolver, Context>(
        named name: String, built: Result<Schema<Resolver, Context>, any Error>
    ) -> GraphQLGateSchema {
        switch built {
        case .success(let built):
            GraphQLGateSchema(schema: built.schema)
        case .failure:
            GraphQLGateSchema(endpoint: UnbuiltSchemaEndpoint(name: name))
        }
    }
}

/// The stand-in of a package endpoint whose schema did not build (``GraphQLGateSchema/package(named:built:)``): an
/// endpoint with no SDL, which runs no document.
private struct UnbuiltSchemaEndpoint: GraphQLEndpoint {
    /// The name of the package endpoint, which the denial of the gate names.
    let name: String

    /// The version of the schema.
    let version = "0"

    /// The scope of the endpoint.
    let scope = GraphQLEndpointScope.server

    /// No SDL: the schema does not build.
    let schema = ""

    /// No name hint.
    let nameHints: [String: String] = [:]

    /// Runs no document.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    /// - Returns: Never.
    /// - Throws: Always, an internal failure: no call reaches this endpoint.
    func execute(query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?)
        async throws -> String
    {
        throw GraphQLToolkitError.internalFailure(detail: Self.noRunDetail)
    }

    /// Starts no subscription.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    /// - Returns: Never.
    /// - Throws: Always, an internal failure: no call reaches this endpoint.
    func subscribe(query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?)
        async throws -> AsyncThrowingStream<String, Error>
    {
        throw GraphQLToolkitError.internalFailure(detail: Self.noRunDetail)
    }

    /// The detail of the failure of a run on this endpoint.
    private static let noRunDetail = "The stand-in of a package endpoint whose schema did not build runs nothing."
}
