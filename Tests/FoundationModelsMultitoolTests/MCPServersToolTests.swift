// `MCPServersToolTests` — the behavioral suite of the `mcpServers` tool: each
// operation, the approval of the user for a change of what runs, the
// `keychain:` references of the env, the verb aliases, and the endpoint of the
// tool.
//
// Each case uses its own registry and a stub approver that records each
// question.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for ``MCPServersTool``.
@Suite("MCPServersToolTests", .ownsTemporaryDirectories)
struct MCPServersToolTests {

    // MARK: - Fixtures

    /// A stdio server.
    private static let github = MCPServerEntry(
        name: "github",
        transport: .stdio(command: "/usr/local/bin/github-mcp", args: ["--stdio"], env: ["LOG": "info"]))

    /// An http server with one header reference.
    private static let linear = MCPServerEntry(
        name: "linear",
        transport: .http(url: "https://mcp.linear.app/mcp", headers: ["Authorization": "keychain:linear-token"]))

    /// A port of live sessions with the maker of a host. Each factory that
    /// it makes fails: no case of this suite connects a server.
    private static var portWithMaker: MCPSessionConnections {
        MCPSessionConnections(transports: { _ in { throw MCPServerError.neverConnected } })
    }

    /// The reference of the secret env variable `TOKEN` of ``github``.
    private static let tokenReference = "keychain:github-token"

    /// The questions that a stub approver got, in order.
    final class Questions: Sendable {
        /// The questions.
        private let list = Mutex<[String]>([])

        /// Records a question.
        ///
        /// - Parameter question: The question.
        func record(_ question: String) {
            list.withLock { $0.append(question) }
        }

        /// The questions, in order.
        var all: [String] {
            list.withLock { $0 }
        }
    }

    /// The tool, its registry, its storage and the questions of its approver,
    /// for one case.
    struct Setup {
        /// The storage.
        let storage: InMemoryMCPServerStorage

        /// The registry.
        let registry: MCPServerRegistry

        /// The questions that the approver got.
        let questions = Questions()

        /// The tool.
        let tool: MCPServersTool

        /// Makes a setup.
        ///
        /// - Parameters:
        ///   - entries: The first servers.
        ///   - userApproves: The answer of the approver.
        ///   - connections: The port of the live sessions. The default has
        ///     none.
        init(
            _ entries: [MCPServerEntry] = [MCPServersToolTests.github], userApproves: Bool = true,
            connections: any MCPServerConnections = NoMCPServerConnections()
        ) throws {
            storage = InMemoryMCPServerStorage(entries)
            registry = MCPServerRegistry(storage: storage, connections: connections)
            let questions = questions
            tool = try MCPServersTool(registry: registry) { message in
                questions.record(message)
                return userApproves
            }
        }

