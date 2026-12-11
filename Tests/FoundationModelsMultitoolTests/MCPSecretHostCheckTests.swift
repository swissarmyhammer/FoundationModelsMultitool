// `MCPSecretHostCheckTests` — no check of the host receives the secret value
// of an MCP server (card ^jbvd57m). A check of a host can be a rule judge or a
// log, so it must not hold a secret.
//
// A host has two checks: the check of each call inside a `runCode` snippet
// (`InnerCallCheck`) and the checks of each GraphQL field (`GraphQLFieldCheck`).
// A call of a model that gives a secret value is refused before each one, for
// `tools.graphql`, for a whole `mcpServers` tool that the host adds, also in a
// decorator, and for a `GraphQLTool` of Extras over the `mcpServers` endpoint. A call of a device
// of the user runs, and the field check gets its arguments with no secret
// value.
//
// Each case uses its own registry. No case reads a clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests that no check of the host receives a secret value of an MCP server.
@Suite("MCPSecretHostCheckTests", .timeLimit(.minutes(1)))
struct MCPSecretHostCheckTests {

    // MARK: - Fixtures

    /// The fixtures of the refusal tests: the token, the registry and the changes.
    private typealias Refusal = MCPSecretValueRefusalTests

    /// A check of the host that records everything that it receives, and allows each call.
    final class RecordingHostCheck: GraphQLFieldCheck {
        /// What each call of the check received, as text.
        private let received = Mutex<[String]>([])

        /// What each call of the check received.
        var seen: [String] {
            received.withLock { $0 }
        }

        /// The check of each call inside a snippet.
        var innerCallCheck: InnerCallCheck {
            { call in
                self.record(call)
                return .allow
            }
        }

        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            record(work)
            return nil
        }

