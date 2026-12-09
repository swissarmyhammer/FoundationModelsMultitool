// `SessionNames` — the alias tables of the `sessions` tool (TestudoApp D250).
// The `sessions` GraphQL endpoint reads no alias: GraphQL is strict (Extras
// SHARED-SURFACES, "GraphQL is strict").

import FoundationModelsExtras
import Operations

/// The names and the aliases of the `sessions` tool, one table for each noun.
///
/// The package writes each alias one time. The resolver of ``SessionsTool``
/// reads the tables.
///
/// The `parameters` of a table apply to each operation of its noun. An alias
/// that only one operation may take is on that operation
/// (`@OperationParam(aliases:)`). For example, `firstMessage` is only on
/// `add session`: a call with no `op` and only `firstMessage` then fits one
/// operation, and runs it.
///
/// Some parameters have one name in the tool and another name in the
/// endpoint, for example `agent` and `agentId`. Each of the two names is an
/// alias of the other one in the tool, so the tool accepts the two.
enum SessionNames {
    /// Each table of the package, for the tool.
    static let tables = [session, trash, message, inbox, share, externalSession, externalSessionIndex]

    /// The operation of a call with no `op` whose keys fit more than one
    /// operation: `edit session`. Such a call with an `id` and a `title` ran
    /// `rename session` before, and `edit session` gives the same answer.
    static let defaultOp = EditSession.opString

    /// The names that code mode takes for a verb of the `sessions` tool: each
    /// verb alias with the noun, for example `tools.sessions.checkSession` for
    /// `tools.sessions.show`. An operation that gets a new name thus keeps its
    /// old name in code mode (D86), for example `tools.sessions.renameSession`
    /// for `tools.sessions.edit`. The name of an operation is never the alias
    /// of another one.
    ///
    /// The long form of a verb, its verb and its noun, for example
    /// `tools.sessions.listSessions` for `tools.sessions.list`, is another
    /// spelling of the name of the verb and no alias (the coordinator,
    /// 2026-12-08). It gets the ordinary unknown-name answer.
    ///
    /// The name of each verb is its model name in the tool
    /// (`ModelOperationName.of(operations:toolNoun:)` of Extras), over the
    /// operations that the tool shows to a model, as
    /// ``OperationVerbTool/modelName(of:in:)`` gives it.
    static let verbSynonyms: [VerbSynonym] = {
        let operations = SessionsTool.operations.filter(\.exposure.includesTool)
        let operationNames = ModelOperationName.of(
            operations: operations.map { ($0.verb, $0.noun) }, toolNoun: SessionsTool.toolName
        ).map(\.snippet)
        return zip(operations, operationNames).compactMap { operation, verb -> VerbSynonym? in
            let table = tables.first { NameMatcher.hasSameWordsInEitherNumber($0.singular, as: operation.noun) }
            let longForm = OperationVerbTool.verbName(for: "\(operation.verb) \(operation.noun)")
            let aliases = (table?.fieldAliases(of: verb, for: operation.definitionType) ?? [])
                .filter { !operationNames.contains($0) && !NameMatcher.hasSameWordsInEitherNumber($0, as: longForm) }
            guard !aliases.isEmpty else {
                return nil
            }
            return VerbSynonym(
                path: "\(SessionsTool.toolName).\(verb)", verbs: VerbSynonyms.names(aliases, without: []),
                binds: true)
        }
    }()

    // MARK: - The tables

    /// The table of the noun `session`.
    ///
    /// A session has the Trash (Extras SHARED-SURFACES, Form 3). The names of
    /// the Trash come from the shared table of Extras (``trashCatalog``):
    /// `remove`, `delete`, `rm` and `del` are aliases of `trash`, and
    /// `untrash` and `putBack` are aliases of `restore`. `rename` is an alias
    /// of `edit`: `rename session` is `edit session` with the same `id` and
    /// `title`.
    static let session: NounAliasTable = {
        let parameters = sessionKey
            .merging(entryKey, uniquingKeysWith: +)
            .merging(
                swapping([
                    "agent": "agentId", "parent": "parentId", "startedBy": "startedById",
                    "thoughts": "includeThoughts", "toolOutput": "includeToolOutput",
                ]), uniquingKeysWith: +)
            .merging(
                [
                    "title": ["name"], "query": ["text", "q"], "folder": ["cwd"],
                    pageCursorParameter.tool: pageCursorAliases,
                    "path": ["file", "fileName"], "replace": ["overwrite"],
                ], uniquingKeysWith: +)
        var table = NounAliasTable(
            singular: "session", plural: "sessions", verbs: sessionVerbs, parameters: parameters)
        // A session keeps its id in the Trash: a restore takes the id, and a
        // session has no trash id.
        table.trashIdentity = trashCatalog.trashIdentity
        // The file of an export takes the names of a path of the files
        // (rule 1 of the catalog contract).
        table.operationParameters = [
            ExportSession.verb: [exportPathParameter: exportPathAliases(besides: parameters)]
        ]
        return table
    }()

