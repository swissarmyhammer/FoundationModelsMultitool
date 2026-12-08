// `MCPServersAliasTests` — the aliases of the `mcpServers` tool and of the
// `mcpServers` GraphQL endpoint are the same (TestudoApp D250): each alias of
// a verb and each alias of the noun works in the tool and in the endpoint.
//
// Each case uses its own registry over an `InMemoryMCPServerStorage`.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the shared aliases of ``MCPServersTool`` and
/// ``MCPServersGraph``.
@Suite("MCPServersAliasTests")
struct MCPServersAliasTests {

    // MARK: - Fixtures

    /// The one stored server of each case.
    private static let github = MCPServerEntry(
        name: "github", transport: .stdio(command: "/usr/local/bin/github-mcp", args: [], env: [:]))

    /// The one record of the Trash of each case: the server `linear`, which
    /// a restore puts back.
    private static let trashedLinear = TrashedItem(
        trashID: "01KAAAAAAAAAAAAAAAAAAAAAAA",
        item: MCPServerEntry(name: "linear", transport: .http(url: "https://example.com/mcp", headers: [:])),
        index: 1, trashed: Date(timeIntervalSince1970: 1_800_000_000))

    /// A new registry with ``github``, and ``trashedLinear`` in its Trash.
    ///
    /// - Returns: The registry.
    private static func makeRegistry() -> MCPServerRegistry {
        MCPServerRegistry(storage: InMemoryMCPServerStorage([github], trash: [trashedLinear]))
    }

    /// One operation of the tool, with each of its verbs, and the field of
    /// the endpoint that does the same work.
    struct OperationCase: Sendable {
        /// The verb of the operation and its aliases.
        let verbs: [String]

        /// The end of the noun: `s` for the operation of all the servers.
        var nounSuffix = ""

        /// The fields of the operation.
        var fields: [String: String] = [:]

        /// The start of the answer of the operation.
        let answer: String

        /// The field of the endpoint.
        let field: String

        /// The kind of the document, before its selection.
        var documentKind = "query"

        /// The arguments of the field, in GraphQL, with the parentheses.
        var arguments = ""

        /// The selection of the field.
        var selection = "name"
    }

    /// One verb of an operation.
    struct VerbCase: Sendable, CustomTestStringConvertible {
        /// The verb, or an alias of it.
        let verb: String

        /// The operation.
        let operation: OperationCase

        /// The name of the case in the test report.
        var testDescription: String { "\(verb) (\(operation.field))" }
    }

    /// Each operation that has a field in the endpoint.
    private static let operationCases = [
        OperationCase(
            verbs: ["list", "all"], nounSuffix: "s", answer: "- github", field: "mcpServers",
            selection: "items { name }"),
        OperationCase(
            verbs: ["show", "get"], fields: ["name": "github"], answer: "- github", field: "mcpServer",
            arguments: "(name: \"github\")"),
        OperationCase(
            verbs: ["add", "create", "new"], fields: ["name": "linear", "url": "https://example.com/mcp"],
            answer: "Added MCP server", field: "addMCPServer", documentKind: "mutation",
            arguments: "(input: {name: \"linear\", url: \"https://example.com/mcp\"})"),
        OperationCase(
            verbs: ["edit", "update", "change"], fields: ["name": "github", "newName": "gh"],
            answer: "Changed MCP server", field: "updateMCPServer", documentKind: "mutation",
            arguments: "(input: {name: \"github\", newName: \"gh\"})"),
        OperationCase(
            verbs: ["trash", "remove", "delete", "rm", "del"], fields: ["name": "github"],
            answer: "Moved MCP server github to the Trash", field: "trashMCPServer", documentKind: "mutation",
            arguments: "(input: {name: \"github\"})", selection: "id trashID"),
        OperationCase(
            verbs: ["restore", "untrash", "putBack"], fields: ["name": "linear"], answer: "Put back MCP server",
            field: "restoreMCPServer", documentKind: "mutation", arguments: "(input: {name: \"linear\"})",
            selection: "id"),
    ]

    /// Each verb of each operation.
    static let verbCases = operationCases.flatMap { operation in
        operation.verbs.map { verb in VerbCase(verb: verb, operation: operation) }
    }

    // MARK: - The table