        func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
            record(work)
            return nil
        }

        /// Records a value that the check received, with each of its properties.
        ///
        /// - Parameter value: The value.
        private func record(_ value: Any) {
            received.withLock { $0.append(String(reflecting: value)) }
        }
    }

    /// A decorator of a host around the `mcpServers` tool, for example one that counts the calls.
    struct DecoratedServers: Tool, ToolDecorator {
        /// The tool beneath this decorator.
        let wrapped: MCPServersTool

        var name: String { wrapped.name }

        var description: String { wrapped.description }

        var parameters: GenerationSchema { wrapped.parameters }

        func call(arguments: GeneratedContent) async throws -> String {
            try await wrapped.call(arguments: arguments)
        }
    }

    /// A decorator of a host that also describes the operations, so the registry makes its verbs: the parent of
    /// each verb is the decorator.
    struct DecoratedOperations: OperationDescribing, ToolDecorator {
        /// The tool beneath this decorator.
        let wrapped: MCPServersTool

        var name: String { wrapped.name }

        var description: String { wrapped.description }

        var parameters: GenerationSchema { wrapped.parameters }

        var operationDescriptors: [OperationDescriptor] { wrapped.operationDescriptors }

        func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
            wrapped.operationDescriptor(for: arguments)
        }

        func call(arguments: GeneratedContent) async throws -> String {
            try await wrapped.call(arguments: arguments)
        }

        func perform(_ arguments: GeneratedContent) async throws -> String {
            try await wrapped.perform(arguments)
        }
    }

    /// A GraphQL tool of a host over the composed endpoint, which reads its arguments itself: they are not
    /// `GraphQLArguments`.
    struct OwnArgumentsTool: GraphQLEndpointTool {
        /// The endpoint of the tool.
        let endpoint: ComposedGraphQLEndpoint

        let name = MCPSecretHostCheckTests.extrasToolName

        let description = "The MCP servers."

        var parameters: GenerationSchema { GraphQLArguments.generationSchema }

        var graphQLEndpoints: [any GraphQLEndpoint] { [endpoint] }

        func call(arguments: GeneratedContent) async throws -> String {
            "ran"
        }
    }

    /// An endpoint whose one mutation takes one text argument, and reads some files when it runs.
    struct VaultEndpoint: GraphQLEndpoint {
        /// The name of the argument of the mutation. It decides if the endpoint takes a secret value.
        let argument: String

        /// The files that a run reads.
        var files: [String] = []

        let name = "vaults"

        let version = "1"

        let scope = GraphQLEndpointScope.server

        var schema: String {
            """
            type Query {
              vaults: [String!]!
            }

            type Mutation {
              addVault(\(argument): String): String
            }
            """
        }

        var fieldMarks: GraphQLFieldMarks {
            GraphQLFieldMarks([
                "Mutation.addVault": GraphQLFieldMark(operations: [CompositionMarks.operation("add", "vault", tool: name)])
            ])
        }

        /// The composed endpoint with this endpoint as its one group, behind the check of a host.
        ///
        /// - Parameter check: The check.
        /// - Returns: The endpoint.
        /// - Throws: An error of the composition.
        func composed(checkedBy check: RecordingHostCheck) throws -> ComposedGraphQLEndpoint {
            let group = GraphQLCatalogGroup(
                name: name, scope: .server, sdl: schema,
                standardFields: GraphQLCatalogGroup.Fields(
                    query: [GraphQLCatalogGroup.Standard.list: "vaults"],
                    mutation: [GraphQLCatalogGroup.Standard.add: "addVault"]),
                feeds: [:], fieldMarks: .none, descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: name),
                endpoint: { _ in self })
            return try ComposedGraphQLEndpoint(groups: [group])
                .with(session: nil, gate: ComposedGraphQLGate(checks: [check]))
        }

        func execute(
            query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
        ) async throws -> String {
            ReadReach.note(files)
            return "{\"data\":{\"addVault\":\"added\"}}"
        }

        func subscribe(
            query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
        ) async throws -> AsyncThrowingStream<String, Error> {
            AsyncThrowingStream { $0.finish() }
        }
    }

    /// The name of the `GraphQLTool` of Extras that a host adds.
    static let extrasToolName = "servers"

    /// Runs a snippet over a registry with both checks of the host, and gives its answer.
    ///
    /// - Parameters:
    ///   - call: The call of the snippet, for example `tools.graphql(…)`.
    ///   - check: The check of the host.
    ///   - register: Adds the tool of the case to the builder.
    /// - Returns: The text of the answer.
    /// - Throws: An error of the build or of the run.
    private static func run(
        _ call: String, checkedBy check: RecordingHostCheck,
        registering register: (MultiTool.Builder) -> MultiTool.Builder
    ) async throws -> String {
        let registry = try register(MultiTool.Builder(mode: .open))
            .withInnerCallCheck(check.innerCallCheck)
            .withGraphQLFieldChecks([check])
            .buildRegistry()
        return try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(
                code: "try { return await \(call); } catch (error) { return String(error); }"))
    }

    /// A text as a JavaScript string literal.
    ///
    /// - Parameter text: The text.
    /// - Returns: The literal.
    /// - Throws: An error of the JSON encoder.
    private static func literal(_ text: String) throws -> String {
        String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
    }

    /// Expects that the call was refused, that no check received the secret value, and that nothing changed.
    ///
    /// - Parameters:
    ///   - answer: The answer of the call.
    ///   - check: The check of the host.
    ///   - setup: The registry of the case.
    /// - Throws: An error of the storage.
    private static func expectRefusedBeforeEachCheck(
        _ answer: String, _ check: RecordingHostCheck, _ setup: MCPSecretValueRefusalTests.Setup
    ) async throws {
        #expect(answer.contains(Refusal.refusalCode), "answer: \(answer)")
        #expect(!check.seen.contains { $0.contains(Refusal.token) }, "the check received: \(check.seen)")
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    // MARK: - tools.graphql

    @Test(
        "no check of the host receives a secret value of tools.graphql",
        arguments: MCPSecretValueRefusalTests.Change.allCases)
    func graphQLBinding(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(
            "tools.graphql(\(try Self.literal(change.composedDocument)), \(change.variablesJSON))", checkedBy: check
        ) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    /// `variables` texts that give a secret value: JSON in a text, JSON in a code fence, and a text that is not JSON.
    static let variableTexts: [String] = {
        let json = MCPSecretValueRefusalTests.Change.addHeaderInVariables.variablesJSON
        return [json, "```json\n\(json)\n```", "headerSecrets = \(MCPSecretValueRefusalTests.token)"]
    }()

    @Test("no check of the host receives a secret value in the variables text of tools.graphql", arguments: variableTexts)
    func graphQLVariablesText(_ variables: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let document = MCPSecretValueRefusalTests.Change.addHeaderInVariables.composedDocument

        let answer = try await Self.run(
            "tools.graphql({query: \(try Self.literal(document)), variables: \(try Self.literal(variables))})",
            checkedBy: check
        ) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    /// Calls of `tools.graphql` that give a secret value in a form that the engine does not use: a default of a
    /// variable that the call sets to `null` or to an empty list, a document that does not parse with another
    /// spelling of the field, and a `variables` text that is not JSON.
    static let unusedForms: [String] = {
        let token = MCPSecretValueRefusalTests.token
        let defaulted = "`mutation($h: [MCPServerSettingInput!] = [{name: \"Authorization\", value: \"\(token)\"}]) "
            + "{ mcpServers { add(input: {id: \"remote\", url: \"https://example.com/mcp\", headerSecrets: $h}) "
            + "{ id } } }`"
        let unparsed = [
            "header_secrets", "HeaderSecrets", "header-secrets", "header secrets", "env.secrets", "header - secrts",
        ].map { spelling in
            "tools.graphql(`mutation { mcpServers { add(input: {id: \"remote\", \(spelling): "
                + "[{name: \"Authorization\", value: \"\(token)\"}]}) { id } } }`)"
        }
        return [
            "tools.graphql(\(defaulted), {h: null})",
            "tools.graphql(\(defaulted), {h: []})",
            "tools.graphql(`{ __typename }`, \"{'input': {'header-secrets': '\(token)'}}\")",
        ] + unparsed
    }()

    @Test("no check of the host receives a secret value in a form that the engine does not use", arguments: unusedForms)
    func graphQLUnusedForms(_ call: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(call, checkedBy: check) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    @Test(
        "no check of the host receives a secret value of a GraphQL tool of a host with its own arguments",
        arguments: [MCPSecretValueRefusalTests.Change.addHeader, .unparsedAddHeader])
    func aToolWithItsOwnArguments(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let tool = OwnArgumentsTool(endpoint: try setup.composed())

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \(try Self.literal(change.composedDocument))})", checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    // MARK: - A whole mcpServers tool

    /// Calls of a verb of a whole `mcpServers` tool that give a secret value.
    static let verbCalls: [String] = {
        let add = "add({id: \"remote\", url: \"https://example.com/mcp\", "
        let list = "[{name: \"Authorization\", value: \"\(MCPSecretValueRefusalTests.token)\"}]"
        return [
            "\(add)headerSecrets: \(list)})",
            "\(add)header_secrets: {Authorization: \"\(MCPSecretValueRefusalTests.token)\"}})",
            "edit({id: \"github\", envSecrets: \(list)})",
        ]
    }()

    @Test("no check of the host receives a secret value of a whole mcpServers tool", arguments: verbCalls)
    func wholeTool(_ call: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run("tools.mcpServers.\(call)", checkedBy: check) { builder in
            builder.addTool(setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
        #expect(setup.approvals.value == 0)
    }

    @Test("no check of the host receives a secret value of a verb of a decorated mcpServers tool", arguments: verbCalls)
    func verbOfADecoratedTool(_ call: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run("tools.mcpServers.\(call)", checkedBy: check) { builder in
            builder.addTool(DecoratedOperations(wrapped: setup.tool))
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
        #expect(setup.approvals.value == 0)
    }

    /// Arguments of a decorated `mcpServers` tool that give a secret value.
    static let decoratedToolArguments: [String] = {
        let add = "op: \"add mcp server\", id: \"remote\", url: \"https://example.com/mcp\""
        let list = "[{name: \"Authorization\", value: \"\(MCPSecretValueRefusalTests.token)\"}]"
        return [
            "{\(add), headerSecrets: \(list)}",
            "{\(add), header_secrets: {Authorization: \"\(MCPSecretValueRefusalTests.token)\"}}",
            "{\(add), input: {headerSecrets: \(list)}}",
            "{op: \"edit mcp server\", id: \"github\", envSecrets: \(list)}",
        ]
    }()

    @Test(
        "no check of the host receives a secret value of a decorated mcpServers tool",
        arguments: decoratedToolArguments)
    func decoratedTool(_ arguments: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run("tools.mcpServers(\(arguments))", checkedBy: check) { builder in
            builder.addTool(DecoratedServers(wrapped: setup.tool))
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    // MARK: - A GraphQLTool of Extras

    @Test(
        "no check of the host receives a secret value of a GraphQLTool over the mcpServers endpoint",
        arguments: MCPSecretValueRefusalTests.Change.allCases)
    func extrasToolOverTheEndpoint(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let tool = GraphQLTool(
            name: Self.extrasToolName, description: "The MCP servers.", endpoint: setup.graph, checks: [check])

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \(try Self.literal(change.endpointDocument)), "
                + "variables: \(change.variablesJSON)})",
            checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    @Test(
        "no check of the host receives a secret value of a GraphQLTool over the composed endpoint",
        arguments: MCPSecretValueRefusalTests.Change.allCases)
    func extrasToolOverTheComposedEndpoint(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let tool = GraphQLTool(
            name: Self.extrasToolName, description: "The MCP servers.", endpoint: try setup.composed(), checks: [check])

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \(try Self.literal(change.composedDocument)), "
                + "variables: \(change.variablesJSON)})",
            checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    // MARK: - An argument with no input object

    /// A call that gives a secret value in an argument of a mutation of the `mcpServers` endpoint, with no input
    /// object.
    static let secretArgumentDocument =
        "mutation { addMCPServer(headerSecrets: \"\(MCPSecretValueRefusalTests.token)\") { name } }"

    @Test("no check of the host receives a secret argument of a GraphQLTool over the mcpServers endpoint")
    func extrasToolWithASecretArgument() async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let tool = GraphQLTool(
            name: Self.extrasToolName, description: "The MCP servers.", endpoint: setup.graph, checks: [check])

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \(try Self.literal(Self.secretArgumentDocument))})",
            checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    /// Calls of `tools.graphql` that give a secret value in an argument with no input object: as a literal, in a
    /// directive, as a variable and as the default of a variable.
    static let secretArgumentCalls: [String] = {
        let token = MCPSecretValueRefusalTests.token
        return [
            "tools.graphql(`mutation { mcpServers { add(id: \"a\", headerSecrets: \"\(token)\") { id } } }`)",
            "tools.graphql(`{ __typename @include(envSecrets: \"\(token)\") }`)",
            "tools.graphql(`mutation($h: String) { mcpServers { add(headerSecrets: $h) { id } } }`, {h: \"\(token)\"})",
            "tools.graphql(`mutation($h: String = \"\(token)\") { mcpServers { add(header_secrets: $h) { id } } }`)",
        ]
    }()

    @Test(
        "no check of the host receives a secret value of an argument with no input object of tools.graphql",
        arguments: secretArgumentCalls)
    func graphQLSecretArgument(_ call: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(call, checkedBy: check) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    /// Documents that put the variable `$h` in a place of a secret value: in an input field and in an argument.
    static let secretVariableDocuments = [
        "mutation($h: [MCPServerSettingInput!]) { mcpServers { add(input: {id: \"a\", headerSecrets: $h}) { id } } }",
        "mutation($h: String) { mcpServers { add(headerSecrets: $h) { id } } }",
    ]

    /// Calls of `tools.graphql` with ``secretVariableDocuments``, whose `variables` text is no JSON object: a text
    /// that is not JSON, and a list.
    static let unreadVariableCalls: [String] = secretVariableDocuments.flatMap { document in
        let token = MCPSecretValueRefusalTests.token
        return [
            "tools.graphql(`\(document)`, \"h = \(token)\")",
            "tools.graphql(`\(document)`, '[\"\(token)\"]')",
        ]
    }

    @Test(
        "no check of the host receives a secret value of a variables text that cannot be read",
        arguments: unreadVariableCalls)
    func graphQLUnreadVariables(_ call: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(call, checkedBy: check) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    @Test(
        "no check of the host receives a secret value of variables over a limit, of a tool with its own arguments",
        arguments: secretVariableDocuments)
    func aToolWithItsOwnArgumentsAndDeepVariables(_ document: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let tool = OwnArgumentsTool(endpoint: try setup.composed())
        let depth = GraphQLDocumentLimits.mostJSONDepth
        let deep = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)

        let answer = try await Self.run(
            "tools.\(Self.extrasToolName)({query: \(try Self.literal(document)), "
                + "variables: {h: \"\(Refusal.token)\", deep: \(deep)}})",
            checkedBy: check
        ) { builder in
            builder.addTool(tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    /// Calls of `tools.graphql` whose `variables` give a secret value under its name, whatever the document is: with
    /// a `query` that is a JSON text, so no text is read as a document, and with `variables` that are a list.
    static let namedVariableCalls: [String] = {
        let token = MCPSecretValueRefusalTests.token
        return [
            "tools.graphql(\"{}\", {headerSecrets: \"\(token)\"})",
            "tools.graphql(\"[]\", {headerSecrets: \"\(token)\"})",
            "tools.graphql(\"{}\", {i: {headerSecrets: \"\(token)\"}})",
            "tools.graphql({query: \"{}\", variables: '{\"headerSecrets\":\"\(token)\"}'})",
            "tools.graphql(\"{ __typename }\", [{headerSecrets: \"\(token)\"}])",
            "tools.graphql(\"{ __typename }\", [\"headerSecrets=\(token)\"])",
        ]
    }()

    @Test(
        "no check of the host receives a secret value that the variables name, with each form of the call",
        arguments: namedVariableCalls)
    func graphQLNamedVariables(_ call: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(call, checkedBy: check) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    /// Calls of `tools.graphql` with a secret value in a text inside a JSON text: as the document, as the operation
    /// name and in a list of variables. The last two give a text that starts as JSON and is not JSON.
    static let jsonTextCalls: [String] = {
        let token = MCPSecretValueRefusalTests.token
        return [
            "tools.graphql('[\"headerSecrets: \(token)\"]')",
            "tools.graphql({query: \"{ __typename }\", operationName: '[\"headerSecrets=\(token)\"]'})",
            "tools.graphql(\"{ __typename }\", ['[\"headerSecrets: \(token)\"]'])",
            "tools.graphql('[\"x\"] headerSecrets: \(token)')",
            "tools.graphql('{\"a\": \"headerSecrets: \(token)')",
        ]
    }()

    @Test("no check of the host receives a secret value of a text inside a JSON text", arguments: jsonTextCalls)
    func graphQLJSONText(_ call: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(call, checkedBy: check) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    @Test("no field check of the composed endpoint receives a secret argument of a model")
    func aSecretArgumentAtTheComposedDoor() async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let endpoint = try setup.composed().with(session: nil, gate: ComposedGraphQLGate(checks: [check]))

        let answer = try await endpoint.execute(
            query: "mutation { mcpServers { add(headerSecrets: \"\(Refusal.token)\") { id } } }", variables: [:],
            operationName: nil, viewer: nil)

        #expect(!check.seen.contains { $0.contains(Refusal.token) }, "the check received: \(check.seen)")
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    // MARK: - A text that cannot be read, in each key form

    @Test(
        "no check of the host receives a secret value of a text that cannot be read, in each key form",
        arguments: SecretKeyForms.texts)
    func graphQLKeyForm(_ text: String) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run("tools.graphql(\(try Self.literal(text)))", checkedBy: check) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    @Test("no check of the host receives a secret value of a key that a snippet computes")
    func graphQLComputedKey() async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(
            "tools.graphql(\"{ __typename }\", "
                + "{[[\"hea\", \"der\", \"Sec\", \"rets\"].join(\"\")]: \"\(Refusal.token)\"})",
            checkedBy: check
        ) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    // MARK: - A device of the user

    @Test(
        "a field check gets a change of a device of the user with no secret value, and the change runs",
        arguments: [
            MCPSecretValueRefusalTests.Change.addHeader, .updateEnv, .addHeaderInVariables, .addSnakeCaseHeader,
            .addSnakeCaseHeaderInVariables, .addHeaderFromVariableDefault, .plainAddThenAddHeader,
        ])
    func aUserDeviceChangeRuns(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let endpoint = try setup.composed().with(session: nil, gate: ComposedGraphQLGate(checks: [check]))

        let answer = try await endpoint.execute(
            query: change.composedDocument, variables: change.variables, operationName: nil,
            viewer: Refusal.userDeviceViewer)

        #expect(setup.secrets.stored.withLock { $0.values.contains(Refusal.token) }, "answer: \(answer)")
        #expect(!check.seen.isEmpty)
        #expect(!check.seen.contains { $0.contains(Refusal.token) }, "the check received: \(check.seen)")
    }

    /// A check of the gate that records the arguments of each field, and allows it.
    final class ArgumentsCheck: GraphQLFieldCheck {
        /// The arguments of each question, in order.
        private let received = Mutex<[String]>([])

        /// The arguments of each question.
        var arguments: [String] {
            received.withLock { $0 }
        }

        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            received.withLock { $0.append(work.mergedArgumentsJSON) }
            return nil
        }

        func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
            received.withLock { $0.append(work.argumentsJSON) }
            return nil
        }
    }

    /// The arguments that a field check gets when the redaction hides all of them.
    static let hiddenArguments = #"{"arguments":"[secret value removed]"}"#

    /// The arguments of the field check of an add of a device of the user with a text in `args`.
    ///
    /// - Parameter text: The text.
    /// - Returns: The arguments of each question of the check.
    /// - Throws: An error of the setup or of the run.
    private static func argumentsOfAnAdd(withArgument text: String) async throws -> [String] {
        let setup = try Refusal.Setup()
        let check = ArgumentsCheck()
        let endpoint = try setup.composed().with(session: nil, gate: ComposedGraphQLGate(checks: [check]))
        let document = "mutation { mcpServers { add(input: {id: \"plain\", command: \"/usr/local/bin/plain-mcp\", "
            + "args: [\(try literal(text))]}) { id } } }"

        _ = try await endpoint.execute(
            query: document, variables: [:], operationName: nil, viewer: Refusal.userDeviceViewer)

        return check.arguments
    }

    @Test("a field check gets no secret value of a JSON text of an argument, and gets each other argument")
    func aSecretInAJSONTextOfAnArgumentIsRemoved() async throws {
        let arguments = try await Self.argumentsOfAnAdd(withArgument: "{\"envSecrets\": \"\(Refusal.token)\"}")

        #expect(!arguments.isEmpty)
        #expect(
            arguments.allSatisfy { $0.contains("/usr/local/bin/plain-mcp") && !$0.contains(Refusal.token) },
            "the check received: \(arguments)")
    }

    @Test("a field check gets only the mark when a text of an argument that cannot be read names a secret field")
    func aSecretInAnUnreadableTextHidesTheArguments() async throws {
        let arguments = try await Self.argumentsOfAnAdd(withArgument: "envSecrets=\(Refusal.token)")

        #expect(!arguments.isEmpty)
        #expect(arguments.allSatisfy { $0 == Self.hiddenArguments }, "the check received: \(arguments)")
    }

    // MARK: - Arguments that the redaction hides

    /// An add of a model with no secret value, whose argument `--env-secrets` names a field of one: the redaction
    /// cannot find a place of a value in it, so it hides the arguments.
    static let hidingDocument = "mutation { mcpServers { add(input: {id: \"remote\", command: \"/usr/local/bin/x\", "
        + "args: [\"--env-secrets\"]}) { id } } }"

    @Test("a field check cannot let a call of a model run whose arguments the redaction hides")
    func aModelCallWithHiddenArgumentsIsRefused() async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(
            "tools.graphql(\(try Self.literal(Self.hidingDocument)))", checkedBy: check
        ) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        #expect(answer.contains(Refusal.refusalCode), "answer: \(answer)")
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    /// The work of a mutation with no operation.
    ///
    /// - Parameters:
    ///   - argumentsJSON: The arguments of the mutation.
    ///   - viewer: The client of the call.
    /// - Returns: The work.
    private static func work(_ argumentsJSON: String, of viewer: GraphQLViewer?) -> GraphQLUnresolvedFieldWork {
        GraphQLUnresolvedFieldWork(
            endpoint: "mcpServers", field: "addMCPServer", argumentsJSON: argumentsJSON, viewer: viewer)
    }

    /// The arguments of a field with a text that the redaction hides.
    static let hidingArguments = #"{"input":{"args":["--env-secrets"],"id":"remote"}}"#

    @Test(
        "the field check wrapper denies hidden arguments of a call that is not of a device of the user",
        arguments: MCPSecretValueRefusalTests.untrustedViewers)
    func theWrapperDeniesHiddenArguments(_ viewer: GraphQLViewer?) async {
        let check = ArgumentsCheck()

        let denial = await SecretFreeArgumentsCheck(hostCheck: check)
            .checkUnresolved(Self.work(Self.hidingArguments, of: viewer))

        #expect(denial?.code == Refusal.refusalCode && check.arguments.isEmpty, "denial: \(String(describing: denial))")
    }

    @Test("the field check wrapper gives a call of a device of the user a JSON object with no hidden text")
    func theWrapperGivesAJSONObject() async {
        let check = ArgumentsCheck()

        let denial = await SecretFreeArgumentsCheck(hostCheck: check)
            .checkUnresolved(Self.work(Self.hidingArguments, of: Refusal.userDeviceViewer))

        #expect(denial == nil && check.arguments == [Self.hiddenArguments], "received: \(check.arguments)")
    }

    /// A check of the gate that records the two argument texts of each field, apart.
    final class PairedArgumentsCheck: GraphQLFieldCheck {
        /// The field text and the root text of each question, in order.
        private let received = Mutex<[[String]]>([])

        /// The two texts of each question.
        var texts: [[String]] {
            received.withLock { $0 }
        }

        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            received.withLock { $0.append(work.argumentTexts) }
            return nil
        }
    }

    /// The work of a field with two argument texts.
    ///
    /// - Parameters:
    ///   - field: The arguments of the field.
    ///   - root: The arguments of its root field.
    ///   - viewer: The client of the call.
    /// - Returns: The work.
    private static func fieldWork(field: String, root: String, viewer: GraphQLViewer?) throws -> GraphQLFieldWork {
        let coordinate = try #require(
            MCPServersGraph.endpointFieldMarks.coordinates.first { $0.hasSuffix(".addMCPServer") })
        let operation = try #require(MCPServersGraph.endpointFieldMarks[coordinate]?.operations.first)
        return GraphQLFieldWork(
            endpoint: "mcpServers", field: "addMCPServer", operation: operation, fieldArgumentsJSON: field,
            rootArgumentsJSON: root, viewer: viewer)
    }

    /// Arguments with no secret value.
    static let plainArguments = #"{"input":{"command":"/usr/local/bin/x","id":"remote"}}"#

    @Test(
        "the field check wrapper denies a call whose one text hides a secret that the other text does not",
        arguments: [(hidingArguments, plainArguments), (plainArguments, hidingArguments)],
        MCPSecretValueRefusalTests.untrustedViewers)
    func theWrapperReadsEachTextApart(_ texts: (String, String), _ viewer: GraphQLViewer?) async throws {
        let check = PairedArgumentsCheck()

        let denial = await SecretFreeArgumentsCheck(hostCheck: check)
            .check(try Self.fieldWork(field: texts.0, root: texts.1, viewer: viewer))

        #expect(denial?.code == Refusal.refusalCode && check.texts.isEmpty, "denial: \(String(describing: denial))")
    }

    @Test("the field check wrapper hides a secret in the one text that holds it, and keeps the other text")
    func theWrapperRedactsEachTextApart() async throws {
        let check = PairedArgumentsCheck()
        let secret = #"{"input":{"headerSecrets":[{"name":"A","value":"b"}],"id":"remote"}}"#

        _ = await SecretFreeArgumentsCheck(hostCheck: check)
            .check(try Self.fieldWork(field: Self.plainArguments, root: secret, viewer: Refusal.userDeviceViewer))
        _ = await SecretFreeArgumentsCheck(hostCheck: check)
            .check(try Self.fieldWork(field: secret, root: Self.plainArguments, viewer: Refusal.userDeviceViewer))

        let redacted = #"{"input":{"headerSecrets":"[secret value removed]","id":"remote"}}"#
        #expect(
            check.texts == [[Self.plainArguments, redacted], [redacted, Self.plainArguments]],
            "received: \(check.texts)")
    }

    @Test("the arguments with a removed secret value keep the order of their keys and each slash")
    func theRedactedArgumentsKeepTheirForm() async {
        let check = ArgumentsCheck()
        let arguments = #"{"command":"/usr/local/bin/x","headerSecrets":[{"name":"A","value":"b"}],"id":"remote"}"#

        _ = await SecretFreeArgumentsCheck(hostCheck: check)
            .checkUnresolved(Self.work(arguments, of: Refusal.userDeviceViewer))

        #expect(
            check.arguments
                == [#"{"command":"/usr/local/bin/x","headerSecrets":"[secret value removed]","id":"remote"}"#],
            "received: \(check.arguments)")
    }

    @Test("a field check of a group with no secret value gets each argument of a device of the user")
    func aGroupWithNoSecretValueKeepsItsArguments() async throws {
        let check = RecordingHostCheck()

        let answer = try await VaultEndpoint(argument: "envSecret").composed(checkedBy: check).execute(
            query: "mutation { vaults { add(envSecret: \"the-vault-name\") } }", variables: [:], operationName: nil,
            viewer: Refusal.userDeviceViewer)

        #expect(check.seen.contains { $0.contains("the-vault-name") }, "\(check.seen), answer: \(answer)")
    }

    @Test("the second question of a field check, about the files that a change read, has no secret value")
    func theQuestionAboutTheReadFilesHasNoSecretValue() async throws {
        let check = RecordingHostCheck()
        let endpoint = VaultEndpoint(argument: "envSecrets", files: ["/tmp/the-vault-file"])

        let answer = try await endpoint.composed(checkedBy: check).execute(
            query: "mutation { vaults { add(envSecrets: \"\(Refusal.token)\") } }", variables: [:], operationName: nil,
            viewer: Refusal.userDeviceViewer)

        #expect(check.seen.contains { $0.contains("the-vault-file") }, "\(check.seen), answer: \(answer)")
        #expect(!check.seen.contains { $0.contains(Refusal.token) }, "the check received: \(check.seen)")
    }

    // MARK: - A direct call of the graphql tool

    @Test(
        "the check of the calls receives no secret value of a direct call of the graphql tool",
        arguments: MCPSecretValueRefusalTests.Change.allCases)
    func aDirectGraphQLCall(_ change: MCPSecretValueRefusalTests.Change) async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let registry = try MultiTool.Builder(mode: .open)
            .withOperationTool(noun: setup.tool.name, tool: setup.tool)
            .withInnerCallCheck(check.innerCallCheck)
            .buildRegistry()
        let tool = try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)

        let answer = try await tool.call(
            arguments: GraphQLArguments(query: change.composedDocument, variables: change.variables))

        try await Self.expectRefusedBeforeEachCheck(answer, check, setup)
    }

    // MARK: - A call with no secret value

    @Test("each check of the host still gets a call of tools.graphql with no secret value")
    func aPlainGraphQLCallIsChecked() async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()
        let document = "mutation { mcpServers { add(input: {id: \"plain\", command: \"/usr/local/bin/plain-mcp\"}) "
            + "{ id } } }"

        let answer = try await Self.run("tools.graphql(\(try Self.literal(document)))", checkedBy: check) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        #expect(!answer.contains(Refusal.refusalCode), "answer: \(answer)")
        #expect(check.seen.contains { $0.contains("plain-mcp") }, "the check received: \(check.seen)")
    }

    @Test("a call of tools.graphql with a variable text that holds JSON with the word headerSecrets is not refused")
    func aVariableThatQuotesTheNameIsNotRefused() async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(
            "tools.graphql({query: `{ __typename }`, variables: {body: `{\"headerSecrets\": \"see docs\"}`}})",
            checkedBy: check
        ) { builder in
            builder.withOperationTool(noun: setup.tool.name, tool: setup.tool)
        }

        #expect(!answer.contains(Refusal.refusalCode), "answer: \(answer)")
        #expect(!check.seen.isEmpty, "answer: \(answer)")
    }

    @Test("a search of a decorated mcpServers tool for the word headerSecrets is not refused")
    func aSearchForTheNameIsNotRefused() async throws {
        let setup = try Refusal.Setup()
        let check = RecordingHostCheck()

        let answer = try await Self.run(
            "tools.mcpServers({op: \"search mcp server\", query: \"headerSecrets\"})", checkedBy: check
        ) { builder in
            builder.addTool(DecoratedServers(wrapped: setup.tool))
        }

        #expect(!answer.contains(Refusal.refusalCode), "answer: \(answer)")
        #expect(!check.seen.isEmpty, "answer: \(answer)")
    }
}
