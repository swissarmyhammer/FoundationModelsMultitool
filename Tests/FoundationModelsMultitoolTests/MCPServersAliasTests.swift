// `MCPServersAliasTests` — the aliases of the `mcpServers` tool (TestudoApp
// D250): each alias of a verb and each alias of the noun works in the tool.
// The `mcpServers` GraphQL endpoint is strict (Extras SHARED-SURFACES,
// "GraphQL is strict"): it refuses each such name with a correction that
// names the real field.
//
// Each case uses its own registry over an `InMemoryMCPServerStorage`.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the aliases of ``MCPServersTool``, and for the
/// corrections of ``MCPServersGraph`` for the same names.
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
            arguments: "(id: \"github\")"),
        OperationCase(
            verbs: ["add", "create", "new"], fields: ["name": "linear", "url": "https://example.com/mcp"],
            answer: "Added MCP server", field: "addMCPServer", documentKind: "mutation",
            arguments: "(input: {id: \"linear\", url: \"https://example.com/mcp\"})"),
        OperationCase(
            verbs: ["edit", "update", "change"], fields: ["name": "github", "newName": "gh"],
            answer: "Changed MCP server", field: "updateMCPServer", documentKind: "mutation",
            arguments: "(input: {id: \"github\", newName: \"gh\"})"),
        OperationCase(
            verbs: ["trash", "remove", "delete", "rm", "del"], fields: ["name": "github"],
            answer: "Moved MCP server github to the Trash", field: "trashMCPServer", documentKind: "mutation",
            arguments: "(input: {id: \"github\"})", selection: "id trashID"),
        OperationCase(
            verbs: ["restore", "untrash", "putBack"], fields: ["name": "linear"], answer: "Put back MCP server",
            field: "restoreMCPServer", documentKind: "mutation", arguments: "(input: {id: \"linear\"})",
            selection: "id"),
    ]

    /// Each verb of each operation.
    static let verbCases = operationCases.flatMap { operation in
        operation.verbs.map { verb in VerbCase(verb: verb, operation: operation) }
    }

    /// One name of the tool for the field of an operation, which is not the
    /// name of the field.
    struct OtherNameCase: Sendable, CustomTestStringConvertible {
        /// The name: a verb of the operation with a name of the noun.
        let name: String

        /// The operation.
        let operation: OperationCase

        /// The name of the case in the test report.
        var testDescription: String { "\(name) (\(operation.field))" }
    }

    /// Each verb of each operation with each name of the noun in the form of
    /// a field, which is not the name of the field.
    static let otherNameCases = verbCases.flatMap { verbCase in
        ["MCPServer", "Server"].map { noun in
            OtherNameCase(
                name: "\(verbCase.verb)\(noun)\(verbCase.operation.nounSuffix)", operation: verbCase.operation)
        }
    }.filter { otherName in otherName.name != otherName.operation.field }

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

    @Test("the endpoint runs the field of each operation by its real name", arguments: operationCases)
    func theEndpointRunsEachField(_ operation: OperationCase) async throws {
        let reply = try await GraphQLReply.run(
            "\(operation.documentKind) { \(operation.field)\(operation.arguments) { \(operation.selection) } }",
            on: MCPServersGraph.endpoint(of: Self.makeRegistry()) { _ in true })

        #expect(reply.codes.isEmpty && reply.data?[operation.field] != nil, "\(operation.field): \(reply.messages)")
    }

    @Test(
        "the endpoint refuses each other name of a field with a correction that names the field",
        arguments: otherNameCases)
    func theEndpointRefusesEachOtherName(_ otherName: OtherNameCase) async throws {
        let operation = otherName.operation

        let reply = try await GraphQLReply.run(
            "\(operation.documentKind) { \(otherName.name)\(operation.arguments) { \(operation.selection) } }",
            on: MCPServersGraph.endpoint(of: Self.makeRegistry()))

        #expect(reply.refusesWrongName(correctingTo: operation.field), "\(otherName.name): \(reply.messages)")
    }

    @Test("a call with no op and a new name runs edit mcp server")
    func aCallWithNoOpRunsTheEdit() async throws {
        let tool = try MCPServersTool(registry: Self.makeRegistry()) { _ in true }

        let answer = try await tool.call(arguments: GeneratedContent(properties: ["name": "github", "newName": "gh"]))

        #expect(answer.hasPrefix("Changed MCP server - gh"), "answer: \(answer)")
    }

    @Test("the endpoint refuses servers with a correction that names mcpServers")
    func theEndpointRefusesTheShortNoun() async throws {
        let reply = try await GraphQLReply.run(
            "{ servers { items { name } } }", on: MCPServersGraph.endpoint(of: Self.makeRegistry()))

        #expect(reply.refusesWrongName(correctingTo: "mcpServers"), "errors: \(reply.messages)")
    }

    @Test("the endpoint refuses name for the id of a server with a correction that names id")
    func theEndpointRefusesNameForTheID() async throws {
        let reply = try await GraphQLReply.run(
            #"mutation { addMCPServer(input: {name: "linear", url: "https://example.com/mcp"}) { name } }"#,
            on: MCPServersGraph.endpoint(of: Self.makeRegistry()))

        #expect(reply.refusesWrongName(correctingTo: "id"), "errors: \(reply.messages)")
    }
}
