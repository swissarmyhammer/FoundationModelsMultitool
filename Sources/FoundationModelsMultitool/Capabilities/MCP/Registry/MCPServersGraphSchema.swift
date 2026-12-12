// The Graphiti schema of the `mcpServers` GraphQL endpoint.

import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL

/// The Graphiti engine of the `mcpServers` endpoint.
struct MCPServersGraphAPI: API {
    /// The schema, built once. The context of a call holds the registry.
    static let builtSchema = Result { try makeSchema() }

    /// The root resolver.
    let resolver = MCPServersGraphResolver()

    /// The schema.
    let schema: Schema<MCPServersGraphResolver, MCPServersGraphContext>

    /// One type of the schema.
    typealias SchemaType = TypeComponent<MCPServersGraphResolver, MCPServersGraphContext>

    /// One root field of the schema.
    typealias SchemaField = FieldComponent<MCPServersGraphResolver, MCPServersGraphContext>

    /// The text of the id of a server.
    private static let idDescription = "The id of the MCP server: its name."

    /// The text of the secret inputs.
    private static let secretDescription =
        "Secret values. Each goes to the Keychain of this Mac, and the server keeps only its keychain: reference. "
        + "Only a person gives them: a call of a model gets \(MCPServersRefusal.Kind.secretValueRefused.code)."

    /// The shape of an env value: a stated exception of the group check. The
    /// tool takes each env value as the text NAME=value, the endpoint as an
    /// object with a name and a value, and the two store the same env.
    private static let envShape = "Each value is an object with a name and a value (the tool takes NAME=value text)."

    /// The text of the `first` argument of a page.
    private static let firstDescription = "The most servers of the page. The default is \(ListPaging.defaultSize)."

    /// The text of the `after` argument of a page.
    private static let afterDescription = "The nextCursor of the page before. None: the first page."

