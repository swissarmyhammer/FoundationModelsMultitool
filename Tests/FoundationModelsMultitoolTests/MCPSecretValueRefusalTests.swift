// `MCPSecretValueRefusalTests` — a model cannot give the secret value of an
// MCP server (the user's D100 (d): "No secret value goes through the endpoint
// or the tool: the user types a secret in the Settings scene, and the agent
// asks the user with an elicitation").
//
// The inputs `headerSecrets` and `envSecrets` of `addMCPServer` and
// `updateMCPServer` take secret values, for the Settings scene of the app. A
// call with no viewer is a call of a model. Each door refuses such a call with
// `SECRET_VALUE_REFUSED`, and the value goes to no Keychain item, no stored
// server, no answer, no notice for the person and no log record. A call of a
// person (a viewer) keeps the two inputs. The doors of a model are the
// `mcpServers` endpoint, the composed endpoint, the `graphql` tool,
// `tools.graphql` in a snippet, the `mcpServers` tool and
// `tools.mcpServers` in a snippet. The tool takes the NAME of a secret only,
// so it has no input for a value.
//
// Each case uses its own registry. No case reads a clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import TelemetryTestSupport
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the refusal of a secret value from a model at each door of the MCP servers.
@Suite("MCPSecretValueRefusalTests")
struct MCPSecretValueRefusalTests {

    // MARK: - Fixtures

    /// The secret value of each change. No answer, notice, log record or stored server may hold it.
    static let token = MCPSecretFixtures.token

    /// The code of the refusal.
    static let refusalCode = "SECRET_VALUE_REFUSED"

    /// The field of the `mcpServers` tool that names a secret header, so that the user gives its value: the
    /// correction of the refusal names it.
    static let namedSecretsField = "secretHeaderNames"

    /// The stdio server that each registry holds first.
    static let github = MCPServerEntry(
        name: "github", transport: .stdio(command: "/usr/local/bin/github-mcp", args: [], env: [:]))

    /// The name of the http server that an add adds.
    static let remoteName = "remote"

    /// The url of the http server that an add adds.
    static let remoteURL = "https://example.com/mcp"

    /// The secret header of an add.
    static let headerName = "Authorization"

    /// The secret env variable of an update.
    static let envName = "TOKEN"

    /// The registry, its Keychain port, its tool and the tools of a session, for one case.
    struct Setup {
        /// The storage.
        let storage = InMemoryMCPServerStorage([MCPSecretValueRefusalTests.github])

        /// The Keychain port.
        let secrets = MCPSecretFixtures.RecordingSecrets()

        /// The registry.
        let registry: MCPServerRegistry

        /// The `mcpServers` tool, whose approver approves each change.
        let tool: MCPServersTool

        /// The tools that a host mounts on a session with the `mcpServers` tool.
        let sessionTools: [any Tool]

        /// Makes a setup whose storage holds ``MCPSecretValueRefusalTests/github``.
        ///
        /// - Throws: An error of the tool or of the mount.
        init() throws {
            registry = MCPServerRegistry(storage: storage, secrets: secrets)
            tool = try MCPServersTool(registry: registry) { _ in true }
            sessionTools = try MultiTool.Builder(mode: .open).withOperationTool(noun: tool.name, tool: tool)
                .buildRegistry().makeSessionTools(selection: nil)
        }

        /// The `mcpServers` endpoint of the registry.
        var graph: MCPServersGraph {
            MCPServersGraph.endpoint(of: registry)
        }

