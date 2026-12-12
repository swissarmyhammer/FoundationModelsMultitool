// The operations of the `mcpServers` tool: the operations of the catalog
// contract for the noun `mcp server` (`list mcp servers`, `show mcp server`,
// `search mcp servers`, `add mcp server`, `edit mcp server`,
// `trash mcp server`, `restore mcp server`, `empty trash`,
// `enable mcp server`, `disable mcp server`, `tag mcp server`,
// `untag mcp server` and `list diagnostics`).
//
// Each answer is plain text, and each refusal is a corrective text. A text
// names an env variable or a header, and never shows its value: a value can
// be a secret.
//
// Each operation that changes a server notes the change for the person after
// the write (D78 (c), `MCPServersToolContext.noteChange(of:as:)`), with the
// kind of the mutation of the `mcpServers` endpoint: `.added`, `.changed`,
// `.turnedOn`, `.turnedOff`, `.movedToTrash`, `.putBack` and
// `.deletedForGood`. The operations do not run the resolvers of the
// endpoint, so each change gives one notice.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

// MARK: - The shared texts

/// The guides of the parameters that more than one operation has.
private enum MCPServersParameterText {
    /// The `id` guide.
    static let id = """
        The name of the MCP server: lower-case letters, digits, - and _. It is the noun of the tools of the server.
        """