    /// The table of the noun `trash`: the operation `empty trash`. Its
    /// parameter `ids` takes the alias `id` of the shared table
    /// ``NounAliasTable/trash`` of Extras, in the tool. A session has no
    /// layer, so the table has no alias of `layer`.
    static let trash: NounAliasTable = {
        let shared = NounAliasTable.trash
        return NounAliasTable(
            singular: shared.singular, plural: shared.plural,
            operationParameters: [EmptyTrash.verb: shared.operationParameters[EmptyTrash.verb] ?? [:]])
    }()

    /// The shared table of Extras of a catalog noun `session` with the Trash,
    /// whose item keeps its id in the Trash. The package reads the names of
    /// the Trash from it, and writes none of them by hand: the aliases of the
    /// verbs `trash` and `restore`, the Trash identity, and the name of the
    /// input of `emptyTrash` (``SessionsGraphMutation/emptyTrash``). It reads
    /// no mutation, so a mutation can read it.
    static let trashCatalog = NounAliasTable.makeCatalog(
        singular: "session", plural: "sessions", trash: true, trashIdentity: .itemID)

    /// The table of the noun `message`. `id` is the key of a message, so it
    /// is no alias of `inReplyTo`. `sessionId` is the session that got the
    /// message, in the operation `read message`.
    static let message = NounAliasTable(
        singular: "message", plural: "messages",
        parameters: [
            "to": ["address", "target", "recipient"], "message": ["text", "content", "body"],
            "inReplyTo": ["messageId", "replyTo"], "sessionId": ["sessionID", "session"],
        ])

    /// The name of the root field that gives one message to a session. The
    /// schema reads the name here, apart from its resolver, so a move of the
    /// field into a group of the catalog changes only this name.
    static let messageField = "message"

    /// The name of the root field that gives the read and unread messages to
    /// a session in pages. The schema, the resolver and the identity of the
    /// cursors read the name here, so a move of the field into a group of the
    /// catalog changes only this name.
    static let messagesField = "messages"

    /// The table of the noun `inbox`. The tool reads the inbox of the caller,
    /// so the table has no parameter.
    static let inbox = NounAliasTable(singular: "inbox", plural: "inboxes")

    /// The table of the noun `share`: the share of a session, whose key is
    /// the id of the session (TestudoApp D250). `refresh` is an alias of
    /// `edit`, because an edit takes a new snapshot. `unshare session` is an
    /// alias of `remove share` in the tool (``opAliases``).
    static let share = NounAliasTable(
        singular: "share", plural: "shares", verbs: shareVerbs,
        parameters: sessionKey.merging(
            [
                "thoughts": ["includeThoughts"], "toolOutput": ["includeToolOutput"],
                "anyoneWithLink": ["anyone", "public"],
            ], uniquingKeysWith: +))

    /// The op of the tool that is an alias of another whole op, because an
    /// alias of its verb alone or of its noun alone would change other
    /// operations: `unshare session` is `remove share`, and `delete session`,
    /// `rm session` and `del session` are `trash session`.
    ///
    /// The resolver of Extras has one verb alias for each word in a tool, and
    /// `delete`, `rm` and `del` are aliases of `remove` for a share. So each
    /// alias of `trash` that the share table also has is here with the noun
    /// `session`.
    static let opAliases: [String: String] = {
        let shareAliases = Set(Self.shareVerbs.values.joined())
        let trashAliases = (sessionVerbs[TrashSession.verb] ?? []).filter(shareAliases.contains)
        return Dictionary(
            uniqueKeysWithValues: [("unshare session", RemoveShare.opString)]
                + trashAliases.map { verb in ("\(verb) \(session.singular)", TrashSession.opString) })
    }()

    /// The table of the noun `externalSession`: a session of another agent
    /// (D212).
    static let externalSession = NounAliasTable(
        singular: "externalSession", plural: "externalSessions",
        parameters: externalSource.merging(swapping(pageSizeNames), uniquingKeysWith: +)
            .merging(entryKey, uniquingKeysWith: +)
            .merging(
                [
                    "id": ["sourceId", "sourceID"], "folder": ["cwd"], "automated": ["includeAutomated"],
                    "name": ["title"], "fromTurn": ["from_turn", "start"], "turns": ["count"],
                    pageCursorParameter.tool: pageCursorAliases,
                ], uniquingKeysWith: +))

    /// The table of the noun `externalSessionIndex` (D212).
    static let externalSessionIndex = NounAliasTable(
        singular: "externalSessionIndex", plural: "externalSessionIndexes", parameters: externalSource)

