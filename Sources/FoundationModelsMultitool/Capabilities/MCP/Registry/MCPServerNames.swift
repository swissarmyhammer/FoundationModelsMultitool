// `MCPServerNames` — the one alias table of the `mcpServers` tool and of the
// `mcpServers` GraphQL endpoint (TestudoApp D250, the catalog contract).

import FoundationModelsExtras
import Operations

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
    /// - The fields of the endpoint write the noun as `MCPServer`, so the
    ///   table names each field so, with the aliases of the contract and of
    ///   each verb of the tool.
    static let server: NounAliasTable = {
        var table = NounAliasTable.makeCatalog(singular: "mcpServer", plural: "mcpServers", trash: true)
        table.nouns = [shortNoun]
        table.parameters = [idParameter: table.parameters[idParameter, default: []] + [shortNoun]]
        let contract = table.rootFields
        let emptyTrash = GraphQLCatalogGroup.Standard.emptyTrash
        let field = { (root: String, name: String, operation: any Operations.OperationDefinition.Type, noun: String) in
            let isSearch = ObjectIdentifier(operation) == ObjectIdentifier(SearchMCPServers.self)
            let bare = root == "Query" && !isSearch ? [noun] : []
            let aliases = Self.aliases(
                of: name, contract: contract[root] ?? [:], in: table, for: operation, noun: noun, bare: bare)
            return (name, aliases)
        }
        table.rootFields = [
            "Query": Dictionary(uniqueKeysWithValues: [
                field("Query", "mcpServers", ListMCPServers.self, shortPluralNoun),
                field("Query", "mcpServer", ShowMCPServer.self, shortNoun),
                field("Query", "searchMCPServers", SearchMCPServers.self, shortPluralNoun),
                ("diagnostics", contract["Query"]?["diagnostics"] ?? []),
                ("cursor", []),
            ]),
            "Mutation": Dictionary(uniqueKeysWithValues: [
                field("Mutation", "addMCPServer", AddMCPServer.self, shortNoun),
                field("Mutation", "updateMCPServer", EditMCPServer.self, shortNoun),
                field("Mutation", "trashMCPServer", TrashMCPServer.self, shortNoun),
                field("Mutation", "restoreMCPServer", RestoreMCPServer.self, shortNoun),
                (emptyTrash, contract["Mutation"]?[emptyTrash] ?? []),
            ]),
            "Subscription": contract["Subscription"] ?? [:],
        ]
        table.arguments = table.arguments.reduce(into: [:]) { arguments, entry in
            arguments[entry.key.replacingOccurrences(of: "searchMcpServers", with: "searchMCPServers")] = entry.value
        }
        // The aliases that only one operation takes, for example `newId` of `newName`, are aliases of the input
        // fields of its mutation too (rule 1 of the catalog contract).
        // The command of a server takes the names of a command of the shell
        // (``ShellNames/commandAliases``), in the add and the edit of the tool
        // and in their mutations (rule 1 of the catalog contract).
        let commandOperations = [
            (AddMCPServer.verb, "Mutation.addMCPServer"), (EditMCPServer.verb, "Mutation.updateMCPServer"),
        ]
        for (verb, coordinate) in commandOperations {
            table.operationParameters[verb, default: [:]][commandParameter] = ShellNames.commandAliases
            table.arguments[coordinate, default: [:]][commandParameter, default: []] += ShellNames.commandAliases
        }
        table.arguments["Mutation.updateMCPServer", default: [:]].merge(
            NounAliasTable.argumentAliases(of: EditMCPServer.self)) { existing, added in existing + added }
        return table
    }()

    /// Each table of the noun, for the tool and for the endpoint.
    static let tables = [server]

    /// The aliases of one root field: the aliases of the contract for the
    /// same words, and each verb of the operation with each name of the noun.
    /// No alias has the same words as the field.
    ///
    /// - Parameters:
    ///   - name: The name of the field, for example `addMCPServer`.
    ///   - contract: The root fields of the contract, by name.
    ///   - table: The table, for the verbs of the operation.
    ///   - operation: The operation of the tool that does the same work.
    ///   - noun: The short name of the noun, in the number of the field.
    ///   - bare: The short name of the noun alone, as an alias of a query
    ///     (`server`, `servers`), or none.
    /// - Returns: The aliases, each one time.
    private static func aliases(
        of name: String, contract: [String: [String]], in table: NounAliasTable,
        for operation: any Operations.OperationDefinition.Type, noun: String, bare: [String]
    ) -> [String] {
        let fromContract = contract.first { key, _ in NameMatcher.hasSameWords(key, as: name) }?.value ?? []
        let all = fromContract + bare + table.fieldAliases(of: name, for: operation, otherNouns: [noun])
        var seen: Set<String> = []
        return all.filter { alias in !NameMatcher.hasSameWords(alias, as: name) && seen.insert(alias).inserted }
    }
}

extension MCPServersTool: AliasTableOwning {
    /// The tables of the nouns of the tool: ``MCPServerNames/tables``.
    var aliasTables: [NounAliasTable] {
        MCPServerNames.tables
    }
}