        /// Calls one operation.
        ///
        /// - Parameters:
        ///   - op: The op string.
        ///   - fields: The fields.
        /// - Returns: The answer.
        /// - Throws: What the tool throws.
        func call(_ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)] = []) async throws -> String {
            try await tool.call(arguments: SessionsToolFixtures.payload(op, fields))
        }

        /// The stored servers.
        var stored: [MCPServerEntry] {
            get async throws { try await storage.loadServers() }
        }
    }

    // MARK: - Read

    @Test("list mcp servers gives one line for each server, with the names of the env and no value")
    func listGivesOneLineForEachServer() async throws {
        let setup = try Setup()

        let output = try await setup.call("list mcp servers")

        #expect(output.contains("- github (stdio, on): /usr/local/bin/github-mcp --stdio; env LOG"), "\(output)")
        #expect(!output.contains("info"), "output was: \(output)")
    }

    @Test("show mcp server of an unknown name gives the corrective of the registry")
    func showOfAnUnknownName() async throws {
        let setup = try Setup()

        let output = try await setup.call("show mcp server", [("name", "absent")])

        #expect(output == MCPServerRegistryError.unknownServer("absent").description)
    }

    // MARK: - Add

    @Test("add mcp server asks the user to approve the program, then adds the server")
    func addAsksForApproval() async throws {
        let setup = try Setup([])

        let output = try await setup.call(
            "add mcp server", [("name", "local"), ("command", "/usr/local/bin/local-mcp"), ("args", ["--fast"])])

        #expect(output.hasPrefix("Added MCP server - local (stdio, on)"), "output was: \(output)")
        #expect(setup.questions.all == [
            "The agent wants to add the MCP server \"local\": it runs the program /usr/local/bin/local-mcp --fast "
                + "on this Mac. Approve it?"
        ])
        #expect(try await setup.stored.map(\.name) == ["local"])
    }

    @Test("add mcp server that the user declines changes nothing")
    func addThatTheUserDeclines() async throws {
        let setup = try Setup([], userApproves: false)

        let output = try await setup.call("add mcp server", [("name", "remote"), ("url", "https://example.com/mcp")])

        #expect(output.contains("did not approve"), "output was: \(output)")
        #expect(try await setup.stored.isEmpty)
    }

    @Test("add mcp server that breaks a rule gives the corrective and asks no question")
    func addThatBreaksARule() async throws {
        let setup = try Setup([])

        let output = try await setup.call("add mcp server", [("name", "local"), ("command", "npx")])

        #expect(output == MCPServerRegistryError.relativeCommand(server: "local", command: "npx").description)
        #expect(setup.questions.all.isEmpty)
    }

    @Test("add mcp server with a keychain: reference in the env stores the reference and shows no value")
    func addWithAKeychainReference() async throws {
        let setup = try Setup([])

        let output = try await setup.call(
            "add mcp server",
            [("name", "local"), ("command", "/usr/local/bin/local-mcp"), ("env", ["TOKEN=\(Self.tokenReference)"])])

        #expect(output.contains("env TOKEN"), "output was: \(output)")
        #expect(!output.contains(Self.tokenReference), "output was: \(output)")
        #expect(try await setup.stored.first?.transport == .stdio(
            command: "/usr/local/bin/local-mcp", args: [], env: ["TOKEN": Self.tokenReference]))
    }

    @Test("the question of add mcp server names each env variable and its value")
    func addAsksWithTheEnv() async throws {
        let setup = try Setup([])

        _ = try await setup.call(
            "add mcp server",
            [("name", "local"), ("command", "/usr/local/bin/local-mcp"), ("env", ["TOKEN=\(Self.tokenReference)"])])

        #expect(setup.questions.all == [
            "The agent wants to add the MCP server \"local\": it runs the program /usr/local/bin/local-mcp on this "
                + "Mac with the env TOKEN=\(Self.tokenReference). Approve it?"
        ])
    }

    @Test("add mcp server whose save fails says that nothing changed")
    func addWhoseSaveFails() async throws {
        let registry = MCPServerRegistry(storage: FailingSaveStorage())
        let tool = try MCPServersTool(registry: registry) { _ in true }

        let answer = try await tool.call(
            arguments: SessionsToolFixtures.payload(
                "add mcp server", [("name", "remote"), ("url", "https://example.com/mcp")]))

        #expect(answer.hasPrefix("The change of the MCP servers failed:"), "answer: \(answer)")
        #expect(answer.hasSuffix("Nothing changed."), "answer: \(answer)")
    }

    // MARK: - Edit

    @Test("edit mcp server of the args asks for approval; a rename asks no question")
    func editAsksForApprovalOnlyForWhatRuns() async throws {
        let setup = try Setup()

        let rename = try await setup.call("edit mcp server", [("name", "github"), ("newName", "gh")])
        let questionsAfterRename = setup.questions.all.count
        let args = try await setup.call("edit mcp server", [("name", "gh"), ("args", ["--verbose"])])

        #expect(rename.hasPrefix("Changed MCP server - gh"), "output was: \(rename)")
        #expect(questionsAfterRename == 0)
        #expect(args.contains("/usr/local/bin/github-mcp --verbose"), "output was: \(args)")
        #expect(setup.questions.all.count == 1)
    }

    /// One edit of the agent that changes only the env or only the headers of a server.
    struct SettingsEditCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let testDescription: String

        /// The server before the edit.
        let server: MCPServerEntry

        /// The fields of the edit, after the name.
        let fields: [(String, [String])]

        /// The question that the user gets.
        let question: String
    }

    /// An edit of only the env and an edit of only the headers.
    static let settingsEditCases: [SettingsEditCase] = [
        SettingsEditCase(
            testDescription: "only the env", server: github, fields: [("env", ["LOG=debug"])],
            question: "The agent wants to change the MCP server \"github\" to: it runs the program "
                + "/usr/local/bin/github-mcp --stdio on this Mac with the env LOG=debug. Approve it?"),
        SettingsEditCase(
            testDescription: "only the headers", server: linear,
            fields: [("headers", ["Authorization=keychain:other-token"])],
            question: "The agent wants to change the MCP server \"linear\" to: it connects to "
                + "https://mcp.linear.app/mcp with the headers Authorization=keychain:other-token. Approve it?"),
    ]

    /// Calls `edit mcp server` with the fields of one case.
    ///
    /// - Parameters:
    ///   - change: The case.
    ///   - setup: The setup that holds the server of the case.
    /// - Returns: The answer.
    /// - Throws: What the tool throws.
    private static func edit(_ change: SettingsEditCase, in setup: Setup) async throws -> String {
        let fields = change.fields.map { field -> (String, any ConvertibleToGeneratedContent) in (field.0, field.1) }
        return try await setup.call("edit mcp server", [("name", change.server.name)] + fields)
    }

    @Test(
        "edit mcp server of the env or the headers asks the user, with the settings",
        arguments: settingsEditCases)
    func editOfTheSettingsAsks(_ change: SettingsEditCase) async throws {
        let setup = try Setup([change.server])

        _ = try await Self.edit(change, in: setup)

        #expect(setup.questions.all == [change.question])
    }

    @Test(
        "edit mcp server of the env or the headers that the user declines changes nothing",
        arguments: settingsEditCases)
    func editOfTheSettingsThatTheUserDeclines(_ change: SettingsEditCase) async throws {
        let setup = try Setup([change.server], userApproves: false)

        _ = try await Self.edit(change, in: setup)

        #expect(try await setup.stored == [change.server])
    }

    @Test("edit mcp server with an env value with no = gives a corrective")
    func editWithABadEnvValue() async throws {
        let setup = try Setup()

        let output = try await setup.call("edit mcp server", [("name", "github"), ("env", ["LOG"])])

        #expect(output.contains("NAME=value"), "output was: \(output)")
        #expect(try await setup.stored == [Self.github])
    }

    @Test("edit mcp server with a header with no = gives a corrective")
    func editWithABadHeader() async throws {
        let setup = try Setup([Self.linear])

        let output = try await setup.call("edit mcp server", [("name", "linear"), ("headers", ["Authorization"])])

        #expect(output == "Write each header as NAME=keychain:<item>. Nothing changed.")
    }

    // MARK: - Trash and switch

    @Test("disable, enable and trash change one server and ask no question")
    func disableEnableAndRemove() async throws {
        let setup = try Setup()

        let off = try await setup.call("disable mcp server", [("name", "github")])
        let on = try await setup.call("enable mcp server", [("name", "github")])
        let removed = try await setup.call("trash mcp server", [("name", "github")])

        #expect(off.contains("(stdio, off)"), "output was: \(off)")
        #expect(on.contains("(stdio, on)"), "output was: \(on)")
        #expect(removed.hasPrefix("Moved MCP server github to the Trash"), "output was: \(removed)")
        #expect([off, on, removed].allSatisfy { $0.hasSuffix(MCPServersToolText.nextSession) })
        #expect(try await setup.stored.isEmpty)
        #expect(setup.questions.all.isEmpty)
    }

    @Test("with a port of live sessions, a disable says that each running session disconnects the server")
    func aDisableWithAPortSaysDisconnect() async throws {
        let setup = try Setup(connections: MCPSessionConnections())

        let off = try await setup.call("disable mcp server", [("name", "github")])

        #expect(off.hasSuffix(MCPServersToolText.disconnectsNow), "output was: \(off)")
    }

    @Test("with a port of live sessions, an enable says that a running session connects the server again")
    func anEnableWithAPortSaysConnectAgain() async throws {
        let setup = try Setup(connections: Self.portWithMaker)

        let on = try await setup.call("enable mcp server", [("name", "github")])

        #expect(on.hasSuffix(MCPServersToolText.connectsAgain), "output was: \(on)")
    }

    @Test("with a port of live sessions, an edit that turns a server off says that each running session disconnects it")
    func anEditThatTurnsOffSaysDisconnect() async throws {
        let setup = try Setup(connections: MCPSessionConnections())

        let off = try await setup.call("edit mcp server", [("name", "github"), ("enabled", false)])

        #expect(off.hasSuffix(MCPServersToolText.disconnectsNow), "output was: \(off)")
    }

    @Test("with a port of live sessions, an edit that turns a server on says that a running session connects it again")
    func anEditThatTurnsOnSaysConnectAgain() async throws {
        let setup = try Setup(connections: Self.portWithMaker)

        let on = try await setup.call("edit mcp server", [("name", "github"), ("enabled", true)])

        #expect(on.hasSuffix(MCPServersToolText.connectsAgain), "output was: \(on)")
    }

    @Test("with a port of live sessions, an edit of the args says that a running session gets the new settings")
    func anEditOfTheArgsWithAPortSaysNewSettings() async throws {
        let setup = try Setup(connections: Self.portWithMaker)

        let edited = try await setup.call("edit mcp server", [("name", "github"), ("args", ["--verbose"])])

        #expect(edited.hasSuffix(MCPServersToolText.newSettingsNow), "output was: \(edited)")
    }

    @Test("with a port of live sessions, an edit of the env alone says that a running session gets the new settings")
    func anEditOfTheEnvWithAPortSaysNewSettings() async throws {
        let setup = try Setup(connections: Self.portWithMaker)

        let edited = try await setup.call(
            "edit mcp server", [("name", "github"), ("env", ["TOKEN=\(Self.tokenReference)"])])

        #expect(edited.hasSuffix(MCPServersToolText.newSettingsNow), "output was: \(edited)")
    }

    @Test("with a port of live sessions and no maker, an edit of the args says that a running session disconnects it")
    func anEditOfTheArgsWithAPortWithNoMakerSaysDisconnect() async throws {
        let setup = try Setup(connections: MCPSessionConnections())

        let edited = try await setup.call("edit mcp server", [("name", "github"), ("args", ["--verbose"])])

        #expect(edited.hasSuffix(MCPServersToolText.newSettingsNextSession), "output was: \(edited)")
    }

    @Test("with a port of live sessions and no maker, an enable says that an edited server comes back in a new session")
    func anEnableWithAPortWithNoMakerSaysUnlessEdited() async throws {
        let setup = try Setup(connections: MCPSessionConnections())

        let on = try await setup.call("enable mcp server", [("name", "github")])

        #expect(on.hasSuffix(MCPServersToolText.connectsAgainUnlessEdited), "output was: \(on)")
    }

    @Test("with a port of live sessions, an edit of the tags alone says that the change applies to later sessions")
    func anEditOfTheTagsWithAPortSaysNextSession() async throws {
        let setup = try Setup(connections: MCPSessionConnections())

        let edited = try await setup.call("edit mcp server", [("name", "github"), ("addTags", ["work"])])

        #expect(edited.hasSuffix(MCPServersToolText.nextSession), "output was: \(edited)")
    }

    @Test("delete and get are aliases of trash and show")
    func theVerbAliases() async throws {
        let setup = try Setup()

        let shown = try await setup.call("get mcp server", [("name", "github")])
        let deleted = try await setup.call("delete mcp server", [("name", "github")])

        #expect(shown.hasPrefix("- github"), "output was: \(shown)")
        #expect(deleted.hasPrefix("Moved MCP server github to the Trash"), "output was: \(deleted)")
    }

    // MARK: - The endpoint

    @Test("the tool gives the one mcpServers endpoint of its registry")
    func theToolGivesTheEndpoint() throws {
        let setup = try Setup()

        let endpoint = try #require(setup.tool.graphQLEndpoints.first as? MCPServersGraph)

        #expect(setup.tool.name == "mcpServers")
        #expect(endpoint === MCPServersGraph.endpoint(of: setup.registry))
    }

    @Test("the default approver approves nothing with no tool call")
    func theDefaultApproverWithNoToolCall() async {
        #expect(await MCPServersTool.askTheUser("Approve it?") == false)
    }

    /// The tool `mcpServers` asks for the approval, also when the context of
    /// the call is the context of another tool.
    @Test("the question of the default approver carries the tool mcpServers as its source")
    func theDefaultApproverQuestionHasTheToolAsItsSource() async throws {
        // No folder: the approver has no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            try await withScriptedElicitationSink(run: stub, answering: .decline) { sink in
                _ = await ToolContext.$current.withValue(stub.context) {
                    await MCPServersTool.askTheUser("Approve it?")
                }
                let request = try #require(await sink.observedRequest)

                #expect(request.source == .tool("mcpServers"))
            }
        }
    }
}