    /// The universal alias of a search (catalog contract, the user
    /// 2026-12-07: "find needs to be a universal alias for search"): `find
    /// sessions` is the search in the tool. A document of the endpoint
    /// takes the name of the field alone.
    static let findVerb = "find"

    /// The parameter of the file that an export writes.
    private static let exportPathParameter = "path"

    /// The names of a file (``FileNames/fileNameAliases``) that the file of
    /// an export takes: each one that is no parameter of the noun and no
    /// alias that `path` has already. A folder (`dir`, `folder` and the other
    /// names of ``FileNames/folderNameAliases``) is not the file of an
    /// export, so a call with no op and a `dir` does not fit `export
    /// session`.
    ///
    /// - Parameter parameters: The parameters of the noun `session`, with
    ///   their aliases.
    /// - Returns: The names, in the order of the list.
    private static func exportPathAliases(besides parameters: [String: [String]]) -> [String] {
        let taken = Array(parameters.keys) + (parameters[exportPathParameter] ?? [])
        return FileNames.fileNameAliases.filter { alias in
            !taken.contains { NameMatcher.hasSameWords($0, as: alias) }
        }
    }

    /// The old verb of a change of the title: an alias of ``EditSession``.
    static let renameVerb = "rename"

    /// The old verb of ``AddSession``. The endpoint keeps the mutation
    /// `startSession` as its own field, because the fields of its input are
    /// different.
    static let startVerb = "start"

    // MARK: - The verbs

    /// The verb aliases of the noun `session`.
    private static let sessionVerbs = [
        ListSessions.verb: ["all"], ShowSession.verb: ["get", "check"],
        AddSession.verb: ["create", "new", startVerb], EditSession.verb: ["update", "change", renameVerb],
        ExportSession.verb: ["save"],
        ForkSession.verb: ["branch"], TrashSession.verb: trashCatalog.verbs[TrashSession.verb] ?? [],
        RestoreSession.verb: trashCatalog.verbs[RestoreSession.verb] ?? [],
        SearchSessions.verb: ["grep", findVerb], TagSession.verb: ["label"], UntagSession.verb: ["unlabel"],
    ]

    /// The verb aliases of the noun `share`.
    private static let shareVerbs = [
        ShowShare.verb: ["get"], AddShare.verb: ["create", "new"],
        EditShare.verb: ["update", "change", "refresh"], RemoveShare.verb: ["delete", "rm", "del"],
    ]

    // MARK: - The shared parameters

    /// The name of the key of a session.
    static let sessionKeyName = "id"

    /// The aliases of the key of a session. `name` is not one of them: it is
    /// an alias of `title`.
    static let sessionKeyAliases = ["sessionId", "sessionID", "session"]

    /// The key of a session, with its aliases.
    private static let sessionKey = [sessionKeyName: sessionKeyAliases]

    /// The entry id that a read of messages starts at, with the name of the
    /// id in a search hit of the endpoint.
    private static let entryKey = ["entry": ["entryId", "entryID"]]

    /// The agent that an external session comes from.
    private static let externalSource = ["source": ["agent", "from"]]

    /// The name in the tool and the name in the endpoint of the size of a
    /// page.
    private static let pageSizeParameter = (tool: "limit", endpoint: GraphQLPage.firstArgument)

    /// The name in the tool and the name in the endpoint of the cursor of a
    /// page.
    private static let pageCursorParameter = (tool: "cursor", endpoint: GraphQLPage.afterArgument)

    /// The name in the tool, then the name in the endpoint, of the size and
    /// the cursor of a page. The field marks read it too.
    static let pageParameters = [
        pageSizeParameter.tool: pageSizeParameter.endpoint, pageCursorParameter.tool: pageCursorParameter.endpoint,
    ]

    /// The name in the tool, then the name in the endpoint, of the size of a
    /// page.
    private static let pageSizeNames = [pageSizeParameter.tool: pageSizeParameter.endpoint]

    /// The aliases of the `cursor` of a list of the tool: its name in the
    /// endpoint.
    private static let pageCursorAliases = [pageCursorParameter.endpoint]

    /// The aliases of parameters that have one name in the tool and another
    /// name in the endpoint: in the tool, each name is an alias of the other
    /// one.
    ///
    /// - Parameter names: The one name of each parameter, with its other
    ///   name.
    /// - Returns: The aliases of each name.
    private static func swapping(_ names: [String: String]) -> [String: [String]] {
        Dictionary(
            uniqueKeysWithValues: names.flatMap { name, otherName in [(name, [otherName]), (otherName, [name])] })
    }
}

extension SessionsTool: AliasTableOwning {
    /// The tables of the nouns of the tool: ``SessionNames/tables``.
    var aliasTables: [NounAliasTable] {
        SessionNames.tables
    }
}
