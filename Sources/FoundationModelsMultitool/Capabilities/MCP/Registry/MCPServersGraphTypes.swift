// The object types, the input objects and the coded errors of the
// `mcpServers` GraphQL endpoint.

import Foundation
import FoundationModelsExtras
import GraphQL

// MARK: - Output types

/// The `MCPServerTransport` enum: how the host reaches a server.
enum MCPServersGraphTransport: String, Codable, CaseIterable, Sendable {
    /// A subprocess that speaks MCP on stdio.
    case stdio = "STDIO"

    /// A remote endpoint that speaks MCP over http or https.
    case http = "HTTP"
}

/// The `MCPServerSetting` type: one env variable or one header.
struct MCPServersGraphSetting: Codable, Sendable {
    /// The name of the variable or the header.
    let name: String

    /// The value. For a secret, the `keychain:<name>` reference.
    let value: String

    /// True when the value is a `keychain:` reference.
    let secret: Bool

    /// The settings of a map, sorted by name.
    ///
    /// - Parameter map: The map.
    /// - Returns: The settings.
    static func sorted(_ map: [String: String]) -> [Self] {
        map.sorted { $0.key < $1.key }.map {
            Self(name: $0.key, value: $0.value, secret: MCPSecretKey.isReference($0.value))
        }
    }
}

/// One live connection of a server in one session.
struct MCPServersGraphConnection: Codable, Sendable {
    /// The session that has the connection.
    let sessionId: ToolkitID

    /// The state of the connection.
    let state: MCPServerConnectionState

    /// The reason of a fault, or `nil` for another state.
    let reason: String?

    /// The connection of a live connection of Multitool.
    ///
    /// - Parameter connection: The connection.
    init(_ connection: MCPServerConnection) {
        sessionId = ToolkitID(connection.sessionID.ulidString)
        state = MCPServerConnectionState(connection.state)
        reason = MCPServerConnectionState.reason(of: connection.state)
    }
}

/// The `MCPServer` type: one MCP server of the host.
struct MCPServersGraphServer: Sendable {
    /// The id: the name of the server.
    let id: ToolkitID

    /// The name: the same text as the id.
    let name: String

    /// True when the host connects the server.
    let enabled: Bool

    /// How the host reaches the server.
    let transport: MCPServersGraphTransport

    /// The command of a stdio server.
    let command: String?

    /// The arguments of a stdio server.
    let args: [String]

    /// The env of a stdio server, sorted by name.
    let env: [MCPServersGraphSetting]

    /// The url of an http server.
    let url: String?

    /// The headers of an http server, sorted by name.
    let headers: [MCPServersGraphSetting]

    /// The tags of the server, sorted.
    let tags: [String]

    /// The live connections of the server, one for each session.
    let connections: [MCPServersGraphConnection]

    /// The findings of the server.
    let diagnostics: [CatalogDiagnostic]

    /// The trash id of a record of the Trash, or `nil` for a live server.
    let trashID: ToolkitID?

    /// The time of the trash in ISO 8601 and UTC, or `nil` for a live server.
    let trashedAt: String?

    /// The live server with the same id that a trash uncovered in a lower
    /// layer: always `nil`, because the servers of a host are one list with
    /// no layer.
    var uncovered: MCPServersGraphServer? {
        nil
    }

    /// The server of an entry, with its connections and its findings.
    ///
    /// - Parameters:
    ///   - entry: The entry.
    ///   - connections: The live connections of the server.
    ///   - diagnostics: The findings of the server.
    ///   - trash: The record of the Trash, or `nil` for a live server.
    init(
        _ entry: MCPServerEntry, connections: [MCPServerConnection] = [], diagnostics: [CatalogDiagnostic] = [],
        trash: TrashedItem<MCPServerEntry>? = nil
    ) {
        trashID = trash.map { record in ToolkitID(record.trashID) }
        trashedAt = trash?.trashedAt
        id = ToolkitID(entry.name)
        name = entry.name
        enabled = entry.enabled
        tags = entry.tags
        self.connections = connections.map(MCPServersGraphConnection.init)
        self.diagnostics = diagnostics
        switch entry.transport {
        case .stdio(let command, let args, let env):
            transport = .stdio
            self.command = command
            self.args = args
            self.env = MCPServersGraphSetting.sorted(env)
            url = nil
            headers = []
        case .http(let url, let headers):
            transport = .http
            command = nil
            args = []
            env = []
            self.url = url
            self.headers = MCPServersGraphSetting.sorted(headers)
        }
    }

