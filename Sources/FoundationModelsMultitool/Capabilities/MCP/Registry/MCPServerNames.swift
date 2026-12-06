// `MCPServerNames` — the one alias table of the `mcpServers` tool and of the
// `mcpServers` GraphQL endpoint (TestudoApp D250).

import FoundationModelsExtras

/// The names and the aliases of the `mcpServers` tool and of the `mcpServers`
/// endpoint.
///
/// The resolver of ``MCPServersTool`` and the name rules of
/// ``MCPServersGraph`` read the same table, so the tool and the endpoint
/// accept the same names.
enum MCPServerNames {
    /// The short name of the noun, for one server.
    private static let shortNoun = "server"

    /// The short name of the noun, for all the servers.
    private static let shortPluralNoun = "servers"

    /// The table of the noun `mcpServer`.
    ///
    /// - The verbs are the verbs of the catalog contract, because the tool
    ///   has the same operations.
    /// - `server` is another name of the noun.
    /// - The key of a server is `name`. No parameter has an alias.
    /// - `enable mcp server` and `disable mcp server` give no alias to
    ///   `setMCPServerEnabled`, because that mutation needs the `enabled`
    ///   input also.
    static let server: NounAliasTable = {
        let catalog = NounAliasTable.makeCatalog(singular: "mcpServer", plural: "mcpServers")
        var table = NounAliasTable(
            singular: catalog.singular, plural: catalog.plural, verbs: catalog.verbs, nouns: [shortNoun])
        table.rootFields = [
            "Query": [
                "mcpServers": [shortPluralNoun]
                    + table.fieldAliases(of: "mcpServers", for: ListMCPServers.self, otherNouns: [shortPluralNoun]),
                "mcpServer": [shortNoun]
                    + table.fieldAliases(of: "mcpServer", for: ShowMCPServer.self, otherNouns: [shortNoun]),
            ],
            "Mutation": [
                "addMCPServer": table.fieldAliases(
                    of: "addMCPServer", for: AddMCPServer.self, otherNouns: [shortNoun]),
                "updateMCPServer": table.fieldAliases(
                    of: "updateMCPServer", for: EditMCPServer.self, otherNouns: [shortNoun]),
                "removeMCPServer": table.fieldAliases(
                    of: "removeMCPServer", for: RemoveMCPServer.self, otherNouns: [shortNoun]),
            ],
            "Subscription": ["changes": ["mcpServerChanges"]],
        ]
        return table
    }()

    /// Each table of the noun, for the tool and for the endpoint.
    static let tables = [server]
}
