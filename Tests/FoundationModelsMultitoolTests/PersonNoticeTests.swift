// `PersonNoticeTests` — the person notice of a model's change (TestudoApp
// D78 (c); Extras `PersonNotice`): each mutation of the `mcpServers` and
// `sessions` endpoints that the agent makes gives one notice in
// `extensions.notice` and one post to the sink of the host. A person's own
// change gives none, and a write that fails gives none. The composer keeps
// the notices of each package response in the composed response, with the
// path of the selection: the field path (`mutation.notes.trash`) for a
// selection with one field of its group, and else the group path
// (`mutation.notes`). A `tools.graphql` call in a snippet posts each notice
// to the sink one time.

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

    /// The name of the MCP server that a case adds.
    private static let addedServerName = "linear"

    /// The name of an MCP server that the registry does not have.
    private static let absentServerName = "absent"

    /// The program of the stdio servers of the cases.
    private static let serverCommand = "/bin/echo"

    /// The first message of a session that a case starts.
    private static let firstMessage = "Go."

    /// The noun of an MCP server in the text for the person.
    private static let serverNoun = "MCP server"

    /// The noun of a session in the text for the person.
    private static let sessionNoun = "session"

    /// The title of the target session of each sessions case.
    private static let sessionTitle = "Parser review"

    /// The title of the subagent session of the target session.
    private static let subagentTitle = "Parser check"

    /// The tag that the sessions cases add and remove.
    private static let tag = "review"

    /// The mutation field that tags a session.
    private static let tagField = "tagSession"

    /// The mutation field that untags a session.
    private static let untagField = "untagSession"

    /// The client of a person's own change.
    private static let person = GraphQLViewer(clientId: "client-test")

    /// The mutation that turns off the MCP server of each case.
    private static let disableServer =
        "mutation { updateMCPServer(input: {id: \"\(serverName)\", enabled: false}) { id } }"

    /// The mutation that deletes each record of a Trash for good.
    private static let emptyEachTrash = "mutation { emptyTrash(input: {}) { count ids } }"

    /// The note `n1` of the test package `notes`.
    private static let firstNote = CompositionNotesResolver.notes[0]

    /// The note `n2` of the test package `notes`.
    private static let secondNote = CompositionNotesResolver.notes[1]

    /// The mutation that moves the note `n1` of the test package `notes` to the Trash.
    private static let trashNote = "mutation { notes { trash(input: {id: \"\(firstNote.id)\"}) { id } } }"

    /// The mutation that moves the notes `n1` and `n2` to the Trash, in two selections of the group `notes`.
    private static let trashTwoNotes =
        "mutation { first: notes { trash(input: {id: \"\(firstNote.id)\"}) { id } } "
        + "second: notes { trash(input: {id: \"\(secondNote.id)\"}) { id } } }"

    /// The mutation that moves the notes `n1` and `n2` to the Trash, in one selection of the group `notes` with the
    /// field `trash` two times.
    private static let trashTwoAliases =
        "mutation { notes { first: trash(input: {id: \"\(firstNote.id)\"}) { id } "
        + "second: trash(input: {id: \"\(secondNote.id)\"}) { id } } }"

    /// The mutation that adds a note and moves the note `n1` to the Trash, in one selection of the group `notes` with
    /// two fields.
    private static let addAndTrashNote =
        "mutation { notes { add(input: {title: \"Three\"}) { id } trash(input: {id: \"\(firstNote.id)\"}) { id } } }"

    /// The snippet that runs ``trashNote`` through `tools.graphql`, and gives the value that it got.
    private static let trashNoteSnippet = "return await tools.graphql('\(trashNote)');"

    /// The notice that the package `notes` posts for a model's trash of a note, with no group path.
    ///
    /// - Parameter note: The note.
    /// - Returns: The notice.
    private static func trashNotice(of note: CompositionNote) -> PersonNotice {
        PersonNotice(
            noun: CompositionNotesResolver.noticeNoun, itemID: note.id, itemName: note.title, kind: .movedToTrash)
    }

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
        return (MCPServersGraph.endpoint(of: registry) { _ in true }, registry)
    }

    /// Gives the stdio server of each MCP case.
    ///
    /// - Parameter enabled: `true` when the host connects the server.
    /// - Returns: The server.
    private static func server(enabled: Bool) -> MCPServerEntry {
        MCPServerEntry(
            name: serverName, transport: .stdio(command: serverCommand, args: [], env: [:]), enabled: enabled)
    }

    /// Runs a document on an endpoint, and gives its response.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - viewer: The client of the call, or `nil` for the agent.
    ///   - endpoint: The endpoint.
    /// - Returns: The response as JSON text.
    /// - Throws: A fault of the call.
    private static func response(
        of document: String, viewer: GraphQLViewer? = nil, on endpoint: some GraphQLEndpoint
    ) async throws -> String {
        try await asRootModel(viewer: viewer) {
            try await endpoint.execute(query: document, variables: [:], operationName: nil, viewer: viewer)
        }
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
        try PersonNotice.notices(inResponse: try await response(of: document, viewer: viewer, on: endpoint))
    }

    /// Gives the notice of a model's change of an MCP server.
    ///
    /// - Parameters:
    ///   - kind: What the model did.
    ///   - name: The name of the server. The default is the server of each case.
    /// - Returns: The notice.
    private static func serverNotice(as kind: PersonNotice.Kind, name: String = serverName) -> PersonNotice {
        PersonNotice(noun: serverNoun, itemID: name, itemName: name, kind: kind)
    }

    /// Gives a registry with no tool and the test groups `notes` and `tags`.
    ///
    /// - Returns: The registry.
    /// - Throws: An error of the schema builder of a test package.
    private func registry() throws -> MultiTool.Registry {
        MultiTool.Registry(
            surface: APISurface(entries: []), tools: [:],
            graphQLGroups: [
                try CompositionGroups.notes(probe: probe),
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
        let notices = try await Self.notices(of: Self.disableServer, on: Self.mcpServers().graph)

        #expect(notices == [Self.serverNotice(as: .turnedOff)])
    }

    @Test("the text of the notice of a model's disable is for the person")
    func theDisableNoticeHasThePersonText() async throws {
        let notices = try await Self.notices(of: Self.disableServer, on: Self.mcpServers().graph)

        #expect(notices.map(\.text) == ["The agent turned off the MCP server \u{201C}github\u{201D}."])
    }

    @Test("a person's own disable of an MCP server gives no notice")
    func aPersonsDisableGivesNoNotice() async throws {
        let notices = try await Self.notices(of: Self.disableServer, viewer: Self.person, on: Self.mcpServers().graph)

        #expect(notices.isEmpty)
    }

    @Test("a model's enable of an MCP server gives a notice that it turned on the server")
    func aModelsEnableGivesATurnedOnNotice() async throws {
        let notices = try await Self.notices(
            of: "mutation { updateMCPServer(input: {id: \"\(Self.serverName)\", enabled: true}) { id } }",
            on: Self.mcpServers(Self.server(enabled: false)).graph)

        #expect(notices == [Self.serverNotice(as: .turnedOn)])
    }

    @Test("a model's edit of an MCP server gives a notice that it changed the server")
    func aModelsEditGivesAChangedNotice() async throws {
        let notices = try await Self.notices(
            of: "mutation { updateMCPServer(input: {id: \"\(Self.serverName)\", addTags: [\"\(Self.tag)\"]}) { id } }",
            on: Self.mcpServers().graph)

        #expect(notices == [Self.serverNotice(as: .changed)])
    }

    @Test("a model's disable with a new tag gives a notice that it changed the server")
    func aModelsDisableWithATagGivesAChangedNotice() async throws {
        let notices = try await Self.notices(
            of: "mutation { updateMCPServer(input: {id: \"\(Self.serverName)\", enabled: false, "
                + "addTags: [\"\(Self.tag)\"]}) { id } }",
            on: Self.mcpServers().graph)

        #expect(notices == [Self.serverNotice(as: .changed)])
    }

    @Test("a model's add of an MCP server gives a notice that it added the server")
    func aModelsAddGivesAnAddedNotice() async throws {
        let notices = try await Self.notices(
            of: "mutation { addMCPServer(input: {id: \"\(Self.addedServerName)\", "
                + "command: \"\(Self.serverCommand)\"}) { id } }",
            on: Self.mcpServers().graph)

        #expect(notices == [Self.serverNotice(as: .added, name: Self.addedServerName)])
    }

    @Test("a model's trash of an MCP server gives a notice that it moved the server to the Trash")
    func aModelsTrashGivesAMovedToTrashNotice() async throws {
        let notices = try await Self.notices(
            of: "mutation { trashMCPServer(input: {id: \"\(Self.serverName)\"}) { id } }", on: Self.mcpServers().graph)

        #expect(notices == [Self.serverNotice(as: .movedToTrash)])
    }

    /// Gives the mutation that puts an MCP server back from the Trash.
    ///
    /// - Parameter name: The name of the server.
    /// - Returns: The mutation.
    private static func restoreServerMutation(named name: String) -> String {
        "mutation { restoreMCPServer(input: {id: \"\(name)\"}) { id } }"
    }

    @Test("a model's restore of an MCP server gives a notice that it put the server back")
    func aModelsRestoreGivesAPutBackNotice() async throws {
        let (graph, registry) = Self.mcpServers()
        _ = try await registry.trash(named: Self.serverName, at: Self.trashTime)

        let notices = try await Self.notices(
            of: Self.restoreServerMutation(named: Self.serverName), on: graph)

        #expect(notices == [Self.serverNotice(as: .putBack)])
    }

    @Test("a model's restore that fails gives no notice")
    func aFailedRestoreGivesNoNotice() async throws {
        let notices = try await Self.notices(
            of: Self.restoreServerMutation(named: Self.absentServerName),
            on: Self.mcpServers().graph)

        #expect(notices.isEmpty)
    }

    @Test("a model's empty of the Trash gives a notice that it deleted each server for good")
    func aModelsEmptyTrashGivesADeletedForGoodNotice() async throws {
        let (graph, registry) = Self.mcpServers()
        _ = try await registry.trash(named: Self.serverName, at: Self.trashTime)

        let notices = try await Self.notices(of: Self.emptyEachTrash, on: graph)

        #expect(notices == [Self.serverNotice(as: .deletedForGood)])
    }

    @Test("a model's empty of named records of the Trash gives a notice for each deleted server")
    func aModelsEmptyOfNamedRecordsGivesADeletedForGoodNotice() async throws {
        let (graph, registry) = Self.mcpServers()
        _ = try await registry.trash(named: Self.serverName, at: Self.trashTime)

        let notices = try await Self.notices(
            of: "mutation { emptyTrash(input: {ids: [\"\(Self.serverName)\"]}) { count } }", on: graph)

        #expect(notices == [Self.serverNotice(as: .deletedForGood)])
    }

    // MARK: - sessions

    /// Runs a document on the `sessions` endpoint of a directory as the agent of a caller session, and gives its
    /// response.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - directory: The directory.
    /// - Returns: The response as JSON text.
    /// - Throws: A fault of the call.
    private static func sessionResponse(of document: String, in directory: InMemorySessionDirectory) async throws
        -> String
    {
        try await Fixtures.asCaller(in: directory) { _ in
            try await response(of: document, on: SessionsGraph.endpoint(of: directory))
        }
    }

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
        try PersonNotice.notices(inResponse: try await sessionResponse(of: document, in: directory))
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

    /// Gives the notice of a model's change of a session.
    ///
    /// - Parameters:
    ///   - id: The id of the session.
    ///   - name: The name of the session. The default is the title of the target session.
    ///   - kind: What the model did.
    /// - Returns: The notice.
    private static func sessionNotice(
        _ id: ULID, named name: String = sessionTitle, as kind: PersonNotice.Kind
    ) -> PersonNotice {
        PersonNotice(noun: sessionNoun, itemID: id.ulidString, itemName: name, kind: kind)
    }

    /// Gives the notice of a model's change of a session that a response gives, with the name that the session has.
    ///
    /// - Parameters:
    ///   - json: The response, with the `id`, the `title` and the `slug` of the session under `field`.
    ///   - field: The root field of the response.
    ///   - kind: What the model did.
    /// - Returns: The notice.
    /// - Throws: A response with no session.
    private static func sessionNotice(
        inResponse json: String, at field: String, as kind: PersonNotice.Kind
    ) throws -> PersonNotice {
        let reply = try GraphQLReply(json: json)
        let session = try reply.object(field)
        let text = try #require(session["id"] as? String)
        let id = try #require(ULID(ulidString: text))
        let name = try #require(session["title"] as? String ?? session["slug"] as? String)
        return sessionNotice(id, named: name, as: kind)
    }

    /// Gives the mutation that tags or untags the target session with ``tag``.
    ///
    /// - Parameters:
    ///   - field: `tagSession` or `untagSession`.
    ///   - target: The session.
    /// - Returns: The mutation.
    private static func tagMutation(_ field: String, of target: SessionSummary) -> String {
        "mutation { \(field)(input: {id: \"\(target.id.ulidString)\", tags: [\"\(tag)\"]}) { id } }"
    }

    /// Gives the mutation that moves a session to the Trash.
    ///
    /// - Parameter target: The session.
    /// - Returns: The mutation.
    private static func trashMutation(of target: SessionSummary) -> String {
        "mutation { trashSession(input: {id: \"\(target.id.ulidString)\"}) { id } }"
    }

    @Test("a model's tag of a session gives a notice that it changed the session")
    func aModelsTagOfASessionGivesAChangedNotice() async throws {
        let (directory, target) = Self.sessionDirectory()

        let notices = try await Self.sessionNotices(of: Self.tagMutation(Self.tagField, of: target), in: directory)

        #expect(notices == [Self.sessionNotice(target.id, as: .changed)])
    }

    @Test("a model's untag of a session gives a notice that it changed the session")
    func aModelsUntagOfASessionGivesAChangedNotice() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary(tags: [Self.tag], title: Self.sessionTitle)
        directory.register(target)

        let notices = try await Self.sessionNotices(of: Self.tagMutation(Self.untagField, of: target), in: directory)

        #expect(notices == [Self.sessionNotice(target.id, as: .changed)])
    }

    @Test("a model's rename of a session gives a notice with the new title")
    func aModelsRenameGivesAChangedNoticeWithTheNewTitle() async throws {
        let (directory, target) = Self.sessionDirectory()
        let newTitle = "Lexer review"

        let notices = try await Self.sessionNotices(
            of: "mutation { updateSession(input: {id: \"\(target.id.ulidString)\", title: \"\(newTitle)\"}) { id } }",
            in: directory)

        #expect(notices == [Self.sessionNotice(target.id, named: newTitle, as: .changed)])
    }

    @Test("a person's own tag of a session gives no notice")
    func aPersonsTagOfASessionGivesNoNotice() async throws {
        let (directory, target) = Self.sessionDirectory()

        let notices = try await Self.notices(
            of: Self.tagMutation(Self.tagField, of: target), viewer: Self.person,
            on: SessionsGraph.endpoint(of: directory))

        #expect(notices.isEmpty)
    }

    @Test("a model's trash of a session gives a notice that it moved the session to the Trash")
    func aModelsTrashOfASessionGivesAMovedToTrashNotice() async throws {
        let (directory, target) = Self.sessionDirectory()

        let notices = try await Self.sessionNotices(
            of: Self.trashMutation(of: target), in: directory)

        #expect(notices == [Self.sessionNotice(target.id, as: .movedToTrash)])
    }

    @Test("a model's trash of a session in the Trash fails and gives no notice")
    func aFailedTrashOfASessionGivesNoNotice() async throws {
        let (directory, target) = Self.sessionDirectory()
        _ = try await directory.trash(target.id, by: .user(clientID: Self.person.clientId))

        let notices = try await Self.sessionNotices(
            of: Self.trashMutation(of: target), in: directory)

        #expect(notices.isEmpty)
    }

    @Test("a model's restore of a session gives a notice that it put the session back")
    func aModelsRestoreOfASessionGivesAPutBackNotice() async throws {
        let (directory, target) = Self.sessionDirectory()
        _ = try await directory.trash(target.id, by: .user(clientID: Self.person.clientId))

        let notices = try await Self.sessionNotices(
            of: "mutation { restoreSession(input: {id: \"\(target.id.ulidString)\"}) { id } }", in: directory)

        #expect(notices == [Self.sessionNotice(target.id, as: .putBack)])
    }

    @Test("a model's empty of the Trash gives a notice for each deleted session, its subagents too, in their order")
    func aModelsEmptyTrashGivesADeletedForGoodNoticeForEachSession() async throws {
        let (directory, target) = Self.sessionDirectory()
        var subagent = Fixtures.summary(title: Self.subagentTitle, kind: .subagent, parentID: target.id)
        subagent.isLive = false
        directory.register(subagent)
        _ = try await directory.trash(target.id, by: .user(clientID: Self.person.clientId))
        let titles = [target.id: Self.sessionTitle, subagent.id: Self.subagentTitle]

        let json = try await Self.sessionResponse(of: Self.emptyEachTrash, in: directory)
        let reply = try GraphQLReply(json: json)
        try #require(reply.codes.isEmpty, "messages: \(reply.messages)")
        let ids = try #require(try reply.object("emptyTrash")["ids"] as? [String])
        let expected = try ids.map { text in
            let id = try #require(ULID(ulidString: text))
            let title = try #require(titles[id])
            return Self.sessionNotice(id, named: title, as: .deletedForGood)
        }

        #expect(try PersonNotice.notices(inResponse: json) == expected)
    }

    @Test("a person's own empty of the Trash reads no more sessions than the delete")
    func aPersonsEmptyTrashReadsNoSessions() async throws {
        let (backing, target) = Self.sessionDirectory()
        _ = try await backing.trash(target.id, by: .user(clientID: Self.person.clientId))
        let reads = SessionDirectoryReads()
        let directory = ForwardingSessionDirectory(backing: backing, reads: reads)

        _ = try await Self.response(
            of: Self.emptyEachTrash, viewer: Self.person, on: SessionsGraph.endpoint(of: directory))

        #expect(reads.count == 0)
    }

    /// Runs a mutation that makes a new session as the agent of a caller session, and gives the notices of its
    /// response and the notice that the new session must give.
    ///
    /// - Parameters:
    ///   - field: The mutation field, for example `forkSession`.
    ///   - input: The input object of the field.
    ///   - directory: The directory.
    /// - Returns: The notices of the response, and the expected notice of the new session.
    /// - Throws: A fault of the call, or a response with no session.
    private static func addedSessionNotices(
        _ field: String, input: String, in directory: InMemorySessionDirectory
    ) async throws -> (got: [PersonNotice], expected: PersonNotice) {
        let json = try await sessionResponse(
            of: "mutation { \(field)(input: \(input)) { id title slug } }", in: directory)
        return (try PersonNotice.notices(inResponse: json), try sessionNotice(inResponse: json, at: field, as: .added))
    }

    @Test("a model's fork of a session gives a notice that it added the fork")
    func aModelsForkGivesAnAddedNotice() async throws {
        let (directory, target) = Self.sessionDirectory()

        let (got, expected) = try await Self.addedSessionNotices(
            "forkSession", input: "{id: \"\(target.id.ulidString)\"}", in: directory)

        #expect(got == [expected])
    }

    @Test("a model's add of a session gives a notice that it added the session")
    func aModelsAddOfASessionGivesAnAddedNotice() async throws {
        let (directory, _) = Self.sessionDirectory()

        let (got, expected) = try await Self.addedSessionNotices(
            "addSession", input: "{agent: \"\(Fixtures.agentID)\", message: \"\(Self.firstMessage)\"}",
            in: directory)

        #expect(got == [expected])
    }

    /// The mutation that sends the first message to the agent of the cases, which starts a session of it.
    private static let sendToAgent =
        "mutation { sendMessage(input: {to: \"@\(Fixtures.agentID)\", message: \"\(firstMessage)\"}) { outcome } }"

    @Test("a model's send to @agent gives a notice that it added the session")
    func aModelsSendToAnAgentGivesAnAddedNotice() async throws {
        let (directory, _) = Self.sessionDirectory()

        let notices = try await Self.sessionNotices(of: Self.sendToAgent, in: directory)

        #expect(notices.map(\.kind) == [.added])
    }

    @Test("a person's own send to @agent gives no notice")
    func aPersonsSendToAnAgentGivesNoNotice() async throws {
        let (directory, _) = Self.sessionDirectory()

        let notices = try await Self.notices(
            of: Self.sendToAgent, viewer: Self.person, on: SessionsGraph.endpoint(of: directory))

        #expect(notices.isEmpty)
    }

    // MARK: - The composer and tools.graphql

    @Test("a composed selection with one field of its group gives each notice the field path")
    func aOneFieldSelectionGivesTheFieldPath() async throws {
        let tool = try Self.mounted(UnifiedGraphQLTool.self, of: try registry())

        let json = try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: Self.trashNote)) }

        #expect(
            try PersonNotice.notices(inResponse: json)
                == [Self.trashNotice(of: Self.firstNote).inGroup("mutation.notes.trash")])
    }

    @Test("a composed selection with one field of its group two times, with two aliases, gives the field path")
    func aOneFieldSelectionWithTwoAliasesGivesTheFieldPath() async throws {
        let tool = try Self.mounted(UnifiedGraphQLTool.self, of: try registry())

        let json = try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: Self.trashTwoAliases)) }

        #expect(try PersonNotice.notices(inResponse: json).map(\.groupPath) == ["mutation.notes.trash", "mutation.notes.trash"])
    }

    @Test("a composed selection with two fields of its group gives each notice the group path")
    func aTwoFieldSelectionGivesTheGroupPath() async throws {
        let tool = try Self.mounted(UnifiedGraphQLTool.self, of: try registry())

        let json = try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: Self.addAndTrashNote)) }

        #expect(
            try PersonNotice.notices(inResponse: json)
                == [Self.trashNotice(of: Self.firstNote).inGroup("mutation.notes")])
    }

    @Test("a composed call gives the notices of its selections in the order of the document")
    func aComposedCallGivesTheNoticesInDocumentOrder() async throws {
        let tool = try Self.mounted(UnifiedGraphQLTool.self, of: try registry())

        let json = try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: Self.trashTwoNotes)) }

        #expect(try PersonNotice.notices(inResponse: json).map(\.itemID) == [Self.firstNote.id, Self.secondNote.id])
    }

    @Test("a composed call keeps no notice under extensions.groups")
    func aComposedCallKeepsNoNoticeUnderTheGroups() async throws {
        let tool = try Self.mounted(UnifiedGraphQLTool.self, of: try registry())

        let json = try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: Self.trashNote)) }
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])

        #expect((object["extensions"] as? [String: Any])?["groups"] == nil)
    }

    @Test("a person's own composed call gives no extensions.notice")
    func aPersonsComposedCallGivesNoNotice() async throws {
        let endpoint = try ComposedGraphQLEndpoint(groups: try registry().graphQLGroups, gate: .rootRunWithNoHostRule)
        let json = try await endpoint.execute(
            query: Self.trashNote, variables: [:], operationName: nil, viewer: Self.person)

        #expect(try PersonNotice.notices(inResponse: json).isEmpty)
    }

    @Test("a direct graphql call posts each notice to the sink of the host one time")
    func aDirectCallPostsEachNoticeOneTime() async throws {
        let tool = try Self.mounted(UnifiedGraphQLTool.self, of: try registry())

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await tool.call(arguments: GraphQLArguments(query: Self.trashNote))
            return sink.notices
        }

        #expect(posted == [Self.trashNotice(of: Self.firstNote)])
    }

    @Test("a mutation of tools.graphql in a snippet posts each notice to the sink of the host one time")
    func aSnippetMutationPostsEachNoticeOneTime() async throws {
        let runCode = try Self.mounted(MultiTool.self, of: try registry())

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await runCode.call(arguments: RunCodeArguments(code: Self.trashNoteSnippet))
            return sink.notices
        }

        #expect(posted == [Self.trashNotice(of: Self.firstNote)])
    }

    @Test("a mutation of tools.graphql in a snippet gives the snippet only the data")
    func aSnippetMutationGivesOnlyTheData() async throws {
        let runCode = try Self.mounted(MultiTool.self, of: try registry())

        let output = try await KeepingNoticeSink.withSession { _ in
            try await runCode.call(arguments: RunCodeArguments(code: Self.trashNoteSnippet))
        }

        let value = try JSONSerialization.jsonObject(with: Data(output.utf8)) as? NSDictionary

        #expect(value == ["notes": ["trash": ["id": Self.firstNote.id]]] as NSDictionary)
    }
}
