// `MCPServersToolSecretRefusalTests` — the `mcpServers` tool refuses a secret
// value (the user's D100 (d): "No secret value goes through the endpoint or
// the tool").
//
// The tool has no input for a secret value, and it must say so: a key that it
// drops silently makes a model think that the secret was stored. So it refuses
// `headerSecrets` and `envSecrets` with `SECRET_VALUE_REFUSED`, in each
// spelling, in a wrapper object and in JSON text, at `call`, at `perform` and
// at `tools.mcpServers` in a snippet. It asks the person nothing and changes
// nothing.
//
// Each case uses its own registry. No case reads a clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the refusal of a secret value by the `mcpServers` tool.
@Suite("MCPServersToolSecretRefusalTests", .timeLimit(.minutes(1)))
struct MCPServersToolSecretRefusalTests {

    // MARK: - Fixtures

    /// The fixtures of the refusal of a secret value.
    typealias Fixtures = MCPSecretValueRefusalTests

    /// The secret value of each call. No answer and no stored server may hold it.
    static let token = Fixtures.token

    /// The code of the refusal.
    static let refusalCode = Fixtures.refusalCode

    /// The stdio server that each registry holds first.
    static let github = Fixtures.github

    /// The name of the http server that an add adds.
    static let remoteName = Fixtures.remoteName

    /// The url of the http server that an add adds.
    static let remoteURL = Fixtures.remoteURL

    /// The count of the times that the tool asked the person to approve a change.
    final class ApprovalCount: Sendable {
        /// The count.
        private let count = Mutex(0)

        /// The count now.
        var value: Int {
            count.withLock { $0 }
        }

        /// Counts one question, and approves the change.
        ///
        /// - Returns: True.
        func approve() -> Bool {
            count.withLock { $0 += 1 }
            return true
        }
    }

    /// The registry, its Keychain port and its tool, for one case.
    struct Setup {
        /// The storage.
        let storage = InMemoryMCPServerStorage([MCPServersToolSecretRefusalTests.github])

        /// The Keychain port.
        let secrets = MCPSecretFixtures.RecordingSecrets()

        /// The questions to the person.
        let approvals = ApprovalCount()

        /// The `mcpServers` tool, whose approver approves each change.
        let tool: MCPServersTool

        /// The `runCode` tool of a session with the `mcpServers` tool.
        let runCodeTool: MultiTool

        /// Makes a setup whose storage holds ``MCPServersToolSecretRefusalTests/github``.
        ///
        /// - Throws: An error of the tool or of the mount.
        init() throws {
            let registry = MCPServerRegistry(storage: storage, secrets: secrets)
            let approvals = approvals
            tool = try MCPServersTool(registry: registry) { _ in approvals.approve() }
            let tools = try MultiTool.Builder(mode: .open).withOperationTool(noun: tool.name, tool: tool)
                .buildRegistry().makeSessionTools(selection: nil)
            runCodeTool = try #require(tools.compactMap { tool in tool as? MultiTool }.first)
        }

        /// Runs a snippet with `runCode`.
        ///
        /// - Parameter code: The snippet.
        /// - Returns: The text of the answer.
        /// - Throws: What the call throws.
        func runCode(_ code: String) async throws -> String {
            try await KeepingNoticeSink.withSession { _ in
                try await runCodeTool.call(arguments: RunCodeArguments(code: code))
            }
        }

        /// Tells that nothing changed: the storage has only the first server, and the Keychain has no item.
        ///
        /// - Returns: True when nothing changed.
        /// - Throws: An error of the storage.
        func changedNothing() async throws -> Bool {
            let servers = try await storage.loadServers()
            return servers == [MCPServersToolSecretRefusalTests.github] && secrets.stored.withLock { $0.isEmpty }
        }
    }

    // MARK: - The mcpServers tool

    /// A payload of the `mcpServers` tool that gives a secret value, as JSON text.
    static let toolPayloads: [String] = {
        let add = "\"id\": \"\(remoteName)\", \"url\": \"\(remoteURL)\""
        let list = "[{\"name\": \"Authorization\", \"value\": \"\(token)\"}]"
        let object = "{\"Authorization\": \"\(token)\"}"
        let escaped = "{\\\"headerSecrets\\\": {\\\"Authorization\\\": \\\"\(token)\\\"}}"
        return [
            "{\"op\": \"add mcp server\", \(add), \"headerSecrets\": \(list)}",
            "{\"op\": \"add mcp server\", \(add), \"header_secrets\": \(object)}",
            "{\"op\": \"add mcp server\", \(add), \"HeaderSecrets\": \"\(token)\"}",
            "{\"op\": \"add mcp server\", \(add), \"header-secrets\": \(list)}",
            "{\"op\": \"add mcp server\", \(add), \"headerSecret\": \(object)}",
            "{\"op\": \"add mcp server\", \(add), \"envSecrets\": \(list)}",
            "{\"op\": \"add mcp server\", \(add), \"env_secrets\": \(object)}",
            "{\"op\": \"add mcp server\", \(add), \"input\": {\"headerSecrets\": \(list)}}",
            "{\"op\": \"add mcp server\", \(add), \"input\": \"\(escaped)\"}",
            "{\"arguments\": {\"op\": \"add mcp server\", \(add), \"headerSecrets\": \(list)}}",
            "{\"op\": \"edit mcp server\", \"id\": \"\(github.name)\", \"envSecrets\": \(list)}",
            "{\"op\": \"list mcp servers\", \"headerSecrets\": \(list)}",
        ]
    }()

