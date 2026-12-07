// `MCPServersCatalogTests` — the `mcpServers` tool and endpoint as a noun of
// the catalog contract: the conformance check of Extras, the pages of 10, the
// search, the tags, the switch with its new connect, the connections, the
// diagnostics, the access of an external client, and the change feed.
//
// Each case uses its own registry over an `InMemoryMCPServerStorage`. No case
// reads a clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool

@Suite("MCPServersCatalogTests", .timeLimit(.minutes(1)))
struct MCPServersCatalogTests {
    // MARK: - Fixtures

    /// A connections port that gives fixed connections and records each new
    /// connect.
    final class RecordingConnections: MCPServerConnections {
        /// The connections of each server.
        let fixed: [String: [MCPServerConnection]]

        /// The servers of each new connect, in order.
        private let reconnects = Mutex<[String]>([])

        /// Makes the port.
        ///
        /// - Parameter fixed: The connections of each server.
        init(_ fixed: [String: [MCPServerConnection]] = [:]) {
            self.fixed = fixed
        }

        /// The servers of each new connect.
        var reconnected: [String] {
            reconnects.withLock { $0 }
        }

        func connections(of server: String) async -> [MCPServerConnection] {
            fixed[server] ?? []
        }

        func changes() -> AsyncStream<String> {
            AsyncStream { $0.finish() }
        }

        func reconnect(_ server: String) async {
            reconnects.withLock { $0.append(server) }
        }
    }

    /// The session of the fixed connections.
    private static let session = ULID()

    /// A stdio server with the name `name`.
    ///
    /// - Parameter name: The name.
    /// - Returns: The server.
    private static func server(_ name: String, enabled: Bool = true) -> MCPServerEntry {
        MCPServerEntry(name: name, transport: .stdio(command: "/bin/\(name)", args: [], env: [:]), enabled: enabled)
    }

    /// One registry, its tool and its endpoint.
    private struct Setup {
        let storage: InMemoryMCPServerStorage

        let connections: RecordingConnections

        let registry: MCPServerRegistry

        let tool: MCPServersTool

        let graph: MCPServersGraph

        init(_ entries: [MCPServerEntry], connections: RecordingConnections = RecordingConnections()) throws {
            storage = InMemoryMCPServerStorage(entries)
            self.connections = connections
            registry = MCPServerRegistry(
                storage: storage, secrets: MCPServerSecretsTests.RecordingSecrets(), connections: connections)
            tool = try MCPServersTool(registry: registry) { _ in true }
            graph = MCPServersGraph.endpoint(of: registry)
        }

