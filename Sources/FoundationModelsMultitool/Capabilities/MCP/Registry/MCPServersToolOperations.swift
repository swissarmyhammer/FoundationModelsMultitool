// The operations of the `mcpServers` tool: `list mcp servers`,
// `show mcp server`, `add mcp server`, `edit mcp server`,
// `remove mcp server`, `enable mcp server` and `disable mcp server`.
//
// Each answer is plain text, and each refusal is a corrective text. A text
// names an env variable or a header, and never shows its value: a value can
// be a secret.

import Foundation
import FoundationModels
import Operations

// MARK: - The shared texts

/// The texts of the parameters of the `mcpServers` tool. Operations with the
/// same rule use one text, so the schema has it one time. A value of
/// `edit mcp server` can remove other values, also the references to secrets,
/// and its text says it.
private enum MCPServersParameterText {
    /// The `name` guide.
    static let name = """
        The name of the MCP server: lower-case letters, digits, - and _. It is the noun of the tools of the server.
        """

    /// The `command` guide.
    static let command = "Optional. The absolute path of the program, for example /opt/homebrew/bin/npx."

    /// The `command` guide of `edit mcp server`.
    static let editedCommand = """
        Optional. The new absolute path of the program. On a server with a url, it removes the url and each header, \
        also the secret ones.
        """

    /// The `args` guide of `add mcp server`.
    static let arguments = "Optional. The arguments of the program."

    /// The `args` guide of `edit mcp server`.
    static let editedArguments = "Optional. The new arguments of the program. They replace all the old arguments."

    /// The `env` guide of `add mcp server`.
    static let env = "Optional. The env variables that are not secret, each as NAME=value."

    /// The `env` guide of `edit mcp server`.
    static let editedEnv = """
        Optional. The new env variables that are not secret, each as NAME=value. They replace the WHOLE env: each old \
        variable that you do not give is removed, also each secret one. To keep a secret variable, name it in \
        secretEnv in the same call, and the user gives its value again.
        """

    /// The `url` guide of `add mcp server`.
    static let url = "Optional. The http or https url of a remote MCP server."

    /// The `url` guide of `edit mcp server`.
    static let editedURL = """
        Optional. The new http or https url. On a server with a command, it removes the command, its arguments and \
        its whole env, also the secret variables.
        """

    /// The `secretHeaders` guide.
    static let secretHeaders = """
        Optional. The names of the headers whose secret the user must give now, for example Authorization.
        """

    /// The `secretEnv` guide.
    static let secretEnv = """
        Optional. The names of the env variables whose secret the user must give now, for example API_TOKEN.
        """
}

// MARK: - Read

/// Lists the MCP servers (`list mcp servers`).
@Generable
@Operation(
    verb: "list", noun: "mcp servers",
    description: "List the MCP servers of this Mac, with their state.",
    isReadOnly: true)
struct ListMCPServers {}

extension ListMCPServers {
    /// Lists the servers.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: One line for each server, or the text of no server.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let servers = try await context.registry.list()
            guard !servers.isEmpty else {
                return "This Mac has no MCP server. Add one with addMcpServer."
            }
            return servers.map(MCPServersToolText.line).joined(separator: "\n")
        }
    }
}

/// Shows one MCP server (`show mcp server`).
@Generable
@Operation(verb: "show", noun: "mcp server", description: "Show one MCP server.", isReadOnly: true)
struct ShowMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.name)
    var name: String
}

extension ShowMCPServer {
    /// Shows the server.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The server, or a corrective for an unknown name.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            guard let server = try await context.registry.server(named: name) else {
                throw MCPServerRegistryError.unknownServer(name)
            }
            return MCPServersToolText.line(server)
        }
    }
}

// MARK: - Add and edit

/// Adds one MCP server (`add mcp server`).
@Generable
@Operation(
    verb: "add", noun: "mcp server",
    description: """
        Add an MCP server, whose program runs or whose url connects in later sessions, after the user approves it. \
        Give a command (a program on this Mac) or a url (a remote server), not both.
        """, facts: [.change, .network])
struct AddMCPServer {
    /// The name of the new server.
    @Guide(description: MCPServersParameterText.name)
    var name: String

    /// The stdio command.
    @Guide(description: MCPServersParameterText.command)
    var command: String?

    /// The stdio arguments.
    @Guide(description: MCPServersParameterText.arguments)
    var args: [String]?

    /// The plain env values.
    @Guide(description: MCPServersParameterText.env)
    var env: [String]?

    /// The http url.
    @Guide(description: MCPServersParameterText.url)
    var url: String?