    /// The `command` guide of `add mcp server`.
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
        Optional. The new env variables that are not secret, each as NAME=value. They replace the WHOLE env: each \
        old variable that you do not give is removed, also each secret one. To keep a secret variable, name it in \
        secretEnvNames in the same call, and the user gives its value again.
        """

    /// The `url` guide of `add mcp server`.
    static let url = "Optional. The http or https url of a remote MCP server."

    /// The `url` guide of `edit mcp server`.
    static let editedURL = """
        Optional. The new http or https url. On a server with a command, it removes the command, its arguments and \
        its whole env, also the secret variables.
        """

    /// The `secretHeaderNames` guide.
    static let secretHeaderNames = """
        Optional. The NAMES of the headers whose secret value the user must give now, for example Authorization. \
        Never a value: the user types each value outside this conversation.
        """

    /// The `secretEnvNames` guide.
    static let secretEnvNames = """
        Optional. The NAMES of the env variables whose secret value the user must give now, for example API_TOKEN. \
        Never a value: the user types each value outside this conversation.
        """

    /// The `enabled` guide of `add mcp server`.
    static let enabled = "Optional. False to add the server turned off. The default is true."

    /// The `enabled` guide of `edit mcp server`.
    static let editedEnabled = """
        Optional. True turns the server on: the sessions that start after the change have it, and a session that \
        runs now and had it makes a new connect. False turns it off and disconnects it from each session that runs now.
        """

    /// The `addTags` guide of `edit mcp server`.
    static let addTags = """
        Optional. The tags to add. The other tags stay. A tag that the server has, also in another case or with \
        other separators, does not change.
        """

    /// The `removeTags` guide of `edit mcp server`.
    static let removeTags = """
        Optional. The tags to remove. The other tags stay. A tag in addTags and in removeTags, also in another case or \
        with other separators, is refused.
        """

    /// The `tags` guide of `add mcp server`.
    static let tags = "Optional. The tags of the server."

    /// The `limit` guide of a list and of a search.
    static let limit = "Optional. The most servers of the page. The default is \(ListPaging.defaultSize)."

    /// The `cursor` guide of a list and of a search.
    static let cursor = "Optional. The cursor of the next page, from the answer before."
}

// MARK: - Read

/// Lists the MCP servers (`list mcp servers`).
@Generable
@Operation(
    verb: "list", noun: "mcp servers",
    description: """
        List the MCP servers of this Mac that match the filter, a page at a time, with their switch and their \
        connections.
        """,
    isReadOnly: true, exposure: .both)
struct ListMCPServers {
    /// The most servers of the page.
    @Guide(description: MCPServersParameterText.limit)
    var limit: Int?

    /// The cursor of the page.
    @Guide(description: MCPServersParameterText.cursor)
    var cursor: String?

    /// The query that each server must match.
    @Guide(description: MCPServerList.filterText)
    var filter: String?
}

extension ListMCPServers {
    /// Lists one page of the servers that match the filter, with the function
    /// of `Query.mcpServers`.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: One line for each server and the cursor of the next page, the text of no server, the text of no
    ///   match, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            // The page arguments are checked first, as the endpoint does: a wrong cursor is wrong also for no server.
            let page = try MCPServerList.page(
                of: try await context.registry.list(), trashed: try await context.registry.trashed(), filter: filter,
                limit: limit, cursor: cursor)
            let filterText = CatalogListFilter.text(of: filter)
            guard !page.items.isEmpty else {
                guard let filterText else {
                    let add = ModelOperationName.of(
                        verb: AddMCPServer.verb, noun: AddMCPServer.noun, toolNoun: MCPServersTool.toolName)
                    return "This Mac has no MCP server. Add one with \(add.snippet) (op `\(add.op)`)."
                }
                return MCPServersToolText.noMatch(filter: filterText)
            }
            let lines = await MCPServersToolText.lines(of: page.items, in: context.registry)
            return try await MCPServersToolText.fittedPage(
                page, lines: lines, op: Self.opString, filter: filterText)
        }
    }
}

/// Shows one MCP server (`show mcp server`). The shared code of the
/// operation tool runs `list mcp servers` for a call with no `id`.
@Generable
@Operation(
    verb: "show", noun: "mcp server", description: "Show one MCP server and its connections.", isReadOnly: true,
    exposure: .both)
struct ShowMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.id)
    var id: String
}

extension ShowMCPServer {
    /// Shows the server and one line for each live connection.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The server, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            guard let server = try await context.registry.server(named: id) else {
                throw MCPServerRegistryError.unknownServer(id)
            }
            let connections = await context.registry.connections(of: id)
            return ([MCPServersToolText.line(server, connections: connections)]
                + connections.map(MCPServersToolText.connectionLine)).joined(separator: "\n")
        }
    }
}

/// Searches the MCP servers (`search mcp servers`).
@Generable
@Operation(
    verb: "search", noun: "mcp servers",
    description: "Search the MCP servers by their metadata, a page at a time, the best match first.",
    isReadOnly: true, exposure: .both)
struct SearchMCPServers {
    /// The query.
    @Guide(description: MCPServerSearch.queryText)
    var query: String

    /// A query that only tests, or `nil` for none.
    @Guide(description: MCPServerSearch.filterText)
    var filter: String?

    /// The most servers of the page.
    @Guide(description: MCPServersParameterText.limit)
    var limit: Int?

    /// The cursor of the page.
    @Guide(description: MCPServersParameterText.cursor)
    var cursor: String?
}

extension SearchMCPServers {
    /// Searches the servers.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: One line for each server of the page, the cursor of the next page, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let page = try await MCPServerSearch.page(
                in: context.registry, query: query, filter: filter, limit: limit, cursor: cursor)
            let lines = await MCPServersToolText.lines(of: page.items, in: context.registry)
            return try await MCPServersToolText.fittedPage(
                page.entries, lines: lines, op: Self.opString, filter: CatalogListFilter.text(of: filter),
                suffix: MCPServersToolText.unknownKeys(page.unknownKeys))
        }
    }
}

/// Lists the findings of the stored servers (`list diagnostics`).
@Generable
@Operation(
    verb: "list", noun: "diagnostics",
    description: "List each rule that a stored MCP server breaks, also for a server that does not connect, a page at a time.",
    isReadOnly: true, exposure: .both)
struct ListMCPServerDiagnostics {
    /// The most findings of the page. The shared table of the diagnostics
    /// (`NounAliasTable.diagnostics` of Extras) gives its alias `first`.
    @Guide(description: MCPServersParameterText.limit)
    var limit: Int?

    /// The cursor of the page. The shared table of the diagnostics gives its
    /// alias `after`.
    @Guide(description: MCPServersParameterText.cursor)
    var cursor: String?
}

extension ListMCPServerDiagnostics {
    /// Lists one page of the findings, with the pages of `Query.diagnostics`
    /// (`CatalogDiagnostic.page(of:request:)` of Extras).
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: One line for each finding and the cursor of the next page,
    ///   the text of no finding, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let findings = try await context.registry.diagnostics()
            let page = try CatalogDiagnostic.page(of: findings, request: PageRequest(size: limit, cursor: cursor))
            guard !findings.isEmpty else {
                return "No MCP server breaks a rule."
            }
            let lines = page.items.map { finding in
                "- \(finding.id?.text ?? "") \(finding.severity.rawValue) \(finding.code): \(finding.message)"
            }
            return try await MCPServersToolText.fittedPage(page, lines: lines, op: Self.opString, items: "findings")
        }
    }
}

// MARK: - Add and edit

/// Adds one MCP server (`add mcp server`).
///
/// It has each fact (`OperationFact.allCases`), as `edit`, `enable` and
/// `restore mcp server` do: each of these can start a program that the model
/// names, and a program can do each thing (card ^cw9cwjp).
@Generable
@Operation(
    verb: "add", noun: "mcp server",
    description: """
        Add an MCP server, whose program runs or whose url connects in the sessions, after the user approves it. \
        Give a command (a program on this Mac) or a url (a remote server), not both.
        """, facts: OperationFact.allCases, exposure: .both)
struct AddMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.id)
    var id: String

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

    /// False to add the server turned off.
    @Guide(description: MCPServersParameterText.enabled)
    var enabled: Bool?

    /// The tags of the server.
    @Guide(description: MCPServersParameterText.tags)
    var tags: [String]?

    /// The headers that need a secret.
    @Guide(description: MCPServersParameterText.secretHeaderNames)
    var secretHeaderNames: [String]?

    /// The env variables that need a secret.
    @Guide(description: MCPServersParameterText.secretEnvNames)
    var secretEnvNames: [String]?
}

extension AddMCPServer {
    /// Checks the server, asks the user to approve it, asks the user for
    /// each secret, and saves.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The new server, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            var entry = try MCPServersToolText.entry(
                name: id, command: command, args: args, env: env, url: url)
            entry.enabled = enabled ?? true
            entry.tags = try MCPServerEntry.checkedTags(tags ?? [])
            let keys = MCPServersToolText.secretKeys(headers: secretHeaderNames, env: secretEnvNames)
            try await context.registry.validate(try entry.setting(references: entry.schemeReferences(of: keys)))
            try await context.requireApproval(MCPServersToolText.approval(adding: entry))
            let references = try await context.registry.requestSecrets(keys, server: id)
            let added = try await context.registry.add(try entry.setting(references: references))
            context.noteChange(of: added, as: .added)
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
        """, facts: OperationFact.allCases, exposure: .both)
