import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the cache of the composed schema of the groups: many compositions of equal groups at once (the
/// builds of many registries of one process) compose the schema one time and share it, and each composition keeps its
/// own groups.
@Suite("ComposedSchemaPartsCacheTests", .timeLimit(.minutes(1)))
struct ComposedSchemaPartsCacheTests {
    /// The number of compositions that run at once.
    private static let concurrentBuilds = 30

    /// A document that lists the first note.
    private static let listQuery = ComposedGraphQLReleaseTests.listQuery

    /// The groups of the cases: `notes` and `tags`, each over a probe of its own.
    ///
    /// - Returns: The groups.
    /// - Throws: An error of the schema builder of the test packages.
    private static func groups() throws -> [GraphQLCatalogGroup] {
        let probe = CompositionProbe()
        return [try CompositionGroups.notes(probe: probe), try CompositionGroups.tags(probe: probe)]
    }

    @Test("30 concurrent compositions of equal groups compose the schema once")
    func concurrentCompositionsOfEqualGroupsComposeOnce() async throws {
        let cache = ComposedSchemaPartsCache()
        let all = try (0..<Self.concurrentBuilds).map { _ in try Self.groups() }
        let schemas = try await withThrowingTaskGroup(of: GraphQLSchema.self) { tasks in
            for groups in all {
                tasks.addTask { try ComposedGraphQLSchema(groups: groups, cache: cache).schema }
            }
            return try await tasks.reduce(into: []) { $0.append($1) }
        }
        #expect(cache.builds == 1)
        #expect(schemas.count == Self.concurrentBuilds && schemas.allSatisfy { $0 === schemas[0] })
    }

    @Test("two compositions of equal groups share the one GraphQL schema")
    func equalGroupsShareTheSchema() throws {
        let cache = ComposedSchemaPartsCache()
        let first = try ComposedGraphQLSchema(groups: try Self.groups(), cache: cache)
        let second = try ComposedGraphQLSchema(groups: try Self.groups(), cache: cache)
        #expect(first.schema === second.schema)
    }

    @Test("a composition of other groups composes its own schema")
    func otherGroupsComposeAgain() throws {
        let cache = ComposedSchemaPartsCache()
        _ = try ComposedGraphQLSchema(groups: try Self.groups(), cache: cache)
        _ = try ComposedGraphQLSchema(groups: [try Self.groups()[0]], cache: cache)
        #expect(cache.builds == 2)
    }

    @Test("a group set that does not compose refuses each composition, and composes once")
    func refusalIsCached() throws {
        let cache = ComposedSchemaPartsCache()
        let broken = ComposedGraphQLSchemaFixtures.group(
            "labels", sdl: ComposedGraphQLSchemaFixtures.brokenSDL,
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "labels"]))
        for _ in 0..<2 {
            #expect(throws: GraphQLCompositionError.self) { try ComposedGraphQLSchema(groups: [broken], cache: cache) }
        }
        #expect(cache.builds == 1)
    }

    @Test("the close of one composition leaves the run of an equal composition")
    func closeKeepsTheEqualCompositionRunning() async throws {
        let closed = try ComposedGraphQLEndpoint(groups: try Self.groups(), gate: .rootRunWithNoHostRule)
        let open = try ComposedGraphQLEndpoint(groups: try Self.groups(), gate: .rootRunWithNoHostRule)
        closed.close()
        let response = try await ComposedGraphQLReleaseTests.run(Self.listQuery, on: open)
        #expect(response.errors == nil)
    }

    @Test("the run of a composition after its close gives ENDPOINT_CLOSED")
    func closedCompositionStaysClosed() async throws {
        let closed = try ComposedGraphQLEndpoint(groups: try Self.groups(), gate: .rootRunWithNoHostRule)
        _ = try ComposedGraphQLEndpoint(groups: try Self.groups(), gate: .rootRunWithNoHostRule)
        closed.close()
        let response = try await ComposedGraphQLReleaseTests.run(Self.listQuery, on: closed)
        #expect(response.firstCode == ComposedGraphQLEndpointClosed.closedCode)
    }

    @Test("two equal compositions over different probes each run their own package")
    func equalCompositionsRunTheirOwnPackage() async throws {
        let firstProbe = CompositionProbe()
        let secondProbe = CompositionProbe()
        let first = try ComposedGraphQLEndpoint(
            groups: [try CompositionGroups.notes(probe: firstProbe)], gate: .rootRunWithNoHostRule)
        let second = try ComposedGraphQLEndpoint(
            groups: [try CompositionGroups.notes(probe: secondProbe)], gate: .rootRunWithNoHostRule)
        _ = try await ComposedGraphQLReleaseTests.run(Self.listQuery, on: second)
        #expect(firstProbe.current.runs.isEmpty && !secondProbe.current.runs.isEmpty)
        _ = first
    }

    // MARK: - The fingerprint

    @Test("a group with other name hints has another fingerprint")
    func nameHintsChangeTheFingerprint() throws {
        var group = try Self.groups()[0]
        let before = GroupCompositionFingerprint(of: group)
        group.nameHints = ["Query.old": "new"]
        #expect(GroupCompositionFingerprint(of: group) != before)
    }

    @Test("a group with other feeds has another fingerprint")
    func feedsChangeTheFingerprint() throws {
        var group = try Self.groups()[0]
        let before = GroupCompositionFingerprint(of: group)
        group.feeds = [:]
        #expect(GroupCompositionFingerprint(of: group) != before)
    }

    @Test("a group with another scope has another fingerprint")
    func scopeChangesTheFingerprint() throws {
        var group = try Self.groups()[0]
        let before = GroupCompositionFingerprint(of: group)
        group.scope = group.scope == .server ? .sessionFolder : .server
        #expect(GroupCompositionFingerprint(of: group) != before)
    }

    @Test("a group with another SDL has another fingerprint")
    func sdlChangesTheFingerprint() throws {
        var group = try Self.groups()[0]
        let before = GroupCompositionFingerprint(of: group)
        group.sdl += "\ntype Extra { id: ID }"
        #expect(GroupCompositionFingerprint(of: group) != before)
    }

    @Test("the fingerprint has each stored property of the group but its endpoint")
    func fingerprintHasEachGroupProperty() throws {
        let group = try Self.groups()[0]
        let groupProperties = Set(Mirror(reflecting: group).children.compactMap(\.label))
        let fingerprintProperties = Set(Mirror(reflecting: GroupCompositionFingerprint(of: group)).children.compactMap(\.label))
        #expect(groupProperties.subtracting(["endpoint"]) == fingerprintProperties)
    }
}