    /// The servers of some entries, each with its connections and its
    /// findings.
    ///
    /// - Parameters:
    ///   - entries: The entries.
    ///   - registry: The registry, which gives the connections and the
    ///     findings.
    /// - Returns: The servers.
    /// - Throws: An error of the storage.
    static func servers(of entries: [MCPServerEntry], in registry: MCPServerRegistry) async throws -> [Self] {
        let findings = try await registry.diagnostics()
        var servers: [Self] = []
        for entry in entries {
            servers.append(
                Self(
                    entry, connections: await registry.connections(of: entry.name),
                    diagnostics: findings.filter { $0.id?.text == entry.name }))
        }
        return servers
    }

    /// The servers of the items of a list: a live server with its
    /// connections and its findings, or a record of the Trash with its trash
    /// id and its time, and no connection and no finding.
    ///
    /// - Parameters:
    ///   - items: The items of the list.
    ///   - registry: The registry, which gives the connections and the
    ///     findings.
    /// - Returns: The servers, in the order of the items.
    /// - Throws: An error of the storage.
    static func servers(of items: [MCPServerMetadata], in registry: MCPServerRegistry) async throws -> [Self] {
        let live = try await servers(of: items.filter { $0.trash == nil }.map(\.entry), in: registry)
        var next = live.makeIterator()
        return items.compactMap { item in
            item.trash.map { record in Self(record.item, trash: record) } ?? next.next()
        }
    }
}

/// One page of servers: the answer of `mcpServers`.
struct MCPServersGraphPage: Sendable {
    /// The servers of the page.
    let items: [MCPServersGraphServer]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The keys of the filter that no server has, sorted. Empty unless a
    /// filtered first page is empty.
    let unknownKeys: [String]

    /// The count of the servers that match the request (`Page.total`), or
    /// `nil` when the page cannot count them with no extra read.
    let total: Int?
}

/// One server of a search, with its snippets.
struct MCPServersGraphSearchItem: Sendable {
    /// The server.
    let item: MCPServersGraphServer

    /// The parts of the text that match. A server has a short text, so it
    /// has none.
    let snippets: [String]
}

/// One page of a search: the answer of `searchMCPServers`.
struct MCPServersGraphSearchPage: Sendable {
    /// The row of each server of the page in the unified search, in the order
    /// of `items`.
    let rows: [SearchRow]

    /// The servers of the page, the best match first.
    let items: [MCPServersGraphSearchItem]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The metadata keys of the query or of the filter that no server has.
    let unknownKeys: [String]

    /// The count of the servers that match the request (`Page.total`), or
    /// `nil` when the page cannot count them with no extra read.
    let total: Int?
}

// MARK: - Arguments and input objects

/// The arguments of `Query.mcpServer`.
struct MCPServersGraphIDArguments: Codable, Sendable {
    /// The id of the server: its name.
    let id: String
}

/// The arguments of `Query.mcpServers`: a page and a filter.
struct MCPServersGraphListArguments: Codable, Sendable {
    /// The most servers of the page, or `nil` for 10.
    let first: Int?

    /// The cursor of the page before, or `nil` for the first page.
    let after: String?

    /// The query that each server must match, or `nil` for each server.
    let filter: String?
}

/// The arguments of `Query.searchMCPServers`.
struct MCPServersGraphSearchArguments: Codable, Sendable {
    /// The query.
    let query: String

    /// A query that only tests, or `nil` for none.
    let filter: String?

    /// The most servers of the page, or `nil` for 10.
    let first: Int?

    /// The cursor of the page before, or `nil` for the first page.
    let after: String?
}

/// The arguments of `Subscription.changes`.
struct MCPServersGraphChangesArguments: Codable, Sendable {
    /// The cursor to resume after, or `nil` for the changes from now on.
    let after: String?
}

/// The arguments of a mutation: one input object.
struct MCPServersGraphMutationArguments<Input: Codable & Sendable>: Codable, Sendable {
    /// The input object.
    let input: Input
}

/// The `MCPServerSettingInput` input object: one env variable or header.
struct MCPServersGraphSettingInput: Codable, Sendable {
    /// The name of the variable or the header.
    let name: String

    /// The value.
    let value: String

    /// The map of a list of settings, or `nil` for no list.
    ///
    /// - Parameter settings: The settings.
    /// - Returns: The map. A later setting with the same name wins.
    static func map(_ settings: [Self]?) -> [String: String]? {
        settings.map { Dictionary($0.map { ($0.name, $0.value) }) { _, later in later } }
    }
}

/// The secret value of each key of an input object.
///
/// - Parameters:
///   - headers: The header secrets.
///   - env: The env secrets.
/// - Returns: The value of each key.
func mcpServersGraphSecrets(
    headers: [MCPServersGraphSettingInput]?, env: [MCPServersGraphSettingInput]?
) -> [MCPSecretKey: String] {
    let headerPairs = (headers ?? []).map { (MCPSecretKey.header($0.name), $0.value) }
    let envPairs = (env ?? []).map { (MCPSecretKey.env($0.name), $0.value) }
    return Dictionary(headerPairs + envPairs) { _, later in later }
}

