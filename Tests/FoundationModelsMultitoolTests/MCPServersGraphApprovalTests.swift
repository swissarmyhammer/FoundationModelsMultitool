// `MCPServersGraphApprovalTests` — the `addMCPServer` and `updateMCPServer`
// mutations take the one path of the `add mcp server` and `edit mcp server`
// operations: the same approval of the user, the same refusals, and the same
// stored server for the same input.
//
// Each case uses its own registry and a stub approver that records each
// question.

import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the approval of the mutations of ``MCPServersGraph``.
@Suite("MCPServersGraphApprovalTests", .timeLimit(.minutes(1)))
struct MCPServersGraphApprovalTests {

    // MARK: - Fixtures

    /// A stdio server.
    private static let github = MCPServerEntry(
        name: "github",
        transport: .stdio(command: "/usr/local/bin/github-mcp", args: ["--stdio"], env: ["LOG": "info"]))

    /// An http server.
    private static let linear = MCPServerEntry(
        name: "linear", transport: .http(url: "https://mcp.linear.app/mcp", headers: [:]))

    /// The registry, its storage, its endpoint and the questions of the approver of the endpoint, for one case.
    private struct Setup {
        /// The storage.
        let storage: InMemoryMCPServerStorage

        /// The registry.
        let registry: MCPServerRegistry

        /// The questions that the approver got.
        let questions = MCPServersToolTests.Questions()

        /// The endpoint.
        let graph: MCPServersGraph

        /// Makes a setup.
        ///
        /// - Parameters:
        ///   - entries: The first servers.
        ///   - userApproves: The answer of the approver.
        init(
            _ entries: [MCPServerEntry] = [MCPServersGraphApprovalTests.github, MCPServersGraphApprovalTests.linear],
            userApproves: Bool = true
        ) {
            storage = InMemoryMCPServerStorage(entries)
            registry = MCPServerRegistry(storage: storage)
            let questions = questions
            graph = MCPServersGraph.endpoint(of: registry) { message in
                questions.record(message)
                return userApproves
            }
        }

        /// Runs one document on the endpoint.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - viewer: The client of the call, or `nil` for the agent.
        /// - Returns: The reply.
        /// - Throws: What the endpoint throws.
        func run(_ document: String, viewer: GraphQLViewer? = nil) async throws -> GraphQLReply {
            try await GraphQLReply.run(document, viewer: viewer, on: graph)
        }

        /// The stored servers.
        var stored: [MCPServerEntry] {
            get async throws { try await storage.loadServers() }
        }
    }

    /// The mutation that adds the stdio server `local`.
    private static let addLocal =
        #"mutation { addMCPServer(input: {id: "local", command: "/usr/local/bin/local-mcp", args: ["--fast"]}) "#
        + "{ name } }"

    // MARK: - Add

