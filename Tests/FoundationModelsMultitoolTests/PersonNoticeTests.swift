// `PersonNoticeTests` — the person notice of a model's change (TestudoApp
// D78 (c); Extras `PersonNotice`): each mutation of the `mcpServers` and
// `sessions` endpoints that the agent makes gives one notice in
// `extensions.notice` and one post to the sink of the host. A person's own
// change gives none. The composer keeps the notices of each package response
// in the composed response, with the group path of the selection, and a
// `tools.graphql` call in a snippet posts each notice to the sink one time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool

@Suite("PersonNoticeTests", .ownsTemporaryDirectories)
struct PersonNoticeTests {
    /// The session fixtures.
    private typealias Fixtures = SessionsToolFixtures

    /// The time of each trash of the MCP registry: no case reads the clock of the system.
    private static let trashTime = Date(timeIntervalSince1970: 1_800_000_000)

    /// The name of the MCP server of each case.
    private static let serverName = "github"

    /// The noun of an MCP server in the text for the person.
    private static let serverNoun = "MCP server"

    /// The noun of a session in the text for the person.
    private static let sessionNoun = "session"

    /// The title of the target session of each sessions case.
    private static let sessionTitle = "Parser review"

    /// The client of a person's own change.
    private static let person = GraphQLViewer(clientId: "client-test")

    /// The mutation that moves the note `n1` of the test package `notes` to the Trash.
    private static let trashNote = #"mutation { notes { trash(input: {id: "n1"}) { id } } }"#

    /// The snippet that runs ``trashNote`` through `tools.graphql`.
    private static let trashNoteSnippet = "return await tools.graphql('\(trashNote)');"

    /// The probe of the composed cases.
    let probe = CompositionProbe()

    // MARK: - Helpers