    /// The headers whose values are secrets.
    @Guide(description: MCPServersParameterText.secretHeaders)
    var secretHeaders: [String]?

    /// The env variables whose values are secrets.
    @Guide(description: MCPServersParameterText.secretEnv)
    var secretEnv: [String]?
}

extension AddMCPServer {
    /// Checks the server, asks the user to approve it, asks the user for
    /// each secret, and adds it.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The new server, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let entry = try MCPServersToolText.entry(name: name, command: command, args: args, env: env, url: url)
            let keys = MCPServersToolText.secretKeys(headers: secretHeaders, env: secretEnv)
            try await context.registry.validate(try entry.setting(references: entry.schemeReferences(of: keys)))
            try await context.requireApproval(MCPServersToolText.approval(adding: entry))
            let references = try await context.registry.requestSecrets(keys, server: name)
            let added = try await context.registry.add(try entry.setting(references: references))
            return "Added MCP server \(MCPServersToolText.line(added))\n\(MCPServersToolText.nextSession)"
        }
    }
}

/// Changes one MCP server (`edit mcp server`).
@Generable
@Operation(
    verb: "edit", noun: "mcp server",
    description: """
        Change the given fields of one MCP server, where a given env replaces the whole old env, and a change \
        between command and url removes the old settings, each with its secrets and with no undo. The other fields \
        stay. A new command, args or url needs the approval of the user.
        """, facts: [.change, .delete, .network])
struct EditMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.name)
    var name: String

    /// The new name.
    @Guide(description: "Optional. The new name.")
    var newName: String?

    /// The new stdio command.
    @Guide(description: MCPServersParameterText.editedCommand)
    var command: String?

    /// The new stdio arguments.
    @Guide(description: MCPServersParameterText.editedArguments)
    var args: [String]?

    /// The new plain env values.
    @Guide(description: MCPServersParameterText.editedEnv)
    var env: [String]?

    /// The new http url.
    @Guide(description: MCPServersParameterText.editedURL)
    var url: String?

    /// The headers that need a new secret.
    @Guide(description: MCPServersParameterText.secretHeaders)
    var secretHeaders: [String]?

    /// The env variables that need a new secret.
    @Guide(description: MCPServersParameterText.secretEnv)
    var secretEnv: [String]?
}

extension EditMCPServer {
    /// Checks the change, asks the user to approve a change of what runs,
    /// asks the user for each secret, and saves.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The server after the change, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let update = MCPServerUpdate(
                name: newName, command: command, args: args, env: try env.map(MCPServersToolText.envMap), url: url)
            let keys = MCPServersToolText.secretKeys(headers: secretHeaders, env: secretEnv)
            let changed = try await context.registry.changed(named: name, with: update)
            _ = try changed.setting(references: changed.schemeReferences(of: keys))
            if update.changesWhatRuns {
                try await context.requireApproval(MCPServersToolText.approval(changing: name, to: changed))
            }
            let references = try await context.registry.requestSecrets(keys, server: changed.name)
            let saved = try await context.registry.update(named: name, with: update, references: references)
            return "Changed MCP server \(MCPServersToolText.line(saved))\n\(MCPServersToolText.nextSession)"
        }
    }
}

// MARK: - Remove and switch

/// Removes one MCP server (`remove mcp server`).
@Generable
@Operation(
    verb: "remove", noun: "mcp server",
    description: """
        Delete one MCP server with all its settings from this Mac, with no undo. To keep the settings, use `disable \
        mcp server`. Sessions that run now do not change.
        """, facts: [.change, .delete])
struct RemoveMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.name)
    var name: String
}

extension RemoveMCPServer {
    /// Removes the server.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The text of the remove, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let removed = try await context.registry.remove(named: name)
            return "Removed MCP server \(removed.name).\n\(MCPServersToolText.nextSession)"
        }
    }
}

/// Turns one MCP server on (`enable mcp server`).
@Generable
@Operation(
    verb: "enable", noun: "mcp server",
    description: """
        Turn on one MCP server, so that later sessions run its program or connect to its url with no new approval.
        """, facts: [.change, .network])
struct EnableMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.name)
    var name: String
}

extension EnableMCPServer {
    /// Turns the server on.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The server, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let server = try await context.registry.setEnabled(true, named: name)
            return "Turned on MCP server \(MCPServersToolText.line(server))\n\(MCPServersToolText.nextSession)"
        }
    }
}

/// Turns one MCP server off (`disable mcp server`).
@Generable
@Operation(
    verb: "disable", noun: "mcp server",
    description: "Turn off one MCP server and keep its settings, so that later sessions do not have its tools.")
struct DisableMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.name)
    var name: String
}