    @Test("addMCPServer asks the user to approve the program, with the question of add mcp server")
    func addAsksForApproval() async throws {
        let setup = Setup([])

        _ = try await setup.run(Self.addLocal)

        #expect(setup.questions.all == [
            "The agent wants to add the MCP server \"local\": it runs the program /usr/local/bin/local-mcp --fast "
                + "on this Mac. Approve it?"
        ])
    }

    @Test("addMCPServer that the user declines is MCP_SERVER_CHANGE_DECLINED")
    func addThatTheUserDeclinesIsRefused() async throws {
        let setup = Setup([], userApproves: false)

        let reply = try await setup.run(Self.addLocal)

        #expect(reply.codes == ["MCP_SERVER_CHANGE_DECLINED"], "messages: \(reply.messages)")
    }

    @Test("addMCPServer that the user declines adds nothing")
    func addThatTheUserDeclinesAddsNothing() async throws {
        let setup = Setup([], userApproves: false)

        _ = try await setup.run(Self.addLocal)

        #expect(try await setup.stored.isEmpty)
    }

    @Test("addMCPServer that breaks a rule asks no question")
    func addThatBreaksARuleAsksNothing() async throws {
        let setup = Setup([])

        _ = try await setup.run(#"mutation { addMCPServer(input: {id: "local", command: "npx"}) { name } }"#)

        #expect(setup.questions.all.isEmpty)
    }

    @Test("addMCPServer of a stdio server with headers is INVALID_MCP_SERVER, as add mcp server refuses it")
    func addOfAStdioServerWithHeadersIsRefused() async throws {
        let setup = Setup([])

        let reply = try await setup.run(
            #"mutation { addMCPServer(input: {id: "local", command: "/usr/local/bin/local-mcp", "#
                + #"headers: [{name: "Authorization", value: "keychain:token"}]}) { name } }"#)

        #expect(reply.codes == ["INVALID_MCP_SERVER"], "messages: \(reply.messages)")
        #expect(try await setup.stored.isEmpty)
    }

    @Test("add mcp server and addMCPServer with the same input store the same server")
    func theOpAndTheMutationStoreTheSameServer() async throws {
        let opSetup = try MCPServersToolTests.Setup([])
        let graphSetup = Setup([])

        _ = try await opSetup.call(
            "add mcp server",
            [
                ("name", "local"), ("command", "/usr/local/bin/local-mcp"), ("args", ["--fast"]),
                ("env", ["TOKEN=keychain:local-token"]), ("enabled", false), ("tags", ["work"]),
            ])
        _ = try await graphSetup.run(
            #"mutation { addMCPServer(input: {id: "local", command: "/usr/local/bin/local-mcp", args: ["--fast"], "#
                + #"env: [{name: "TOKEN", value: "keychain:local-token"}], enabled: false, tags: ["work"]}) "#
                + "{ name } }")

        #expect(try await graphSetup.stored == opSetup.stored)
    }

    // MARK: - Update

    /// One update that changes what a server runs or reaches.
    struct WhatRunsCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let testDescription: String

        /// The fields of the input, after the id.
        let fields: String
    }

    /// Each field that changes what a server runs or reaches.
    static let whatRunsCases: [WhatRunsCase] = [
        WhatRunsCase(testDescription: "a new command", fields: #"command: "/usr/local/bin/other-mcp""#),
        WhatRunsCase(testDescription: "new args", fields: #"args: ["--verbose"]"#),
        WhatRunsCase(testDescription: "a new url", fields: #"url: "https://example.com/mcp""#),
    ]

    /// The mutation that changes the server `github` with `fields`.
    ///
    /// - Parameter fields: The fields of the input, after the id.
    /// - Returns: The mutation.
    private static func updateGithub(_ fields: String) -> String {
        #"mutation { updateMCPServer(input: {id: "github", "# + fields + "}) { name } }"
    }

    @Test("updateMCPServer that changes what runs asks the user", arguments: whatRunsCases)
    func updateOfWhatRunsAsks(_ change: WhatRunsCase) async throws {
        let setup = Setup()

        _ = try await setup.run(Self.updateGithub(change.fields))

        #expect(setup.questions.all.count == 1, "questions: \(setup.questions.all)")
    }

    @Test("updateMCPServer that changes what runs and that the user declines changes nothing", arguments: whatRunsCases)
    func updateOfWhatRunsThatTheUserDeclines(_ change: WhatRunsCase) async throws {
        let setup = Setup(userApproves: false)

        let reply = try await setup.run(Self.updateGithub(change.fields))

        #expect(reply.codes == ["MCP_SERVER_CHANGE_DECLINED"], "messages: \(reply.messages)")
        #expect(try await setup.stored == [Self.github, Self.linear])
    }

    @Test("updateMCPServer of a rename asks no question")
    func updateOfARenameAsksNothing() async throws {
        let setup = Setup()

        _ = try await setup.run(Self.updateGithub(#"newName: "gh""#))

        #expect(setup.questions.all.isEmpty)
    }

    // MARK: - The person's own change

    @Test("addMCPServer of a client, the person's own change, asks no question")
    func addOfAClientAsksNothing() async throws {
        let setup = Setup([], userApproves: false)

        _ = try await setup.run(Self.addLocal, viewer: .testClient)

        #expect(setup.questions.all.isEmpty)
    }

    @Test("addMCPServer of a client adds the server, also with an approver that declines")
    func addOfAClientAddsTheServer() async throws {
        let setup = Setup([], userApproves: false)

        let reply = try await setup.run(Self.addLocal, viewer: .testClient)

        #expect(reply.codes.isEmpty, "messages: \(reply.messages)")
        #expect(try await setup.stored.map(\.name) == ["local"])
    }

    @Test("updateMCPServer of a client that changes what runs asks no question", arguments: whatRunsCases)
    func updateOfAClientAsksNothing(_ change: WhatRunsCase) async throws {
        let setup = Setup(userApproves: false)

        let reply = try await setup.run(Self.updateGithub(change.fields), viewer: .testClient)

        #expect(reply.codes.isEmpty, "messages: \(reply.messages)")
        #expect(setup.questions.all.isEmpty)
    }

    // MARK: - The approver of the tool

    @Test("the endpoint of the tool asks the approver of the tool")
    func theEndpointOfTheToolAsksTheApproverOfTheTool() async throws {
        let setup = try MCPServersToolTests.Setup([])
        let graph = try #require(setup.tool.graphQLEndpoints.first as? MCPServersGraph)

        _ = try await GraphQLReply.run(Self.addLocal, on: graph)

        #expect(setup.questions.all.count == 1, "questions: \(setup.questions.all)")
    }
}