    /// Gives the `mcpServers` endpoint over a registry with one server.
    ///
    /// - Parameter entry: The server.
    /// - Returns: The endpoint and its registry.
    private static func mcpServers(
        _ entry: MCPServerEntry = server(enabled: true)
    ) -> (graph: MCPServersGraph, registry: MCPServerRegistry) {
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage([entry]), now: { trashTime })
        return (MCPServersGraph.endpoint(of: registry), registry)
    }

    /// Gives the stdio server of each MCP case.
    ///
    /// - Parameter enabled: `true` when the host connects the server.
    /// - Returns: The server.
    private static func server(enabled: Bool) -> MCPServerEntry {
        MCPServerEntry(name: serverName, transport: .stdio(command: "/bin/echo", args: [], env: [:]), enabled: enabled)
    }

    /// Runs a document on an endpoint and gives the notices of its response.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - viewer: The client of the call, or `nil` for the agent.
    ///   - endpoint: The endpoint.
    /// - Returns: The notices of the response.
    /// - Throws: A fault of the call, or a response that is not a GraphQL response.
    private static func notices(
        of document: String, viewer: GraphQLViewer? = nil, on endpoint: some GraphQLEndpoint
    ) async throws -> [PersonNotice] {
        let json = try await asRootModel(viewer: viewer) {
            try await endpoint.execute(query: document, variables: [:], operationName: nil, viewer: viewer)
        }
        return try PersonNotice.notices(inResponse: json)
    }

    /// Gives the notice of a model's change of the MCP server of each case.
    ///
    /// - Parameter kind: What the model did.
    /// - Returns: The notice.
    private static func serverNotice(_ kind: PersonNotice.Kind) -> PersonNotice {
        PersonNotice(noun: serverNoun, itemID: serverName, itemName: serverName, kind: kind)
    }

    /// Gives a registry with no tool and the test groups `notes` and `tags`.
    ///
    /// - Returns: The registry.
    /// - Throws: An error of the schema builder of a test package.
    private func registry() throws -> MultiTool.Registry {
        MultiTool.Registry(
            surface: APISurface(entries: []), tools: [:],
            graphQLGroups: [
                try CompositionGroups.notes(probe: probe, fieldMarks: ComposedGraphQLPrePassTests.marks),
                try CompositionGroups.tags(probe: probe),
            ])
    }

    /// Gives one tool of the mount of a registry.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The tool.
    /// - Throws: An error of the mount, or no tool of the type in it.
    private static func mounted<Mounted>(_: Mounted.Type, of registry: MultiTool.Registry) throws -> Mounted {
        try #require(try registry.makeSessionTools(selection: nil).compactMap { $0 as? Mounted }.first)
    }

    // MARK: - mcpServers

    @Test("a model's disable of an MCP server gives one notice that it turned off the server")
    func aModelsDisableGivesATurnedOffNotice() async throws {
        let notices = try await Self.notices(
            of: #"mutation { updateMCPServer(input: {id: "github", enabled: false}) { id } }"#,
            on: Self.mcpServers().graph)

        #expect(notices == [Self.serverNotice(.turnedOff)])
    }

    @Test("the text of the notice of a model's disable is for the person")
    func theDisableNoticeHasThePersonText() async throws {
        let notices = try await Self.notices(
            of: #"mutation { updateMCPServer(input: {id: "github", enabled: false}) { id } }"#,
            on: Self.mcpServers().graph)

        #expect(notices.map(\.text) == ["The agent turned off the MCP server \u{201C}github\u{201D}."])
    }

    @Test("a person's own disable of an MCP server gives no notice")
    func aPersonsDisableGivesNoNotice() async throws {
        let notices = try await Self.notices(
            of: #"mutation { updateMCPServer(input: {id: "github", enabled: false}) { id } }"#, viewer: Self.person,
            on: Self.mcpServers().graph)

        #expect(notices.isEmpty)
    }

    @Test("a model's enable of an MCP server gives a notice that it turned on the server")
    func aModelsEnableGivesATurnedOnNotice() async throws {
        let notices = try await Self.notices(
            of: #"mutation { updateMCPServer(input: {id: "github", enabled: true}) { id } }"#,
            on: Self.mcpServers(Self.server(enabled: false)).graph)

        #expect(notices == [Self.serverNotice(.turnedOn)])
    }

    @Test("a model's edit of an MCP server gives a notice that it changed the server")
    func aModelsEditGivesAChangedNotice() async throws {
        let notices = try await Self.notices(
            of: #"mutation { updateMCPServer(input: {id: "github", addTags: ["work"]}) { id } }"#,
            on: Self.mcpServers().graph)

        #expect(notices == [Self.serverNotice(.changed)])
    }

    @Test("a model's add of an MCP server gives a notice that it added the server")
    func aModelsAddGivesAnAddedNotice() async throws {
        let notices = try await Self.notices(
            of: #"mutation { addMCPServer(input: {id: "linear", command: "/bin/echo"}) { id } }"#,
            on: Self.mcpServers().graph)

        #expect(notices == [PersonNotice(noun: Self.serverNoun, itemID: "linear", itemName: "linear", kind: .added)])
    }

    @Test("a model's trash of an MCP server gives a notice that it moved the server to the Trash")
    func aModelsTrashGivesAMovedToTrashNotice() async throws {
        let notices = try await Self.notices(
            of: #"mutation { trashMCPServer(input: {id: "github"}) { id } }"#, on: Self.mcpServers().graph)

        #expect(notices == [Self.serverNotice(.movedToTrash)])
    }

    @Test("a model's restore of an MCP server gives a notice that it put the server back")
    func aModelsRestoreGivesAPutBackNotice() async throws {
        let (graph, registry) = Self.mcpServers()
        _ = try await registry.trash(named: Self.serverName, at: Self.trashTime)

        let notices = try await Self.notices(
            of: #"mutation { restoreMCPServer(input: {id: "github"}) { id } }"#, on: graph)

        #expect(notices == [Self.serverNotice(.putBack)])
    }

    @Test("a model's empty of the Trash gives a notice that it deleted each server for good")
    func aModelsEmptyTrashGivesADeletedForGoodNotice() async throws {
        let (graph, registry) = Self.mcpServers()
        _ = try await registry.trash(named: Self.serverName, at: Self.trashTime)

        let notices = try await Self.notices(of: "mutation { emptyTrash(input: {}) { count } }", on: graph)

        #expect(notices == [Self.serverNotice(.deletedForGood)])
    }

    // MARK: - sessions

    /// Runs a document on the `sessions` endpoint of a directory as the agent of a caller session, and gives the
    /// notices of its response.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - directory: The directory.
    /// - Returns: The notices of the response.
    /// - Throws: A fault of the call, or a response that is not a GraphQL response.
    private static func sessionNotices(
        of document: String, in directory: InMemorySessionDirectory
    ) async throws -> [PersonNotice] {
        try await Fixtures.asCaller(in: directory) { _ in
            try await notices(of: document, on: SessionsGraph.endpoint(of: directory))
        }
    }

    /// Gives a directory with a launcher and one session with the title of the cases.
    ///
    /// - Returns: The directory and the session.
    private static func sessionDirectory() -> (directory: InMemorySessionDirectory, target: SessionSummary) {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary(title: sessionTitle)
        directory.register(target)
        return (directory, target)
    }

    /// Gives the notice of a model's change of the target session.
    ///
    /// - Parameters:
    ///   - target: The session.
    ///   - kind: What the model did.
    /// - Returns: The notice.
    private static func sessionNotice(_ target: SessionSummary, _ kind: PersonNotice.Kind) -> PersonNotice {
        PersonNotice(noun: sessionNoun, itemID: target.id.ulidString, itemName: sessionTitle, kind: kind)
    }

    @Test("a model's tag of a session gives a notice that it changed the session")
    func aModelsTagOfASessionGivesAChangedNotice() async throws {
        let (directory, target) = Self.sessionDirectory()

        let notices = try await Self.sessionNotices(
            of: "mutation { tagSession(input: {id: \"\(target.id.ulidString)\", tags: [\"review\"]}) { id } }",
            in: directory)

        #expect(notices == [Self.sessionNotice(target, .changed)])
    }

    @Test("a person's own tag of a session gives no notice")
    func aPersonsTagOfASessionGivesNoNotice() async throws {
        let (directory, target) = Self.sessionDirectory()

        let notices = try await Self.notices(
            of: "mutation { tagSession(input: {id: \"\(target.id.ulidString)\", tags: [\"review\"]}) { id } }",
            viewer: Self.person, on: SessionsGraph.endpoint(of: directory))

        #expect(notices.isEmpty)
    }

    @Test("a model's trash of a session gives a notice that it moved the session to the Trash")
    func aModelsTrashOfASessionGivesAMovedToTrashNotice() async throws {
        let (directory, target) = Self.sessionDirectory()

        let notices = try await Self.sessionNotices(
            of: "mutation { trashSession(input: {id: \"\(target.id.ulidString)\"}) { id } }", in: directory)

        #expect(notices == [Self.sessionNotice(target, .movedToTrash)])
    }

    @Test("a model's restore of a session gives a notice that it put the session back")
    func aModelsRestoreOfASessionGivesAPutBackNotice() async throws {
        let (directory, target) = Self.sessionDirectory()
        _ = try await directory.trash(target.id, by: .user(clientID: Self.person.clientId))

        let notices = try await Self.sessionNotices(
            of: "mutation { restoreSession(input: {id: \"\(target.id.ulidString)\"}) { id } }", in: directory)

        #expect(notices == [Self.sessionNotice(target, .putBack)])
    }

    @Test("a model's empty of the Trash gives a notice that it deleted each session for good")
    func aModelsEmptyTrashGivesADeletedForGoodNoticeForEachSession() async throws {
        let (directory, target) = Self.sessionDirectory()
        _ = try await directory.trash(target.id, by: .user(clientID: Self.person.clientId))

        let notices = try await Self.sessionNotices(of: "mutation { emptyTrash(input: {}) { count } }", in: directory)

        #expect(notices == [Self.sessionNotice(target, .deletedForGood)])
    }

    @Test("a model's fork of a session gives a notice that it added a session")
    func aModelsForkGivesAnAddedNotice() async throws {
        let (directory, target) = Self.sessionDirectory()

        let notices = try await Self.sessionNotices(
            of: "mutation { forkSession(input: {id: \"\(target.id.ulidString)\"}) { id } }", in: directory)

        #expect(notices.map(\.kind) == [.added])
    }

    @Test("a model's add of a session gives a notice that it added a session")
    func aModelsAddOfASessionGivesAnAddedNotice() async throws {
        let (directory, _) = Self.sessionDirectory()

        let notices = try await Self.sessionNotices(
            of: "mutation { addSession(input: {agent: \"\(Fixtures.agentID)\", message: \"Go.\"}) { id } }",
            in: directory)

        #expect(notices.map(\.kind) == [.added])
    }

    // MARK: - The composer and tools.graphql

    @Test("a composed call gives extensions.notice with the group path of the selection")
    func aComposedCallGivesTheNoticeWithTheGroupPath() async throws {
        let tool = try Self.mounted(UnifiedGraphQLTool.self, of: try registry())

        let json = try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: Self.trashNote)) }

        #expect(try PersonNotice.notices(inResponse: json).map(\.groupPath) == ["mutation.notes"])
    }

    @Test("a direct graphql call posts each notice to the sink of the host one time")
    func aDirectCallPostsEachNoticeOneTime() async throws {
        let tool = try Self.mounted(UnifiedGraphQLTool.self, of: try registry())

        let posted = try await withPersonNoticeSink { sink in
            _ = try await tool.call(arguments: GraphQLArguments(query: Self.trashNote))
            return sink.notices
        }

        #expect(posted.count == 1)
    }

    @Test("a mutation of tools.graphql in a snippet posts each notice to the sink of the host one time")
    func aSnippetMutationPostsEachNoticeOneTime() async throws {
        let runCode = try Self.mounted(MultiTool.self, of: try registry())

        let posted = try await withPersonNoticeSink { sink in
            _ = try await runCode.call(arguments: RunCodeArguments(code: Self.trashNoteSnippet))
            return sink.notices
        }

        #expect(posted.count == 1)
    }
}