struct EditMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.id)
    var id: String

    /// The new name.
    @Guide(description: "Optional. The new name.")
    @OperationParam(aliases: ["newId"])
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

    /// The new switch.
    @Guide(description: MCPServersParameterText.editedEnabled)
    var enabled: Bool?

    /// The tags to add.
    @Guide(description: MCPServersParameterText.addTags)
    var addTags: [String]?

    /// The tags to remove.
    @Guide(description: MCPServersParameterText.removeTags)
    var removeTags: [String]?

    /// The headers that need a new secret.
    @Guide(description: MCPServersParameterText.secretHeaderNames)
    var secretHeaderNames: [String]?

    /// The env variables that need a new secret.
    @Guide(description: MCPServersParameterText.secretEnvNames)
    var secretEnvNames: [String]?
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
                name: newName, command: command, args: args, env: try env.map(MCPServersToolText.envMap), url: url,
                enabled: enabled, addTags: addTags, removeTags: removeTags)
            let keys = MCPServersToolText.secretKeys(headers: secretHeaderNames, env: secretEnvNames)
            let changed = try await context.registry.changed(named: id, with: update)
            _ = try changed.setting(references: changed.schemeReferences(of: keys))
            if update.changesWhatRuns {
                try await context.requireApproval(MCPServersToolText.approval(changing: id, to: changed))
            }
            let saved = try await context.registry.withSessionsRefreshedOnFailure(of: changed.name) {
                let references = try await context.registry.requestSecrets(keys, server: changed.name)
                return try await context.registry.edit(named: id, with: update, references: references)
            }
            context.noteChange(of: saved.entry, as: update.noticeKind(givesSecrets: !keys.isEmpty))
            let applies = MCPServersToolText.applies(
                enabled: enabled, newSettings: saved.givesNewSettings, in: context.registry)
            return "Changed MCP server \(MCPServersToolText.line(saved.entry))\n\(applies)"
        }
    }
}

