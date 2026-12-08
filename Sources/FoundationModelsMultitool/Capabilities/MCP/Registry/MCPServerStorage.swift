// `MCPServerStorage` — the port through which `MCPServerRegistry` reads and
// writes the MCP servers of the host. The host supplies it: ACPAgent writes
// the servers to its user settings layer. `InMemoryMCPServerStorage` is the
// storage of a test.
//
// The Trash of the servers is the settings form of Extras
// (`docs/SHARED-SURFACES.md`, "The Trash", form 2): a storage that also
// adopts `TrashStorage<MCPServerEntry>` keeps a list of trashed records beside
// the live list. A storage that does not adopt it has no Trash, and the
// registry refuses a trash and a restore.

import FoundationModelsExtras
import Synchronization

/// The storage of the MCP servers of a host.
///
/// The registry reads the whole list before each change and writes the whole
/// list after it, so a change of another writer between two changes stays.
///
/// A storage with a Trash also adopts `TrashStorage<MCPServerEntry>`: the
/// registry then writes the live list and the Trash in one
/// `save(live:trash:)`. A host that adopts it keeps the secrets of a trashed
/// server until an empty of the Trash deletes its record.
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

/// A storage in memory, with a Trash, for a test or a host with no
/// persistence.
public final class InMemoryMCPServerStorage: MCPServerStorage, TrashStorage {
    /// The live servers and the records of the Trash, which change together.
    private struct Lists {
        /// The live servers.
        var servers: [MCPServerEntry]

        /// The records of the Trash.
        var trash: [TrashedItem<MCPServerEntry>]
    }

    /// The live servers and the records of the Trash.
    private let lists: Mutex<Lists>

    /// Makes a storage that holds `servers`.
    ///
    /// - Parameters:
    ///   - servers: The first servers. The default is none.
    ///   - trash: The first records of the Trash. The default is none.
    public init(_ servers: [MCPServerEntry] = [], trash: [TrashedItem<MCPServerEntry>] = []) {
        lists = Mutex(Lists(servers: servers, trash: trash))
    }

    /// The servers, in their stored order.
    ///
    /// - Returns: The servers.
    public func loadServers() async throws -> [MCPServerEntry] {
        lists.withLock { $0.servers }
    }

    /// Replaces the stored servers. The Trash does not change.
    ///
    /// - Parameter servers: The servers, in order.
    public func saveServers(_ servers: [MCPServerEntry]) async throws {
        lists.withLock { $0.servers = servers }
    }

    /// The records of the Trash, as the last save wrote them.
    ///
    /// - Returns: The records.
    public func loadTrash() async throws -> [TrashedItem<MCPServerEntry>] {
        lists.withLock { $0.trash }
    }

    /// Writes the live servers and the Trash in one write.
    ///
    /// - Parameters:
    ///   - live: The live servers, or `nil` to keep them.
    ///   - trash: The records of the Trash.
    public func save(live: [MCPServerEntry]?, trash: [TrashedItem<MCPServerEntry>]) async throws {
        lists.withLock { lists in
            lists.servers = live ?? lists.servers
            lists.trash = trash
        }
    }
}

extension TrashedItem where Item == MCPServerEntry {
    /// The time of the trash in ISO 8601 and UTC, as the item field
    /// `trashedAt` and the line of the tool give it.
    var trashedAt: String {
        trashed.formatted(.iso8601)
    }
}
