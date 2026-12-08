// `MCPServerEntry` — one MCP server of the host, as the host stores it: a
// name, one transport, an on or off switch, and its tags.
//
// The registry changes the servers one at a time (`MCPServerRegistry`), and
// the host stores them through its `MCPServerStorage` port. Multitool does not
// own the file of the host.

import Foundation
import FoundationModelsExtras

/// One MCP server of the host: the name, the transport and the switch.
///
/// The name is the id of the server. It is also the noun of its tools, as
/// `tools.<name>.<verb>`. A rename changes it.
///
/// An env value or a header value is a literal or a `keychain:<name>`
/// reference (D101). A header value must be a reference, because a header
/// carries a token.
public struct MCPServerEntry: Codable, Equatable, Hashable, Sendable {
    /// How the host reaches a server.
    public enum Transport: Codable, Equatable, Hashable, Sendable {
        /// A subprocess that speaks MCP on stdio. The command is an absolute
        /// path, and `env` adds to the environment of the host.
        case stdio(command: String, args: [String], env: [String: String])

        /// A remote endpoint that speaks MCP over http or https. The
        /// headers carry the authorization.
        case http(url: String, headers: [String: String])

        /// The name of the transport: `stdio` or `http`.
        public var kind: String {
            switch self {
            case .stdio: "stdio"
            case .http: "http"
            }
        }
    }

    /// The name: the id of the server and the noun of its tools.
    public var name: String

    /// How the host reaches the server.
    public var transport: Transport

    /// True when the host connects the server and mounts its tools.
    public var enabled: Bool

    /// The tags of the server, sorted, each one time by its `TagKey`.
    public var tags: [String]

    /// Makes a server entry.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - transport: The transport.
    ///   - enabled: True to connect the server. The default is true.
    ///   - tags: The tags. The entry keeps each tag one time by its `TagKey`,
    ///     with its first spelling, sorted. An empty tag goes. The default is
    ///     none.
    public init(name: String, transport: Transport, enabled: Bool = true, tags: [String] = []) {
        self.name = name
        self.transport = transport
        self.enabled = enabled
        self.tags = Self.normalized(tags)
    }

    /// The keys of the stored form of an entry.
    private enum CodingKeys: String, CodingKey {
        case name, transport, enabled, tags
    }

    /// Reads an entry. An entry that was stored before the tags has none.
    ///
    /// - Parameter decoder: The decoder.
    /// - Throws: A decoding error.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try container.decode(String.self, forKey: .name),
            transport: try container.decode(Transport.self, forKey: .transport),
            enabled: try container.decode(Bool.self, forKey: .enabled),
            tags: try container.decodeIfPresent([String].self, forKey: .tags) ?? [])
    }

    /// The tags of an add or of a full new list of tags, checked as the edit
    /// of the tags checks them (`CatalogTags.edit`), each one time by its
    /// `TagKey`, sorted.
    ///
    /// - Parameter tags: The tags.
    /// - Returns: The tags.
    /// - Throws: `TagEditError` (`INVALID_TAGS`) for an empty tag.
    static func checkedTags(_ tags: [String]) throws(TagEditError) -> [String] {
        normalized(try CatalogTags.edit(add: tags, remove: []).applied(to: []))
    }

    /// Tags with each tag one time by its `TagKey` (`CatalogTags.unique`),
    /// sorted.
    ///
    /// - Parameter tags: The tags.
    /// - Returns: The tags, sorted, with no two of one key and no empty tag.
    static func normalized(_ tags: [String]) -> [String] {
        CatalogTags.unique(tags).sorted()
    }
}

/// The key of one secret of a server: a header name or an env name.
public enum MCPSecretKey: Codable, Equatable, Hashable, Sendable, CustomStringConvertible {
    /// A header of an http server.
    case header(String)

    /// An env variable of a stdio server.
    case env(String)

    /// The prefix of a reference to a secret in the Keychain (D101).
    public static let keychainPrefix = "keychain:"

    /// The words of the key in a text: `header Authorization` or
    /// `env TOKEN`.
    public var description: String {
        switch self {
        case .header(let name): "header \(name)"
        case .env(let name): "env \(name)"
        }
    }

    /// The name of the Keychain item of this key of a server:
    /// `mcp.<server>.header.<name>` or `mcp.<server>.env.<name>`. A host
    /// that stores a secret uses this name, so each host makes the same
    /// reference.
    ///
    /// - Parameter server: The name of the server.
    /// - Returns: The name of the Keychain item.
    public func keychainItemName(server: String) -> String {
        switch self {
        case .header(let name): "mcp.\(server).header.\(name)"
        case .env(let name): "mcp.\(server).env.\(name)"
        }
    }

    /// The reference to the Keychain item of this key of a server:
    /// `keychain:` and ``keychainItemName(server:)``.
    ///
    /// - Parameter server: The name of the server.
    /// - Returns: The reference.
    public func keychainReference(server: String) -> String {
        Self.keychainPrefix + keychainItemName(server: server)
    }

    /// Tells if `value` is a `keychain:<name>` reference with a name.
    ///
    /// - Parameter value: An env value or a header value.
    /// - Returns: True for a reference.
    public static func isReference(_ value: String) -> Bool {
        value.hasPrefix(keychainPrefix) && value.count > keychainPrefix.count
    }
}