// MARK: - The Trash, the switch and the tags

/// Moves one MCP server to the Trash (`trash mcp server`).
@Generable
@Operation(
    verb: "trash", noun: "mcp server",
    description: """
        Move one MCP server with all its settings from this Mac to the Trash. It deletes nothing: restore mcp \
        server puts it back. To keep it in the list, use disable mcp server. When the host gives its running \
        sessions, each session that runs now disconnects the server at once.
        """, facts: [.read, .change, .network], exposure: .both)
struct TrashMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.id)
    var id: String
}

extension TrashMCPServer {
    /// Moves the server to the Trash, at the time of the clock of the
    /// registry.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The name and the trash id of the record, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let record = try await context.registry.trash(named: id, at: context.registry.now())
            context.noteChange(of: record.item, as: .movedToTrash)
            return "Moved MCP server \(record.item.name) to the Trash, trashID \(record.trashID). "
                + "\(RestoreMCPServer.opString) puts it back.\n\(MCPServersToolText.trashApplies(in: context.registry))"
        }
    }
}

/// Puts one MCP server back from the Trash (`restore mcp server`).
@Generable
@Operation(
    verb: "restore", noun: "mcp server",
    description: """
        Put one MCP server back from the Trash, at its old place in the list. Give trashID when the Trash has more \
        than one record of the name. When the host gives its running sessions, each server that the trash of this \
        record disconnected in a session that runs now makes a new connect when the server is on, and stays \
        disconnected when it is off.
        """, facts: OperationFact.allCases, exposure: .both)
struct RestoreMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.id)
    var id: String

    /// The record to put back.
    @Guide(description: "Optional. The trash id of the record to put back. Omit it for the newest record of the name.")
    var trashID: String?
}

extension RestoreMCPServer {
    /// Puts the server back.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The server, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let server = try await context.registry.restore(named: id, trashID: trashID)
            context.noteChange(of: server, as: .putBack)
            return "Put back MCP server \(MCPServersToolText.line(server))\n"
                + MCPServersToolText.restoreApplies(enabled: server.enabled, in: context.registry)
        }
    }
}

/// Deletes records of the Trash of the MCP servers for good (`empty trash`).
@Generable
@Operation(
    verb: "empty", noun: "trash",
    description: """
        Delete for good the MCP servers in the Trash. They cannot come back. Give ids for some records, or omit it \
        for each record.
        """, facts: [.read, .change, .delete], exposure: .both)
struct EmptyMCPServersTrash {
    /// The records to delete, or `nil` for each record.
    @Guide(
        description: """
            Optional. The records to delete: a name selects each record of that server, and a trash id selects one \
            record. Omit it for each record.
            """)
    var ids: [String]?
}

extension EmptyMCPServersTrash {
    /// Deletes the records.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The count and the trash ids of the deleted records, or a
    ///   corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let deleted = try await context.registry.emptyTrash(ids: ids)
            for record in deleted {
                context.noteChange(of: record.item, as: .deletedForGood)
            }
            return MCPServersToolText.emptied(deleted)
        }
    }
}

/// Turns one MCP server on (`enable mcp server`): `edit mcp server` with
/// `enabled` true.
@Generable
@Operation(
    verb: "enable", noun: "mcp server",
    description: """
        Turn on one MCP server, so that later sessions run its program or connect to its url with no new approval. \
        When the host gives its running sessions, a session that runs now and had the server makes a new connect.
        """, facts: OperationFact.allCases, exposure: .both)
