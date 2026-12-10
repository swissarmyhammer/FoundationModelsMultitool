import Foundation
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the release of the groups of a composed endpoint.
///
/// The GraphQL library keeps the object types of each schema that it builds for the life of the process, because the
/// `fields` thunk of each type holds the type map that holds the type. So the resolvers on those types must not hold a
/// group. Each case watches the object of a group with a weak reference: the probe of the test group `notes`, the
/// graph of the real group `mcpServers`, and the endpoint of the real group `sessions`. A weak reference that is `nil`
/// after the close, or after the release of the last holder, shows that nothing keeps the object. No case reads a
/// clock.
@Suite("ComposedGraphQLReleaseTests")
struct ComposedGraphQLReleaseTests {
    /// The decoded response of a call.
    typealias Response = ComposedGraphQLPrePassTests.Response

    /// A document that lists the first note.
    static let listQuery = UnifiedGraphQLToolTests.listQuery

    /// A subscription to the feed of the notes.
    static let feedQuery = "subscription { notesChanged(after: null) { cursor } }"

    /// The weak references to the objects of the groups of one case.
    struct Watches {
        /// The probe of the test group `notes`, which its endpoint resolver holds.
        weak var probe: CompositionProbe?

        /// The graph of the group `mcpServers`, which its endpoint resolver holds.
        weak var graph: MCPServersGraph?

        /// The endpoint of the group `sessions`, which its endpoint resolver holds.
        weak var sessions: SessionsGraph?
    }

    // MARK: - Helpers

    /// Gives the test group `notes` over a probe, the group `mcpServers` over a graph, and the group `sessions` over
    /// an endpoint, in that order.
    ///
    /// - Parameters:
    ///   - probe: The probe of the `notes` group.
    ///   - graph: The graph of the `mcpServers` group.
    ///   - sessions: The endpoint of the `sessions` group.
    /// - Returns: The groups.
    /// - Throws: An error of the schema builder of the test package.
    private static func groups(probe: CompositionProbe, graph: MCPServersGraph, sessions: SessionsGraph) throws
        -> [GraphQLCatalogGroup]
    {
        [try CompositionGroups.notes(probe: probe), graph.catalogGroup, sessions.catalogGroup]
    }

    /// Gives a new endpoint of the group `sessions`, over a directory with no session.
    ///
    /// - Returns: The endpoint.
    private static func makeSessions() -> SessionsGraph {
        SessionsGraph.endpoint(of: InMemorySessionDirectory())
    }

