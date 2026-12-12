// `MCPServersToolTests` — the behavioral suite of the `mcpServers` tool: each
// operation, the approval of the user for a change of what runs, the secrets
// that the user gives outside the transcript, the verb aliases, and the
// endpoint of the tool.
//
// Each case uses its own registry, a stub approver that records each question,
// and the recording Keychain port of `MCPServerSecretsTests`.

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

    /// A port of live sessions with the maker of a host. Each factory that
    /// it makes fails: no case of this suite connects a server.
    private static var portWithMaker: MCPSessionConnections {
        MCPSessionConnections(transports: { _ in { throw MCPServerError.neverConnected } })
    }

    /// The server ``github`` with its secret env variable `TOKEN`, as a
    /// reference.
    private static let githubWithToken = MCPServerEntry(
        name: "github",
        transport: .stdio(
            command: "/usr/local/bin/github-mcp", args: ["--stdio"],
            env: ["LOG": "info", "TOKEN": MCPSecretKey.env("TOKEN").keychainReference(server: "github")]))

    /// The value that the recording Keychain port gives for each request.
    private static let secretValue = MCPSecretFixtures.token

    /// The fields of an add of an http server with two secret headers:
    /// `Authorization`, then `X-Second`.
    private static var twoSecretHeaders: [(String, any ConvertibleToGeneratedContent)] {
        secretHeaders(["Authorization", "X-Second"])
    }

    /// The fields of an add of an http server with the secret header
    /// `Authorization`.
    private static var oneSecretHeader: [(String, any ConvertibleToGeneratedContent)] {
        secretHeaders(["Authorization"])
    }

    /// The fields of an add of the http server `remote` with secret headers.
    ///
    /// - Parameter names: The names of the secret headers.
    /// - Returns: The fields.
    private static func secretHeaders(_ names: [String]) -> [(String, any ConvertibleToGeneratedContent)] {
        [("name", "remote"), ("url", "https://example.com/mcp"), ("secretHeaderNames", names)]
    }

    /// Adds `remote` with the secret header `Authorization` through a tool
    /// over a registry, with an approver that approves.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The answer of the tool.
    /// - Throws: An error of the tool.
    private static func addWithOneSecret(in registry: MCPServerRegistry) async throws -> String {
        let tool = try MCPServersTool(registry: registry) { _ in true }
        return try await tool.call(arguments: SessionsToolFixtures.payload("add mcp server", oneSecretHeader))
    }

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

    /// A Keychain port that gives each secret, and then saves a server with
    /// the same name in the storage, as another change at the same time
    /// does. So the add after the questions is a `duplicateName` refusal of
    /// the registry, after a write.
    private final class NameTakingSecrets: MCPServerSecrets {
        /// The port that keeps each value.
        private let kept = MCPSecretFixtures.RecordingSecrets()

        /// The storage that gets the server with the same name.
        private let storage: InMemoryMCPServerStorage

        /// Makes the port.
        ///
        /// - Parameter storage: The storage that gets the server with the
        ///   same name.
        init(storage: InMemoryMCPServerStorage) {
            self.storage = storage
        }

        /// Stores the value in ``kept``.
        func store(_ value: String, server: String, key: MCPSecretKey) async throws -> String {
            try await kept.store(value, server: server, key: key)
        }

        /// Gives the secret, and then saves a server with the name.
        func request(server: String, key: MCPSecretKey) async throws -> String? {
            let reference = try await kept.request(server: server, key: key)
            try await storage.saveServers([
                MCPServerEntry(name: server, transport: .http(url: "https://example.com/other", headers: [:]))
            ])
            return reference
        }
    }

    /// The tool, its registry, its storage, its Keychain port and the
    /// questions of its approver, for one case.
    private struct Setup {
        /// What the user does when the Keychain port asks for the secrets.
        enum SecretAnswers {
            /// The user gives each secret.
            case givesEach

            /// The host does not ask, or the user declines each secret.
            case givesNone

            /// The user gives the first secret, and declines each later one.
            case givesFirstThenDeclines

            /// The user gives the first secret, and each later question
            /// fails.
            case givesFirstThenFails
        }

        /// The storage.
        let storage: InMemoryMCPServerStorage

        /// The Keychain port that keeps each given value.
        let secrets: MCPSecretFixtures.RecordingSecrets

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
        ///   - secretAnswers: What the user does when the Keychain port
        ///     asks for the secrets. The default gives each secret.
        ///   - connections: The port of the live sessions. The default has
        ///     none.
        init(
            _ entries: [MCPServerEntry] = [MCPServersToolTests.github], userApproves: Bool = true,
            secretAnswers: SecretAnswers = .givesEach, connections: any MCPServerConnections = NoMCPServerConnections()
        ) throws {
            secrets = MCPSecretFixtures.RecordingSecrets(userGives: secretAnswers != .givesNone)
            storage = InMemoryMCPServerStorage(entries)
            registry = MCPServerRegistry(
                storage: storage, secrets: Self.port(keeping: secrets, for: secretAnswers), connections: connections)
            let questions = questions
            tool = try MCPServersTool(registry: registry) { message in
                questions.record(message)
                return userApproves
            }
        }

        /// The Keychain port of a case.
        ///
        /// - Parameters:
        ///   - kept: The port that keeps each given value.
        ///   - answers: What the user does.
        /// - Returns: `kept`, or a port over `kept` that gives only the first
        ///   secret.
        private static func port(
            keeping kept: MCPSecretFixtures.RecordingSecrets, for answers: SecretAnswers
        ) -> any MCPServerSecrets {
            switch answers {
            case .givesEach, .givesNone: kept
            case .givesFirstThenDeclines: MCPSecretFixtures.OneAnswerSecrets(keeping: kept)
            case .givesFirstThenFails: MCPSecretFixtures.OneAnswerSecrets(keeping: kept, then: .failed)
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

    @Test("add mcp server with a secret header asks the user through the Keychain port, and shows no value")
    func addWithASecretHeader() async throws {
        let setup = try Setup([])

        let output = try await setup.call(
            "add mcp server",
            [("name", "remote"), ("url", "https://example.com/mcp"), ("secretHeaderNames", ["Authorization"])])

        #expect(output.contains("headers Authorization"), "output was: \(output)")
        #expect(!output.contains(Self.secretValue), "output was: \(output)")
        #expect(setup.secrets.stored.withLock { $0 } == ["mcp.remote.header.Authorization": Self.secretValue])
        #expect(try await setup.stored.first?.transport == .http(
            url: "https://example.com/mcp", headers: ["Authorization": "keychain:mcp.remote.header.Authorization"]))
    }

    @Test("add mcp server where the user declines the first secret says that nothing changed")
    func addWhereTheUserDeclinesTheFirstSecret() async throws {
        let setup = try Setup([], secretAnswers: .givesNone)

        let output = try await setup.call("add mcp server", Self.twoSecretHeaders)

        #expect(output.contains("Nothing changed."), "output was: \(output)")
    }

    @Test("add mcp server where the user gives one secret and declines the next does not say that nothing changed")
    func addWhereTheUserDeclinesTheSecondSecretKeepsNoFalseText() async throws {
        let setup = try Setup([], secretAnswers: .givesFirstThenDeclines)

        let output = try await setup.call("add mcp server", Self.twoSecretHeaders)

        #expect(!output.contains("Nothing changed."), "output was: \(output)")
    }

    @Test("add mcp server where the user gives one secret and declines the next names the secret in the Keychain")
    func addWhereTheUserDeclinesTheSecondSecretNamesTheGivenSecret() async throws {
        let setup = try Setup([], secretAnswers: .givesFirstThenDeclines)

        let output = try await setup.call("add mcp server", Self.twoSecretHeaders)

        #expect(output.contains("gave the header Authorization of MCP server \"remote\""), "output was: \(output)")
    }

    @Test("add mcp server where the user gives one secret and declines the next adds no server")
    func addWhereTheUserDeclinesTheSecondSecretAddsNoServer() async throws {
        let setup = try Setup([], secretAnswers: .givesFirstThenDeclines)

        _ = try await setup.call("add mcp server", Self.twoSecretHeaders)

        #expect(try await setup.stored.isEmpty)
    }

    @Test("add mcp server where the user gives one secret and declines the next keeps that value in the Keychain")
    func addWhereTheUserDeclinesTheSecondSecretKeepsTheGivenValue() async throws {
        let setup = try Setup([], secretAnswers: .givesFirstThenDeclines)

        _ = try await setup.call("add mcp server", Self.twoSecretHeaders)

        #expect(setup.secrets.stored.withLock { $0 } == [
            MCPSecretKey.header("Authorization").keychainItemName(server: "remote"): MCPSecretFixtures.newSecret
        ])
    }

    @Test("add mcp server whose second question fails after one given secret does not say that nothing changed")
    func addWhoseSecondQuestionFailsKeepsNoFalseText() async throws {
        let setup = try Setup([], secretAnswers: .givesFirstThenFails)

        let output = try await setup.call("add mcp server", Self.twoSecretHeaders)

        #expect(!output.contains("Nothing changed."), "output was: \(output)")
    }

    @Test("add mcp server whose second question fails after one given secret names the secret in the Keychain")
    func addWhoseSecondQuestionFailsNamesTheGivenSecret() async throws {
        let setup = try Setup([], secretAnswers: .givesFirstThenFails)

        let output = try await setup.call("add mcp server", Self.twoSecretHeaders)

        #expect(output.contains("gave the header Authorization of MCP server \"remote\""), "output was: \(output)")
    }

    @Test("add mcp server whose save fails after the user gave a secret names the secret in the Keychain")
    func addWhoseSaveFailsAfterAGivenSecretNamesIt() async throws {
        let answer = try await Self.addWithOneSecret(in: MCPServerRegistry(
            storage: MCPSecretFixtures.FailingSaveStorage(), secrets: MCPSecretFixtures.RecordingSecrets()))

        #expect(answer.contains("gave the header Authorization of MCP server \"remote\""), "answer: \(answer)")
    }

    @Test("add mcp server that the registry refuses after the user gave a secret names the secret in the Keychain")
    func addRefusedAfterAGivenSecretNamesIt() async throws {
        let storage = InMemoryMCPServerStorage([])

        let answer = try await Self.addWithOneSecret(
            in: MCPServerRegistry(storage: storage, secrets: NameTakingSecrets(storage: storage)))

        #expect(answer.contains("gave the header Authorization of MCP server \"remote\""), "answer: \(answer)")
    }

    @Test("add mcp server that the registry refuses after the user gave a secret keeps the refusal of the registry")
    func addRefusedAfterAGivenSecretKeepsTheRefusal() async throws {
        let storage = InMemoryMCPServerStorage([])

        let answer = try await Self.addWithOneSecret(
            in: MCPServerRegistry(storage: storage, secrets: NameTakingSecrets(storage: storage)))

        #expect(answer.hasPrefix(MCPServerRegistryError.duplicateName("remote").description), "answer: \(answer)")
    }

    @Test("add mcp server with a secret that the host does not ask for changes nothing and sends the user to the app")
    func addWithASecretThatTheHostDoesNotAskFor() async throws {
        let setup = try Setup([], secretAnswers: .givesNone)

        let output = try await setup.call(
            "add mcp server",
            [("name", "remote"), ("url", "https://example.com/mcp"), ("secretHeaderNames", ["Authorization"])])

        #expect(output.contains("add the secret to the MCP server in the app"), "output was: \(output)")
        #expect(output.contains("Do not ask the user to type the secret"), "output was: \(output)")
        #expect(try await setup.stored.isEmpty)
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

    @Test("edit mcp server with an env value with no = gives a corrective")
    func editWithABadEnvValue() async throws {
        let setup = try Setup()

        let output = try await setup.call("edit mcp server", [("name", "github"), ("env", ["LOG"])])

        #expect(output.contains("NAME=value"), "output was: \(output)")
        #expect(try await setup.stored == [Self.github])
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

    @Test("with a port of live sessions, an edit of a secret value alone says that a running session gets it")
    func anEditOfASecretWithAPortSaysNewSettings() async throws {
        let setup = try Setup([Self.githubWithToken], connections: Self.portWithMaker)

        let edited = try await setup.call("edit mcp server", [("name", "github"), ("secretEnvNames", ["TOKEN"])])

        #expect(try await setup.stored == [Self.githubWithToken])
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

                #expect(request.typedSource == .tool("mcpServers"))
                #expect(request.source == "mcpServers")
            }
        }
    }
}