struct EnableMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.id)
    var id: String
}

extension EnableMCPServer {
    /// Turns the server on, as an edit with `enabled` true.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The server, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let server = try await context.registry.update(named: id, with: MCPServerUpdate(enabled: true))
            context.noteChange(of: server, as: .turnedOn)
            return "Turned on MCP server \(MCPServersToolText.line(server))\n"
                + MCPServersToolText.applies(enabled: true, in: context.registry)
        }
    }
}

/// Turns one MCP server off (`disable mcp server`): `edit mcp server` with
/// `enabled` false.
@Generable
@Operation(
    verb: "disable", noun: "mcp server",
    description: """
        Turn off and disconnect one MCP server and keep its settings, so that sessions do not have its tools.
        """, facts: [.read, .change, .network], exposure: .both)
struct DisableMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.id)
    var id: String
}

extension DisableMCPServer {
    /// Turns the server off, as an edit with `enabled` false: each running
    /// session disconnects it.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The server, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let server = try await context.registry.update(named: id, with: MCPServerUpdate(enabled: false))
            context.noteChange(of: server, as: .turnedOff)
            return "Turned off MCP server \(MCPServersToolText.line(server))\n"
                + MCPServersToolText.applies(enabled: false, in: context.registry)
        }
    }
}

/// Adds tags to one MCP server (`tag mcp server`).
@Generable
@Operation(
    verb: "tag", noun: "mcp server",
    description: "Add tags to one MCP server. The other tags stay. Gives the tags after the call.",
    facts: [.read, .change], exposure: .both)
struct TagMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.id)
    var id: String

    /// The tags to add.
    @Guide(description: "The tags to add.")
    var tags: [String]
}

extension TagMCPServer {
    /// Adds the tags.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The tags of the server, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let server = try await context.registry.tag(tags, named: id)
            context.noteChange(of: server, as: .changed)
            return MCPServersToolText.tags(of: server)
        }
    }
}

/// Removes tags from one MCP server (`untag mcp server`).
@Generable
@Operation(
    verb: "untag", noun: "mcp server",
    description: "Remove only the named tags from one MCP server. The other tags stay. Gives the tags after the call.",
    facts: [.read, .change], exposure: .both)
struct UntagMCPServer {
    /// The name of the server.
    @Guide(description: MCPServersParameterText.id)
    var id: String

    /// The tags to remove.
    @Guide(description: "The tags to remove. A tag that the server does not have changes nothing.")
    var tags: [String]
}

extension UntagMCPServer {
    /// Removes the tags.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The tags of the server, or a corrective.
    func execute(in context: MCPServersToolContext) async throws -> String {
        await context.answer {
            let server = try await context.registry.untag(tags, named: id)
            context.noteChange(of: server, as: .changed)
            return MCPServersToolText.tags(of: server)
        }
    }
}

// MARK: - Text

/// The texts and the argument readers of the `mcpServers` tool.
enum MCPServersToolText {
    /// When a change other than a switch applies: the host mounts the MCP
    /// servers when a session starts, and the change does not change a
    /// running session.
    static let nextSession = "The change applies to each session that starts after it, not to this session."

    /// What a disable does now: each running session that has the server
    /// disconnects it, and loses its tools at the next message.
    static let disconnectsNow = """
        Each session that runs now disconnects the server, and its tools go away at the next message. A call of one \
        of its tools is refused with \(MCPServerDisabledRefusal.disabledCode).
        """

    /// What a trash does now: each running session that has the server
    /// disconnects it at once, and loses its tools at the next message.
    static let trashDisconnectsNow = """
        Each session that runs now disconnects the server now, and its tools go away at the next message. A call of \
        one of its tools is refused with \(MCPServerDisabledRefusal.trashedCode).
        """

    /// What an enable does: later sessions connect the server, and a running
    /// session that had it connects it again.
    static let connectsAgain = """
        Each session that starts after the change has the server. A session that runs now and had the server makes \
        a new connect; when the connect succeeds, its tools come back at the next message.
        """