        /// The composed endpoint with the group `mcpServers`.
        ///
        /// - Returns: The endpoint.
        /// - Throws: When the tool gives no group, or an error of the composition.
        func composed() throws -> ComposedGraphQLEndpoint {
            try ComposedGraphQLEndpoint(
                groups: [try #require(tool.graphQLGroups.first)], gate: .rootRunWithNoHostRule)
        }

        /// One tool of the session.
        ///
        /// - Parameter type: The type of the tool.
        /// - Returns: The tool.
        /// - Throws: When the session has no tool of the type.
        func mounted<Mounted>(_ type: Mounted.Type) throws -> Mounted {
            try #require(sessionTools.compactMap { tool in tool as? Mounted }.first)
        }

        /// The stored servers now.
        ///
        /// - Returns: The servers.
        /// - Throws: An error of the storage.
        func servers() async throws -> [MCPServerEntry] {
            try await storage.loadServers()
        }

        /// The value of each Keychain item now, by its name.
        var keychain: [String: String] {
            secrets.stored.withLock { $0 }
        }
    }

    /// A change that gives a secret, or a reference of a secret.
    enum Change: CaseIterable, CustomTestStringConvertible {
        /// An add of an http server with a secret header value in the document.
        case addHeader

        /// An update of a stdio server with a secret env value in the document.
        case updateEnv

        /// An add of an http server with a secret header value in a variable.
        case addHeaderInVariables

        /// An add of an http server with a secret header value in a variable, beside a value of a wrong type, so
        /// that the engine refuses the variable.
        case addHeaderInBadVariables

        /// An add of an http server with a secret header value in a document that does not parse.
        case unparsedAddHeader

        /// An add of a server with no secret, then an add of an http server with a secret header value, in one
        /// mutation.
        case plainAddThenAddHeader

        /// An add of an http server with a `keychain:` reference in `headers`, and no secret value.
        case addHeaderReference

        /// An add of an http server with no secret, whose tag is the text `headerSecrets`.
        case addTagNamedHeaderSecrets

        /// An add of an http server with an empty list of secret header values.
        case addEmptyHeaderSecrets

        /// An add of an http server whose secret header values are a variable that the call leaves out.
        case addLeftOutHeaderVariable

        /// An add of an http server with an empty list of secret header values in a variable.
        case addEmptyHeaderSecretsInVariables

        /// An add of a server with no secret, whose directive argument holds a secret header value: the gate refuses
        /// its type in a validation error.
        case addWithSecretInDirective

        /// An add of an http server whose secret header values are a left-out variable with a default that holds a
        /// secret value.
        case addHeaderFromVariableDefault

        /// As ``addHeaderFromVariableDefault``, with a value of a wrong type in the default: the gate refuses its
        /// type in a validation error.
        case addHeaderFromBadVariableDefault

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .addHeader: "an add with headerSecrets"
            case .updateEnv: "an update with envSecrets"
            case .addHeaderInVariables: "an add with headerSecrets in a variable"
            case .addHeaderInBadVariables: "an add with headerSecrets in a variable that the engine refuses"
            case .unparsedAddHeader: "an add with headerSecrets in a document that does not parse"
            case .plainAddThenAddHeader: "an add with no secret, then an add with headerSecrets"
            case .addHeaderReference: "an add with a keychain: reference in headers"
            case .addTagNamedHeaderSecrets: "an add with no secret and the tag headerSecrets"
            case .addEmptyHeaderSecrets: "an add with an empty headerSecrets"
            case .addLeftOutHeaderVariable: "an add with headerSecrets in a variable that is left out"
            case .addEmptyHeaderSecretsInVariables: "an add with an empty headerSecrets in a variable"
            case .addWithSecretInDirective: "an add with headerSecrets in a directive argument"
            case .addHeaderFromVariableDefault: "an add with headerSecrets in the default of a left-out variable"
            case .addHeaderFromBadVariableDefault:
                "an add with headerSecrets in a default of a wrong type of a left-out variable"
            }
        }

        /// The GraphQL list of one setting.
        ///
        /// - Parameters:
        ///   - name: The name of the setting.
        ///   - value: The value of the setting.
        /// - Returns: The list.
        private static func setting(_ name: String, _ value: String) -> String {
            "[{name: \"\(name)\", value: \"\(value)\"}]"
        }

        /// The input object of an add of the http server with the secret header value.
        private static var secretAddInput: String {
            let test = MCPSecretValueRefusalTests.self
            return "{id: \"\(test.remoteName)\", url: \"\(test.remoteURL)\", "
                + "headerSecrets: \(setting(test.headerName, test.token))}"
        }

