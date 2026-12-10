// `MCPServersGraphTests` — the behavioral suite of the `mcpServers` GraphQL
// endpoint: the toolkit conformance, the schema golden file, each query and
// mutation, the coded errors, the secrets, and the change subscription.
//
// Each case uses its own registry over an `InMemoryMCPServerStorage`. No case
// reads a clock or waits for a time.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for ``MCPServersGraph``.
@Suite("MCPServersGraphTests", .timeLimit(.minutes(1)))
struct MCPServersGraphTests {

    // MARK: - Fixtures

    /// A secret value that no response may hold.
    private static let token = "s3cr3t-t0ken-value"

    /// A stdio server.
    private static let github = MCPServerEntry(
        name: "github",
        transport: .stdio(command: "/usr/local/bin/github-mcp", args: ["--stdio"], env: ["LOG": "info"]))

    /// An http server, turned off.
    private static let linear = MCPServerEntry(
        name: "linear",
        transport: .http(url: "https://mcp.linear.app/mcp", headers: ["Authorization": "keychain:linear-token"]),
        enabled: false)

    /// The selection of each server that a case reads.
    private static let selection =
        "{ name enabled transport command args env { name value secret } url headers { name value secret } }"

    /// The codes of the endpoint: the refusals, the codes of a search and the codes of a page.
    private static let codes =
        MCPServersRefusal.codes
        + [PageError.invalidCursor.code, SearchQueryError.code, PageError.pageSizeBelowOne.code]

    /// The registry, its storage and its endpoint, for one case.
    private struct Setup {
        /// The storage.
        let storage: InMemoryMCPServerStorage

        /// The Keychain port.
        let secrets = MCPServerSecretsTests.RecordingSecrets()

        /// The registry.
        let registry: MCPServerRegistry

        /// The endpoint.
        let graph: MCPServersGraph

        /// Makes a setup whose storage holds `entries`.
        ///
        /// - Parameter entries: The first servers.
        init(_ entries: [MCPServerEntry] = [MCPServersGraphTests.github, MCPServersGraphTests.linear]) {
            storage = InMemoryMCPServerStorage(entries)
            registry = MCPServerRegistry(storage: storage, reservedNames: ["files"], secrets: secrets)
            graph = MCPServersGraph.endpoint(of: registry)
        }

    }

    // MARK: - The endpoint contract

    @Test("the endpoint is mcpServers, version 3, with the server scope, one endpoint for each registry")
    func theEndpointFacts() {
        let setup = Setup()

        #expect(setup.graph.name == "mcpServers")
        #expect(setup.graph.version == "3")
        #expect(setup.graph.scope == .server)
        #expect(MCPServersGraph.endpoint(of: setup.registry) === setup.graph)
    }

    @Test("the endpoint conforms, with the listMCPServers and mcpServerChanges alias probes")
    func theEndpointConforms() async throws {
        let setup = Setup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        try await setup.registry.setEnabled(true, named: "linear")
        let probes = [
            GraphQLAliasProbe(query: "{ listMCPServers { items { name } } }", from: "listMCPServers", to: "mcpServers"),
            GraphQLAliasProbe(
                query: "subscription($after: String) { mcpServerChanges(after: $after) { changed } }",
                variables: ["after": .string(cursor)], from: "mcpServerChanges", to: "changes", kind: .subscription),
        ]

        let problems = await GraphQLEndpointConformance.problems(
            of: setup.graph, scope: .server, probes: probes, codes: Self.codes, clock: ManualRunClock())

        #expect(problems.isEmpty, "problems: \(problems)")
    }

    @Test("the schema matches the golden file")
    func theSchemaMatchesTheGoldenFile() {
        let goldenFile = RepositoryFile.root
            .appendingPathComponent("Tests/FoundationModelsMultitoolTests/Goldens")
            .appendingPathComponent("mcpServers.graphql")

        let problems = GraphQLSchemaGolden.problems(of: Setup().graph.schema, against: goldenFile)

        #expect(problems.isEmpty, "problems: \(problems)")
    }

    // MARK: - Queries

