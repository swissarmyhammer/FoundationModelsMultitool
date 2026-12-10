// `ToolOpNoticeTests` — the person notice of a model's change through the
// TOOL ops (TestudoApp D78 (c); Extras `PersonNotice`): each operation of the
// `mcpServers` tool and of the `sessions` tool that changes an item posts one
// notice to the sink of the host, with the same kind as the mutation of the
// endpoint. A call in a `runCode` snippet posts one notice too. A change that
// fails posts none, and a person's own change posts none.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

@Suite("ToolOpNoticeTests", .ownsTemporaryDirectories)
struct ToolOpNoticeTests {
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

    /// The noun of an MCP server in the text for the person.
    private static let serverNoun = "MCP server"

    /// The noun of a session in the text for the person.
    private static let sessionNoun = "session"

    /// The title of the target session of each sessions case.
    private static let sessionTitle = "Parser review"

    /// The new title of the target session of an edit.
    private static let newTitle = "Lexer review"

    /// The tag that the cases add and remove.
    private static let tag = "review"

    /// The first message of a session that a case starts.
    private static let firstMessage = "Go."

    /// The token of a case payload that stands for the id of the target session.
    private static let targetToken = "TARGET"

    /// The client of a person's own change.
    private static let person = GraphQLViewer(clientId: "client-test")

    // MARK: - The cases

    /// What an item is before the call of a case.
    enum Start: Sendable {
        /// The item is on, with no tag.
        case on

        /// The item is off.
        case off

        /// The item has the tag of the cases.
        case tagged

        /// The item is in the Trash.
        case trashed
    }

    /// One operation that changes an item, as a model calls it through its tool.
    struct ToolCase: Sendable, CustomTestStringConvertible {
        /// The op of the operation.
        let op: String

        /// The fields of the call after the op, as the members of a JSON object. ``targetToken`` stands for the id of
        /// the target session.
        let members: String

        /// What the item is before the call.
        var start: Start = .on

        /// The kind of the notice.
        let kind: PersonNotice.Kind

        /// The name of the item in the notice.
        var name: String

        /// The name of the case in the test report.
        var testDescription: String { "\(op) {\(members)}" }

        /// The payload of the call.
        ///
        /// - Parameter target: The id of the target session, or `nil` for a case of the `mcpServers` tool.
        /// - Returns: The payload.
        /// - Throws: A payload that is not JSON.
        func payload(target: ULID? = nil) throws -> GeneratedContent {
            let fields = target.map { members.replacing(ToolOpNoticeTests.targetToken, with: $0.ulidString) } ?? members
            return try GeneratedContent(json: #"{"op": "\#(op)", \#(fields)}"#)
        }
    }