        func call(_ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)] = []) async throws -> String {
            try await tool.call(arguments: SessionsToolFixtures.payload(op, fields))
        }

        func run(_ document: String, viewer: GraphQLViewer? = nil) async throws -> GraphQLReply {
            try await GraphQLReply.run(document, viewer: viewer, on: graph)
        }
    }

    // MARK: - The contract

    @Test("the tool and the endpoint conform to the catalog contract")
    func theToolAndTheEndpointConform() async throws {
        let setup = try Setup([Self.server("github")])

        let problems = await GraphQLCatalogConformance.problems(
            tool: setup.tool, endpoint: setup.graph, rules: MCPServersGraph.rules, noun: MCPServerNames.server,
            columns: [.enabled, .diagnostics, .search], oneSided: MCPServersCatalogTests.oneSided)

        #expect(problems.filter { !Self.selectionLetterProblems.contains($0) } == [])
        withKnownIssue(
            """
            Extras c9bcdd0 finds the aliases of an argument by words, but the aliases of a root field (a selection) \
            by letters, so it asks addMcpServer for the aliases of addMCPServer: the Extras card of the compare by \
            words, 01M98DVTSP75F6S43JQ42C25A8
            """
        ) {
            #expect(problems.filter(Self.selectionLetterProblems.contains) == [])
        }
    }

    /// The problems of the lookup by letters of the aliases of a root field in
    /// Extras c9bcdd0. Only these exact texts are known: each other problem
    /// fails the test, and the known issue fails when Extras finds them by
    /// words.
    private static let selectionLetterProblems: Set = [
        "The field Mutation.addMcpServer has no alias createMcpServer.",
        "The field Mutation.removeMcpServer has no alias deleteMcpServer.",
        "The field Mutation.updateMcpServer has no alias editMcpServer.",
        "The field Query.searchMcpServers has no alias findMcpServers.",
    ]

    /// The names that only one side has, each with its reason.
    static let oneSided: Set<GraphQLCatalogOneSidedName> = [
        GraphQLCatalogOneSidedName(
            "secretHeaderNames", onlyIn: .tool, reason: "a model names a header, and the user gives its value"),
        GraphQLCatalogOneSidedName(
            "secretEnvNames", onlyIn: .tool, reason: "a model names an env variable, and the user gives its value"),
        GraphQLCatalogOneSidedName(
            "headerSecrets", onlyIn: .endpoint, reason: "a device of the user gives the value of a header"),
        GraphQLCatalogOneSidedName(
            "envSecrets", onlyIn: .endpoint, reason: "a device of the user gives the value of an env variable"),
        GraphQLCatalogOneSidedName(
            "headers", onlyIn: .endpoint, reason: "each header value is a keychain reference that a device keeps"),
    ]

    // MARK: - Pages

    @Test("a list gives pages of 10 with a cursor, in the tool and in the endpoint")
    func aListGivesPagesOfTen() async throws {
        let names = (1...12).map { String(format: "s%02d", $0) }
        let setup = try Setup(names.map { Self.server($0) })

        let first = try await setup.run("{ mcpServers { items { id } nextCursor } }").object("mcpServers")
        let cursor = try #require(first["nextCursor"] as? String)
        let second = try await setup.run("{ mcpServers(after: \"\(cursor)\") { items { id } nextCursor } }")
            .object("mcpServers")
        let tool = try await setup.call("list mcp servers", [("cursor", cursor)])

        #expect((first["items"] as? [[String: Any]])?.count == MCPServerPages.defaultLimit)
        #expect((second["items"] as? [[String: Any]])?.compactMap { $0["id"] as? String } == ["s11", "s12"])
        #expect(second["nextCursor"] is NSNull)
        #expect(tool.hasPrefix("- s11"), "tool: \(tool)")
    }

    @Test("a cursor that names no server is INVALID_CURSOR, in the tool and in the endpoint")
    func anUnknownCursorIsInvalid() async throws {
        let setup = try Setup([Self.server("github")])

        let reply = try await setup.run("{ mcpServers(after: \"gone\") { nextCursor } }")
        let tool = try await setup.call("list mcp servers", [("cursor", "gone")])

        #expect(reply.codes == ["INVALID_CURSOR"])
        #expect(tool.hasPrefix("INVALID_CURSOR: "), "tool: \(tool)")
    }

    @Test("a search finds a server by its name, with find as the verb too")
    func aSearchFindsAServer() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])

        let reply = try await setup.run("{ searchMCPServers(query: \"linear\") { items { item { id } } } }")
        let tool = try await setup.call("find mcp servers", [("query", "linear")])

        let items = try reply.object("searchMCPServers")["items"] as? [[String: Any]]
        #expect(items?.compactMap { ($0["item"] as? [String: Any])?["id"] as? String } == ["linear"])
        #expect(tool.hasPrefix("- linear"), "tool: \(tool)")
    }

    // MARK: - Tags

    @Test("tag adds tags, and untag removes only the tags that it names")
    func tagAndUntag() async throws {
        let setup = try Setup([Self.server("github")])

        _ = try await setup.call("tag mcp server", [("id", "github"), ("tags", ["work", "git"])])
        let answer = try await setup.call("untag mcp server", [("id", "github"), ("tags", ["git", "absent"])])

        #expect(answer == "MCP server github has the tags: work.")
        #expect(try await setup.storage.loadServers().first?.tags == ["work"])
    }

    // MARK: - The switch and the connections

    @Test("enabled true on a server that is on writes nothing and starts a new connect, in each form")
    func enabledTrueOnAServerThatIsOnReconnects() async throws {
        let setup = try Setup([Self.server("github")])
        let changes = setup.registry.changes()
        var iterator = changes.makeAsyncIterator()

        _ = try await setup.call("enable mcp server", [("id", "github")])
        _ = try await setup.call("edit mcp server", [("id", "github"), ("enabled", true)])
        _ = try await setup.run("mutation { updateMCPServer(input: {id: \"github\", enabled: true}) { id } }")
        _ = try await setup.call("disable mcp server", [("id", "github")])

        #expect(setup.connections.reconnected == ["github", "github", "github"])
        #expect(await iterator.next()?.entry.enabled == false)
    }

    @Test("show and the endpoint give the connections of a server, with the reason of a fault")
    func theConnectionsShow() async throws {
        let connections = RecordingConnections([
            "github": [MCPServerConnection(sessionID: Self.session, state: .faulted("the program ended"))]
        ])
        let setup = try Setup([Self.server("github")], connections: connections)

        let shown = try await setup.call("show mcp server", [("id", "github")])
        let reply = try await setup.run("{ mcpServer(id: \"github\") { connections { sessionId state reason } } }")

        let rows = try reply.object("mcpServer")["connections"] as? [[String: Any]]
        #expect(shown.contains("session \(Self.session.ulidString): faulted: the program ended"), "shown: \(shown)")
        #expect(rows?.first?["state"] as? String == "FAULTED")
        #expect(rows?.first?["reason"] as? String == "the program ended")
    }

    // MARK: - Diagnostics

    @Test("a stored server that breaks a rule is a diagnostic, in the tool and in the endpoint")
    func aBrokenServerIsADiagnostic() async throws {
        let broken = MCPServerEntry(name: "local", transport: .stdio(command: "npx", args: [], env: [:]))
        let setup = try Setup([broken])

        let reply = try await setup.run("{ diagnostics { items { code severity id } nextCursor } }")
        let tool = try await setup.call("list diagnostics")

        let items = try #require(try reply.object("diagnostics")["items"] as? [[String: Any]])
        #expect(items.first?["code"] as? String == "RELATIVE_COMMAND")
        #expect(tool.contains("local ERROR RELATIVE_COMMAND"), "tool: \(tool)")
    }

    // MARK: - Access

    @Test("an external client gets EXTERNAL_CLIENT_READ_ONLY for each mutation and UNTRUSTED_CLIENT for a read")
    func anExternalClientIsRefused() async throws {
        let setup = try Setup([Self.server("github")])
        let external = GraphQLViewer.external()

        let mutation = try await setup.run(
            "mutation { removeMCPServer(input: {id: \"github\"}) { id } }", viewer: external)
        let read = try await setup.run("{ mcpServers { nextCursor } }", viewer: external)

        #expect(mutation.codes == ["EXTERNAL_CLIENT_READ_ONLY"])
        #expect(read.codes == ["UNTRUSTED_CLIENT"])
        #expect(try await setup.storage.loadServers().count == 1)
    }

    // MARK: - Changes

    @Test("a change names the ids to read again, and a rename removes the old id")
    func aChangeNamesTheIDs() async throws {
        let setup = try Setup([Self.server("github"), Self.server("linear")])
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        var responses = try await setup.graph.subscribe(
            query: "subscription($after: String) { changes(after: $after) { added changed removed } }",
            variables: ["after": .string(cursor)], operationName: nil, viewer: nil
        ).makeAsyncIterator()

        _ = try await setup.run("mutation { updateMCPServer(input: {id: \"github\", newName: \"gh\"}) { id } }")
        _ = try await setup.run("mutation { removeMCPServer(input: {id: \"linear\"}) { id } }")
        var changes: [[String: Any]] = []
        for _ in 0..<2 {
            changes.append(try GraphQLReply(json: try #require(try await responses.next())).object("changes"))
        }

        #expect(changes.map { $0["changed"] as? [String] } == [["gh"], []])
        #expect(changes.map { $0["removed"] as? [String] } == [["github"], ["linear"]])
    }

    // MARK: - The skill

    @Test("the built-in skill mcp-servers names each operation of the tool")
    func theSkillNamesEachOperation() throws {
        let setup = try Setup([])
        let file = BuiltinSkills.directory.appendingPathComponent("mcp-servers/SKILL.md")

        let text = try String(contentsOf: file, encoding: .utf8)

        let missing = setup.tool.operationDescriptors.map(\.opString).filter { !text.contains("\"\($0)\"") }
        #expect(missing == [])
    }

    // MARK: - Names

    @Test("name is an alias of the key in the tool")
    func theOldNamesWork() async throws {
        let setup = try Setup([Self.server("github")])

        let shown = try await setup.call("show mcp server", [("name", "github")])

        #expect(shown.hasPrefix("- github"), "shown: \(shown)")
    }

    @Test("the secret names of the tool have no alias, so a name never looks like a value of the endpoint")
    func theSecretNamesHaveNoAlias() throws {
        let setup = try Setup([])

        let aliases = setup.tool.operationDescriptors.flatMap(\.parameters)
            .filter { ["secretHeaderNames", "secretEnvNames"].contains($0.name) }
            .flatMap(\.aliases)

        #expect(aliases == [])
    }
}
