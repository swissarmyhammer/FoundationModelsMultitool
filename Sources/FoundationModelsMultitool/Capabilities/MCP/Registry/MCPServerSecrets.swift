// `MCPServerSecrets` — the port through which `MCPServerRegistry` puts a
// secret of an MCP server into the Keychain of the host (D101). The host
// supplies it: ACPAgent writes to its `SecretStore`.
//
// The store of the servers holds only `keychain:<name>` references. A secret
// value goes from a client (the app, through the `mcpServers` endpoint) or
// from the user (through the form of the host) to this port, and never into
// an entry, a change event, an error text, a log record or a tool result. The
// model never gives a secret value: it names the key, and the host asks the
// user.

import Foundation
import Synchronization

/// The Keychain of the host, for the secrets of the MCP servers.
public protocol MCPServerSecrets: Sendable {
    /// Stores a secret value and gives its reference.
    ///
    /// - Parameters:
    ///   - value: The secret value.
    ///   - server: The name of the server.
    ///   - key: The header or the env variable of the secret.
    /// - Returns: The `keychain:<name>` reference. A host uses
    ///   ``MCPSecretKey/keychainReference(server:)``.
    /// - Throws: An error of the Keychain.
    func store(_ value: String, server: String, key: MCPSecretKey) async throws -> String

    /// Asks the user for a secret value outside the transcript, stores it,
    /// and gives its reference.
    ///
    /// - Parameters:
    ///   - server: The name of the server.
    ///   - key: The header or the env variable of the secret.
    /// - Returns: The `keychain:<name>` reference, or `nil` when the user
    ///   declines or the host cannot ask.
    /// - Throws: An error of the Keychain.
    func request(server: String, key: MCPSecretKey) async throws -> String?
}

extension MCPServerEntry {
    /// This server with a reference in place of each secret key.
    ///
    /// - Parameter references: The reference of each key.
    /// - Returns: The server with the references.
    /// - Throws: ``MCPServerRegistryError/conflictingTransport(server:)``
    ///   for a header of a stdio server or an env variable of an http server.
    func setting(references: [MCPSecretKey: String]) throws(MCPServerRegistryError) -> MCPServerEntry {
        var entry = self
        for (key, reference) in references.sorted(by: { $0.key.description < $1.key.description }) {
            switch (entry.transport, key) {
            case (.stdio(let command, let args, var env), .env(let variable)):
                env[variable] = reference
                entry.transport = .stdio(command: command, args: args, env: env)
            case (.http(let url, var headers), .header(let header)):
                headers[header] = reference
                entry.transport = .http(url: url, headers: headers)
            default:
                throw .conflictingTransport(server: name)
            }
        }
        return entry
    }

    /// The deterministic reference of each key, from the name scheme of
    /// ``MCPSecretKey/keychainReference(server:)``.
    ///
    /// - Parameter keys: The keys. A model can give one key two times, also
    ///   as two names that Swift calls equal.
    /// - Returns: The reference of each key.
    func schemeReferences(of keys: some Sequence<MCPSecretKey>) -> [MCPSecretKey: String] {
        Dictionary(keys.map { ($0, $0.keychainReference(server: name)) }) { first, _ in first }
    }
}

extension MCPServerRegistry {
    /// Adds a server, and first stores each secret value through the
    /// secret port. The entry, the storage and the change hold only the
    /// references.
    ///
    /// The registry checks the server with the references of the name scheme
    /// before it stores a value, so a refused server stores no secret.
    ///
    /// - Parameters:
    ///   - entry: The server.
    ///   - secrets: The secret value of each key.
    /// - Returns: The server, with the references.
    /// - Throws: ``MCPServerRegistryError`` for a refusal, the
    ///   `noSecretStore` refusal when a value comes and the host gave no
    ///   port, and each error of the port or the storage.
    @discardableResult
    public func add(_ entry: MCPServerEntry, secrets: [MCPSecretKey: String]) async throws -> MCPServerEntry {
        try await validate(try entry.setting(references: entry.schemeReferences(of: secrets.keys)))
        let references = try await storeSecrets(secrets, server: entry.name)
        return try await add(try entry.setting(references: references))
    }

