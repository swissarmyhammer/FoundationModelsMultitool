// `MCPServersToolContext+Changes` — the one path of an add and of an edit of an
// MCP server. The `add mcp server` and `edit mcp server` operations and the
// `addMCPServer` and `updateMCPServer` mutations each read their own wire shape,
// resolve it at the edge to an `MCPServerEntry` or an `MCPServerUpdate` and to
// the caller of the change, and call this path: it checks the server, asks the
// user under one rule, and makes the registry call. Thus each caller gets the
// same approval and the same refusals.
//
// The rule is the rule of the notices for the person (D78 (c)): the person
// approves a change of the agent, and the person's own change needs no
// approval.

import Foundation
import FoundationModelsExtras

/// Who makes a change of an MCP server.
enum MCPServerChangeCaller: Sendable {
    /// The agent: an operation of the `mcpServers` tool, or a GraphQL call with no viewer. The user approves an
    /// add, and a change of the transport of a server.
    case agent

    /// The person, through a client of the host: a GraphQL call with a viewer. The change is the person's own
    /// action, so it needs no approval.
    case person

    /// The caller of a GraphQL call.
    ///
    /// - Parameter viewer: The client of the call, or `nil` for the agent.
    init(viewer: GraphQLViewer?) {
        self = viewer == nil ? .agent : .person
    }
}

extension MCPServersToolContext {
    /// Adds a server. An add of the agent waits for the user to approve it; a server that the registry refuses
    /// asks nothing.
    ///
    /// - Parameters:
    ///   - entry: The server.
    ///   - caller: Who adds the server.
    /// - Returns: The server.
    /// - Throws: ``MCPServerRegistryError`` for a server that breaks a rule or that has the name of another server,
    ///   the `MCP_SERVER_CHANGE_DECLINED` ``MCPServersRefusal`` when the user declines, and each error of the
    ///   storage.
    func add(_ entry: MCPServerEntry, by caller: MCPServerChangeCaller) async throws -> MCPServerEntry {
        switch caller {
        case .agent:
            try await registry.add(entry) { entry in
                try await requireApproval(MCPServersToolText.approval(adding: entry))
            }
        case .person:
            try await registry.add(entry)
        }
    }

    /// Changes the given fields of one server. A change of the agent of the transport (the command, the args, the
    /// env, the url or the headers) asks the user first, with the server after the change; a change that the
    /// registry refuses asks nothing.
    ///
    /// - Parameters:
    ///   - name: The name of the server.
    ///   - update: The change.
    ///   - caller: Who changes the server.
    /// - Returns: The server after the change, and whether it has new settings.
    /// - Throws: What ``MCPServerRegistry/update(named:with:)`` throws, the `MCP_SERVER_CHANGE_DECLINED`
    ///   ``MCPServersRefusal`` when the user declines, and
    ///   ``MCPServerRegistryError/changedWhileDeciding(_:)`` when another writer changed the server while the user
    ///   decided.
    func edit(
        named name: String, with update: MCPServerUpdate, by caller: MCPServerChangeCaller
    ) async throws -> MCPServerRegistry.Edit {
        guard case .agent = caller, update.changesTransport else {
            return try await registry.edit(named: name, with: update)
        }
        return try await registry.edit(named: name, with: update) { changed in
            try await requireApproval(MCPServersToolText.approval(changing: name, to: changed))
        }
    }
}

extension MCPServerEntry {
    /// The server of the fields of an add, as each caller gives them: the one rule of the transport of a new
    /// server. A command gives a stdio server with its args and env, and a url gives an http server with its
    /// headers.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - command: The stdio command, or `nil` for an http server.
    ///   - args: The stdio arguments, or `nil` for none.
    ///   - env: The stdio env, or `nil` for none.
    ///   - url: The http url, or `nil` for a stdio server.
    ///   - headers: The http headers, or `nil` for none.
    ///   - enabled: The switch, or `nil` for on.
    ///   - tags: The tags, or `nil` for none.
    /// - Returns: The server.
    /// - Throws: ``MCPServerRegistryError/conflictingTransport(server:)`` for both or neither of a command and a
    ///   url, or for a key of the other transport (headers on a stdio server, args or env on an http server), and
    ///   `TagEditError` (`INVALID_TAGS`) for an empty tag.
    static func requested(
        name: String, command: String?, args: [String]?, env: [String: String]?, url: String?,
        headers: [String: String]?, enabled: Bool?, tags: [String]?
    ) throws -> MCPServerEntry {
        let transport: Transport
        switch (command, url) {
        case (let command?, nil) where headers == nil:
            transport = .stdio(command: command, args: args ?? [], env: env ?? [:])
        case (nil, let url?) where args == nil && env == nil:
            transport = .http(url: url, headers: headers ?? [:])
        default:
            throw MCPServerRegistryError.conflictingTransport(server: name)
        }
        return MCPServerEntry(
            name: name, transport: transport, enabled: enabled ?? true, tags: try checkedTags(tags ?? []))
    }
}