    /// Builds the schema.
    ///
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema() throws -> Schema<MCPServersGraphResolver, MCPServersGraphContext> {
        try SchemaBuilder(MCPServersGraphResolver.self, MCPServersGraphContext.self)
            .addToolkitScalars()
            .addToolkitIDScalar()
            // `SearchRow`, the shared row type of the unified search, for `MCPServerSearchPage`.
            .addUnifiedSearchTypes()
            .addDiagnostics(at: MCPServersGraphResolver.diagnostics)
            .add {
                transportEnum()
                connectionStateEnum()
                settingType()
                connectionType()
                serverType()
                pageType()
                searchItemType()
                searchPageType()
                changeType()
                settingInput()
                addInput()
                updateInput()
                trashInput()
                restoreInput()
                emptyTrashInput()
                emptyTrashPayloadType()
            }
            .addQuery {
                Field(MCPServerList.name, at: MCPServersGraphResolver.mcpServers) {
                    Argument("first", at: \.first).defaultValue(ListPaging.defaultSize)
                        .description(firstDescription)
                    Argument("after", at: \.after).description(afterDescription)
                    Argument(PageList.filterArgument, at: \.filter).description(MCPServerList.filterText)
                }
                .description(
                    "One page of the MCP servers of this Mac that match the filter: the live servers in their "
                        + "stored order, then the Trash, the newest first, which only a filter that names trashed "
                        + "shows. INVALID_CURSOR for a cursor of another filter.")
                Field("mcpServer", at: MCPServersGraphResolver.mcpServer) {
                    Argument("id", at: \.id).description(idDescription)
                }
                .description("One MCP server, or null when no server has the id.")
                Field(MCPServerSearch.name, at: MCPServersGraphResolver.searchMCPServers) {
                    Argument("query", at: \.query)
                        .description(MCPServerSearch.queryText)
                    Argument(PageList.filterArgument, at: \.filter).description(MCPServerSearch.filterText)
                    Argument("first", at: \.first).defaultValue(ListPaging.defaultSize)
                        .description(firstDescription)
                    Argument("after", at: \.after).description(afterDescription)
                }
                .description(
                    "One page of the MCP servers that match a query and a filter, the best match first. "
                        + "INVALID_QUERY for a query or a filter that does not parse, INVALID_CURSOR for a cursor "
                        + "of another query or filter.")
                Field("cursor", at: MCPServersGraphResolver.cursor)
                    .description(GraphQLChangeFeedText.cursor)
            }
            .addMutation {
                Field(MCPServersGraph.addServerMutation, at: MCPServersGraphResolver.addMCPServer) {
                    Argument(MCPServersGraph.mutationInputArgument, at: \.input).description("The new server.")
                }
                .description("Adds one MCP server after the others. Gives the server.")
                Field(MCPServersGraph.updateServerMutation, at: MCPServersGraphResolver.updateMCPServer) {
                    Argument(MCPServersGraph.mutationInputArgument, at: \.input)
                        .description("The server and the fields to change.")
                }
                .description(
                    "Changes the given fields of one MCP server in its place: a rename, the command, the url, the "
                        + "switch and the other fields. A field that is not given does not change. Gives the server.")
                Field("trashMCPServer", at: MCPServersGraphResolver.trashMCPServer) {
                    Argument("input", at: \.input).description("The server to move to the Trash.")
                }
                .description(
                    "Moves one MCP server with all its settings to the Trash. It deletes nothing: restoreMCPServer "
                        + "puts it back. When the host gives its running sessions, each session that runs now "
                        + "disconnects the server at once. Gives the server with its trashID, or NOT_FOUND. A host with "
                        + "no Trash gives "
                        + "\(MCPServersRefusal.Kind.unavailable.code).")
                Field("restoreMCPServer", at: MCPServersGraphResolver.restoreMCPServer) {
                    Argument("input", at: \.input).description("The server to put back.")
                }
                .description(
                    "Puts one MCP server back from the Trash, at its old place in the list or at the end of a "
                        + "shorter list. When the host gives its running sessions, each server that the trash of this "
                        + "record disconnected in a session that runs now makes a new connect when the server is on, "
                        + "and stays disconnected when it is off. Gives the server, or NOT_FOUND, "
                        + "MCP_SERVER_EXISTS when a live server has the "
                        + "id, or \(MCPServersRefusal.Kind.unavailable.code) for a host with no Trash.")
                Field(GraphQLCatalogGroup.Standard.emptyTrash, at: MCPServersGraphResolver.emptyTrash) {
                    Argument("input", at: \.input).description("The records to delete.")
                }
                .description(
                    "Deletes for good the MCP servers in the Trash. It is the only call that deletes a server for "
                        + "good. Gives the count and the trash ids, or NOT_FOUND for an id that is not in the Trash.")
            }
            .addSubscription {
                SubscriptionField(
                    "changes",
                    at: { (entry: KeyedChangeLogEntry<ChangedIDs, String>) in
                        { (_: MCPServersGraphContext, _: MCPServersGraphChangesArguments) async throws -> IDChange in
                            IDChange(entry)
                        }
                    },
                    atSub: MCPServersGraphResolver.changes
                ) {
                    Argument("after", at: \.after)
                        .description("The cursor to resume after, from the cursor query or a change. None: from now.")
                }
                .description(
                    "The changes of the MCP servers after a cursor. A change means: read the server of each id "
                        + "again. You can get a change that your state already has. After a long time you get only "
                        + "the newest change of each id. RESYNC_REQUIRED ends it when the endpoint cannot resume "
                        + "after the cursor, for example a cursor of an earlier run: forget your cursor and your "
                        + "state. " + GraphQLChangeFeedText.order)
            }
            .build()
    }

    // MARK: Enums

