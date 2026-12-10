import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the one GraphQL endpoint `sah` over the composed schema (M4 of the unified namespace): its name, its
/// scope, its schema and its version, the refusals of its build, and its runs through the composer with the session
/// and the gate of the host.
@Suite("ComposedGraphQLEndpointTests")
struct ComposedGraphQLEndpointTests {
    /// The decoded response of a run.
    struct Response: Decodable {
        /// The `errors` of the response, each as a map.
        let errors: [Map]?

        /// The `extensions.code` of the first error, or `nil` when the response has no error.
        var firstCode: String? {
            errors?.first?.dictionary?["extensions"]?.dictionary?["code"]?.string
        }
    }

    /// The fixtures of the static groups.
    typealias Fixtures = ComposedGraphQLSchemaFixtures

    /// The session of the runs of a case.
    private static let session = "session-1"

    /// The probe of the case.
    let probe = CompositionProbe()

    /// The endpoint over the `notes` and `tags` groups of the probe.
    let endpoint: ComposedGraphQLEndpoint

    /// Makes the endpoint of a case.
    ///
    /// - Throws: An error of the build of the endpoint.
    init() throws {
        endpoint = try ComposedGraphQLEndpoint(
            groups: [CompositionGroups.tags(probe: probe), CompositionGroups.notes(probe: probe)],
            gate: .rootRunWithNoHostRule)
    }

    // MARK: - Helpers

    /// Gives a static group with the version of its endpoint.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - version: The version of the endpoint of its package.
    /// - Returns: The group, with an endpoint of that version.
    private static func group(_ group: GraphQLCatalogGroup, version: String) -> GraphQLCatalogGroup {
        let endpoint = Fixtures.StubEndpoint(name: group.name, version: version, scope: group.scope)
        return group.with { _ in endpoint }
    }

    /// Gives the error that the build of an endpoint over some groups throws.
    ///
    /// - Parameter groups: The groups.
    /// - Returns: The error.
    /// - Throws: When the build throws no `GraphQLCompositionError`.
    private static func buildError(of groups: [GraphQLCatalogGroup]) throws -> GraphQLCompositionError {
        let error = #expect(throws: GraphQLCompositionError.self) {
            try ComposedGraphQLEndpoint(groups: groups, gate: .rootRunWithNoHostRule)
        }
        return try #require(error)
    }

    /// Runs one document on the endpoint for the session of the case, and decodes the response.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - gate: The gate of the call.
    /// - Returns: The response.
    /// - Throws: A fault of the run, or a response that does not decode.
    private func run(_ query: String, gate: ComposedGraphQLGate = .rootRunWithNoHostRule) async throws -> Response {
        let json = try await endpoint.with(session: Self.session, gate: gate).execute(
            query: query, variables: [:], operationName: nil, viewer: nil)
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// Starts a subscription on the endpoint for the session of the case, and decodes its first response.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - gate: The gate of the call.
    /// - Returns: The first response.
    /// - Throws: A fault of the run, a stream with no response, or a response that does not decode.
    private func firstEvent(
        of query: String, gate: ComposedGraphQLGate = .rootRunWithNoHostRule
    ) async throws -> Response {
        let stream = try await endpoint.with(session: Self.session, gate: gate).subscribe(
            query: query, variables: [:], operationName: nil, viewer: nil)
        var iterator = stream.makeAsyncIterator()
        let json = try #require(try await iterator.next())
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// The subscription to the standard feed of the `notes` group.
    private static let notesFeed = "subscription { notesChanged { cursor } }"

    // MARK: - The description

    @Test("the name of the endpoint is sah")
    func nameIsSah() {
        #expect(endpoint.name == "sah")
    }

    @Test("the scope of the endpoint is server")
    func scopeIsServer() {
        #expect(endpoint.scope == .server)
    }

    @Test("the schema of the endpoint is the composed SDL of its groups")
    func schemaIsTheComposedSDL() throws {
        let groups = [Fixtures.tags, Fixtures.notes]

        #expect(
            try ComposedGraphQLEndpoint(groups: groups, gate: .rootRunWithNoHostRule).schema
                == ComposedGraphQLSchema(groups: groups).sdl)
    }

    @Test("the name hints of the endpoint are the composed name hints of its groups, with the hint of notes")
    func nameHintsAreTheComposedHints() throws {
        let groups = [try CompositionGroups.tags(probe: probe), try CompositionGroups.notes(probe: probe)]

        #expect(
            try ComposedGraphQLEndpoint(groups: groups, gate: .rootRunWithNoHostRule).nameHints
                == GraphQLCatalogGroup.composedNameHints(of: groups))
    }

    @Test("the version of the endpoint is the composed version of its groups, sorted by name")
    func versionIsTheComposedVersion() throws {
        let groups = [Self.group(Fixtures.tags, version: "7"), Self.group(Fixtures.notes, version: "3")]

        #expect(try ComposedGraphQLEndpoint(groups: groups, gate: .rootRunWithNoHostRule).version == "notes:3,tags:7")
    }

    // MARK: - The build

    @Test("a group version that isValidVersionPart refuses is refused with invalidVersionPart")
    func invalidGroupVersionIsRefused() throws {
        let groups = [Self.group(Fixtures.notes, version: "3:1")]

        #expect(try Self.buildError(of: groups) == .invalidVersionPart(group: "notes", text: "3:1"))
    }

    @Test("a group name that isValidVersionPart refuses is refused with invalidVersionPart")
    func invalidGroupNameIsRefused() throws {
        let groups = [Fixtures.group("no,tes", sdl: Fixtures.readOnlySDL, fields: GraphQLCatalogGroup.Fields())]

        #expect(try Self.buildError(of: groups) == .invalidVersionPart(group: "no,tes", text: "no,tes"))
    }

    @Test("the build calls the endpoint resolver of each group with no session")
    func buildCallsEachResolverWithNoSession() {
        #expect(probe.current.sessions == [nil, nil])
    }

    @Test("the endpoint of a session has the schema of the endpoint with no session")
    func endpointOfASessionHasTheSameSchema() {
        #expect(endpoint.with(session: Self.session, gate: .rootRunWithNoHostRule).schema == endpoint.schema)
    }

    // MARK: - The runs

    @Test("execute runs the document through the composer with the session of the endpoint")
    func executeRunsWithTheSession() async throws {
        _ = try await run("{ notes { cursor } }")

        #expect(probe.current.sessions.last == Self.session)
    }

    @Test("execute runs the gate of the host before any group runs")
    func executeRunsTheGate() async throws {
        let response = try await run(
            "{ notes { cursor } }",
            gate: ComposedGraphQLGate(checks: [], isChildRun: false, sessionGroups: ["tags"], folderCheck: nil))

        #expect(response.firstCode == ComposedGraphQLRefusal.unknownGroupCode)
    }

    @Test("subscribe starts the feed through the composer with the session of the endpoint")
    func subscribeRunsWithTheSession() async throws {
        _ = try await firstEvent(of: Self.notesFeed)

        #expect(probe.current.sessions.last == Self.session)
    }

    @Test("subscribe runs the gate of the host before the feed starts")
    func subscribeRunsTheGate() async throws {
        let response = try await firstEvent(
            of: Self.notesFeed,
            gate: ComposedGraphQLGate(checks: [], isChildRun: false, sessionGroups: ["tags"], folderCheck: nil))

        #expect(response.firstCode == ComposedGraphQLRefusal.unknownGroupCode)
    }
}