extension DisableMCPServer {
    /// Turns the server off.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The server, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let server = try await context.registry.setEnabled(false, named: name)
            return "Turned off MCP server \(MCPServersToolText.line(server))\n\(MCPServersToolText.nextSession)"
        }
    }
}

// MARK: - Text

/// The texts and the argument readers of the `mcpServers` tool.
enum MCPServersToolText {
    /// When a change applies: the host mounts the MCP servers when a session
    /// starts, and does not change a running session.
    static let nextSession = "The change applies to each session that starts after it, not to this session."

    /// One line for a server: its name, transport, switch, and what runs.
    /// It names each env variable and header, and shows no value.
    ///
    /// - Parameter server: The server.
    /// - Returns: The line.
    static func line(_ server: MCPServerEntry) -> String {
        let state = server.enabled ? "on" : "off"
        switch server.transport {
        case .stdio(let command, let args, let env):
            let program = ([command] + args).joined(separator: " ")
            return "- \(server.name) (stdio, \(state)): \(program)\(names(" env", env))"
        case .http(let url, let headers):
            return "- \(server.name) (http, \(state)): \(url)\(names(" headers", headers))"
        }
    }

    /// The names of the keys of a map, after a label, or no text.
    ///
    /// - Parameters:
    ///   - label: The label.
    ///   - map: The map.
    /// - Returns: The text.
    private static func names(_ label: String, _ map: [String: String]) -> String {
        map.isEmpty ? "" : ";\(label) \(map.keys.sorted().joined(separator: ", "))"
    }

    /// The approval text of a new server.
    ///
    /// - Parameter entry: The server.
    /// - Returns: The text.
    static func approval(adding entry: MCPServerEntry) -> String {
        "The agent wants to add the MCP server \"\(entry.name)\": \(what(entry)). Approve it?"
    }

    /// The approval text of a change of what a server runs.
    ///
    /// - Parameters:
    ///   - name: The name of the server before the change.
    ///   - entry: The server after the change.
    /// - Returns: The text.
    static func approval(changing name: String, to entry: MCPServerEntry) -> String {
        "The agent wants to change the MCP server \"\(name)\" to: \(what(entry)). Approve it?"
    }

    /// What a server runs or reaches, in words.
    ///
    /// - Parameter entry: The server.
    /// - Returns: The words.
    private static func what(_ entry: MCPServerEntry) -> String {
        switch entry.transport {
        case .stdio(let command, let args, _):
            "it runs the program \(([command] + args).joined(separator: " ")) on this Mac"
        case .http(let url, _):
            "it connects to \(url)"
        }
    }

    /// The entry of the arguments of an add.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - command: The stdio command.
    ///   - args: The stdio arguments.
    ///   - env: The plain env values, each as `NAME=value`.
    ///   - url: The http url.
    /// - Returns: The entry.
    /// - Throws: ``MCPServerRegistryError/conflictingTransport(server:)``
    ///   for both or neither of a command and a url, and
    ///   ``MCPServersToolRefusal`` for an env value with no `=`.
    static func entry(
        name: String, command: String?, args: [String]?, env: [String]?, url: String?
    ) throws -> MCPServerEntry {
        switch (command, url) {
        case (let command?, nil):
            return MCPServerEntry(
                name: name, transport: .stdio(command: command, args: args ?? [], env: try envMap(env ?? [])))
        case (nil, let url?) where args == nil && env == nil:
            return MCPServerEntry(name: name, transport: .http(url: url, headers: [:]))
        default:
            throw MCPServerRegistryError.conflictingTransport(server: name)
        }
    }

    /// The map of env values written as `NAME=value`.
    ///
    /// - Parameter pairs: The values.
    /// - Returns: The map.
    /// - Throws: ``MCPServersToolRefusal`` for a value with no `=` or no
    ///   name.
    static func envMap(_ pairs: [String]) throws -> [String: String] {
        var map: [String: String] = [:]
        for pair in pairs {
            guard let separator = pair.firstIndex(of: "="), separator != pair.startIndex else {
                throw MCPServersToolRefusal(text: "Write each env variable as NAME=value. Nothing changed.")
            }
            map[String(pair[..<separator])] = String(pair[pair.index(after: separator)...])
        }
        return map
    }

    /// The secret keys of the names that the model gave.
    ///
    /// - Parameters:
    ///   - headers: The header names.
    ///   - env: The env names.
    /// - Returns: The keys, the headers first.
    static func secretKeys(headers: [String]?, env: [String]?) -> [MCPSecretKey] {
        (headers ?? []).map(MCPSecretKey.header) + (env ?? []).map(MCPSecretKey.env)
    }
}
