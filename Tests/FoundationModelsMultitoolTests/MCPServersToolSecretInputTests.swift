import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The `mcpServers` tool has no input for a secret value: a call that still gives `headerSecrets` or `envSecrets`
/// has the key dropped as a key that the operation does not have, and the value is neither stored nor shown. A `call`
/// names the dropped key in its answer.
@Suite("MCPServersToolSecretInputTests")
struct MCPServersToolSecretInputTests {
    /// A secret value that no answer and no stored server may hold.
    private static let token = "s3cr3t-t0ken-value"

    /// The tool over an empty registry that the user would approve.
    private static func tool() throws -> (MCPServersTool, MCPServerRegistry) {
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage())
        return (try MCPServersTool(registry: registry, approve: { _ in true }), registry)
    }

    @Test("a call with headerSecrets names the ignored key in its answer")
    func headerSecretsAreNamedAsIgnored() async throws {
        let (tool, _) = try Self.tool()
        let payload = try GeneratedContent(
            json: #"{"op": "add mcp server", "name": "x", "url": "https://example.com/mcp", "headerSecrets": [{"name": "Authorization", "value": "\#(Self.token)"}]}"#)

        let answer = try await tool.call(arguments: payload)

        #expect(answer.contains("ignored: headerSecrets"), "answer: \(answer)")
    }

    @Test("a call with headerSecrets does not show the value, and does not store it")
    func headerSecretsAreNeitherShownNorStored() async throws {
        let (tool, registry) = try Self.tool()
        let payload = try GeneratedContent(
            json: #"{"op": "add mcp server", "name": "x", "url": "https://example.com/mcp", "headerSecrets": [{"name": "Authorization", "value": "\#(Self.token)"}]}"#)

        let answer = try await tool.call(arguments: payload)

        #expect(!answer.contains(Self.token), "answer: \(answer)")
        #expect(try await registry.server(named: "x")?.transport == .http(url: "https://example.com/mcp", headers: [:]))
    }

    @Test("a perform with envSecrets does not show the value, and stores no env")
    func envSecretsAreNeitherShownNorStored() async throws {
        let (tool, registry) = try Self.tool()
        let payload = try GeneratedContent(
            json: #"{"op": "add mcp server", "name": "x", "command": "/usr/local/bin/x", "envSecrets": [{"name": "K", "value": "\#(Self.token)"}]}"#)

        let answer = try await tool.perform(payload)

        #expect(!answer.contains(Self.token), "answer: \(answer)")
        #expect(try await registry.server(named: "x")?.transport == .stdio(command: "/usr/local/bin/x", args: [], env: [:]))
    }
}