    /// Changes one server, and first stores each secret value through the
    /// secret port. Each secret key goes into the headers or the env after
    /// the change, next to the keys that stay.
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - update: The change.
    ///   - secrets: The secret value of each key.
    /// - Returns: The server after the change, with the references.
    /// - Throws: ``MCPServerRegistryError`` for a refusal, and each error of
    ///   the port or the storage.
    @discardableResult
    public func update(
        named name: String, with update: MCPServerUpdate, secrets: [MCPSecretKey: String]
    ) async throws -> MCPServerEntry {
        let newName = update.name ?? name
        let probe = try await changed(named: name, with: update)
        _ = try probe.setting(references: probe.schemeReferences(of: secrets.keys))
        return try await withSessionsRefreshedOnFailure(of: newName) {
            let references = try await storeSecrets(secrets, server: newName)
            return try await self.update(named: name, with: update, references: references)
        }
    }

    /// Runs `change`, a change that writes secret values of a name to the
    /// Keychain and then saves. When it throws after a value reached the
    /// Keychain, that value stays there with no edit of the live sessions.
    /// So the live sessions then get the settings of the stored server of
    /// the name (``refreshSessions(of:)``), with each value of the Keychain
    /// now, and no live server keeps an old value. A change that throws
    /// before any write changes no session. A name with no stored server,
    /// for example the new name of a rename that failed, has no live server
    /// to change.
    ///
    /// - Parameters:
    ///   - name: The name whose secret values the change writes.
    ///   - change: The change.
    /// - Returns: What `change` gives.
    /// - Throws: What `change` throws.
    func withSessionsRefreshedOnFailure<Result: Sendable>(
        of name: String, _ change: () async throws -> Result
    ) async throws -> Result {
        let writes = KeychainWrites()
        do {
            return try await KeychainWrites.$current.withValue(writes) { try await change() }
        } catch {
            if writes.happened {
                await refreshSessions(of: name)
            }
            throw error
        }
    }

    /// Asks the user for each secret through the secret port, for a change
    /// by the model. The model never sees a value. The live sessions are told
    /// before and after the questions, also on a decline or a failure, that
    /// the secrets of the name change (``MCPServerConnections/secretsChanged(of:)``).
    ///
    /// - Parameters:
    ///   - keys: The keys.
    ///   - server: The name of the server after the change.
    /// - Returns: The reference of each key.
    /// - Throws: ``MCPServerRegistryError/secretDeclined(server:key:)`` when
    ///   the user declines the first key, and
    ///   ``MCPServerRegistryError/secretDeclinedAfterWrites(server:key:written:)``,
    ///   with the keys that the user gave, when the user declines a later
    ///   key. The values of those keys stay in the Keychain: the port cannot
    ///   remove a value, and a write replaces the old value of the key, if
    ///   there is one. Also `noSecretStore` when the host gave no port, and
    ///   each error of the port.
    public func requestSecrets(_ keys: [MCPSecretKey], server: String) async throws -> [MCPSecretKey: String] {
        guard !keys.isEmpty else {
            return [:]
        }
        let port = try secretPort()
        return try await writeSecrets(of: server) {
            var references: [MCPSecretKey: String] = [:]
            var written: [MCPSecretKey] = []
            for key in keys {
                guard let reference = try await port.request(server: server, key: key) else {
                    throw written.isEmpty
                        ? MCPServerRegistryError.secretDeclined(server: server, key: key)
                        : MCPServerRegistryError.secretDeclinedAfterWrites(server: server, key: key, written: written)
                }
                references[key] = reference
                written.append(key)
                KeychainWrites.current?.record(KeychainWrite(server: server, key: key))
            }
            return references
        }
    }