    /// What an edit of the settings of a server does now: each running
    /// session that has the server gets the new settings.
    static let newSettingsNow = """
        Each session that starts after the change has the new settings. A session that runs now and had the server \
        gets them too: when the server is on, it makes a new connect with them now; when the server is off, an enable \
        connects it with them.
        """

    /// What an edit of the settings of a server does now on a port that
    /// cannot connect with new settings: each running session that has the
    /// server disconnects it.
    static let newSettingsNextSession = """
        Each session that starts after the change has the new settings. A session that runs now and had the server \
        cannot connect with them: it disconnects the server now, and its tools go away at the next message. A call of \
        one of its tools is refused with \(MCPServerDisabledRefusal.editedCode).
        """

    /// What an enable does on a port that cannot connect with new settings:
    /// a running session connects the server again, unless an edit gave the
    /// server new settings in that session.
    static let connectsAgainUnlessEdited = """
        Each session that starts after the change has the server. A session that runs now and had the server makes \
        a new connect; when the connect succeeds, its tools come back at the next message. A session in which an edit \
        changed the settings of the server does not connect it: the server comes back in a new session.
        """

    /// The text of what a change applies to, after the switch of the change
    /// and the port of the registry.
    ///
    /// - Parameters:
    ///   - enabled: The new switch, or `nil` when the change does not give
    ///     one.
    ///   - newSettings: True when the change gives the server new settings:
    ///     a new transport or a new secret value. The default is false.
    ///   - registry: The registry, whose port tells if a switch changes the
    ///     sessions that run now.
    /// - Returns: ``nextSession`` with no port of live sessions. Else
    ///   ``disconnectsNow`` for false; for a port that connects with new
    ///   settings, ``connectsAgain`` for true and ``newSettingsNow`` for new
    ///   settings with no switch; for a port that cannot,
    ///   ``newSettingsNextSession`` for new settings and
    ///   ``connectsAgainUnlessEdited`` for true. ``nextSession`` else.
    static func applies(enabled: Bool?, newSettings: Bool = false, in registry: MCPServerRegistry) -> String {
        guard registry.hasLiveSessions else {
            return nextSession
        }
        guard enabled != false else {
            return disconnectsNow
        }
        guard registry.connectsWithNewSettings else {
            if newSettings {
                return newSettingsNextSession
            }
            return enabled == true ? connectsAgainUnlessEdited : nextSession
        }
        if enabled == true {
            return connectsAgain
        }
        return newSettings ? newSettingsNow : nextSession
    }

    /// What a restore of a server that is on does now: each server that the
    /// trash of the record disconnected in a running session connects again.
    static let restoreConnectsAgain = """
        Each session that starts after the change has the server. Each server that the trash of this record \
        disconnected in a session that runs now makes a new connect; when the connect succeeds, its tools come back at \
        the next message. A server that another trash disconnected does not change. A server whose secret got a new \
        value while it was in the Trash does not connect in a session that runs now: a call of one of its tools is \
        refused with \(MCPServerDisabledRefusal.editedCode), and a new session has the server.
        """

    /// What a restore of a server that is off does now: each server that the
    /// trash of the record disconnected stays disconnected.
    static let restoreStaysOff = """
        The server is off. Each server that the trash of this record disconnected in a session that runs now stays \
        disconnected, and a call of one of its tools is refused with \(MCPServerDisabledRefusal.disabledCode). A \
        server whose secret got a new value while it was in the Trash is refused with \
        \(MCPServerDisabledRefusal.editedCode): an enable does not connect it in a session that runs now, and a new \
        session has the server.
        """

    /// The text of what a restore applies to, after the switch of the
    /// server and the port of the registry.
    ///
    /// - Parameters:
    ///   - enabled: The switch of the restored server.
    ///   - registry: The registry, whose port tells if a restore changes the
    ///     sessions that run now.
    /// - Returns: ``restoreConnectsAgain`` or ``restoreStaysOff`` with a port
    ///   of live sessions, and ``nextSession`` else.
    static func restoreApplies(enabled: Bool, in registry: MCPServerRegistry) -> String {
        guard registry.hasLiveSessions else {
            return nextSession
        }
        return enabled ? restoreConnectsAgain : restoreStaysOff
    }

