// `MCPServersGroupTests` — the group `mcpServers` of the unified GraphQL
// namespace (Extras `docs/SHARED-SURFACES.md`, "The unified namespace",
// parts 3 to 5): its fields, its feed, its endpoint, and the switch of a
// server through `update`. `MCPServersCatalogTests` runs the group check.
//
// Each case uses its own registry over an `InMemoryMCPServerStorage`. No case
// reads a clock or waits for a time.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

@Suite("MCPServersGroupTests")
struct MCPServersGroupTests {
    /// The standard fields of the group, with the root field of the endpoint
    /// of each one.
    private static let standardFields = GraphQLCatalogGroup.Fields(
        query: [
            "list": "mcpServers", "show": "mcpServer", "search": "searchMCPServers", "diagnostics": "diagnostics",
            "cursor": "cursor",
        ],
        mutation: [
            "add": "addMCPServer", "update": "updateMCPServer", "trash": "trashMCPServer",
            "restore": "restoreMCPServer", "emptyTrash": "emptyTrash",
        ])

    /// A registry with one stdio server that is on, its tool and its group.
    private struct Setup {
        let registry: MCPServerRegistry

        let tool: MCPServersTool

        let group: GraphQLCatalogGroup

        init() throws {
            let entry = MCPServerEntry(
                name: "github", transport: .stdio(command: "/bin/github", args: [], env: [:]), enabled: true)
            registry = MCPServerRegistry(
                storage: InMemoryMCPServerStorage([entry]), secrets: MCPServerSecretsTests.RecordingSecrets(),
                connections: MCPServersCatalogTests.RecordingConnections())
            tool = try MCPServersTool(registry: registry) { _ in true }
            group = try #require(tool.graphQLGroups.first)
        }
    }

    /// The names of the root fields of one root type of an SDL.
    ///
    /// - Parameters:
    ///   - sdl: The SDL.
    ///   - root: The root type.
    /// - Returns: The names, or none when the SDL has no such root type.
    /// - Throws: An error when the SDL does not build.
    private static func rootFields(of sdl: String, _ root: KeyPath<GraphQLSchema, GraphQLObjectType?>) throws
        -> Set<String>
    {
        Set(try buildSchema(source: sdl)[keyPath: root].map { type in try type.fields().keys } ?? [])
    }

    @Test("the tool gives one group mcpServers of the form catalog, with the noun table and the server scope")
    func theToolGivesTheGroup() throws {
        let setup = try Setup()

        #expect(setup.tool.graphQLGroups.count == 1)
        #expect(setup.group.name == MCPServersGraph.endpointName)
        #expect(setup.group.form == .catalog)
        #expect(setup.group.scope == .server)
        #expect(setup.group.noun?.plural == MCPServerNames.server.plural)
    }

    @Test("the standard fields of the group delegate to the root fields of the endpoint")
    func theStandardFields() throws {
        #expect(try Setup().group.standardFields == Self.standardFields)
    }

    @Test("the group has the feed mcpServersChanged, and no field that is not standard")
    func theFeedAndNoExtraField() throws {
        let group = try Setup().group

        #expect(group.feeds == ["mcpServersChanged": "changes"])
        #expect(group.extraFields == GraphQLCatalogGroup.Fields())
    }

    @Test("the SDL of the group is the static SDL of the endpoint, with no registry")
    func theStaticSDL() throws {
        #expect(try Setup().group.sdl == MCPServersGraph.sdl)
    }

    @Test("each field of the group delegates to a root field of the endpoint, of the right root type")
    func eachFieldDelegates() throws {
        let group = try Setup().group

        #expect(try Set(group.standardFields.query.values).isSubset(of: Self.rootFields(of: group.sdl, \.queryType)))
        #expect(
            try Set(group.standardFields.mutation.values).isSubset(of: Self.rootFields(of: group.sdl, \.mutationType)))
        #expect(try Set(group.feeds.values).isSubset(of: Self.rootFields(of: group.sdl, \.subscriptionType)))
    }

    @Test("the group gives the endpoint of the tool, with a session and with no session")
    func theEndpoint() throws {
        let setup = try Setup()
        let endpoint = MCPServersGraph.endpoint(of: setup.registry)

        for session in [nil, "session-1"] as [String?] {
            #expect(setup.group.endpoint(session) as? MCPServersGraph === endpoint)
        }
    }

    @Test("the group has no enable and no disable: update with enabled false turns a server off")
    func updateTurnsAServerOff() async throws {
        let setup = try Setup()
        let update = try #require(setup.group.standardFields.mutation[GraphQLCatalogGroup.Standard.update])

        let reply = try await GraphQLReply.run(
            "mutation { \(update)(input: {id: \"github\", enabled: false}) { id enabled } }",
            on: MCPServersGraph.endpoint(of: setup.registry))

        #expect(try reply.object(update)["enabled"] as? Bool == false)
        #expect(setup.group.standardFields.mutation.keys.filter { ["enable", "disable"].contains($0) }.isEmpty)
    }
}