    /// The `MCPServerTransport` enum.
    ///
    /// - Returns: The enum.
    private static func transportEnum() -> SchemaType {
        Enum(MCPServersGraphTransport.self, as: "MCPServerTransport") {
            Value(.stdio).description("A program on this Mac that speaks MCP on stdio.")
            Value(.http).description("A remote endpoint that speaks MCP over http or https.")
        }
        .description("How the host reaches an MCP server.")
    }

    /// The `MCPServerConnectionState` enum.
    ///
    /// - Returns: The enum.
    private static func connectionStateEnum() -> SchemaType {
        Enum(MCPServerConnectionState.self, as: "MCPServerConnectionState") {
            Value(.connecting).description("The connect runs.")
            Value(.ready).description("The connection is up, and the session has the tools of the server.")
            Value(.disconnected).description("The host disconnected the server.")
            Value(.faulted).description("The last connect failed. The reason tells why.")
        }
        .description("The state of one live connection of an MCP server.")
    }

    // MARK: Object types

    /// The `MCPServerSetting` type.
    ///
    /// - Returns: The type.
    private static func settingType() -> SchemaType {
        Type(MCPServersGraphSetting.self, as: "MCPServerSetting") {
            Field("name", at: \.name).description("The name of the env variable or the header.")
            Field("value", at: \.value).description("The value. For a secret, its keychain: reference.")
            Field("secret", at: \.secret).description("True when the value is a keychain: reference.")
        }
        .description("One env variable or one header of an MCP server.")
    }

    /// The `MCPServerConnection` type.
    ///
    /// - Returns: The type.
    private static func connectionType() -> SchemaType {
        Type(MCPServersGraphConnection.self, as: "MCPServerConnection") {
            Field("sessionId", at: \.sessionId).description("The session that has the connection.")
            Field("state", at: \.state).description("The state of the connection.")
            Field("reason", at: \.reason).description("The reason of a fault, or null.")
        }
        .description("One live connection of an MCP server in one session.")
    }

    /// The `MCPServer` type.
    ///
    /// - Returns: The type.
    private static func serverType() -> SchemaType {
        Type(MCPServersGraphServer.self, as: "MCPServer") {
            Field("id", at: \.id).description("The id: the name of the server and the noun of its tools.")
            Field("name", at: \.name).description("The name: the same text as the id.")
            Field("enabled", at: \.enabled).description("True when the host connects the server.")
            Field("transport", at: \.transport).description("How the host reaches the server.")
            Field("command", at: \.command).description("The absolute path of the program (STDIO), or null.")
            Field("args", at: \.args).description("The arguments of the program (STDIO).")
            Field("env", at: \.env).description("The env variables of the program (STDIO), sorted by name.")
            Field("url", at: \.url).description("The url of the endpoint (HTTP), or null.")
            Field("headers", at: \.headers).description("The headers of each request (HTTP), sorted by name.")
            Field("tags", at: \.tags).description("The tags of the server, sorted.")
            Field("connections", at: \.connections)
                .description("The live connections of the server, one for each session that has it.")
            Field("diagnostics", at: \.diagnostics).description("Each rule that the stored server breaks.")
            Field("trashID", at: \.trashID)
                .description(
                    "The id of the record in the Trash, or null for a live server. Give it to restoreMCPServer when "
                        + "the Trash has more than one record of the id.")
            Field("trashedAt", at: \.trashedAt)
                .description("The time of the trash in ISO 8601 and UTC, or null for a live server.")
            Field("uncovered", at: \.uncovered)
                .description(
                    "The live server with the same id that shows from a lower layer after a trash. Always null: the "
                        + "servers of a host are one list with no layer.")
        }
        .description("One MCP server of this Mac, live or in the Trash.")
    }

    /// The `MCPServerPage` type.
    ///
    /// - Returns: The type.
    private static func pageType() -> SchemaType {
        Type(MCPServersGraphPage.self, as: "MCPServerPage") {
            Field("items", at: \.items).description("The servers of the page.")
            Field("nextCursor", at: \.nextCursor).description("The cursor of the next page, or null on the last page.")
            Field(GraphQLPage.unknownKeysField, at: \.unknownKeys)
                .description("The keys of the filter that no server has. Show them when the page is empty.")
            Field(GraphQLPage.totalField, at: \.total)
                .description("The count of the servers that match the filter. It is a number on each page.")
        }
        .description("One page of the MCP servers.")
    }

