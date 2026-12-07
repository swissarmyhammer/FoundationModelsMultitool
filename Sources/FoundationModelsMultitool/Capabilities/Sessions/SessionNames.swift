// `SessionNames` — the alias tables of the `sessions` tool and of the
// `sessions` GraphQL endpoint (TestudoApp D250).

import FoundationModelsExtras
import Operations

/// The names and the aliases of the `sessions` tool and of the `sessions`
/// endpoint, one table for each noun.
///
/// The package writes each alias one time. The resolver of ``SessionsTool``
/// and the name rules of ``SessionsGraph`` read the same tables, so the tool
/// and the endpoint accept the same names.
///
/// The `parameters` of a table apply to each operation of its noun. An alias
/// that only one operation may take is on that operation
/// (`@OperationParam(aliases:)`), and its table reads it from there into
/// `arguments`. For example, `firstMessage` is only on `add session`: a call
/// with no `op` and only `firstMessage` then fits one operation, and runs it.
///
/// Some parameters have one name in the tool and another name in the
/// endpoint, for example `agent` and `agentId`. Each of the two names is an
/// alias of the other one, so each side accepts the two.
///
/// Each mutation also takes its bare verb, for example `fork` for
/// `forkSession`.
enum SessionNames {
    /// Each table of the package, for the tool and for the endpoint.
    static let tables = [session, message, inbox, share, sharing, externalSession, externalSessionIndex]

    /// The verb aliases that only the tool has.
    ///
    /// `find sessions` is `search sessions` in the tool. In the endpoint,
    /// `findSessions` is `sessions`, because `find` is a general query verb
    /// of the toolkit. No caller may break (D86), so each side keeps its
    /// meaning, and `find` is not in the table of the noun.
    ///
    /// This difference is a decision of the catalog contract. Do not make the
    /// two sides the same: the contract wants the same parameters and the
    /// same parameter aliases on the two sides, but the verb aliases of the
    /// tool and the root field aliases of the endpoint can be different.
    static let toolVerbAliases = ["find": SearchSessions.verb]

    /// The operation of a call with no `op` whose keys fit more than one
    /// operation. The `id` and the `title` fit `rename session` and
    /// `edit session`. Such a call ran `rename session` before `edit session`
    /// came, so it keeps its answer (D86).
    static let defaultOp = RenameSession.opString

    /// The names that code mode takes for a verb of the `sessions` tool: each
    /// verb alias with the noun, for example `tools.sessions.checkSession` for
    /// `tools.sessions.showSession`. An operation that gets a new name thus
    /// keeps its old name in code mode (D86). The name of an operation is never
    /// the alias of another one: `archiveSession` is only `archive session`.
    static let verbSynonyms = SessionsTool.operations.compactMap { operation -> VerbSynonym? in
        let operationNames = SessionsTool.operations.map { OperationVerbTool.verbName(for: $0.opString) }
        let verb = OperationVerbTool.verbName(for: operation.opString)
        let table = tables.first { NameMatcher.hasSameWordsInEitherNumber($0.singular, as: operation.noun) }
        let aliases = (table?.fieldAliases(of: verb, for: operation.definitionType) ?? [])
            .filter { !operationNames.contains($0) }
        guard !aliases.isEmpty else {
            return nil
        }
        return VerbSynonym(
            path: "\(SessionsTool.toolName).\(verb)", verbs: Set(aliases.map(VerbSynonyms.normalized)), binds: true)
    }

    // MARK: - The tables