    /// Stores each secret value through the port.
    ///
    /// - Parameters:
    ///   - secrets: The value of each key.
    ///   - server: The name of the server.
    /// - Returns: The reference of each key.
    /// - Throws: `noSecretStore` when a value comes and the host gave no
    ///   port, and each error of the port.
    private func storeSecrets(
        _ secrets: [MCPSecretKey: String], server: String
    ) async throws -> [MCPSecretKey: String] {
        guard !secrets.isEmpty else {
            return [:]
        }
        let port = try secretPort()
        return try await writeSecrets(of: server) {
            var references: [MCPSecretKey: String] = [:]
            for (key, value) in secrets.sorted(by: { $0.key.description < $1.key.description }) {
                references[key] = try await port.store(value, server: server, key: key)
                KeychainWrites.current?.record(KeychainWrite(server: server, key: key))
            }
            return references
        }
    }

    /// Runs `writes`, the writes of secret values of a name to the Keychain,
    /// between two calls of ``MCPServerConnections/secretsChanged(of:)``.
    ///
    /// The call before the writes takes the old settings away from each
    /// trashed server of the name first, so a restore that runs while a
    /// write waits cannot connect one with the old value. The call after the
    /// writes, also when one of them throws, does the same for a server that
    /// a trash took out during the writes. A write that throws after another
    /// write stored a value leaves the new value in the Keychain, so the
    /// calls do not depend on the result.
    ///
    /// - Parameters:
    ///   - server: The name of the server whose secret values change.
    ///   - writes: The writes. They give the reference of each value.
    /// - Returns: What `writes` gives.
    /// - Throws: What `writes` throws.
    private func writeSecrets(
        of server: String, _ writes: () async throws -> [MCPSecretKey: String]
    ) async throws -> [MCPSecretKey: String] {
        await connections.secretsChanged(of: server)
        do {
            let references = try await writes()
            await connections.secretsChanged(of: server)
            return references
        } catch {
            await connections.secretsChanged(of: server)
            throw error
        }
    }

    /// The secret port of the host.
    ///
    /// - Returns: The port.
    /// - Throws: ``MCPServerRegistryError/noSecretStore`` when the host gave
    ///   none.
    private func secretPort() throws(MCPServerRegistryError) -> any MCPServerSecrets {
        guard let secrets else {
            throw .noSecretStore
        }
        return secrets
    }
}

/// One write of a secret value to the Keychain: the server and the key.
struct KeychainWrite: Equatable, Sendable {
    /// The name of the server.
    let server: String

    /// The header or the env variable of the value.
    let key: MCPSecretKey
}

/// The record of the Keychain writes of one change, for example of
/// ``MCPServerRegistry/withSessionsRefreshedOnFailure(of:_:)``: each write of
/// a secret value records itself here, through ``current``. A record that
/// starts inside the scope of another record also records each write in that
/// other record, so the outer change knows each write too.
final class KeychainWrites: Sendable {
    /// The record of the change that runs in the current task, or `nil`
    /// outside such a change.
    @TaskLocal static var current: KeychainWrites?

    /// The record of the change around this change, or `nil`.
    private let outer: KeychainWrites?

    /// Each write, in the order of the writes.
    private let writes = Mutex<[KeychainWrite]>([])

    /// Makes a record, inside the record of the current task, if there is one.
    init() {
        outer = Self.current
    }

    /// Each write, in the order of the writes.
    var all: [KeychainWrite] {
        writes.withLock { $0 }
    }

    /// True when at least one value reached the Keychain.
    var happened: Bool {
        !all.isEmpty
    }

    /// Records one write, here and in the outer record.
    ///
    /// - Parameter write: The write.
    func record(_ write: KeychainWrite) {
        writes.withLock { $0.append(write) }
        outer?.record(write)
    }
}