    /// Gives a new graph of the group `mcpServers`, over a registry with no server.
    ///
    /// - Returns: The graph.
    static func makeGraph() -> MCPServersGraph {
        MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage([])))
    }

    /// Runs one document on an endpoint, and decodes the response.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - endpoint: The endpoint.
    ///   - viewer: The client of the call, or `nil` for the agent. The default is `nil`.
    /// - Returns: The response.
    /// - Throws: A fault of the run, or a response that does not decode.
    static func run(_ query: String, on endpoint: ComposedGraphQLEndpoint, viewer: GraphQLViewer? = nil) async throws
        -> Response
    {
        let json = try await asRootModel(viewer: viewer) {
            try await endpoint.execute(query: query, variables: [:], operationName: nil, viewer: viewer)
        }
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// Starts one subscription on an endpoint, and decodes its first response.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - endpoint: The endpoint.
    /// - Returns: The first response.
    /// - Throws: A fault of the run, a stream with no response, or a response that does not decode.
    private static func firstEvent(of query: String, on endpoint: ComposedGraphQLEndpoint) async throws -> Response {
        let stream = try await endpoint.subscribe(query: query, variables: [:], operationName: nil, viewer: nil)
        var events = stream.makeAsyncIterator()
        let json = try #require(try await events.next())
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// Builds an endpoint over the groups of a new probe and a new graph, runs one query on it, and closes it. The
    /// endpoint stays, and the case holds no other reference to the probe or to the graph.
    ///
    /// - Returns: The closed endpoint, and the watches of the probe and of the graph.
    /// - Throws: An error of the build of the endpoint, or of the run.
    private static func closedEndpoint() async throws -> (endpoint: ComposedGraphQLEndpoint, watches: Watches) {
        var watches = Watches()
        let endpoint: ComposedGraphQLEndpoint
        do {
            let probe = CompositionProbe()
            let graph = makeGraph()
            let sessions = makeSessions()
            watches.probe = probe
            watches.graph = graph
            watches.sessions = sessions
            endpoint = try ComposedGraphQLEndpoint(
                groups: try groups(probe: probe, graph: graph, sessions: sessions), gate: .rootRunWithNoHostRule)
        }
        _ = try await run(listQuery, on: endpoint)
        endpoint.close()
        return (endpoint, watches)
    }

    /// Builds an endpoint over the groups of a new probe and a new graph, runs one query on it, and releases it with
    /// no close.
    ///
    /// - Returns: The watches of the probe and of the graph.
    /// - Throws: An error of the build of the endpoint, or of the run.
    private static func releasedEndpoint() async throws -> Watches {
        var watches = Watches()
        do {
            let probe = CompositionProbe()
            let graph = makeGraph()
            let sessions = makeSessions()
            watches.probe = probe
            watches.graph = graph
            watches.sessions = sessions
            let endpoint = try ComposedGraphQLEndpoint(
                groups: try groups(probe: probe, graph: graph, sessions: sessions), gate: .rootRunWithNoHostRule)
            _ = try await run(listQuery, on: endpoint)
        }
        return watches
    }

    /// Mounts the session tools of a registry over the groups of a new probe and a new graph, runs one document on
    /// the `graphql` tool, and ends the session as a host does: the host releases the tools and the staging.
    ///
    /// - Returns: The watches of the probe and of the graph.
    /// - Throws: An error of the mount, or of the call.
    private static func endedSession() async throws -> Watches {
        var watches = Watches()
        do {
            let probe = CompositionProbe()
            let graph = makeGraph()
            let sessions = makeSessions()
            watches.probe = probe
            watches.graph = graph
            watches.sessions = sessions
            let registry = MultiTool.Registry(
                surface: APISurface(entries: []), tools: [:],
                graphQLGroups: try groups(probe: probe, graph: graph, sessions: sessions))
            let mounted = try registry.makeSessionToolsAndStaging(selection: nil)
            let tool = try #require(mounted.tools.compactMap { tool in tool as? UnifiedGraphQLTool }.first)
            _ = try await tool.call(arguments: GraphQLArguments(query: listQuery))
        }
        return watches
    }

    /// A mutation of two groups: `notes` runs first, then `tags`, because the root fields of a mutation run in
    /// series.
    static let twoGroupMutation =
        #"mutation { notes { add(input: {title: "a"}) { id } } tags { add(input: {name: "b"}) { name } } }"#

    /// Runs ``twoGroupMutation`` on an endpoint whose `notes` package closes the endpoint after its document runs.
    ///
    /// - Returns: The response.
    /// - Throws: An error of the build of the endpoint, or of the run.
    private static func runClosedDuringTheRun() async throws -> Response {
        let probe = CompositionProbe()
        let closer = EndpointCloser()
        let notes = try CompositionGroups.notes(probe: probe)
        let closing = ClosingEndpoint(base: notes.endpoint(nil), closer: closer)
        let endpoint = try ComposedGraphQLEndpoint(
            groups: [notes.with(endpoint: { _ in closing }), try CompositionGroups.tags(probe: probe)],
            gate: .rootRunWithNoHostRule)
        closer.watch(endpoint)
        return try await run(twoGroupMutation, on: endpoint)
    }

    // MARK: - The close

    @Test("a close during a run gives ENDPOINT_CLOSED for the group that did not run")
    func closeDuringARunGivesEndpointClosed() async throws {
        let response = try await Self.runClosedDuringTheRun()

        #expect(response.firstCode == ComposedGraphQLEndpointClosed.closedCode)
    }

    @Test("a close during a run gives its error under the group that did not run")
    func closeDuringARunGivesTheErrorUnderTheGroupThatDidNotRun() async throws {
        let response = try await Self.runClosedDuringTheRun()

        #expect(response.errors?.first?.dictionary?["path"] == .array([.string("tags")]))
    }

    @Test("a close during a run gives no data for the group that did not run")
    func closeDuringARunGivesNoDataForTheGroupThatDidNotRun() async throws {
        let response = try await Self.runClosedDuringTheRun()

        #expect(response.data?.dictionary?["tags"] == .null)
    }

    @Test("a close during a run keeps the data of the group that ran")
    func closeDuringARunKeepsTheDataOfTheGroupThatRan() async throws {
        let response = try await Self.runClosedDuringTheRun()

        #expect(response.data?.dictionary?["notes"]?.dictionary?["add"] != nil)
    }

    @Test("the close of an endpoint releases the object of the test group")
    func closeReleasesTheProbe() async throws {
        let closed = try await Self.closedEndpoint()

        #expect(closed.watches.probe == nil)
    }

    @Test("the close of an endpoint releases the graph of the group mcpServers")
    func closeReleasesTheGraph() async throws {
        let closed = try await Self.closedEndpoint()

        #expect(closed.watches.graph == nil)
    }

    @Test("the close of an endpoint releases the endpoint of the group sessions")
    func closeReleasesTheSessionsEndpoint() async throws {
        let closed = try await Self.closedEndpoint()

        #expect(closed.watches.sessions == nil)
    }

    @Test("the close of an endpoint leaves it with no group")
    func closeLeavesNoGroup() async throws {
        let closed = try await Self.closedEndpoint()

        #expect(closed.endpoint.composed.groups.isEmpty)
    }

    @Test("a query before the close gives its data")
    func queryBeforeTheCloseGivesItsData() async throws {
        let endpoint = try ComposedGraphQLEndpoint(
            groups: Self.groups(probe: CompositionProbe(), graph: Self.makeGraph(), sessions: Self.makeSessions()),
            gate: .rootRunWithNoHostRule)

        let response = try await Self.run(Self.listQuery, on: endpoint)

        #expect(response.data?.dictionary?["notes"]?.dictionary?["list"] != nil)
    }

    @Test("a query after the close gives ENDPOINT_CLOSED")
    func queryAfterTheCloseGivesEndpointClosed() async throws {
        let closed = try await Self.closedEndpoint()

        let response = try await Self.run(Self.listQuery, on: closed.endpoint)

        #expect(response.firstCode == ComposedGraphQLEndpointClosed.closedCode)
    }

    @Test("a query after the close on a copy of the endpoint for a call gives ENDPOINT_CLOSED")
    func queryOnACopyAfterTheCloseGivesEndpointClosed() async throws {
        let closed = try await Self.closedEndpoint()
        let copy = closed.endpoint.with(session: "session-1", gate: .rootRunWithNoHostRule)

        let response = try await Self.run(Self.listQuery, on: copy)

        #expect(response.firstCode == ComposedGraphQLEndpointClosed.closedCode)
    }

    @Test("a subscription after the close gives ENDPOINT_CLOSED")
    func subscriptionAfterTheCloseGivesEndpointClosed() async throws {
        let closed = try await Self.closedEndpoint()

        let response = try await Self.firstEvent(of: Self.feedQuery, on: closed.endpoint)

        #expect(response.firstCode == ComposedGraphQLEndpointClosed.closedCode)
    }

    // MARK: - The release with no close

    @Test("the release of an endpoint with no close releases the object of the test group")
    func releaseReleasesTheProbe() async throws {
        let watches = try await Self.releasedEndpoint()

        #expect(watches.probe == nil)
    }

    @Test("the release of an endpoint with no close releases the graph of the group mcpServers")
    func releaseReleasesTheGraph() async throws {
        let watches = try await Self.releasedEndpoint()

        #expect(watches.graph == nil)
    }

    @Test("the release of an endpoint with no close releases the endpoint of the group sessions")
    func releaseReleasesTheSessionsEndpoint() async throws {
        let watches = try await Self.releasedEndpoint()

        #expect(watches.sessions == nil)
    }

    // MARK: - The end of a mounted session

    @Test("the end of a mounted session releases the object of the test group")
    func sessionEndReleasesTheProbe() async throws {
        let watches = try await Self.endedSession()

        #expect(watches.probe == nil)
    }

    @Test("the end of a mounted session releases the graph of the group mcpServers")
    func sessionEndReleasesTheGraph() async throws {
        let watches = try await Self.endedSession()

        #expect(watches.graph == nil)
    }

    @Test("the end of a mounted session releases the endpoint of the group sessions")
    func sessionEndReleasesTheSessionsEndpoint() async throws {
        let watches = try await Self.endedSession()

        #expect(watches.sessions == nil)
    }
}

/// The box of the endpoint that ``ClosingEndpoint`` closes. The endpoint is made after its groups, so the box gets it
/// after the build.
final class EndpointCloser: Sendable {
    /// The endpoint to close, or `nil` before ``watch(_:)`` and after ``close()``.
    private let endpoint = Mutex<ComposedGraphQLEndpoint?>(nil)

    /// Keeps the endpoint to close.
    ///
    /// - Parameter endpoint: The endpoint.
    func watch(_ endpoint: ComposedGraphQLEndpoint) {
        self.endpoint.withLock { held in held = endpoint }
    }

    /// Closes the endpoint, and releases it.
    func close() {
        let closed = endpoint.withLock { held in
            defer { held = nil }
            return held
        }
        closed?.close()
    }
}

/// A package endpoint that runs each document on its base endpoint, and then closes the composed endpoint of the
/// case: a close during a run.
struct ClosingEndpoint: GraphQLEndpoint {
    /// The endpoint that runs the documents.
    let base: any GraphQLEndpoint

    /// The box of the composed endpoint to close.
    let closer: EndpointCloser

    /// The name of the base endpoint.
    var name: String {
        base.name
    }

    /// The version of the base endpoint.
    var version: String {
        base.version
    }

    /// The scope of the base endpoint.
    var scope: GraphQLEndpointScope {
        base.scope
    }

    /// The name hints of the base endpoint.
    var nameHints: [String: String] {
        base.nameHints
    }

    /// The SDL of the base endpoint.
    var schema: String {
        base.schema
    }

    /// The marks of the base endpoint, so that the gate sees the operation of each mutation of the base.
    var fieldMarks: GraphQLFieldMarks {
        base.fieldMarks
    }

    /// The count of the stored responses of a subscription of the base endpoint.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation, or `nil`.
    /// - Returns: The count of the base, or `nil` when it does not know.
    func storedResponseCount(ofSubscription query: String, variables: [String: Map], operationName: String?) async
        -> Int?
    {
        await base.storedResponseCount(ofSubscription: query, variables: variables, operationName: operationName)
    }

    /// Runs the document on the base endpoint, then closes the composed endpoint.
    func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        let json = try await base.execute(
            query: query, variables: variables, operationName: operationName, viewer: viewer)
        closer.close()
        return json
    }

    /// Starts the subscription on the base endpoint.
    func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await base.subscribe(query: query, variables: variables, operationName: operationName, viewer: viewer)
    }
}
