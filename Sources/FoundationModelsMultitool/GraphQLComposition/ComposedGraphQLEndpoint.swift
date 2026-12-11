// The one GraphQL endpoint of a host, `sah` (M4 of the unified namespace;
// Extras SHARED-SURFACES, "The unified namespace", part 10, Q1 and Q10; the
// half of Multitool, section 2, "The host endpoint and the version").
//
// The endpoint is the composed schema of the groups of the host and the
// static schemas of the session groups, so its schema is the same with or
// without a session. Each run goes through the composer, with the session
// and the gate of the call, which the host gives with
// `ComposedGraphQLEndpoint.with(session:gate:)`. The package endpoints stay as
// the delegates of the groups.

import FoundationModelsExtras
import GraphQL

/// The one GraphQL endpoint of a host, `sah`: the composed schema of the catalog groups.
///
/// - The ``schema`` is the composed SDL (``ComposedGraphQLSchema/sdl``).
/// - The ``version`` is `GraphQLCatalogGroup.composedVersion(of:)` of the name of each group and the version of the
///   endpoint of its package, for example `notes:3,tags:7`.
/// - The ``scope`` is ``GraphQLEndpointScope/server``: each group has its own scope, and the composer checks it.
/// - The ``wireGroups`` give the name, the scope, the owner and the version of each group, sorted by name, for the
///   entry `sah` of the endpoint list of the host.
/// - ``execute(query:variables:operationName:viewer:)`` and ``subscribe(query:variables:operationName:viewer:)`` run
///   on the composer, with the session and the gate of the endpoint.
///
/// A host builds one endpoint from its groups and the static schemas of the session groups. For each call, it gives
/// the session and the gate of the call with ``with(session:gate:)``.
public struct ComposedGraphQLEndpoint: GraphQLEndpoint {
    /// The name of the one endpoint (the coordinator, Q1).
    public static let oneEndpointName = "sah"

    /// The composed schema of the groups. Each run goes through it.
    public let composed: ComposedGraphQLSchema

    /// The composed version of the groups (the coordinator, Q10).
    public let version: String

    /// The composed SDL of the groups.
    public let schema: String

    /// The schema that runs the documents: the composed schema.
    public var executableSchema: GraphQLSchema? {
        composed.schema
    }

    /// The name hints of the groups, by the types of the composed schema
    /// (`GraphQLCatalogGroup.composedNameHints(of:)`), for example `SessionsMutation.delete` → `trash`. A door in
    /// front of the endpoint gives them in its correction of a wrong name. The hints stay after ``close()``.
    public let nameHints: [String: String]

    /// The entry of each group for the endpoint list of the host: the name, the scope, the owner and the version of
    /// the group, sorted by name. The entries stay after ``close()``.
    public let wireGroups: [ComposedGraphQLWireGroup]

    /// The session of each run, or `nil` for a run with no session. The endpoint resolver of each group gets it.
    public let session: String?

    /// The gate of each run, which the gate pre-pass of the composer reads.
    public let gate: ComposedGraphQLGate

    /// The name of the endpoint: ``oneEndpointName``.
    public var name: String {
        Self.oneEndpointName
    }

    /// The scope of the endpoint: ``GraphQLEndpointScope/server``. Each group has its own scope, and the gate
    /// pre-pass of the composer checks it.
    public var scope: GraphQLEndpointScope {
        .server
    }