    /// Each operation of the `mcpServers` tool that changes a server.
    static let serverCases = [
        ToolCase(
            op: "add mcp server", members: #""id": "\#(addedServerName)", "command": "\#(serverCommand)""#,
            kind: .added, name: addedServerName),
        ToolCase(
            op: "edit mcp server", members: #""id": "\#(serverName)", "addTags": ["\#(tag)"]"#, kind: .changed,
            name: serverName),
        ToolCase(
            op: "edit mcp server", members: #""id": "\#(serverName)", "enabled": false"#, kind: .turnedOff,
            name: serverName),
        ToolCase(
            op: "enable mcp server", members: #""id": "\#(serverName)""#, start: .off, kind: .turnedOn,
            name: serverName),
        ToolCase(op: "disable mcp server", members: #""id": "\#(serverName)""#, kind: .turnedOff, name: serverName),
        ToolCase(
            op: "tag mcp server", members: #""id": "\#(serverName)", "tags": ["\#(tag)"]"#, kind: .changed,
            name: serverName),
        ToolCase(
            op: "untag mcp server", members: #""id": "\#(serverName)", "tags": ["\#(tag)"]"#, start: .tagged,
            kind: .changed, name: serverName),
        ToolCase(op: "trash mcp server", members: #""id": "\#(serverName)""#, kind: .movedToTrash, name: serverName),
        ToolCase(
            op: "restore mcp server", members: #""id": "\#(serverName)""#, start: .trashed, kind: .putBack,
            name: serverName),
        ToolCase(
            op: "empty trash", members: #""ids": ["\#(serverName)"]"#, start: .trashed, kind: .deletedForGood,
            name: serverName),
    ]

    /// Each operation of the `sessions` tool that changes the target session.
    static let sessionCases = [
        ToolCase(
            op: "edit session", members: #""id": "\#(targetToken)", "title": "\#(newTitle)""#, kind: .changed,
            name: newTitle),
        ToolCase(
            op: "tag session", members: #""id": "\#(targetToken)", "tags": ["\#(tag)"]"#, kind: .changed,
            name: sessionTitle),
        ToolCase(
            op: "untag session", members: #""id": "\#(targetToken)", "tags": ["\#(tag)"]"#, start: .tagged,
            kind: .changed, name: sessionTitle),
        ToolCase(
            op: "trash session", members: #""id": "\#(targetToken)""#, kind: .movedToTrash, name: sessionTitle),
        ToolCase(
            op: "restore session", members: #""id": "\#(targetToken)""#, start: .trashed, kind: .putBack,
            name: sessionTitle),
        ToolCase(
            op: "empty trash", members: #""ids": ["\#(targetToken)"]"#, start: .trashed, kind: .deletedForGood,
            name: sessionTitle),
    ]

    // MARK: - Helpers

    /// Gives the registry of the MCP cases: one server in the state of a case.
    ///
    /// - Parameter start: The state of the server.
    /// - Returns: The registry.
    /// - Throws: An error of the trash of the server.
    private static func registry(_ start: Start = .on) async throws -> MCPServerRegistry {
        let entry = MCPServerEntry(
            name: serverName, transport: .stdio(command: serverCommand, args: [], env: [:]), enabled: start != .off,
            tags: start == .tagged ? [tag] : [])
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage([entry]), now: { trashTime })
        if start == .trashed {
            _ = try await registry.trash(named: serverName, at: trashTime)
        }
        return registry
    }

    /// Gives the `mcpServers` tool over a registry. The user approves each change.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The tool.
    /// - Throws: An error of the build of the tool.
    private static func serversTool(of registry: MCPServerRegistry) throws -> MCPServersTool {
        try MCPServersTool(registry: registry) { _ in true }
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

    /// Gives a directory with a launcher and one target session in the state of a case.
    ///
    /// - Parameter start: The state of the session.
    /// - Returns: The directory and the session.
    /// - Throws: An error of the trash of the session.
    private static func sessionDirectory(
        _ start: Start = .on
    ) async throws -> (directory: InMemorySessionDirectory, target: SessionSummary) {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary(tags: start == .tagged ? [tag] : [], title: sessionTitle)
        directory.register(target)
        if start == .trashed {
            _ = try await directory.trash(target.id, by: .user(clientID: person.clientId))
        }
        return (directory, target)
    }

    /// Gives the notice of a model's change of a session.
    ///
    /// - Parameters:
    ///   - id: The id of the session.
    ///   - name: The name of the session.
    ///   - kind: What the model did.
    /// - Returns: The notice.
    private static func sessionNotice(_ id: ULID, named name: String, as kind: PersonNotice.Kind) -> PersonNotice {
        PersonNotice(noun: sessionNoun, itemID: id.ulidString, itemName: name, kind: kind)
    }

    /// Runs one call of the `sessions` tool as the agent of a caller session, and gives the posts to the sink and
    /// the notice of each session that the call added.
    ///
    /// - Parameters:
    ///   - payload: The payload of the call, given the target session.
    ///   - directory: The directory.
    ///   - target: The target session.
    /// - Returns: The posts, and an added notice for each session that is new after the call.
    /// - Throws: An error of the call.
    private static func addedSessionPosts(
        _ payload: (ULID) throws -> GeneratedContent, in directory: InMemorySessionDirectory, target: ULID
    ) async throws -> (posted: [PersonNotice], expected: [PersonNotice]) {
        let visibility = SessionsVisibility(directory: directory, viewer: nil)
        let tool = try SessionsTool(directory: directory)
        return try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            let before = Set(try await visibility.eachSession().map(\.id))
            let answer = try await tool.call(arguments: try payload(target))
            let added = try await visibility.eachSession().filter { summary in !before.contains(summary.id) }
            try #require(added.count == 1, "answer: \(answer)")
            let expected = added.map { summary in
                sessionNotice(summary.id, named: summary.title ?? summary.slug, as: .added)
            }
            return (sink.notices, expected)
        }
    }

    // MARK: - mcpServers

    @Test("each operation of the mcpServers tool that changes a server posts one notice with its kind", arguments: serverCases)
    func eachServerOperationPostsOneNotice(_ toolCase: ToolCase) async throws {
        let tool = try Self.serversTool(of: try await Self.registry(toolCase.start))

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await tool.call(arguments: try toolCase.payload())
            return sink.notices
        }

        #expect(posted == [Self.serverNotice(as: toolCase.kind, name: toolCase.name)])
    }

    @Test("an operation of the mcpServers tool that fails posts no notice")
    func aFailedServerOperationPostsNoNotice() async throws {
        let tool = try Self.serversTool(of: try await Self.registry())

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await tool.call(
                arguments: try GeneratedContent(json: #"{"op": "restore mcp server", "id": "\#(Self.absentServerName)"}"#))
            return sink.notices
        }

        #expect(posted.isEmpty)
    }

    @Test("an operation of the mcpServers tool that reads posts no notice")
    func aServerReadPostsNoNotice() async throws {
        let tool = try Self.serversTool(of: try await Self.registry())

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await tool.call(arguments: try GeneratedContent(json: #"{"op": "list mcp servers"}"#))
            return sink.notices
        }

        #expect(posted.isEmpty)
    }

    @Test("a person's own change of an MCP server posts no notice to the sink")
    func aPersonsServerChangePostsNoNotice() async throws {
        let graph = MCPServersGraph.endpoint(of: try await Self.registry())

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await graph.execute(
                query: "mutation { updateMCPServer(input: {id: \"\(Self.serverName)\", enabled: false}) { id } }",
                variables: [:], operationName: nil, viewer: Self.person)
            return sink.notices
        }

        #expect(posted.isEmpty)
    }

    @Test("a call of tools.mcpServers in a runCode snippet posts one notice")
    func aServerVerbInASnippetPostsOneNotice() async throws {
        let tool = try Self.serversTool(of: try await Self.registry())
        let runCode = MultiTool(
            registry: try MultiTool.Builder(mode: .open).withOperationTool(noun: tool.name, tool: tool).buildRegistry())

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await runCode.call(
                arguments: RunCodeArguments(code: "return await tools.mcpServers.disable({id: \"\(Self.serverName)\"});"))
            return sink.notices
        }

        #expect(posted == [Self.serverNotice(as: .turnedOff)])
    }

    // MARK: - sessions

    @Test("each operation of the sessions tool that changes a session posts one notice with its kind", arguments: sessionCases)
    func eachSessionOperationPostsOneNotice(_ toolCase: ToolCase) async throws {
        let (directory, target) = try await Self.sessionDirectory(toolCase.start)
        let tool = try SessionsTool(directory: directory)

        let posted = try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            _ = try await tool.call(arguments: try toolCase.payload(target: target.id))
            return sink.notices
        }

        #expect(posted == [Self.sessionNotice(target.id, named: toolCase.name, as: toolCase.kind)])
    }

