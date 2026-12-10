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

    /// The items and the notices of the cases.
    private typealias NoticeCases = NoticeFixtures

    /// The fake external session host.
    private typealias Host = FakeExternalSessionHost

    /// The new title of the target session of an edit.
    private static let newTitle = "Lexer review"

    /// The token of a case payload that stands for the id of the target session.
    private static let targetToken = "TARGET"

    /// The name of the session that a continue of an external session makes.
    private static let continuedName = "parser-fix"

    /// The folder of the session that a continue of an external session makes.
    private static let continuedFolder = "/work/other"

    /// The text of the notice of the session that a continue of an external session makes.
    private static let continuedNoticeText = "The agent added the session \u{201C}\(continuedName)\u{201D}."

    // MARK: - The cases

    /// One operation that changes an item, as a model calls it through its tool.
    struct ToolCase: Sendable, CustomTestStringConvertible {
        /// The op of the operation.
        let op: String

        /// The fields of the call after the op, as the members of a JSON object. ``targetToken`` stands for the id of
        /// the target session.
        let members: String

        /// What the item is before the call.
        var start: NoticeFixtures.Start = .on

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
            op: "add mcp server",
            members: #""id": "\#(NoticeCases.addedServerName)", "command": "\#(NoticeCases.serverCommand)""#,
            kind: .added, name: NoticeCases.addedServerName),
        ToolCase(
            op: "edit mcp server", members: #""id": "\#(NoticeCases.serverName)", "addTags": ["\#(NoticeCases.tag)"]"#,
            kind: .changed, name: NoticeCases.serverName),
        ToolCase(
            op: "edit mcp server", members: #""id": "\#(NoticeCases.serverName)", "enabled": false"#, kind: .turnedOff,
            name: NoticeCases.serverName),
        ToolCase(
            op: "enable mcp server", members: #""id": "\#(NoticeCases.serverName)""#, start: .off, kind: .turnedOn,
            name: NoticeCases.serverName),
        ToolCase(
            op: "disable mcp server", members: #""id": "\#(NoticeCases.serverName)""#, kind: .turnedOff,
            name: NoticeCases.serverName),
        ToolCase(
            op: "tag mcp server", members: #""id": "\#(NoticeCases.serverName)", "tags": ["\#(NoticeCases.tag)"]"#,
            kind: .changed, name: NoticeCases.serverName),
        ToolCase(
            op: "untag mcp server", members: #""id": "\#(NoticeCases.serverName)", "tags": ["\#(NoticeCases.tag)"]"#,
            start: .tagged, kind: .changed, name: NoticeCases.serverName),
        ToolCase(
            op: "trash mcp server", members: #""id": "\#(NoticeCases.serverName)""#, kind: .movedToTrash,
            name: NoticeCases.serverName),
        ToolCase(
            op: "restore mcp server", members: #""id": "\#(NoticeCases.serverName)""#, start: .trashed, kind: .putBack,
            name: NoticeCases.serverName),
        ToolCase(
            op: "empty trash", members: #""ids": ["\#(NoticeCases.serverName)"]"#, start: .trashed,
            kind: .deletedForGood,
            name: NoticeCases.serverName),
    ]

    /// Each operation of the `sessions` tool that changes the target session.
    static let sessionCases = [
        ToolCase(
            op: "edit session", members: #""id": "\#(targetToken)", "title": "\#(newTitle)""#, kind: .changed,
            name: newTitle),
        ToolCase(
            op: "tag session", members: #""id": "\#(targetToken)", "tags": ["\#(NoticeCases.tag)"]"#, kind: .changed,
            name: NoticeCases.sessionTitle),
        ToolCase(
            op: "untag session", members: #""id": "\#(targetToken)", "tags": ["\#(NoticeCases.tag)"]"#, start: .tagged,
            kind: .changed, name: NoticeCases.sessionTitle),
        ToolCase(
            op: "trash session", members: #""id": "\#(targetToken)""#, kind: .movedToTrash,
            name: NoticeCases.sessionTitle),
        ToolCase(
            op: "restore session", members: #""id": "\#(targetToken)""#, start: .trashed, kind: .putBack,
            name: NoticeCases.sessionTitle),
        ToolCase(
            op: "empty trash", members: #""ids": ["\#(targetToken)"]"#, start: .trashed, kind: .deletedForGood,
            name: NoticeCases.sessionTitle),
    ]

    // MARK: - Helpers

    /// Gives the `mcpServers` tool over a registry. The user approves each change.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The tool.
    /// - Throws: An error of the build of the tool.
    private static func serversTool(of registry: MCPServerRegistry) throws -> MCPServersTool {
        try MCPServersTool(registry: registry) { _ in true }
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
                NoticeCases.sessionNotice(summary.id, named: summary.title ?? summary.slug, as: .added)
            }
            return (sink.notices, expected)
        }
    }

    // MARK: - mcpServers

    @Test(
        "each operation of the mcpServers tool that changes a server posts one notice with its kind",
        arguments: serverCases)
    func eachServerOperationPostsOneNotice(_ toolCase: ToolCase) async throws {
        let tool = try Self.serversTool(of: try await NoticeCases.registry(toolCase.start))

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await tool.call(arguments: try toolCase.payload())
            return sink.notices
        }

        #expect(posted == [NoticeCases.serverNotice(as: toolCase.kind, name: toolCase.name)])
    }

    @Test("an operation of the mcpServers tool that fails posts no notice")
    func aFailedServerOperationPostsNoNotice() async throws {
        let tool = try Self.serversTool(of: try await NoticeCases.registry())

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await tool.call(
                arguments: try GeneratedContent(
                    json: #"{"op": "restore mcp server", "id": "\#(NoticeCases.absentServerName)"}"#))
            return sink.notices
        }

        #expect(posted.isEmpty)
    }

    @Test("an operation of the mcpServers tool that reads posts no notice")
    func aServerReadPostsNoNotice() async throws {
        let tool = try Self.serversTool(of: try await NoticeCases.registry())

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await tool.call(arguments: try GeneratedContent(json: #"{"op": "list mcp servers"}"#))
            return sink.notices
        }

        #expect(posted.isEmpty)
    }

    @Test("a person's own change of an MCP server posts no notice to the sink")
    func aPersonsServerChangePostsNoNotice() async throws {
        let graph = MCPServersGraph.endpoint(of: try await NoticeCases.registry())

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await graph.execute(
                query:
                    "mutation { updateMCPServer(input: {id: \"\(NoticeCases.serverName)\", enabled: false}) { id } }",
                variables: [:], operationName: nil, viewer: NoticeCases.person)
            return sink.notices
        }

        #expect(posted.isEmpty)
    }

    @Test("a call of tools.mcpServers in a runCode snippet posts one notice")
    func aServerVerbInASnippetPostsOneNotice() async throws {
        let tool = try Self.serversTool(of: try await NoticeCases.registry())
        let runCode = MultiTool(
            registry: try MultiTool.Builder(mode: .open).withOperationTool(noun: tool.name, tool: tool).buildRegistry())

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await runCode.call(
                arguments: RunCodeArguments(
                    code: "return await tools.mcpServers.disable({id: \"\(NoticeCases.serverName)\"});"))
            return sink.notices
        }

        #expect(posted == [NoticeCases.serverNotice(as: .turnedOff)])
    }

    // MARK: - sessions

    @Test(
        "each operation of the sessions tool that changes a session posts one notice with its kind",
        arguments: sessionCases)
    func eachSessionOperationPostsOneNotice(_ toolCase: ToolCase) async throws {
        let (directory, target) = try await NoticeCases.sessionDirectory(toolCase.start)
        let tool = try SessionsTool(directory: directory)

        let posted = try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            _ = try await tool.call(arguments: try toolCase.payload(target: target.id))
            return sink.notices
        }

        #expect(posted == [NoticeCases.sessionNotice(target.id, named: toolCase.name, as: toolCase.kind)])
    }

    @Test("add session posts one notice that the agent added the new session")
    func addSessionPostsAnAddedNotice() async throws {
        let (directory, target) = try await NoticeCases.sessionDirectory()

        let (posted, expected) = try await Self.addedSessionPosts(
            { _ in
                try GeneratedContent(
                    json: #"""
                        {"op": "add session", "agent": "\#(Fixtures.agentID)", \#
                        "message": "\#(NoticeCases.firstMessage)"}
                        """#)
            }, in: directory, target: target.id)

        #expect(posted == expected)
    }

    @Test("fork session posts one notice that the agent added the fork")
    func forkSessionPostsAnAddedNotice() async throws {
        let (directory, target) = try await NoticeCases.sessionDirectory()

        let (posted, expected) = try await Self.addedSessionPosts(
            { id in try GeneratedContent(json: #"{"op": "fork session", "id": "\#(id.ulidString)"}"#) },
            in: directory, target: target.id)

        #expect(posted == expected)
    }

    @Test("continue external session posts one notice that the agent added the new session")
    func continueExternalSessionPostsAnAddedNotice() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory, externalSessionHost: Host())

        let posted = try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            _ = try await tool.call(
                arguments: try GeneratedContent(
                    json: #"""
                        {"op": "continue external session", "source": "\#(Host.claudeCode)", \#
                        "id": "\#(Host.typedSession.sourceID)", "folder": "\#(Self.continuedFolder)", \#
                        "name": "\#(Self.continuedName)"}
                        """#))
            return sink.notices
        }

        #expect(posted.map(\.text) == [Self.continuedNoticeText])
    }

    @Test("a model's continueExternalSession mutation posts one notice that the agent added the new session")
    func theContinueMutationPostsAnAddedNotice() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let graph = SessionsGraph.endpoint(of: directory, externalSessionHost: Host())

        let posted = try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            _ = try await graph.execute(
                query: """
                    mutation { continueExternalSession(input: {source: "\(Host.claudeCode)", \
                    id: "\(Host.typedSession.sourceID)", folder: "\(Self.continuedFolder)", \
                    name: "\(Self.continuedName)"}) { id } }
                    """, variables: [:], operationName: nil, viewer: nil)
            return sink.notices
        }

        #expect(posted.map(\.text) == [Self.continuedNoticeText])
    }

    @Test("an operation of the sessions tool that fails posts no notice")
    func aFailedSessionOperationPostsNoNotice() async throws {
        let (directory, target) = try await NoticeCases.sessionDirectory(.trashed)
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
        let (directory, target) = try await NoticeCases.sessionDirectory()

        let posted = try await KeepingNoticeSink.withSession { sink in
            _ = try await SessionsGraph.endpoint(of: directory).execute(
                query: "mutation { trashSession(input: {id: \"\(target.id.ulidString)\"}) { id } }", variables: [:],
                operationName: nil, viewer: NoticeCases.person)
            return sink.notices
        }

        #expect(posted.isEmpty)
    }

    @Test("a call of tools.sessions in a runCode snippet posts one notice")
    func aSessionVerbInASnippetPostsOneNotice() async throws {
        let (directory, target) = try await NoticeCases.sessionDirectory()
        let runCode = MultiTool(
            registry: try MultiTool.Builder(mode: .open).withSessions(try SessionsTool(directory: directory))
                .buildRegistry())

        let posted = try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            _ = try await runCode.call(
                arguments: RunCodeArguments(
                    code: "return await tools.sessions.trash({id: \"\(target.id.ulidString)\"});"))
            return sink.notices
        }

        #expect(posted == [NoticeCases.sessionNotice(target.id, as: .movedToTrash)])
    }
}
