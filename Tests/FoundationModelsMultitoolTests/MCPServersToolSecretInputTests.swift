import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The `mcpServers` tool takes no secret value: a call that gives `headerSecrets` or `envSecrets` gets a corrective
/// that says where a secret is given, and the call changes nothing.
@Suite("MCPServersToolSecretInputTests")
struct MCPServersToolSecretInputTests {
    /// The tool over an empty registry that the user would approve.
    private static func tool() throws -> (MCPServersTool, MCPServerRegistry) {
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage())
        return (try MCPServersTool(registry: registry, approve: { _ in true }), registry)
    }

    @Test("a call with headerSecrets gets the corrective, and adds nothing")
    func headerSecretsGetTheCorrective() async throws {
        let (tool, registry) = try Self.tool()
        let payload = try GeneratedContent(
            json: #"{"op": "add mcp server", "name": "x", "url": "https://example.com/mcp", "headerSecrets": [{"name": "Authorization", "value": "t"}]}"#)

        let answer = try await tool.call(arguments: payload)

        #expect(answer.contains("secretHeaderNames"), "answer: \(answer)")
        #expect(try await registry.list().isEmpty)
    }

    @Test("a perform with envSecrets gets the same corrective")
    func envSecretsGetTheCorrective() async throws {
        let (tool, _) = try Self.tool()
        let payload = try GeneratedContent(json: #"{"op": "add mcp server", "name": "x", "envSecrets": [{"name": "K", "value": "t"}]}"#)

        let answer = try await tool.perform(payload)

        #expect(answer.contains("secretEnvNames"), "answer: \(answer)")
    }
}
