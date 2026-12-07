// `MCPServerStorage` — the port through which `MCPServerRegistry` reads and
// writes the MCP servers of the host. The host supplies it: ACPAgent writes
// the servers to its user settings layer. `InMemoryMCPServerStorage` is the
// storage of a test.

import Synchronization

/// The storage of the MCP servers of a host.
///
/// The registry reads the whole list before each change and writes the whole
/// list after it, so a change of another writer between two changes stays.
public protocol MCPServerStorage: Sendable {
    /// The servers, in their stored order.
    ///
    /// - Returns: The servers.
    /// - Throws: An error of the host storage.
    func loadServers() async throws -> [MCPServerEntry]

    /// Replaces the stored servers.
    ///
    /// - Parameter servers: The servers, in order.
    /// - Throws: An error of the host storage.
    func saveServers(_ servers: [MCPServerEntry]) async throws

    /// The stored entries that do not decode, each as the text of the
    /// problem with its place, for example the index of the entry in the
    /// settings and the missing key. A person can edit the settings file, so
    /// an entry can break the form. ``loadServers()`` gives the other
    /// entries. The default is none: a storage that cannot tell gives none.
    ///
    /// - Returns: One text for each entry that does not decode.
    /// - Throws: An error of the host storage.
    func undecodableEntries() async throws -> [String]
}

extension MCPServerStorage {
    /// No entry that does not decode: the storage cannot tell.
    ///
    /// - Returns: None.
    public func undecodableEntries() async throws -> [String] {
        []
    }
}

/// A storage in memory, for a test or a host with no persistence.
public final class InMemoryMCPServerStorage: MCPServerStorage {
    /// The servers.
    private let servers: Mutex<[MCPServerEntry]>

    /// Makes a storage that holds `servers`.
    ///
    /// - Parameter servers: The first servers. The default is none.
    public init(_ servers: [MCPServerEntry] = []) {
        self.servers = Mutex(servers)
    }

    /// The servers, in their stored order.
    ///
    /// - Returns: The servers.
    public func loadServers() async throws -> [MCPServerEntry] {
        servers.withLock { $0 }
    }

    /// Replaces the stored servers.
    ///
    /// - Parameter servers: The servers, in order.
    public func saveServers(_ servers: [MCPServerEntry]) async throws {
        self.servers.withLock { $0 = servers }
    }
}