    @Test("the mcpServers tool refuses a secret value, asks the person nothing and changes nothing",
        arguments: toolPayloads)
    func theToolRefuses(_ json: String) async throws {
        let setup = try Setup()

        let answer = try await setup.tool.call(arguments: try GeneratedContent(json: json))

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(!answer.contains(Self.token), "answer: \(answer)")
        #expect(setup.approvals.value == 0)
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    @Test("the mcpServers tool refuses a secret value in arguments that are one JSON text")
    func theToolRefusesJSONText() async throws {
        let setup = try Setup()
        let json = Self.toolPayloads[0]

        let answer = try await setup.tool.call(arguments: GeneratedContent(json))

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(setup.approvals.value == 0)
    }

    @Test("perform of the mcpServers tool refuses a secret value", arguments: toolPayloads)
    func performRefuses(_ json: String) async throws {
        let setup = try Setup()

        let answer = try await setup.tool.perform(try GeneratedContent(json: json))

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(setup.approvals.value == 0)
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    @Test(
        "tools.mcpServers in runCode refuses a secret value",
        arguments: [
            "add({id: \"remote\", url: \"https://example.com/mcp\", headerSecrets: {Authorization: \"TOKEN\"}})",
            "add({id: \"remote\", url: \"https://example.com/mcp\", header_secrets: [\"TOKEN\"]})",
            "edit({id: \"github\", envSecrets: {API_TOKEN: \"TOKEN\"}})",
            "add({id: \"remote\", url: \"https://example.com/mcp\"}, {headerSecrets: {Authorization: \"TOKEN\"}})",
            "add(\"remote\", {url: \"https://example.com/mcp\"}, {envSecrets: [\"TOKEN\"]})",
        ])
    func runCodeToolRefuses(_ call: String) async throws {
        let setup = try Setup()
        let snippet = call.replacingOccurrences(of: "\"TOKEN\"", with: "\"\(Self.token)\"")

        let answer = try await setup.runCode(
            "try { return await tools.mcpServers.\(snippet); } catch (error) { return String(error); }")

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(setup.approvals.value == 0)
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    /// A `tools.graphql` call that gives a secret value in a place that the document does not read: a variable with
    /// the name of the field, a key beside the arguments, or a value that the call drops.
    static let unreadGraphQLCalls: [String] = {
        let add = "mutation { mcpServers { add(input: {id: \\\"remote\\\", url: \\\"https://example.com/mcp\\\"}) { id } } }"
        let secret = "{headerSecrets: [{name: \"Authorization\", value: \"\(token)\"}]}"
        return [
            "tools.graphql(\"\(add)\", \(secret))",
            "tools.graphql({query: \"\(add)\"}, \(secret))",
            "tools.graphql({query: \"\(add)\", headerSecrets: [\"\(token)\"]})",
            "tools.graphql(\"\(add)\", {}, null, \(secret))",
        ]
    }()

    @Test("tools.graphql refuses a secret value that the document does not read", arguments: unreadGraphQLCalls)
    func graphQLRefusesAnUnreadSecret(_ call: String) async throws {
        let setup = try Setup()

        let answer = try await setup.runCode("try { return await \(call); } catch (error) { return String(error); }")

        #expect(answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(!answer.contains(Self.token), "answer: \(answer)")
        #expect(try await setup.changedNothing(), "answer: \(answer)")
    }

    @Test("the mcpServers tool still asks the user for a secret that the call names")
    func theToolAsksForANamedSecret() async throws {
        let setup = try Setup()

        let answer = try await setup.tool.call(
            arguments: try GeneratedContent(
                json: "{\"op\": \"add mcp server\", \"id\": \"\(Self.remoteName)\", \"url\": \"\(Self.remoteURL)\", "
                    + "\"secretHeaderNames\": [\"Authorization\"], \"headerSecrets\": []}"))

        #expect(!answer.contains(Self.refusalCode), "answer: \(answer)")
        #expect(setup.approvals.value == 1)
        #expect(setup.secrets.stored.withLock { $0.keys.sorted() } == ["mcp.remote.header.Authorization"])
    }
}
