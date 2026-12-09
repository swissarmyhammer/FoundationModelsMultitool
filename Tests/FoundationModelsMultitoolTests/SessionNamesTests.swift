// `SessionNamesTests` — the alias tables of the `sessions` tool have each
// alias at each position (TestudoApp D250), and no caller of the tool loses a
// name (D86). The `sessions` GraphQL endpoint reads no alias: GraphQL is
// strict.

import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Tests for the content of ``SessionNames``.
///
/// The tool reads the tables, so each full table is text here: an alias or a
/// position that is only in the tables, or only in this file, is a failure.
@Suite("SessionNamesTests")
struct SessionNamesTests {

    // MARK: - The expected tables

    /// The parameters of the noun `session`.
    private static let sessionParameters = [
        "id": ["sessionId", "sessionID", "session"],
        "agent": ["agentId"],
        "agentId": ["agent"],
        "parent": ["parentId"],
        "parentId": ["parent"],
        "startedBy": ["startedById"],
        "startedById": ["startedBy"],
        "entry": ["entryId", "entryID"],
        "thoughts": ["includeThoughts"],
        "includeThoughts": ["thoughts"],
        "toolOutput": ["includeToolOutput"],
        "includeToolOutput": ["toolOutput"],
        "title": ["name"],
        "query": ["text", "q"],
        "folder": ["cwd"],
        "path": ["file", "fileName"],
        "replace": ["overwrite"],
        "cursor": ["after"],
    ]

    /// The names of a file that the file of an export takes and that its
    /// `path` does not have already. A folder is not the file of an export.
    private static let exportPathAliases = ["filePath", "pathname"]

    /// The table of the noun `session`.
    private static let session = NounAliasTable(
        singular: "session", plural: "sessions",
        verbs: [
            "list": ["all"], "show": ["get", "check"], "add": ["create", "new", "start"],
            "edit": ["update", "change", "rename"], "export": ["save"], "fork": ["branch"],
            "trash": ["remove", "delete", "rm", "del"], "restore": ["untrash", "putBack"],
            "search": ["grep", "find"], "tag": ["label"], "untag": ["unlabel"],
        ],
        parameters: sessionParameters,
        operationParameters: [
            "export": ["path": exportPathAliases]
        ])

    /// The table of the noun `message`.
    private static let message = NounAliasTable(
        singular: "message", plural: "messages",
        parameters: [
            "to": ["address", "target", "recipient"],
            "message": ["text", "content", "body"],
            "inReplyTo": ["messageId", "replyTo"],
            "sessionId": ["sessionID", "session"],
        ])

    /// The table of the noun `externalSession`.
    private static let externalSession = NounAliasTable(
        singular: "externalSession", plural: "externalSessions",
        parameters: [
            "source": ["agent", "from"],
            "limit": ["first"],
            "first": ["limit"],
            "entry": ["entryId", "entryID"],
            "id": ["sourceId", "sourceID"],
            "folder": ["cwd"],
            "automated": ["includeAutomated"],
            "name": ["title"],
            "fromTurn": ["from_turn", "start"],
            "turns": ["count"],
            "cursor": ["after"],
        ])

    /// The table of the noun `trash`: the operation `empty trash`, whose
    /// `ids` takes the alias `id` of the shared table of Extras.
    private static let trash = NounAliasTable(
        singular: "trash", plural: "trash", operationParameters: ["empty": ["ids": ["id"]]])

    /// Each table.
    static let expectedTables = [
        session,
        trash,
        message,
        NounAliasTable(singular: "inbox", plural: "inboxes"),
        NounAliasTable(
            singular: "share", plural: "shares",
            verbs: [
                "show": ["get"], "add": ["create", "new"], "edit": ["update", "change", "refresh"],
                "remove": ["delete", "rm", "del"],
            ],
            parameters: [
                "id": ["sessionId", "sessionID", "session"], "thoughts": ["includeThoughts"],
                "toolOutput": ["includeToolOutput"], "anyoneWithLink": ["anyone", "public"],
            ]),
        externalSession,
        NounAliasTable(
            singular: "externalSessionIndex", plural: "externalSessionIndexes",
            parameters: ["source": ["agent", "from"]]),
    ]

    // MARK: - Tests

    @Test("there is an expected table for each noun")
    func thereIsAnExpectedTableForEachNoun() {
        #expect(SessionNames.tables.map(\.singular) == Self.expectedTables.map(\.singular))
    }

    @Test("a table has each alias at each position, and no other alias", arguments: expectedTables)
    func aTableHasEachAlias(_ expected: NounAliasTable) throws {
        let table = try #require(SessionNames.tables.first { $0.singular == expected.singular })

        #expect(table.plural == expected.plural)
        #expect(table.verbs == expected.verbs)
        #expect(table.nouns == expected.nouns)
        #expect(table.parameters == expected.parameters)
        #expect(table.operationParameters == expected.operationParameters)
    }

    /// The verbs of code mode that a verb alias gives, by the path of the verb
    /// that they call. The long form of a verb, for example `listSessions`
    /// for `list`, is another spelling of its name, and no alias.
    private static let verbSynonyms: [String: Set<String>] = [
        "sessions.list": ["allSessions"],
        "sessions.show": ["getSession", "checkSession"],
        "sessions.add": ["createSession", "newSession", "startSession"],
        "sessions.edit": ["updateSession", "changeSession", "renameSession"],
        "sessions.export": ["saveSession"],
        "sessions.fork": ["branchSession"],
        "sessions.trash": ["removeSession", "deleteSession", "rmSession", "delSession"],
        "sessions.restore": ["untrashSession", "putBackSession"],
        "sessions.search": ["grepSessions", "findSessions"],
        "sessions.tag": ["labelSession"],
        "sessions.untag": ["unlabelSession"],
        "sessions.showShare": ["getShare"],
        "sessions.addShare": ["createShare", "newShare"],
        "sessions.editShare": ["updateShare", "changeShare", "refreshShare"],
        "sessions.removeShare": ["deleteShare", "rmShare", "delShare"],
    ]

    @Test("code mode takes each verb alias with the noun, and no long form of a verb")
    func codeModeTakesEachVerbAlias() {
        let rows = VerbSynonyms.rows.filter { $0.path.hasPrefix("sessions.") }

        #expect(Dictionary(rows.map { ($0.path, $0.verbs) }, uniquingKeysWith: { $0.union($1) }) == Self.verbSynonyms)
        #expect(rows.filter { !$0.binds }.isEmpty)
    }

    @Test("a session keeps its id in the Trash: the table has the Trash identity itemID")
    func aSessionKeepsItsIDInTheTrash() {
        #expect(SessionNames.session.trashIdentity == .itemID)
    }

    @Test("find is the search of the sessions in the tool")
    func findIsTheSearch() {
        #expect(SessionNames.session.verbs["search"] == ["grep", "find"])
    }

    @Test("archive names nothing, rename is an alias of edit, and an operation names itself")
    func noAliasIsTheNameOfAnotherOperation() throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())
        let operations = Set(
            tool.modelOperationDescriptors.map { OperationVerbTool.modelName(of: $0, in: tool).snippet.lowercased() })
        let mutations = Set(SessionsGraphMutation.all.map(\.name))

        #expect(!operations.contains("archivesession") && !mutations.contains("archiveSession"))
        #expect(!operations.contains("renamesession") && !mutations.contains("renameSession"))
        #expect(
            SessionNames.verbSynonyms.filter { !Set($0.verbs.map { $0.lowercased() }).isDisjoint(with: operations) }
                .map(\.path) == [])
    }
}