        /// The input object of an add of a stdio server with no secret.
        private static let plainAddInput = "{id: \"plain\", command: \"/usr/local/bin/plain-mcp\"}"

        /// The input object of the change in the document, or the variable `$input`.
        private var input: String {
            let test = MCPSecretValueRefusalTests.self
            return switch self {
            case .addHeader, .unparsedAddHeader, .plainAddThenAddHeader:
                Self.secretAddInput
            case .addWithSecretInDirective:
                Self.plainAddInput
            case .addEmptyHeaderSecrets:
                "{id: \"\(test.remoteName)\", url: \"\(test.remoteURL)\", headerSecrets: []}"
            case .addLeftOutHeaderVariable, .addHeaderFromVariableDefault, .addHeaderFromBadVariableDefault:
                "{id: \"\(test.remoteName)\", url: \"\(test.remoteURL)\", headerSecrets: $headerSecrets}"
            case .updateEnv:
                "{id: \"\(test.github.name)\", envSecrets: \(Self.setting(test.envName, test.token))}"
            case .addHeaderInVariables, .addHeaderInBadVariables, .addEmptyHeaderSecretsInVariables:
                "$input"
            case .addHeaderReference:
                "{id: \"\(test.remoteName)\", url: \"\(test.remoteURL)\", "
                    + "headers: \(Self.setting(test.headerName, test.reference))}"
            case .addTagNamedHeaderSecrets:
                "{id: \"\(test.remoteName)\", url: \"\(test.remoteURL)\", "
                    + "tags: [\"\(MCPServersGraph.headerSecretsField)\"]}"
            }
        }

        /// True when the change gives its input in the variable `$input`.
        private var usesVariables: Bool {
            [.addHeaderInVariables, .addHeaderInBadVariables, .addEmptyHeaderSecretsInVariables].contains(self)
        }

        /// The variable definitions of the operation.
        private var definitions: String {
            let test = MCPSecretValueRefusalTests.self
            switch self {
            case .addLeftOutHeaderVariable:
                return "($headerSecrets: [MCPServerSettingInput!])"
            case .addHeaderFromVariableDefault:
                return "($headerSecrets: [MCPServerSettingInput!] = \(Self.setting(test.headerName, test.token)))"
            case .addHeaderFromBadVariableDefault:
                return "($headerSecrets: [MCPServerSettingInput!] = "
                    + "[{name: \"\(test.headerName)\", value: [\"\(test.token)\"]}])"
            case .addHeaderInVariables, .addHeaderInBadVariables, .addEmptyHeaderSecretsInVariables:
                return "($input: AddMCPServerInput!)"
            case .addHeader, .updateEnv, .unparsedAddHeader, .plainAddThenAddHeader, .addHeaderReference,
                .addTagNamedHeaderSecrets, .addEmptyHeaderSecrets, .addWithSecretInDirective:
                return ""
            }
        }

        /// The directive of the field of the change: a `@skip` whose argument holds a secret value, or none.
        private var directive: String {
            guard self == .addWithSecretInDirective else {
                return ""
            }
            let test = MCPSecretValueRefusalTests.self
            return " @skip(if: {headerSecrets: \(Self.setting(test.headerName, test.token))})"
        }

        /// The values of the variables of the document.
        var variables: [String: Map] {
            guard usesVariables else {
                return [:]
            }
            let test = MCPSecretValueRefusalTests.self
            let secrets: Map =
                self == .addEmptyHeaderSecretsInVariables
                ? [] : [["name": .string(test.headerName), "value": .string(test.token)]]
            guard self == .addHeaderInBadVariables else {
                return [
                    "input": ["id": .string(test.remoteName), "url": .string(test.remoteURL), "headerSecrets": secrets]
                ]
            }
            return [
                "input": [
                    "id": .string(test.remoteName), "url": .string(test.remoteURL), "headerSecrets": secrets,
                    "enabled": .string(Self.wrongBoolean),
                ]
            ]
        }