/// The `AddMCPServerInput` input object.
struct MCPServersGraphAddInput: Codable, Sendable {
    /// The id: the name of the new server.
    let id: String

    /// The stdio command, or `nil` for an http server.
    let command: String?

    /// The stdio arguments.
    let args: [String]?

    /// The plain stdio env values.
    let env: [MCPServersGraphSettingInput]?

    /// The http url, or `nil` for a stdio server.
    let url: String?

    /// The http headers: each value is a `keychain:` reference.
    let headers: [MCPServersGraphSettingInput]?

    /// The secret header values, which go to the Keychain.
    let headerSecrets: [MCPServersGraphSettingInput]?

    /// The secret env values, which go to the Keychain.
    let envSecrets: [MCPServersGraphSettingInput]?

    /// True to connect the server. The default is true.
    let enabled: Bool?

    /// The tags of the new server.
    let tags: [String]?

    /// The entry of this input.
    ///
    /// - Returns: The entry.
    /// - Throws: ``MCPServerRegistryError/conflictingTransport(server:)``
    ///   when the input gives both a command and a url, or neither.
    func entry() throws -> MCPServerEntry {
        let tags = try MCPServerEntry.checkedTags(tags ?? [])
        switch (command, url) {
        case (let command?, nil):
            return MCPServerEntry(
                name: id,
                transport: .stdio(
                    command: command, args: args ?? [], env: MCPServersGraphSettingInput.map(env) ?? [:]),
                enabled: enabled ?? true, tags: tags)
        case (nil, let url?) where args == nil && env == nil:
            return MCPServerEntry(
                name: id, transport: .http(url: url, headers: MCPServersGraphSettingInput.map(headers) ?? [:]),
                enabled: enabled ?? true, tags: tags)
        default:
            throw MCPServerRegistryError.conflictingTransport(server: id)
        }
    }
}

/// The `UpdateMCPServerInput` input object.
struct MCPServersGraphUpdateInput: Codable, Sendable {
    /// The id of the server: its name.
    let id: String

    /// The new name.
    let newName: String?

    /// The new stdio command.
    let command: String?

    /// The new stdio arguments.
    let args: [String]?

    /// The new plain stdio env values: they replace the whole env.
    let env: [MCPServersGraphSettingInput]?

    /// The new http url.
    let url: String?

    /// The new http headers: they replace all headers.
    let headers: [MCPServersGraphSettingInput]?

    /// The secret header values, which go to the Keychain.
    let headerSecrets: [MCPServersGraphSettingInput]?

    /// The secret env values, which go to the Keychain.
    let envSecrets: [MCPServersGraphSettingInput]?

    /// The new switch.
    let enabled: Bool?

    /// The tags to add.
    let addTags: [String]?

    /// The tags to remove.
    let removeTags: [String]?

    /// What this input does to the server, for the notice for the person: the rule of
    /// ``MCPServerUpdate/noticeKind(givesSecrets:)`` on the change that the registry writes (``update``) and the
    /// secrets, so each field of the input that changes the server counts.
    var noticeKind: PersonNotice.Kind {
        update.noticeKind(givesSecrets: !mcpServersGraphSecrets(headers: headerSecrets, env: envSecrets).isEmpty)
    }

    /// The change of this input.
    var update: MCPServerUpdate {
        MCPServerUpdate(
            name: newName, command: command, args: args, env: MCPServersGraphSettingInput.map(env), url: url,
            headers: MCPServersGraphSettingInput.map(headers), enabled: enabled, addTags: addTags,
            removeTags: removeTags)
    }
}

/// The `TrashMCPServerInput` input object.
struct MCPServersGraphTrashInput: Codable, Sendable {
    /// The id of the server: its name.
    let id: ToolkitID
}

/// The `RestoreMCPServerInput` input object.
struct MCPServersGraphRestoreInput: Codable, Sendable {
    /// The id of the server: its name.
    let id: ToolkitID

    /// The record to put back, or `nil` for the newest record of the id.
    let trashID: ToolkitID?
}

/// The `EmptyTrashMCPServersInput` input object.
struct MCPServersGraphEmptyTrashInput: Codable, Sendable {
    /// Names and trash ids, or `nil` for each record of the Trash.
    let ids: [ToolkitID]?
}

/// The `EmptyTrashPayload` of `Mutation.emptyTrash`: what the call deleted
/// for good. The name and the fields are the shared ones of each noun with a
/// Trash, so the types of two groups merge.
struct MCPServersGraphEmptyTrashPayload: Sendable {
    /// The number of the deleted records.
    let count: Int

    /// The trash id of each deleted record.
    let ids: [ToolkitID]

    /// The payload of the deleted records.
    ///
    /// - Parameter records: The deleted records.
    init(_ records: [TrashedItem<MCPServerEntry>]) {
        count = records.count
        ids = records.map { record in ToolkitID(record.trashID) }
    }
}