    @Test("add session posts one notice that the agent added the new session")
    func addSessionPostsAnAddedNotice() async throws {
        let (directory, target) = try await Self.sessionDirectory()

        let (posted, expected) = try await Self.addedSessionPosts(
            { _ in
                try GeneratedContent(
                    json: #"{"op": "add session", "agent": "\#(Fixtures.agentID)", "message": "\#(Self.firstMessage)"}"#)
            }, in: directory, target: target.id)

        #expect(posted == expected)
    }

    @Test("fork session posts one notice that the agent added the fork")
    func forkSessionPostsAnAddedNotice() async throws {
        let (directory, target) = try await Self.sessionDirectory()

        let (posted, expected) = try await Self.addedSessionPosts(
            { id in try GeneratedContent(json: #"{"op": "fork session", "id": "\#(id.ulidString)"}"#) },
            in: directory, target: target.id)

        #expect(posted == expected)
    }

    @Test("an operation of the sessions tool that fails posts no notice")
    func aFailedSessionOperationPostsNoNotice() async throws {
        let (directory, target) = try await Self.sessionDirectory(.trashed)
        let tool = try SessionsTool(directory: directory)

        let posted = try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            _ = try await tool.call(
                arguments: try GeneratedContent(json: #"{"op": "trash session", "id": "\#(target.id.ulidString)"}"#))
            return sink.notices
        }

        #expect(posted.isEmpty)
    }

    @Test("a person's own change of a session posts no notice to the sink")
    func aPersonsSessionChangePostsNoNotice() async throws {
        let (directory, target) = try await Self.sessionDirectory()

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await SessionsGraph.endpoint(of: directory).execute(
                query: "mutation { trashSession(input: {id: \"\(target.id.ulidString)\"}) { id } }", variables: [:],
                operationName: nil, viewer: Self.person)
            return sink.notices
        }

        #expect(posted.isEmpty)
    }

    @Test("a call of tools.sessions in a runCode snippet posts one notice")
    func aSessionVerbInASnippetPostsOneNotice() async throws {
        let (directory, target) = try await Self.sessionDirectory()
        let runCode = MultiTool(
            registry: try MultiTool.Builder(mode: .open).withSessions(try SessionsTool(directory: directory))
                .buildRegistry())

        let posted = try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            _ = try await runCode.call(
                arguments: RunCodeArguments(
                    code: "return await tools.sessions.trash({id: \"\(target.id.ulidString)\"});"))
            return sink.notices
        }

        #expect(posted == [Self.sessionNotice(target.id, named: Self.sessionTitle, as: .movedToTrash)])
    }
}