    /// The text of what a trash applies to, after the port of the registry.
    ///
    /// - Parameter registry: The registry, whose port tells if a trash
    ///   changes the sessions that run now.
    /// - Returns: ``trashDisconnectsNow`` with a port of live sessions, and
    ///   ``nextSession`` else.
    static func trashApplies(in registry: MCPServerRegistry) -> String {
        registry.hasLiveSessions ? trashDisconnectsNow : nextSession
    }

    /// One line for a server: its name, transport, switch, what runs, its
    /// tags, and the count of its connections by state. It names each env
    /// variable and header, and shows no value.
    ///
    /// - Parameters:
    ///   - server: The server.
    ///   - connections: The live connections of the server. The default has
    ///     none, and the line then names no connection.
    /// - Returns: The line.
    static func line(_ server: MCPServerEntry, connections: [MCPServerConnection] = []) -> String {
        let state = server.enabled ? "on" : "off"
        let tags = server.tags.isEmpty ? "" : "; tags \(server.tags.joined(separator: ", "))"
        let tail = tags + connectionCounts(connections)
        switch server.transport {
        case .stdio(let command, let args, let env):
            let program = ([command] + args).joined(separator: " ")
            return "- \(server.name) (stdio, \(state)): \(program)\(names(" env", env))\(tail)"
        case .http(let url, let headers):
            return "- \(server.name) (http, \(state)): \(url)\(names(" headers", headers))\(tail)"
        }
    }

    /// The lines of the items of a list: a live server with its live
    /// connections, or a record of the Trash with its time and its trash id.
    ///
    /// - Parameters:
    ///   - items: The items.
    ///   - registry: The registry, which gives the connections.
    /// - Returns: The lines.
    static func lines(of items: [MCPServerMetadata], in registry: MCPServerRegistry) async -> [String] {
        var lines: [String] = []
        for item in items {
            guard let trash = item.trash else {
                lines.append(line(item.entry, connections: await registry.connections(of: item.entry.name)))
                continue
            }
            lines.append(line(item.entry) + "; in the Trash since \(trash.trashedAt), trashID \(trash.trashID)")
        }
        return lines
    }

    /// The answer of `empty trash`: the count and the trash ids of the
    /// deleted records.
    ///
    /// - Parameter records: The deleted records.
    /// - Returns: The answer.
    static func emptied(_ records: [TrashedItem<MCPServerEntry>]) -> String {
        guard !records.isEmpty else {
            return "The Trash of the MCP servers had no record to delete. Nothing changed."
        }
        let noun = records.count == 1 ? "record" : "records"
        let ids = records.map(\.trashID).joined(separator: ", ")
        return "Deleted \(records.count) \(noun) of the Trash for good: \(ids)."
    }

    /// The lines of some servers, each with its live connections.
    ///
    /// - Parameters:
    ///   - servers: The servers.
    ///   - registry: The registry, which gives the connections.
    /// - Returns: The lines.
    static func lines(of servers: [MCPServerEntry], in registry: MCPServerRegistry) async -> [String] {
        var lines: [String] = []
        for server in servers {
            lines.append(line(server, connections: await registry.connections(of: server.name)))
        }
        return lines
    }

    /// The count of the connections in each state, or no text for no
    /// connection.
    ///
    /// - Parameter connections: The connections.
    /// - Returns: The text, for example `; sessions 2 ready, 1 faulted`.
    private static func connectionCounts(_ connections: [MCPServerConnection]) -> String {
        guard !connections.isEmpty else {
            return ""
        }
        let counts = MCPServerConnectionState.allCases.compactMap { state in
            let count = connections.filter { MCPServerConnectionState($0.state) == state }.count
            return count == 0 ? nil : "\(count) \(state.word)"
        }
        return "; sessions \(counts.joined(separator: ", "))"
    }