    @Test("mcpServers gives each server in its stored order, with each field")
    func mcpServersGivesEachServer() async throws {
        let setup = Setup()

        let page = try await GraphQLReply.run("{ mcpServers { items \(Self.selection) } }", on: setup.graph)
            .object("mcpServers")
        let servers = try #require(page["items"] as? [[String: Any]])

        #expect(servers.compactMap { $0["name"] as? String } == ["github", "linear"])
        #expect(servers[0]["transport"] as? String == "STDIO")
        #expect(servers[0]["command"] as? String == "/usr/local/bin/github-mcp")
        #expect(servers[0]["args"] as? [String] == ["--stdio"])
        #expect(servers[1]["transport"] as? String == "HTTP")
        #expect(servers[1]["enabled"] as? Bool == false)
        let header = try #require((servers[1]["headers"] as? [[String: Any]])?.first)
        #expect(header["value"] as? String == "keychain:linear-token")
        #expect(header["secret"] as? Bool == true)
    }

    @Test("mcpServer gives one server, or null for an unknown name")
    func mcpServerGivesOneServer() async throws {
        let setup = Setup()

        let known = try await GraphQLReply.run("{ mcpServer(name: \"linear\") { name url } }", on: setup.graph).object(
            "mcpServer")
        let unknown = try await GraphQLReply.run("{ mcpServer(name: \"absent\") { name } }", on: setup.graph)

        #expect(known["url"] as? String == "https://mcp.linear.app/mcp")
        #expect(unknown.isNull("mcpServer"))
    }

    // MARK: - Mutations

    @Test("a person's addMCPServer with a header secret stores the value in the Keychain and shows its reference")
    func addWithASecret() async throws {
        let setup = Setup([])

        let reply = try await GraphQLReply.run(
            "mutation { addMCPServer(input: {name: \"remote\", url: \"https://example.com/mcp\", "
                + "headerSecrets: [{name: \"Authorization\", value: \"\(Self.token)\"}]}) \(Self.selection) }",
            viewer: .testClient, on: setup.graph)
        let stored = String(decoding: try JSONEncoder().encode(try await setup.storage.loadServers()), as: UTF8.self)

        #expect(reply.codes.isEmpty, "messages: \(reply.messages)")
        let header = try #require((try reply.object("addMCPServer")["headers"] as? [[String: Any]])?.first)
        #expect(header["value"] as? String == "keychain:mcp.remote.header.Authorization")
        #expect(setup.secrets.stored.withLock { $0 } == ["mcp.remote.header.Authorization": Self.token])
        #expect(!stored.contains(Self.token))
    }

    @Test("updateMCPServer renames, changes the args in place and turns one on; trashMCPServer trashes one")
    func updateEnableAndRemove() async throws {
        let setup = Setup()

        let update = try await GraphQLReply.run(
            "mutation { updateMCPServer(input: {name: \"github\", newName: \"gh\", args: [\"--verbose\"]}) "
                + "{ name args } }", on: setup.graph)
        let enable = try await GraphQLReply.run(
            "mutation { updateMCPServer(input: {id: \"linear\", enabled: true}) { enabled } }", on: setup.graph)
        let trash = try await GraphQLReply.run(
            "mutation { trashMCPServer(input: {name: \"gh\"}) { id trashID } }", on: setup.graph)

        #expect(try update.object("updateMCPServer")["args"] as? [String] == ["--verbose"])
        #expect(try enable.object("updateMCPServer")["enabled"] as? Bool == true)
        #expect(try trash.object("trashMCPServer")["id"] as? String == "gh")
        #expect(try trash.object("trashMCPServer")["trashID"] is String)
        #expect(try await setup.storage.loadServers().map(\.name) == ["linear"])
    }

    /// One refused mutation and its code.
    struct RefusalCase: Sendable, CustomTestStringConvertible {
        /// The name of the case in the test report.
        let testDescription: String

        /// The mutation.
        let document: String

        /// The code.
        let code: String
    }