// MARK: - Coded errors

/// A call that the `mcpServers` endpoint refuses, with the text of the
/// registry.
struct MCPServersRefusal: CodedError {
    /// The kind of each refusal.
    enum Kind: CaseIterable, Sendable {
        /// A server has the id already.
        case exists

        /// The id is not valid or is reserved, or a field of the input breaks
        /// a rule.
        case invalid

        /// The user gave no secret.
        case secretDeclined

        /// The host cannot store a secret.
        case noSecretStore

        /// The storage of the host has no Trash.
        case unavailable

        /// A call with no viewer (a model), or with an `.external` viewer, gave a secret value (the user's D100 (d)),
        /// or has a text that the redaction hides, so that no check of the host can read it.
        case secretValueRefused

        /// The code of the kind.
        var code: String {
            switch self {
            case .exists: "MCP_SERVER_EXISTS"
            case .invalid: "INVALID_MCP_SERVER"
            case .secretDeclined: "SECRET_DECLINED"
            case .noSecretStore: "NO_SECRET_STORE"
            case .unavailable: Trash.unavailableCode(nouns: MCPServerNames.server.plural)
            case .secretValueRefused: "SECRET_VALUE_REFUSED"
            }
        }
    }

    /// The code of each refusal, for the conformance check.
    static let codes = Kind.allCases.map(\.code)

    /// The refusal of a secret value from a call with no viewer, that is, from a model, or from a viewer with the
    /// trust `.external` (the user's D100 (d): "No secret value goes through the endpoint or the tool: the user types
    /// a secret in the Settings scene, and the agent asks the user with an elicitation"). The text does not hold the
    /// value.
    ///
    /// It also refuses such a call that gives no secret value, when the redaction hides a text of its arguments, for
    /// example a text that names a field of a secret value, in two places: at the composed endpoint when the host has
    /// a field check (`SecretFreeArgumentsCheck`), and for a call inside a snippet of a GraphQL tool of a host that
    /// can take a secret value, also with no field check
    /// (`ModelSecretValueCheck.refusal(ofSnippetCall:argumentsJSON:)`).
    static let secretValueRefused = MCPServersRefusal(
        kind: .secretValueRefused,
        message: "Only a person can give the value of a secret, in the app. Nothing changed.",
        correction: "Do not give the value of a secret in headerSecrets or envSecrets. Use the mcpServers tool "
            + "(add mcp server or edit mcp server), and give the NAME of each secret in secretHeaderNames or "
            + "secretEnvNames: then the user types each value outside this conversation. Or give the "
            + "\(MCPSecretKey.keychainPrefix)<name> reference of a secret that the Keychain has already, in headers "
            + "or env. Nothing changed. Do not ask the user to type the secret in this conversation.")

    /// The kind.
    let kind: Kind

    /// The text for a person, or, with no ``correction``, the one text of the refusal.
    let message: String

    /// The text for a model, or `nil` for none.
    let correction: String?

    /// The code in `extensions.code`.
    var code: String {
        kind.code
    }

    /// The coded error of a refusal of the registry.
    ///
    /// - Parameter error: The refusal.
    /// - Returns: The `NOT_FOUND` of the toolkit for an unknown server or a
    ///   name or trash id that is not in the Trash, or a refusal with the text
    ///   of the registry.
    static func coded(_ error: MCPServerRegistryError) -> any CodedError {
        let kind: Kind
        switch error {
        case .unknownServer(let name), .notInTrash(let name):
            return GraphQLToolkitError.notFound(kind: "mcpServer", id: name)
        case .duplicateName, .liveNameTaken:
            kind = .exists
        case .invalidName, .reservedName, .relativeCommand, .invalidURL, .literalSecret, .conflictingTransport:
            kind = .invalid
        case .secretDeclined, .secretDeclinedAfterWrites:
            kind = .secretDeclined
        case .noSecretStore:
            kind = .noSecretStore
        case .noTrash:
            kind = .unavailable
        }
        return MCPServersRefusal(kind: kind, message: error.description, correction: nil)
    }
}

extension MCPServerUpdate {
    /// What this change does to the server, for the notice for the person (D78 (c)): a change of only the switch
    /// (`enabled`), with no secret, turns the server on or off, and each other change changes it. The `updateMCPServer`
    /// mutation and the `edit mcp server` operation use this one rule.
    ///
    /// - Parameter givesSecrets: True when the change also writes a secret.
    /// - Returns: The kind of the notice.
    func noticeKind(givesSecrets: Bool) -> PersonNotice.Kind {
        guard let enabled, self == MCPServerUpdate(enabled: enabled), !givesSecrets else {
            return .changed
        }
        return enabled ? .turnedOn : .turnedOff
    }
}
