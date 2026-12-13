// `FailingSaveStorage` — the storage of the MCP server tests whose each save
// fails: a host that cannot write its settings file.

@testable import FoundationModelsMultitool

/// A storage whose each save fails.
struct FailingSaveStorage: MCPServerStorage {
    /// The default error of each save.
    struct SaveFailed: Error {}

    /// The servers that each load gives. The default is no server.
    var servers: [MCPServerEntry] = []

    /// The error of each save. The default is ``SaveFailed``.
    var error: any Error = SaveFailed()

    /// Gives ``servers``.
    func loadServers() async throws -> [MCPServerEntry] {
        servers
    }

    /// Throws ``error``.
    func saveServers(_ servers: [MCPServerEntry]) async throws {
        throw error
    }
}
