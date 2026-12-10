// `EnvironmentGraph` — the `environment` GraphQL endpoint: the date and the
// time now, the facts of the host, and the environment variables of the
// process that runs the session.
//
// The schema, the resolver and the coded errors are in
// `EnvironmentGraphSchema.swift`. This file holds the endpoint.
//
// **The endpoint reuses the engines of the verbs.** Each query calls the verb
// of `tools.environment` with the same name (`Now`, `OperatingSystem`,
// `Variables`) over one `EnvironmentContext`. Thus the endpoint and the verbs
// give the same values, with the same filter and the same secret handling.
//
// **The endpoint is a group only.** `EnvironmentCapability` does not give it
// in `graphQLEndpoints`, thus a host that calls `withEnvironment()` serves no
// new endpoint. It gives it as the group `environment` of the unified
// namespace (``EnvironmentGraph/catalogGroup``, step 3).

import Foundation
import FoundationModelsExtras
import GraphQL

/// The `environment` GraphQL endpoint: the queries `now`, `os` and
/// `variables` over the process that runs the session.
///
/// ```swift
/// let endpoint = EnvironmentGraph()
/// let json = try await endpoint.execute(
///     query: "{ now { date time timeZone } }", variables: [:], operationName: nil, viewer: nil)
/// ```
///
/// The endpoint has the server scope: it reads the process of the host, and a
/// call needs no session.
///
/// - `Query.now(timeZone:)` gives the date and the time now, as the `now`
///   verb does. An identifier that names no time zone gives
///   `UNKNOWN_TIME_ZONE`.
/// - `Query.os` gives the facts of the operating system and of the host, as
///   the `os` verb does.
/// - `Query.variables(name:prefix:)` gives the environment variables in name
///   order, through the `variables` verb: the same filter, and each value as
///   the process has it, with no redaction. A name that is not set gives an
///   empty list. `name` and `prefix` together give `NAME_AND_PREFIX`.
///
/// Each caller reads all three fields: a connection with a valid token has
/// full access (user decision, 2026-12-08).
///
/// **The endpoint has no `changes` feed.** Each query reads its value at the
/// time of the call, and the endpoint keeps no state. The clock changes at
/// each instant, and the process gets no event when its environment
/// variables or the facts of its host change. Thus there is no change that a
/// change log can record, and a client queries again when it needs a new
/// value.
public struct EnvironmentGraph: GraphQLEndpoint {
    /// The name of the endpoint.
    public static let endpointName = "environment"

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    public let version = "1"

    /// The scope of the endpoint: the server.
    public let scope = GraphQLEndpointScope.server

    /// The name hints of the group `environment` and of this endpoint alone: the
    /// long names of the read of each field (``GroupNameHints``). The
    /// initializer makes them one time.
    private(set) var groupNameHints: GroupNameHints

    /// The name hints of this endpoint alone (``GroupNameHints/package``): a door in front of the endpoint gives them
    /// in its correction of a wrong name.
    public var nameHints: [String: String] {
        groupNameHints.package
    }

    /// The schema of the endpoint, which the gate at its door checks each document against. The initializer builds
    /// it one time, at its end (`GraphQLGateSchema(endpoint: self)`), so the gate builds no schema for a call.
    private(set) var gateSchema: GraphQLGateSchema

    /// The root resolver over the context.
    private let resolver: EnvironmentGraphResolver

    /// Makes the endpoint over the real process: its environment variables,
    /// the facts of its host, its clock, and its time zone. Each call reads
    /// them again.
    public init() {
        self.init(context: EnvironmentContext())
    }

    /// Makes the endpoint over a context that the caller gives. A test uses
    /// this initializer to inject each input.
    ///
    /// - Parameter context: The inputs that each query reads.
    init(context: EnvironmentContext) {
        resolver = EnvironmentGraphResolver(environment: context)
        groupNameHints = .none
        gateSchema = .beforeInit
        groupNameHints = GroupNameHints(of: .readOnlyGraph(of: self, queryFields: Self.queryFields))
        gateSchema = GraphQLGateSchema(endpoint: self)
    }

    /// The root query fields of the endpoint. Each one is a field of the group
    /// `environment` with the same name.
    static let queryFields = ["now", "os", "variables"]

    /// The marks of the fields: a mark with no operation on each root field
    /// (``queryFields``). Each one reads, and no tool has an operation of the
    /// environment. The group gives the same.
    public let fieldMarks = GraphQLFieldMarks(
        GraphQLToolFieldMarks.queryReadMarks(of: queryFields))

    /// The group `environment` of the namespace: a graph with no changes,
    /// because the endpoint keeps no state and has no change feed.
    public var catalogGroup: GraphQLCatalogGroup {
        groupNameHints.applied(to: .readOnlyGraph(of: self, queryFields: Self.queryFields))
    }

    /// The schema of the endpoint in SDL. The schema is built once for each
    /// process; when that build fails, the text is empty and each call throws
    /// the error of the build.
    public var schema: String {
        switch EnvironmentGraphAPI.builtSchema {
        case .success(let built):
            printSchema(schema: built.schema)
        case .failure:
            ""
        }
    }

    /// Runs one GraphQL document.
    ///
    /// The gate runs at the door for each call, and its denial is final
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:gateSchema:)``):
    /// a document that does not parse, does not validate or cannot run never
    /// reaches the engine. A wrong name gets its correction with the real
    /// name of a name hint of the endpoint (``nameHints``).
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent.
    /// - Returns: The GraphQL response as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        let hints = nameHints
        return try await gatedRun(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: hints,
            gateSchema: gateSchema
        ) {
            try await api().respond(
                to: query, variables: variables, operationName: operationName, nameHints: hints,
                formattedWith: .sortedKeys, context: EnvironmentGraphContext())
        }
    }

    /// Starts one GraphQL subscription. The schema has no subscription (see
    /// ``EnvironmentGraph``), thus the stream gives one response with the
    /// error of the document, and then ends.
    ///
    /// The gate runs at the door first, and its denial is final
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:gateSchema:)``):
    /// a denied document gives one response with the denial, and the stream
    /// ends with no run of the engine.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent. The
    ///     gate at the door reads it.
    /// - Returns: The GraphQL response of each event as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        let hints = nameHints
        return try await gatedFeed(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: hints,
            gateSchema: gateSchema
        ) {
            try await api().subscribe(
                to: query, variables: variables, operationName: operationName, nameHints: hints,
                formattedWith: .sortedKeys, context: EnvironmentGraphContext())
        }
    }

    /// The Graphiti engine of a call: the schema of the process and the
    /// resolver of this endpoint.
    ///
    /// - Returns: The engine.
    /// - Throws: The error of a schema build that failed.
    private func api() throws -> EnvironmentGraphAPI {
        EnvironmentGraphAPI(resolver: resolver, schema: try EnvironmentGraphAPI.builtSchema.get())
    }
}