    /// The table of the noun `session`.
    ///
    /// `archive` is an alias of `remove`, as the catalog contract says. The
    /// operation `archive session` still runs for its own name, because the
    /// words as given win over an alias. The two do the same work.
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
                    "title": ["name"], "query": ["text", "q"], "folder": ["cwd"], "cursor": pageCursorAliases,
                    "anyoneWithLink": ["anyone", "public"], "path": ["file", "fileName"], "replace": ["overwrite"],
                ], uniquingKeysWith: +)
        var table = NounAliasTable(
            singular: "session", plural: "sessions",
            verbs: [
                ListSessions.verb: ["all"], ShowSession.verb: ["get", "check"],
                AddSession.verb: ["create", "new", startVerb], EditSession.verb: ["update", "change"],
                ExportSession.verb: ["save"],
                ForkSession.verb: ["branch"], RemoveSession.verb: ["delete", "rm", "del", ArchiveSession.verb],
                SearchSessions.verb: ["grep"], ShareSession.verb: ["publish"],
            ],
            parameters: parameters,
            arguments: [
                "Query.sessionPage": pageArguments,
                "Query.searchSessions": pageArguments
                    .merging(["session": ["sessionId", "sessionID"]], uniquingKeysWith: +)
                    .merging(
                        NounAliasTable.argumentAliases(of: SearchSessions.self, renaming: ["limit": "first"]),
                        uniquingKeysWith: +),
                "Subscription.changes": ["after": ["since"]],
                "Session.export": parameters,
                "Session.messages": parameters,
                "Mutation.\(SessionsGraphMutation.add.name)": NounAliasTable.argumentAliases(of: AddSession.self),
                "Mutation.\(SessionsGraphMutation.start.name)": NounAliasTable.argumentAliases(of: AddSession.self)
                    .merging(["cwd": ["folder"]], uniquingKeysWith: +),
                "Mutation.\(SessionsGraphMutation.fork.name)": NounAliasTable.argumentAliases(of: ForkSession.self),
            ])
        table.rootFields = [
            "Query": [
                "sessions": table.fieldAliases(of: "sessions", for: ListSessions.self),
                "session": table.fieldAliases(of: "session", for: ShowSession.self),
                "searchSessions": table.fieldAliases(of: "searchSessions", for: SearchSessions.self),
                "sessionPage": ["sessionsPage", "pagedSessions"],
            ],
            "Mutation": mutationFields(of: table),
            "Subscription": ["changes": ["sessionChanges", "sessionsChanges"]],
        ]
        return table
    }()

    /// The table of the noun `message`.
    static let message: NounAliasTable = {
        var table = NounAliasTable(
            singular: "message", plural: "messages",
            parameters: [
                "to": ["address", "target", "recipient"], "message": ["text", "content", "body"],
                "inReplyTo": ["messageId", "replyTo", "id"], "fromSession": ["fromSessionId", "from_session"],
            ])
        table.rootFields = ["Mutation": mutationFields(of: table)]
        return table
    }()

    /// The table of the noun `inbox`. Only the endpoint has the parameter
    /// `sessionId`: the tool reads the inbox of the caller.
    static let inbox = NounAliasTable(
        singular: "inbox", plural: "inboxes", parameters: ["sessionId": ["id", "session"]],
        rootFields: ["Query": ["inbox": []]])

    /// The table of the noun `share`.
    static let share: NounAliasTable = {
        var table = NounAliasTable(
            singular: "share", plural: "shares", verbs: [UpdateShare.verb: ["refresh"]], parameters: sessionKey)
        table.rootFields = ["Mutation": mutationFields(of: table)]
        return table
    }()

    /// The table of the noun `sharing`, which has no plural.
    static let sharing: NounAliasTable = {
        var table = NounAliasTable(singular: "sharing", plural: "sharing", parameters: sessionKey)
        table.rootFields = ["Mutation": mutationFields(of: table)]
        return table
    }()

    /// The table of the noun `externalSession`: a session of another agent
    /// (D212).
    static let externalSession: NounAliasTable = {
        var table = NounAliasTable(
            singular: "externalSession", plural: "externalSessions",
            parameters: externalSource.merging(swapping(["limit": "first"]), uniquingKeysWith: +)
                .merging(entryKey, uniquingKeysWith: +)
                .merging(
                    [
                        "id": ["sourceId", "sourceID"], "folder": ["cwd"], "automated": ["includeAutomated"],
                        "name": ["title"], "fromTurn": ["from_turn", "start"], "turns": ["count"],
                        "cursor": pageCursorAliases,
                    ], uniquingKeysWith: +),
            arguments: ["Query.externalSessions": pageArguments])
        table.rootFields = [
            "Query": [
                "externalSessions": table.fieldAliases(of: "externalSessions", for: ListExternalSessions.self),
                "externalSessionCounts": table.fieldAliases(
                    of: "externalSessionCounts", for: CountExternalSessions.self),
            ],
            "Mutation": mutationFields(of: table),
            "Subscription": ["externalSessionChanges": [], "externalSessionUpdates": []],
        ]
        return table
    }()

    /// The table of the noun `externalSessionIndex` (D212).
    static let externalSessionIndex: NounAliasTable = {
        var table = NounAliasTable(
            singular: "externalSessionIndex", plural: "externalSessionIndexes", parameters: externalSource)
        table.rootFields = ["Mutation": mutationFields(of: table)]
        return table
    }()

    /// The old verb of ``AddSession``. The endpoint keeps the mutation
    /// `startSession` as its own field, because the fields of its input are
    /// different.
    static let startVerb = "start"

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

    /// The cursor of a page of the endpoint.
    private static let pageArguments = ["after": ["cursor"]]

    /// The aliases of the `cursor` of a list of the tool: its name in the
    /// endpoint.
    private static let pageCursorAliases = ["after"]

    /// The aliases of parameters that have one name in the tool and another
    /// name in the endpoint: each name is an alias of the other one.
    ///
    /// - Parameter names: The one name of each parameter, with its other
    ///   name.
    /// - Returns: The aliases of each name.
    private static func swapping(_ names: [String: String]) -> [String: [String]] {
        Dictionary(
            uniqueKeysWithValues: names.flatMap { name, otherName in [(name, [otherName]), (otherName, [name])] })
    }

    // MARK: - The mutations

    /// The mutations of the operations of one noun, each with its aliases:
    /// each verb of the mutation alone, and with the noun.
    ///
    /// A mutation that keeps the old verb of its operation has only that
    /// verb, and the new mutation of the operation does not have it. Thus no
    /// alias names two mutations. For the same reason, an alias that is the
    /// verb of another operation is not a bare verb of the mutation: `update`
    /// is `updateSessionShare`, as before `edit session` came. The name of a
    /// mutation is never the alias of another one: `archiveSession` is its own
    /// field, and not `removeSession`.
    ///
    /// - Parameter table: The table of the noun, with its verbs.
    /// - Returns: The aliases, by the name of the mutation.
    private static func mutationFields(of table: NounAliasTable) -> [String: [String]] {
        let mutations = SessionsGraphMutation.all.filter { mutation in
            NameMatcher.hasSameWords(mutation.operation.noun, as: table.singular)
        }
        let mutationNames = SessionsGraphMutation.all.map(\.name)
        return Dictionary(
            uniqueKeysWithValues: mutations.map { mutation in
                let oldVerbs = mutations.filter { $0.operation == mutation.operation }.compactMap(\.oldVerb)
                let verbs = mutation.oldVerb.map { [$0] }
                    ?? table.verbNames(of: mutation.operation).filter { !oldVerbs.contains($0) }
                let names = verbs.map { verb in OperationVerbTool.verbName(for: "\(verb) \(mutation.operation.noun)") }
                let otherVerbs = SessionsGraphMutation.all.filter { $0.operation != mutation.operation }
                    .map { $0.operation.verb }
                let bareVerbs = verbs.filter { $0 == mutation.operation.verb || !otherVerbs.contains($0) }
                return (mutation.name, bareVerbs + names.filter { !mutationNames.contains($0) })
            })
    }
}