        /// The value of a wrong type for `enabled`, which the engine refuses.
        private static let wrongBoolean = "yes"

        /// The JSON text of ``variables``, for a snippet.
        var variablesJSON: String {
            guard usesVariables else {
                return "{}"
            }
            let test = MCPSecretValueRefusalTests.self
            let wrong = self == .addHeaderInBadVariables ? ", \"enabled\": \"\(Self.wrongBoolean)\"" : ""
            let secrets = self == .addEmptyHeaderSecretsInVariables ? "[]" : Self.secretJSON(named: test.headerName)
            return "{\"input\": {\"id\": \"\(test.remoteName)\", \"url\": \"\(test.remoteURL)\", "
                + "\"headerSecrets\": \(secrets)\(wrong)}}"
        }

        /// The root field of the endpoint.
        private var endpointField: String {
            self == .updateEnv ? "updateMCPServer" : "addMCPServer"
        }

        /// The field of the group `mcpServers` of the composed endpoint.
        private var groupField: String {
            self == .updateEnv ? "update" : "add"
        }

        /// A mutation with these selections, cut at its end when the change has a document that does not parse.
        ///
        /// - Parameter selections: The selections of the mutation.
        /// - Returns: The document.
        private func mutation(_ selections: String) -> String {
            let document = "mutation\(definitions) { \(selections) }"
            return self == .unparsedAddHeader ? String(document.dropLast()) : document
        }

        /// The mutation of the `mcpServers` endpoint.
        var endpointDocument: String {
            guard self == .plainAddThenAddHeader else {
                return mutation("\(endpointField)(input: \(input))\(directive) { name }")
            }
            return mutation(
                "plain: addMCPServer(input: \(Self.plainAddInput)) { name } "
                    + "secret: addMCPServer(input: \(input)) { name }")
        }

        /// The mutation of the group `mcpServers` of the composed endpoint.
        var composedDocument: String {
            guard self == .plainAddThenAddHeader else {
                return mutation("mcpServers { \(groupField)(input: \(input))\(directive) { id } }")
            }
            return mutation(
                "mcpServers { plain: add(input: \(Self.plainAddInput)) { id } secret: add(input: \(input)) { id } }")
        }

        /// The snippet that runs ``composedDocument`` with `tools.graphql`, and returns the text of its error.
        var graphQLSnippet: String {
            "try { return await tools.graphql(`\(composedDocument)`, \(variablesJSON)); } "
                + "catch (error) { return String(error); }"
        }

        /// The fields of the call of the `mcpServers` tool, with the secret value in the field of the endpoint.
        var toolFieldsJSON: String {
            let test = MCPSecretValueRefusalTests.self
            return switch self {
            case .updateEnv:
                "\"id\": \"\(test.github.name)\", \"envSecrets\": \(Self.secretJSON(named: test.envName))"
            case .addHeader, .addHeaderInVariables, .addHeaderInBadVariables, .unparsedAddHeader,
                .plainAddThenAddHeader, .addHeaderReference, .addTagNamedHeaderSecrets, .addEmptyHeaderSecrets,
                .addLeftOutHeaderVariable, .addEmptyHeaderSecretsInVariables, .addWithSecretInDirective,
                .addHeaderFromVariableDefault, .addHeaderFromBadVariableDefault:
                "\"id\": \"\(test.remoteName)\", \"url\": \"\(test.remoteURL)\", "
                    + "\"headerSecrets\": \(Self.secretJSON(named: test.headerName))"
            }
        }

        /// The JSON list of one setting with the secret value.
        ///
        /// - Parameter name: The name of the setting.
        /// - Returns: The list.
        private static func secretJSON(named name: String) -> String {
            "[{\"name\": \"\(name)\", \"value\": \"\(MCPSecretValueRefusalTests.token)\"}]"
        }

        /// The op of the `mcpServers` tool.
        private var toolOp: String {
            self == .updateEnv ? "edit mcp server" : "add mcp server"
        }

