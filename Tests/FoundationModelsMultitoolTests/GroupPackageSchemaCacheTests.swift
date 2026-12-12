import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the cache of the built static SDL of the groups: many builds of one SDL at once (the builds of many
/// registries of one process) parse and build it one time.
@Suite("GroupPackageSchemaCacheTests", .timeLimit(.minutes(1)))
struct GroupPackageSchemaCacheTests {
    /// The number of builds that run at once.
    private static let concurrentBuilds = 30

    /// The static SDL of the group of the cases.
    private static let sdl = "type Query { ping: String } type Mutation { poke: String }"

    /// A group over ``sdl``, or over the SDL that the case gives.
    ///
    /// - Parameter sdl: The SDL of the group.
    /// - Returns: The group.
    private static func group(sdl: String = sdl) -> GraphQLCatalogGroup {
        let endpoint = ComposedGraphQLSchemaFixtures.StubEndpoint(name: "ping", version: "1", scope: .server)
        return GraphQLCatalogGroup(
            name: "ping", noun: NounAliasTable(singular: "ping", plural: "pings"), scope: .server, sdl: sdl,
            standardFields: GraphQLCatalogGroup.Fields(), feeds: [:],
            descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: "ping"), endpoint: { _ in endpoint })
    }

    @Test("a cache that builds one SDL in 30 concurrent builds builds it once")
    func concurrentBuildsOfOneSDLBuildOnce() async throws {
        let cache = GroupPackageSchemaCache()
        await withTaskGroup(of: Void.self) { tasks in
            for _ in 0..<Self.concurrentBuilds {
                tasks.addTask { _ = try? GroupPackageSchema(group: Self.group(), cache: cache) }
            }
        }
        #expect(cache.builds == 1)
    }

    @Test("a cache that gets a second SDL builds it too")
    func anotherSDLBuildsAgain() throws {
        let cache = GroupPackageSchemaCache()
        _ = try GroupPackageSchema(group: Self.group(), cache: cache)
        _ = try GroupPackageSchema(group: Self.group(sdl: "type Query { pong: String }"), cache: cache)
        #expect(cache.builds == 2)
    }

    @Test("the schema of a group is the one shared schema of its SDL")
    func schemaIsTheSharedSchema() throws {
        let package = try GroupPackageSchema(group: Self.group(), cache: GroupPackageSchemaCache())
        #expect(try package.schema === GraphQLSharedSchema.schema(forSource: Self.sdl))
    }

    @Test("an SDL that does not build refuses each build with the group and the reason")
    func invalidSDLRefusesEachBuild() throws {
        let cache = GroupPackageSchemaCache()
        let group = Self.group(sdl: "type Query {")
        for _ in 0..<2 {
            let error = #expect(throws: GraphQLCompositionError.self) {
                try GroupPackageSchema(group: group, cache: cache)
            }
            guard case .invalidGroupSchema(let name, _)? = error else {
                Issue.record("expected invalidGroupSchema, got \(String(describing: error))")
                continue
            }
            #expect(name == "ping")
        }
    }

    @Test("an SDL that does not build is built once for each of its builds")
    func invalidSDLBuildsOnce() {
        let cache = GroupPackageSchemaCache()
        let group = Self.group(sdl: "type Query {")
        for _ in 0..<2 {
            _ = try? GroupPackageSchema(group: group, cache: cache)
        }
        #expect(cache.builds == 1)
    }
}