    /// The `MCPServerSearchItem` type.
    ///
    /// - Returns: The type.
    private static func searchItemType() -> SchemaType {
        Type(MCPServersGraphSearchItem.self, as: "MCPServerSearchItem") {
            Field("item", at: \.item).description("The server.")
            Field("snippets", at: \.snippets).description("The parts of the text that match. A server has none.")
        }
        .description("One MCP server of a search.")
    }

    /// The `MCPServerSearchPage` type.
    ///
    /// - Returns: The type.
    private static func searchPageType() -> SchemaType {
        Type(MCPServersGraphSearchPage.self, as: "MCPServerSearchPage") {
            Field("items", at: \.items).description("The servers of the page, the best match first.")
            Field("nextCursor", at: \.nextCursor).description("The cursor of the next page, or null on the last page.")
            Field("unknownKeys", at: \.unknownKeys)
                .description(
                    "The metadata keys of the query or of the filter that no server has. Show them when the page is "
                        + "empty.")
            Field(GraphQLPage.totalField, at: \.total)
                .description("The count of the servers that match the query and the filter.")
            Field("rows", at: \.rows)
                .description("The row of each server of the page in the unified search, in the order of items.")
        }
        .description("One page of a search of the MCP servers.")
    }

    /// The `MCPServerChange` type.
    ///
    /// - Returns: The type.
    private static func changeType() -> SchemaType {
        Type(IDChange.self, as: "MCPServerChange") {
            Field("cursor", at: \.cursor).description("The cursor that resumes the subscription after this change.")
            Field("at", at: \.at).description("The time of the change.")
            Field("added", at: \.added).description("The ids of the new servers: read them.")
            Field("changed", at: \.changed)
                .description("The ids of the servers that changed, also the new id of a rename: read them again.")
            Field("removed", at: \.removed).description("The ids that went away, also the old id of a rename.")
        }
        .description("One change of the MCP servers or of their connections. Each id is the name of a server.")
    }

    // MARK: Input objects

    /// The `MCPServerSettingInput` input object.
    ///
    /// - Returns: The input object.
    private static func settingInput() -> SchemaType {
        Input(MCPServersGraphSettingInput.self, as: "MCPServerSettingInput") {
            InputField("name", at: \.name).description("The name of the env variable or the header.")
            InputField("value", at: \.value).description("The value.")
        }
        .description("One env variable or one header.")
    }

    /// The `AddMCPServerInput` input object.
    ///
    /// - Returns: The input object.
    private static func addInput() -> SchemaType {
        Input(MCPServersGraphAddInput.self, as: "AddMCPServerInput") {
            InputField("id", at: \.id).description(MCPServerRegistry.nameRule)
            InputField("command", at: \.command).description("STDIO: the absolute path of the program.")
            InputField("args", at: \.args).description("STDIO: the arguments of the program.")
            InputField("env", at: \.env)
                .description("STDIO: the plain env values. \(envShape) Give a secret in envSecrets.")
            InputField("url", at: \.url).description("HTTP: the http or https url.")
            InputField("headers", at: \.headers)
                .description(
                    "HTTP: the headers. Each value must be a keychain: reference. Give a token in headerSecrets.")
            InputField(MCPServersGraph.headerSecretsField, at: \.headerSecrets)
                .description("HTTP: \(secretDescription)")
            InputField(MCPServersGraph.envSecretsField, at: \.envSecrets).description("STDIO: \(secretDescription)")
            InputField("enabled", at: \.enabled).defaultValue(true).description("True to connect the server.")
            InputField("tags", at: \.tags).description("The tags of the server.")
        }
        .description("A new MCP server: give a command (STDIO) or a url (HTTP), not both.")
    }