    /// The full table, as text. An alias or a position that is only in the
    /// table, or only here, is a failure.
    private static let expectedTable = NounAliasTable(
        singular: "mcpServer", plural: "mcpServers",
        verbs: [
            "list": ["all"], "show": ["get"], "add": ["create", "new"], "edit": ["update", "change"],
            "trash": ["remove", "delete", "rm", "del"], "restore": ["untrash", "putBack"], "empty": [],
            "search": ["find"], "tag": ["label"], "untag": ["unlabel"],
        ],
        nouns: ["server"],
        parameters: ["id": ["name", "mcpServerName", "mcpServerId", "mcpServerID", "server"]],
        operationParameters: [
            "search": ["query": ["text", "q"], "limit": ["first"], "cursor": ["after"]],
            "list": ["limit": ["first"], "cursor": ["after"]],
            "add": ["command": ["cmd", "script", "commandline"]],
            "edit": ["command": ["cmd", "script", "commandline"]],
        ],
        rootFields: [
            "Query": [
                "mcpServers": ["listMcpServers", "allMcpServers", "servers", "listServers", "allServers"],
                "mcpServer": ["getMcpServer", "showMcpServer", "server", "showServer", "getServer"],
                "searchMCPServers": ["findMcpServers", "searchServers", "findServers"],
                "diagnostics": ["listDiagnostics"],
                "cursor": [],
            ],
            "Mutation": [
                "addMCPServer": ["createMcpServer", "addServer", "createServer", "newMcpServer", "newServer"],
                "updateMCPServer": [
                    "editMcpServer", "editServer", "updateServer", "changeMcpServer", "changeServer",
                ],
                "trashMCPServer": [
                    "removeMcpServer", "deleteMcpServer", "trashServer", "removeServer", "deleteServer", "rmMcpServer",
                    "rmServer", "delMcpServer", "delServer",
                ],
                "restoreMCPServer": [
                    "untrashMcpServer", "putBackMcpServer", "restoreServer", "untrashServer", "putBackServer",
                ],
                "emptyTrash": [],
            ],
            "Subscription": ["changes": ["mcpServerChanges", "mcpServersChanges"]],
        ],
        arguments: [
            "Query.diagnostics": ["first": ["limit"], "after": ["cursor"]],
            "Query.mcpServers": ["first": ["limit"], "after": ["cursor"]],
            "Mutation.addMCPServer": ["command": ["cmd", "script", "commandline"]],
            "Mutation.emptyTrash": ["ids": ["id"]],
            "Mutation.updateMCPServer": ["command": ["cmd", "script", "commandline"], "newName": ["newId"]],
            "Query.searchMCPServers": ["query": ["text", "q"], "first": ["limit"], "after": ["cursor"]],
            "Subscription.changes": ["after": ["since"]],
        ])

    @Test("the table has each alias at each position, and no other alias")
    func theTableHasEachAlias() {
        #expect(MCPServerNames.tables == [Self.expectedTable])
    }

    // MARK: - The verbs and the noun

    @Test("the tool takes each verb with each name of the noun", arguments: verbCases, ["mcp server", "server"])
    func theToolTakesEachVerb(_ verbCase: VerbCase, noun: String) async throws {
        let tool = try MCPServersTool(registry: Self.makeRegistry()) { _ in true }
        let operation = verbCase.operation
        let op = "\(verbCase.verb) \(noun)\(operation.nounSuffix)"

        let answer = try await tool.call(
            arguments: SessionsToolFixtures.payload(op, operation.fields.map { ($0.key, $0.value) }))

        #expect(answer.hasPrefix(operation.answer), "\(op): \(answer)")
    }

    @Test("the endpoint takes each verb with each name of the noun", arguments: verbCases, ["MCPServer", "Server"])
    func theEndpointTakesEachVerb(_ verbCase: VerbCase, noun: String) async throws {
        let operation = verbCase.operation
        let name = "\(verbCase.verb)\(noun)\(operation.nounSuffix)"

        let reply = try await GraphQLReply.run(
            "\(operation.documentKind) { \(name)\(operation.arguments) { \(operation.selection) } }",
            on: MCPServersGraph.endpoint(of: Self.makeRegistry()))

        #expect(reply.codes.isEmpty, "\(name): \(reply.messages)")
        #expect(reply.data?[name] != nil, "\(name)")
        #expect(name == operation.field || reply.rewrote(name, to: operation.field), "rewrites: \(reply.rewrites)")
    }

    @Test("a call with no op and a new name runs edit mcp server")
    func aCallWithNoOpRunsTheEdit() async throws {
        let tool = try MCPServersTool(registry: Self.makeRegistry()) { _ in true }

        let answer = try await tool.call(arguments: GeneratedContent(properties: ["name": "github", "newName": "gh"]))

        #expect(answer.hasPrefix("Changed MCP server - gh"), "answer: \(answer)")
    }

    @Test("the endpoint takes servers and server for its two queries")
    func theEndpointTakesTheShortNoun() async throws {
        let reply = try await GraphQLReply.run(
            "{ servers { items { name } } server(name: \"github\") { name } }",
            on: MCPServersGraph.endpoint(of: Self.makeRegistry()))

        #expect(reply.rewrote("servers", to: "mcpServers"), "rewrites: \(reply.rewrites)")
        #expect(reply.rewrote("server", to: "mcpServer"), "rewrites: \(reply.rewrites)")
    }
}