        /// The verb of `tools.mcpServers` in a snippet.
        private var toolVerb: String {
            self == .updateEnv ? "edit" : "add"
        }

        /// The JSON payload of the call of the `mcpServers` tool.
        var toolJSON: String {
            "{\"op\": \"\(toolOp)\", \(toolFieldsJSON)}"
        }

        /// The snippet that calls `tools.mcpServers`, and returns the text of its error.
        var toolSnippet: String {
            "try { return await tools.mcpServers.\(toolVerb)({\(toolFieldsJSON)}); } "
                + "catch (error) { return String(error); }"
        }
    }

    /// The `keychain:` reference of the secret header of the add: a model can give it (D100 (a)).
    static let reference = MCPSecretKey.header(headerName).keychainReference(server: remoteName)

    /// A door of the MCP servers.
    enum Door: CaseIterable, CustomTestStringConvertible {
        /// The `mcpServers` endpoint.
        case endpoint

        /// The composed endpoint, with the group `mcpServers`.
        case composed

        /// The `graphql` tool of the session.
        case graphQLTool

        /// `tools.graphql` in a `runCode` snippet.
        case runCodeGraphQL

        /// The `mcpServers` tool.
        case mcpServersTool

        /// `tools.mcpServers` in a `runCode` snippet.
        case runCodeMCPServers

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .endpoint: "the mcpServers endpoint"
            case .composed: "the composed endpoint"
            case .graphQLTool: "the graphql tool"
            case .runCodeGraphQL: "tools.graphql in runCode"
            case .mcpServersTool: "the mcpServers tool"
            case .runCodeMCPServers: "tools.mcpServers in runCode"
            }
        }

        /// The GraphQL doors: each one has the inputs `headerSecrets` and `envSecrets`.
        static let graphQLDoors: [Door] = [.endpoint, .composed, .graphQLTool, .runCodeGraphQL]

        /// The doors where a person (a viewer) calls.
        static let personDoors: [Door] = [.endpoint, .composed]

        /// Runs a change through this door.
        ///
        /// - Parameters:
        ///   - change: The change.
        ///   - setup: The registry and the tools.
        ///   - viewer: The viewer of a GraphQL endpoint, or `nil` for a model.
        /// - Returns: The text of the answer.
        /// - Throws: What the door throws.
        func run(_ change: Change, on setup: Setup, viewer: GraphQLViewer? = nil) async throws -> String {
            switch self {
            case .endpoint:
                try await setup.graph.execute(
                    query: change.endpointDocument, variables: change.variables, operationName: nil, viewer: viewer)
            case .composed:
                try await setup.composed().execute(
                    query: change.composedDocument, variables: change.variables, operationName: nil, viewer: viewer)
            case .graphQLTool:
                try await setup.mounted(UnifiedGraphQLTool.self).call(
                    arguments: GraphQLArguments(query: change.composedDocument, variables: change.variables))
            case .runCodeGraphQL:
                try await setup.mounted(MultiTool.self).call(arguments: RunCodeArguments(code: change.graphQLSnippet))
            case .mcpServersTool:
                try await setup.tool.call(arguments: try GeneratedContent(json: change.toolJSON))
            case .runCodeMCPServers:
                try await setup.mounted(MultiTool.self).call(arguments: RunCodeArguments(code: change.toolSnippet))
            }
        }
    }

    /// One call of a model: a door and a change with a secret value.
    typealias ModelCall = (door: Door, change: Change)

    /// The changes with a secret value.
    static let secretChanges: [Change] = [
        .addHeader, .updateEnv, .addHeaderInVariables, .addHeaderInBadVariables, .unparsedAddHeader,
        .plainAddThenAddHeader, .addWithSecretInDirective, .addHeaderFromVariableDefault,
        .addHeaderFromBadVariableDefault,
    ]

    /// The changes of a model that give no secret value, but name a field of a secret value: each one runs.
    static let changesWithNoSecretValue: [Change] = [
        .addTagNamedHeaderSecrets, .addEmptyHeaderSecrets, .addLeftOutHeaderVariable,
        .addEmptyHeaderSecretsInVariables,
    ]

    /// The changes with a secret value in a document that parses and runs, for a person.
    static let personChanges: [Change] = [.addHeader, .updateEnv, .addHeaderInVariables]

    /// Each GraphQL door with each change with a secret value.
    static let graphQLCalls: [ModelCall] = Door.graphQLDoors.flatMap { door in
        secretChanges.map { change in (door, change) }
    }

    /// Each door with each change with a secret value. A tool takes no variables, so it gets the two changes in a
    /// call.
    static let modelCalls: [ModelCall] =
        graphQLCalls + [Door.mcpServersTool, .runCodeMCPServers].flatMap { door in
            [Change.addHeader, .updateEnv].map { change in (door, change) }
        }

    /// What one call left behind.
    struct Outcome {
        /// The text of the answer.
        let answer: String

        /// The notices for the person that the call posted.
        let notices: [PersonNotice]

        /// Each log record, span or metric that holds the secret value.
        let leaks: [String]

        /// The stored servers after the call.
        let servers: [MCPServerEntry]

        /// The value of each Keychain item after the call, by its name.
        let keychain: [String: String]

        /// The JSON text of the stored servers.
        var storedText: String {
            (try? JSONEncoder().encode(servers)).map { data in String(decoding: data, as: UTF8.self) } ?? ""
        }

        /// True when the secret value is in no stored server and no Keychain item.
        var storesNoValue: Bool {
            !storedText.contains(MCPSecretValueRefusalTests.token)
                && !keychain.values.contains(MCPSecretValueRefusalTests.token)
        }
    }

    /// Runs one call of a model through a door, in a root session whose mount site has a notice sink, in a telemetry
    /// capture that looks for the secret value.
    ///
    /// - Parameter call: The door and the change.
    /// - Returns: What the call left behind.
    /// - Throws: An error of the setup or of the door.
    static func outcome(of call: ModelCall) async throws -> Outcome {
        try await outcome { setup in try await call.door.run(call.change, on: setup) }
    }

    /// Runs one call on a new setup, in a root session whose mount site has a notice sink, in a telemetry capture
    /// that looks for the secret value.
    ///
    /// - Parameter call: The call, which gives the text of its answer.
    /// - Returns: What the call left behind.
    /// - Throws: An error of the setup or of the call.
    static func outcome(running call: (Setup) async throws -> String) async throws -> Outcome {
        let setup = try Setup()
        var leaks: [String] = []
        let (answer, notices) = try await TelemetryCapture.run(
            forbidding: [token], reportingLeaksTo: { leak in leaks.append("\(leak)") }
        ) { context in
            try await MultitoolTelemetry.$boundLogger.withValue(context.logger) {
                try await KeepingNoticeSink.withSession { sink in
                    (try await call(setup), sink.notices)
                }
            }
        }
        return Outcome(
            answer: answer, notices: notices, leaks: leaks, servers: try await setup.servers(),
            keychain: setup.keychain)
    }

    // MARK: - A model

    @Test("a model's secret value gets SECRET_VALUE_REFUSED at each GraphQL door", arguments: graphQLCalls)
    func aModelsSecretValueIsRefused(_ call: ModelCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(outcome.answer.contains(Self.refusalCode), "answer: \(outcome.answer)")
    }

    @Test("the refusal tells the model to name the secret so that the user gives it", arguments: graphQLCalls)
    func theRefusalGivesTheCorrection(_ call: ModelCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(outcome.answer.contains(Self.namedSecretsField), "answer: \(outcome.answer)")
    }

    @Test("a refused secret value writes no server and no Keychain item", arguments: graphQLCalls)
    func aRefusedSecretValueWritesNothing(_ call: ModelCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(outcome.servers == [Self.github] && outcome.keychain.isEmpty, "answer: \(outcome.answer)")
    }

    @Test("a refused secret value gives the person no notice", arguments: graphQLCalls)
    func aRefusedSecretValueGivesNoNotice(_ call: ModelCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(outcome.notices.isEmpty)
    }

    @Test("a model's secret value is in no stored server and no Keychain item at each door", arguments: modelCalls)
    func aModelsSecretValueIsNotStored(_ call: ModelCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(outcome.storesNoValue, "answer: \(outcome.answer)")
    }

    @Test("the answer to a model does not hold its secret value at each door", arguments: modelCalls)
    func theAnswerDoesNotHoldTheValue(_ call: ModelCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(!outcome.answer.contains(Self.token), "answer: \(outcome.answer)")
    }

    @Test("no notice for the person holds a model's secret value at each door", arguments: modelCalls)
    func noNoticeHoldsTheValue(_ call: ModelCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(!outcome.notices.map(\.text).joined().contains(Self.token))
    }

    @Test("no log record, span or metric holds a model's secret value at each door", arguments: modelCalls)
    func noLogHoldsTheValue(_ call: ModelCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(outcome.leaks.isEmpty, "\(outcome.leaks)")
    }

    @Test("a model can give a keychain: reference in headers at each GraphQL door", arguments: Door.graphQLDoors)
    func aModelCanGiveAReference(_ door: Door) async throws {
        let outcome = try await Self.outcome(of: (door, .addHeaderReference))

        #expect(outcome.servers.map(\.name) == [Self.github.name, Self.remoteName], "answer: \(outcome.answer)")
    }

    @Test(
        "a model's call that gives no secret value is not refused at each GraphQL door",
        arguments: Door.graphQLDoors, changesWithNoSecretValue)
    func aModelsCallWithNoSecretValueRuns(_ door: Door, _ change: Change) async throws {
        let outcome = try await Self.outcome(of: (door, change))

        #expect(outcome.servers.map(\.name) == [Self.github.name, Self.remoteName], "answer: \(outcome.answer)")
    }

    @Test(
        "a model's secret value reaches no field check of the host at the composed endpoint",
        arguments: secretChanges)
    func noHostCheckSeesTheValue(_ change: Change) async throws {
        let setup = try Setup()
        let check = ComposedGraphQLPrePassTests.RecordingCheck()
        let composed = try ComposedGraphQLEndpoint(
            groups: [try #require(setup.tool.graphQLGroups.first)], gate: .rootRun(checks: [check]))

        _ = try await KeepingNoticeSink.withSession { _ in
            try await composed.execute(
                query: change.composedDocument, variables: change.variables, operationName: nil, viewer: nil)
        }

        #expect(!check.works.contains { work in work.argumentTexts.contains { $0.contains(Self.token) } })
    }

    @Test(
        "a secret value in a field of the endpoint writes no Keychain item through the mcpServers tool",
        arguments: [Door.mcpServersTool, .runCodeMCPServers], [Change.addHeader, .updateEnv])
    func theToolWritesNoKeychainItem(_ door: Door, _ change: Change) async throws {
        let outcome = try await Self.outcome(of: (door, change))

        #expect(outcome.keychain.isEmpty, "answer: \(outcome.answer)")
    }

    // MARK: - A person

    @Test(
        "a person's secret value goes to the Keychain at each door with a viewer",
        arguments: Door.personDoors, personChanges)
    func aPersonsSecretValueGoesToTheKeychain(_ door: Door, _ change: Change) async throws {
        let setup = try Setup()

        let answer = try await door.run(change, on: setup, viewer: .testClient)

        #expect(setup.keychain.values.contains(Self.token), "answer: \(answer)")
    }

    @Test(
        "a person's secret value is in no answer and no stored server, only in the Keychain",
        arguments: Door.personDoors, personChanges)
    func aPersonsSecretValueStaysInTheKeychain(_ door: Door, _ change: Change) async throws {
        let setup = try Setup()

        let answer = try await door.run(change, on: setup, viewer: .testClient)
        let stored = String(decoding: try JSONEncoder().encode(try await setup.servers()), as: UTF8.self)

        #expect(!answer.contains(Self.token) && !stored.contains(Self.token), "answer: \(answer)")
    }
}
