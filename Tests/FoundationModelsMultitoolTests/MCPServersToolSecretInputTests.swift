import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The `mcpServers` tool has no input for a secret value: a call that still gives `headerSecrets` or `envSecrets`
/// is refused with a corrective that names the key and says what to send, and the value is neither stored nor shown.
/// The answer is the same for `call` and `perform`. A server takes its secret as a `keychain:<name>` reference in `headers` or `env`.
@Suite("MCPServersToolSecretInputTests")
struct MCPServersToolSecretInputTests {
    /// A secret value that no answer and no stored server may hold.
    private static let token = "s3cr3t-t0ken-value"

    /// The tool over an empty registry that the user would approve.
    private static func tool() throws -> (MCPServersTool, MCPServerRegistry) {
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage())
        return (try MCPServersTool(registry: registry, approve: { _ in true }), registry)
    }

    @Test("a call with headerSecrets gets the corrective that names the key")
    func headerSecretsAreNamedAsIgnored() async throws {
        let (tool, _) = try Self.tool()
        let payload = try GeneratedContent(
            json: #"{"op": "add mcp server", "name": "x", "url": "https://example.com/mcp", "headerSecrets": [{"name": "Authorization", "value": "\#(Self.token)"}]}"#)

        let answer = try await tool.call(arguments: payload)

        #expect(answer.contains("headerSecrets is gone"), "answer: \(answer)")
    }

    @Test("a call with headerSecrets does not show the value, and adds nothing")
    func headerSecretsAreNeitherShownNorStored() async throws {
        let (tool, registry) = try Self.tool()
        let payload = try GeneratedContent(
            json: #"{"op": "add mcp server", "name": "x", "url": "https://example.com/mcp", "headerSecrets": [{"name": "Authorization", "value": "\#(Self.token)"}]}"#)

        let answer = try await tool.call(arguments: payload)

        #expect(!answer.contains(Self.token), "answer: \(answer)")
        #expect(try await registry.server(named: "x") == nil, "the refused call adds nothing")
    }

    @Test("a perform with envSecrets does not show the value, and adds nothing")
    func envSecretsAreNeitherShownNorStored() async throws {
        let (tool, registry) = try Self.tool()
        let payload = try GeneratedContent(
            json: #"{"op": "add mcp server", "name": "x", "command": "/usr/local/bin/x", "envSecrets": [{"name": "K", "value": "\#(Self.token)"}]}"#)

        let answer = try await tool.perform(payload)

        #expect(!answer.contains(Self.token), "answer: \(answer)")
        #expect(answer.contains("envSecrets is gone"), "answer: \(answer)")
        #expect(try await registry.server(named: "x") == nil, "the refused call adds nothing")
    }

    @Test("a perform with secretHeaderNames, the old input, gets the corrective")
    func oldSecretNamesAreNamedAsIgnored() async throws {
        let (tool, _) = try Self.tool()
        let payload = try GeneratedContent(
            json: #"{"op": "add mcp server", "name": "x", "url": "https://example.com/mcp", "secretHeaderNames": ["Authorization"]}"#)

        let answer = try await tool.perform(payload)

        #expect(answer.contains("secretHeaderNames is gone"), "answer: \(answer)")
    }

    @Test("an http server takes its headers as keychain references")
    func headersTakeKeychainReferences() async throws {
        let (tool, registry) = try Self.tool()
        let payload = try GeneratedContent(
            json: #"{"op": "add mcp server", "name": "x", "url": "https://example.com/mcp", "headers": ["Authorization=keychain:mcp.x.token"]}"#)

        _ = try await tool.call(arguments: payload)

        #expect(
            try await registry.server(named: "x")?.transport
                == .http(url: "https://example.com/mcp", headers: ["Authorization": "keychain:mcp.x.token"]))
    }

    @Test("a header that is not a keychain reference is refused, and nothing is added")
    func aLiteralHeaderIsRefused() async throws {
        let (tool, registry) = try Self.tool()
        let payload = try GeneratedContent(
            json: #"{"op": "add mcp server", "name": "x", "url": "https://example.com/mcp", "headers": ["Authorization=\#(Self.token)"]}"#)

        let answer = try await tool.call(arguments: payload)

        #expect(answer.contains("keychain:"), "answer: \(answer)")
        #expect(!answer.contains(Self.token), "answer: \(answer)")
        #expect(try await registry.server(named: "x") == nil)
    }
}