    /// One line for a live connection: its session, its state, and the
    /// reason of a fault.
    ///
    /// - Parameter connection: The connection.
    /// - Returns: The line.
    static func connectionLine(_ connection: MCPServerConnection) -> String {
        let state = MCPServerConnectionState(connection.state)
        let reason = MCPServerConnectionState.reason(of: connection.state).map { ": \($0)" } ?? ""
        return "  - session \(connection.sessionID.ulidString): \(state.word)\(reason)"
    }

    /// The text of a page: its lines, then the call for the next page when
    /// more items exist. The call names the filter of the list, because a
    /// cursor opens only the list of its own filter.
    ///
    /// - Parameters:
    ///   - lines: The lines of the items of the page.
    ///   - nextCursor: The cursor of the next page, or `nil` on the last page.
    ///   - op: The op string of the operation, for the call of the next page.
    ///   - filter: The text of the filter of the list, or `nil` for no filter.
    ///   - items: The word for the items, in the call for the next page.
    /// - Returns: The text.
    static func page(
        _ lines: [String], nextCursor: String?, op: String, filter: String? = nil, items: String = "servers"
    ) -> String {
        let more = nextCursor.map { cursor in [nextPage(op: op, cursor: cursor, filter: filter, items: items)] } ?? []
        return (lines + more).joined(separator: "\n")
    }

    /// The call for the next page.
    ///
    /// - Parameters:
    ///   - op: The op string of the operation.
    ///   - cursor: The cursor of the next page.
    ///   - filter: The text of the filter of the list, or `nil` for no filter.
    ///   - items: The word for the items.
    /// - Returns: The sentence.
    static func nextPage(op: String, cursor: String, filter: String?, items: String = "servers") -> String {
        let filterPart = filter.map { text in "filter \"\(text)\" and " } ?? ""
        return "More \(items): call \(op) again with \(filterPart)the cursor \(cursor)."
    }

    /// The text of a page that fits the room of the call: the first items that
    /// fit, and the call for the next page with the cursor after the last of
    /// them. A page that fits stays whole.
    ///
    /// - Parameters:
    ///   - page: The page of the registry.
    ///   - lines: The lines of the items of the page, in the same order.
    ///   - op: The op string of the operation, for the call of the next page.
    ///   - filter: The text of the filter of the list, or `nil` for no filter.
    ///   - items: The word for the items, in the call for the next page.
    ///   - suffix: The text after the page. The default is none.
    /// - Returns: The text.
    /// - Throws: The error of the token counter of the host.
    static func fittedPage<Item: Sendable>(
        _ page: Page<Item>, lines: [String], op: String, filter: String? = nil, items: String = "servers",
        suffix: String = ""
    ) async throws -> String {
        try await page.fitted(in: ToolContext.current?.modelTextBudget) { shown in
            Self.page(
                Array(lines.prefix(shown.count)), nextCursor: page.cursor(afterShowing: shown.count), op: op,
                filter: filter, items: items) + suffix
        } readingItem: { _ in
            restOfLine
        }
        .text
    }

    /// The sentence that tells how to read the rest of a line that does not
    /// fit alone in the room of the call.
    private static let restOfLine = "The rest of this line does not fit in your context now."

    /// The answer of a list whose filter no server matches.
    ///
    /// - Parameter filter: The filter.
    /// - Returns: The answer.
    static func noMatch(filter: String) -> String {
        "No MCP server matches the filter \(filter)."
    }

    /// The line of the metadata keys of a query that no server has, or no
    /// text.
    ///
    /// - Parameter keys: The keys.
    /// - Returns: The text, with a line break before it.
    static func unknownKeys(_ keys: [String]) -> String {
        keys.isEmpty ? "" : "\nNo MCP server has the keys: \(keys.joined(separator: ", "))."
    }

    /// The answer of `tag mcp server` and `untag mcp server`: the tags of the
    /// server after the call.
    ///
    /// - Parameter server: The server after the call.
    /// - Returns: The answer.
    static func tags(of server: MCPServerEntry) -> String {
        server.tags.isEmpty
            ? "MCP server \(server.name) has no tags."
            : "MCP server \(server.name) has the tags: \(server.tags.joined(separator: ", "))."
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