    /// Builds the endpoint from the static SDL of each group, with no session.
    ///
    /// The build calls the endpoint resolver of each group one time, with no session, for the version of its
    /// package and the schema of its gate (``ComposedGraphQLSchema/gateSchemas``). It runs no document.
    ///
    /// - Parameters:
    ///   - groups: The groups of the host and the session groups, in any order.
    ///   - gate: The gate of each run. It has no default: the host states it.
    /// - Throws: ``GraphQLCompositionError/invalidVersionPart(group:text:)`` for a group name or a version that
    ///   `GraphQLCatalogGroup.isValidVersionPart(_:)` refuses, and each refusal of
    ///   ``ComposedGraphQLSchema/init(groups:)``.
    public init(groups: [GraphQLCatalogGroup], gate: ComposedGraphQLGate) throws(
        GraphQLCompositionError
    ) {
        let endpoints = groups.map { group in (group, group.endpoint(nil)) }
        let wireGroups = endpoints.map { group, endpoint in
            ComposedGraphQLWireGroup(
                name: group.name, scope: group.scope, owner: group.owner, version: endpoint.version)
        }
        for part in wireGroups {
            for text in [part.name, part.version] where !GraphQLCatalogGroup.isValidVersionPart(text) {
                throw .invalidVersionPart(group: part.name, text: text)
            }
        }
        let composed = try ComposedGraphQLSchema(
            groups: groups,
            runningSchemas: ComposedGraphQLSchema.runningSchemas(
                of: endpoints.map { group, endpoint in (group.name, endpoint) }))
        self.init(
            composed: composed,
            version: GraphQLCatalogGroup.composedVersion(of: wireGroups.map { part in (part.name, part.version) }),
            schema: composed.sdl, nameHints: GraphQLCatalogGroup.composedNameHints(of: groups),
            wireGroups: wireGroups.sorted { first, second in first.name < second.name }, session: nil, gate: gate)
    }

    /// Makes an endpoint from its parts.
    ///
    /// - Parameters:
    ///   - composed: The composed schema.
    ///   - version: The composed version.
    ///   - schema: The composed SDL.
    ///   - nameHints: The name hints of the groups.
    ///   - wireGroups: The entry of each group, sorted by name.
    ///   - session: The session of each run.
    ///   - gate: The gate of each run.
    private init(
        composed: ComposedGraphQLSchema, version: String, schema: String, nameHints: [String: String],
        wireGroups: [ComposedGraphQLWireGroup], session: String?, gate: ComposedGraphQLGate
    ) {
        self.composed = composed
        self.version = version
        self.schema = schema
        self.nameHints = nameHints
        self.wireGroups = wireGroups
        self.session = session
        self.gate = gate
    }

    /// Gives a copy of this endpoint for one call: with the session and the gate of the call. The schema, the version
    /// and the wire groups stay the same.
    ///
    /// - Parameters:
    ///   - session: The session of the call, or `nil` for a call with no session.
    ///   - gate: The gate of the call.
    /// - Returns: The endpoint of the call.
    public func with(session: String?, gate: ComposedGraphQLGate) -> ComposedGraphQLEndpoint {
        ComposedGraphQLEndpoint(
            composed: composed, version: version, schema: schema, nameHints: nameHints, wireGroups: wireGroups,
            session: session, gate: gate)
    }

    /// Closes the endpoint: it releases each group, and so the graph of each group
    /// (``ComposedGraphQLSchema/close()``). Each copy that ``with(session:gate:)`` gives shares the close. A call
    /// after the close gives ``ComposedGraphQLEndpointClosed``.
    ///
    /// A host does not have to call it: the release of the last copy of the endpoint also releases each group. A
    /// host calls it to release the groups at the end of a session while a copy of the endpoint stays. A feed that
    /// started before the close keeps the event stream of its package until that stream ends.
    public func close() {
        composed.close()
    }

    /// Runs one query or mutation document through the composer, with the session and the gate of the endpoint.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session itself.
    /// - Returns: The response as JSON text.
    /// - Throws: An error that is not a GraphQL error, for example an error from the JSON encoder.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        try await composed.execute(
            query: query, variables: variables, operationName: operationName, viewer: viewer, session: session,
            gate: gate)
    }

    /// Starts one subscription document through the composer, with the session and the gate of the endpoint.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session itself.
    /// - Returns: The response of each event, in the order of the events.
    /// - Throws: A fault that is not a GraphQL error, for example a fault of the package endpoint.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await composed.subscribe(
            query: query, variables: variables, operationName: operationName, viewer: viewer, session: session,
            gate: gate)
    }
}
