// `MCPServerNames` — the one alias table of the `mcpServers` tool (TestudoApp
// D250, the catalog contract). The `mcpServers` GraphQL endpoint reads no
// alias: GraphQL is strict (Extras SHARED-SURFACES, "GraphQL is strict").

import FoundationModelsExtras

/// The names and the aliases of the `mcpServers` tool.
///
/// The resolver of ``MCPServersTool`` reads the table. The group
/// `mcpServers` reads the noun for the names of its standard fields.
enum MCPServerNames {
    /// The short name of the noun, for one server.
    private static let shortNoun = "server"

    /// The key of an item of the catalog contract.
    private static let idParameter = "id"

    /// The parameter of the command that starts a server.
    private static let commandParameter = "command"

    /// The table of the noun `mcpServer`.
    ///
    /// - The verbs, the key, the search and the Trash are those of the catalog
    ///   contract (`NounAliasTable.makeCatalog` with `trash: true`), which has
    ///   `find` for `search`, and `remove`, `delete`, `rm` and `del` for
    ///   `trash`. A server
    ///   has no `layer`, `content` and `path`, so the table has no alias of
    ///   them.
    /// - `server` is another name of the noun, and an alias of the key `id`.
    static let server: NounAliasTable = {
        var table = NounAliasTable.makeCatalog(singular: "mcpServer", plural: "mcpServers", trash: true)
        table.nouns = [shortNoun]
        table.parameters = [idParameter: table.parameters[idParameter, default: []] + [shortNoun]]
        // The command of a server takes the names of a command of the shell
        // (``ShellNames/commandAliases``), in the add and the edit of the tool.
        for verb in [AddMCPServer.verb, EditMCPServer.verb] {
            table.operationParameters[verb, default: [:]][commandParameter] = ShellNames.commandAliases
        }
        return table
    }()

    /// Each table of the noun, for the tool.
    static let tables = [server]

    /// The rows of ``VerbSynonyms`` for the verbs of `tools.mcpServers`: the
    /// search, so that `tools.mcpServers.find(...)` runs
    /// `tools.mcpServers.search(...)`, as `find` does on each noun
    /// (``SearchNames``).
    static let verbSynonyms = VerbSynonyms.rows(
        group: MCPServersTool.toolName, table: server,
        toolVerbs: [(SearchMCPServers.verb, SearchMCPServers.verb)], binds: true)
}

extension MCPServersTool: AliasTableOwning {
    /// The tables of the nouns of the tool: ``MCPServerNames/tables``.
    var aliasTables: [NounAliasTable] {
        MCPServerNames.tables
    }
}