    /// Each kind of refusal of the registry, as a coded error.
    static let refusalCases: [RefusalCase] = [
        RefusalCase(
            testDescription: "a duplicate name",
            document: "mutation { addMCPServer(input: {name: \"github\", command: \"/bin/x\"}) { name } }",
            code: "MCP_SERVER_EXISTS"),
        RefusalCase(
            testDescription: "a reserved name",
            document: "mutation { addMCPServer(input: {name: \"files\", command: \"/bin/x\"}) { name } }",
            code: "INVALID_MCP_SERVER"),
        RefusalCase(
            testDescription: "a relative command",
            document: "mutation { addMCPServer(input: {name: \"local\", command: \"npx\"}) { name } }",
            code: "INVALID_MCP_SERVER"),
        RefusalCase(
            testDescription: "a command and a url",
            document: "mutation { addMCPServer(input: {name: \"x\", command: \"/bin/x\", url: \"https://a.b\"}) "
                + "{ name } }",
            code: "INVALID_MCP_SERVER"),
        RefusalCase(
            testDescription: "a literal header",
            document: "mutation { addMCPServer(input: {name: \"x\", url: \"https://a.b\", "
                + "headers: [{name: \"Authorization\", value: \"abc\"}]}) { name } }",
            code: "INVALID_MCP_SERVER"),
        RefusalCase(
            testDescription: "an unknown server",
            document: "mutation { trashMCPServer(input: {name: \"absent\"}) { id } }",
            code: "NOT_FOUND"),
    ]

    @Test("a refusal of the registry is a coded error, and nothing changes", arguments: refusalCases)
    func aRefusalIsACodedError(_ refusal: RefusalCase) async throws {
        let setup = Setup()

        let reply = try await GraphQLReply.run(refusal.document, on: setup.graph)

        #expect(reply.codes == [refusal.code], "messages: \(reply.messages)")
        #expect(try await setup.storage.loadServers() == [Self.github, Self.linear])
    }

    // MARK: - Changes

    @Test("each change names the ids to read again: a rename removes the old id, a switch changes the id")
    func eachChangeNamesTheIDs() async throws {
        let setup = Setup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        var responses = try await setup.graph.subscribe(
            query: "subscription($after: String) { changes(after: $after) { cursor added changed removed } }",
            variables: ["after": .string(cursor)], operationName: nil, viewer: nil
        ).makeAsyncIterator()

        _ = try await GraphQLReply.run(
            "mutation { updateMCPServer(input: {id: \"github\", newName: \"gh\"}) { id } }", on: setup.graph)
        _ = try await GraphQLReply.run(
            "mutation { updateMCPServer(input: {id: \"gh\", enabled: false}) { id } }", on: setup.graph)
        _ = try await GraphQLReply.run(
            "mutation { trashMCPServer(input: {id: \"linear\"}) { id } }", on: setup.graph)
        var changes: [[String: Any]] = []
        for _ in 0..<3 {
            changes.append(try GraphQLReply(json: try #require(try await responses.next())).object("changes"))
        }

        #expect(changes.map { $0["changed"] as? [String] } == [["gh"], ["gh"], []])
        #expect(changes.map { $0["removed"] as? [String] } == [["github"], [], ["linear"]])
        #expect(changes.allSatisfy { ($0["added"] as? [String])?.isEmpty == true })
    }

    /// One more change than the 256 that the log kept before. The log (Extras
    /// `KeyedChangeLog`) keeps the newest change of each server and no count,
    /// so no number of changes makes a cursor too old.
    private static let changesPastTheOldLog = 257

    @Test("a cursor before more than 256 changes of one server gives its newest change, not RESYNC_REQUIRED")
    func aCursorFarBehindGivesTheNewestChange() async throws {
        let setup = Setup()
        let old = try await GraphQLReply.cursor(of: setup.graph)
        let document = "subscription($after: String) { changes(after: $after) { cursor added changed removed } }"
        var live = try await setup.graph.subscribe(
            query: document, variables: ["after": .string(old)], operationName: nil, viewer: nil
        ).makeAsyncIterator()
        var newest: String?
        // Each change is read before the next is made, so the feed of the
        // registry loses none.
        for index in 0..<Self.changesPastTheOldLog {
            _ = try await setup.registry.setEnabled(!index.isMultiple(of: 2), named: Self.github.name)
            newest = try GraphQLReply(json: try #require(try await live.next())).object("changes")["cursor"] as? String
        }

        var behind = try await setup.graph.subscribe(
            query: document, variables: ["after": .string(old)], operationName: nil, viewer: nil
        ).makeAsyncIterator()
        let first = try GraphQLReply(json: try #require(try await behind.next())).object("changes")

        #expect(first["cursor"] as? String == newest)
    }
}