    /// The `UpdateMCPServerInput` input object.
    ///
    /// - Returns: The input object.
    private static func updateInput() -> SchemaType {
        Input(MCPServersGraphUpdateInput.self, as: "UpdateMCPServerInput") {
            InputField("id", at: \.id).description(idDescription)
            InputField("newName", at: \.newName).description("The new name, which is the new id.")
            InputField("command", at: \.command)
                .description("The new program. On an HTTP server, it changes the server to STDIO.")
            InputField("args", at: \.args).description("The new arguments.")
            InputField("env", at: \.env)
                .description("The new plain env values: they replace the whole env. \(envShape)")
            InputField("url", at: \.url).description("The new url. On a STDIO server, it changes the server to HTTP.")
            InputField("headers", at: \.headers).description("The new headers: they replace all headers.")
            InputField(MCPServersGraph.headerSecretsField, at: \.headerSecrets).description(secretDescription)
            InputField(MCPServersGraph.envSecretsField, at: \.envSecrets).description(secretDescription)
            InputField("enabled", at: \.enabled)
                .description(
                    "True turns the server on: the sessions that start after the change have it, and a session "
                        + "that runs now and had it makes a new connect. False turns it off and disconnects it from "
                        + "each session that runs now.")
            InputField("addTags", at: \.addTags)
                .description(
                    "The tags to add. The other tags stay. A tag that the server has, also in another case or with "
                        + "other separators, does not change.")
            InputField("removeTags", at: \.removeTags)
                .description(
                    "The tags to remove. The other tags stay. A tag in the two lists, also in another case or with "
                        + "other separators, is \(CatalogTags.Code.invalidTags).")
        }
        .description("The fields of one MCP server to change. A field that is not given does not change.")
    }

    /// The `TrashMCPServerInput` input object.
    ///
    /// - Returns: The input object.
    private static func trashInput() -> SchemaType {
        Input(MCPServersGraphTrashInput.self, as: "TrashMCPServerInput") {
            InputField("id", at: \.id).description(idDescription)
        }
        .description("The fields of trashMCPServer.")
    }

    /// The `RestoreMCPServerInput` input object.
    ///
    /// - Returns: The input object.
    private static func restoreInput() -> SchemaType {
        Input(MCPServersGraphRestoreInput.self, as: "RestoreMCPServerInput") {
            InputField("id", at: \.id).description(idDescription)
            InputField("trashID", at: \.trashID)
                .description("The record to put back. Omit it for the newest record of the id.")
        }
        .description("The fields of restoreMCPServer.")
    }

    /// The `EmptyTrashMCPServersInput` input object: the name of the shared
    /// rule (`GraphQLCatalogGroupConformance.emptyTrashInputName(of:)`).
    ///
    /// - Returns: The input object.
    private static func emptyTrashInput() -> SchemaType {
        Input(
            MCPServersGraphEmptyTrashInput.self,
            as: GraphQLCatalogGroupConformance.emptyTrashInputName(of: MCPServerNames.server)
        ) {
            InputField("ids", at: \.ids)
                .description(
                    "The records to delete: a server id selects each record of that server, and a trash id selects "
                        + "one record. Omit it for each record.")
        }
        .description("The fields of emptyTrash. The input {} deletes each record of the Trash.")
    }

    /// The `EmptyTrashPayload` type, with the shared name and fields.
    ///
    /// - Returns: The type.
    private static func emptyTrashPayloadType() -> SchemaType {
        Type(MCPServersGraphEmptyTrashPayload.self, as: "EmptyTrashPayload") {
            Field("count", at: \.count).description("The number of the records that the call deleted.")
            Field("ids", at: \.ids).description("The trash id of each record that the call deleted.")
        }
        .description("What emptyTrash deleted for good.")
    }
}
