// The field marks of the `sessions` endpoint (Extras `GraphQLFieldMarks`; card
// 01M9BVKJY9BVE9ERWD154QHXKX): the operation of the `sessions` tool that does
// the work of each root field, and the read of each nested field that gives
// content. The table names each root field by its coordinate in the endpoint.
// The group `sessions` (`SessionsGraphGroup.swift`) gives the same marks.
//
// The content of a transcript (`Session.messages` and each other field that
// gives the text of the transcript) runs `read session`, the text of a message
// to a session runs `read message` and `read session`, and the content of the
// session of another agent runs `read external session`. Thus a rule on one
// of these operations stops a read of that content through the endpoint, at
// each depth of a document and in a fragment. The facts of a session (its id,
// its title, its state and its dates) run no read.

import FoundationModelsExtras

extension SessionsGraph {
    /// The operations of the `sessions` tool whose work each root field
    /// does, the main operation first, by the coordinate of the field.
    ///
    /// `updateSession` does the work of `edit session`, `tag session` and
    /// `untag session` (its `addTags` and `removeTags`); its input selects
    /// one of them (``marks(of:tool:)``). `updateMessage` marks messages
    /// read, which is the change of `read inbox`: no other operation of the
    /// tool marks a message read. `unreadableFolders` is a
    /// part of the answer of `list sessions`. `messages` reads the content of
    /// the messages to a session, and its filter reads their text, so it runs
    /// `read session`, with its `sessionId` as the `id` of that operation.
    static let rootFieldOperations: [String: [String]] = [
        "Query.sessions": [ListSessions.opString],
        "Query.pinnedSessions": [ListSessions.opString],
        "Query.recentSessions": [ListSessions.opString],
        "Query.unreadableFolders": [ListSessions.opString],
        "Query.searchSessions": [SearchSessions.opString],
        "Query.session": [ShowSession.opString],
        "Query.\(SessionNames.messagesField)": [ReadSession.opString],
        "Query.share": [ShowShare.opString],
        "Query.externalSessions": [ListExternalSessions.opString],
        "Query.externalSessionCounts": [CountExternalSessions.opString],
        "Mutation.addSession": [AddSession.opString],
        "Mutation.startSession": [AddSession.opString],
        "Mutation.updateSession": [EditSession.opString, TagSession.opString, UntagSession.opString],
        "Mutation.tagSession": [TagSession.opString],
        "Mutation.untagSession": [UntagSession.opString],
        "Mutation.trashSession": [TrashSession.opString],
        "Mutation.restoreSession": [RestoreSession.opString],
        "Mutation.emptyTrash": [EmptyTrash.opString],
        "Mutation.forkSession": [ForkSession.opString],
        "Mutation.sendMessage": [SendMessage.opString],
        "Mutation.replyMessage": [ReplyMessage.opString],
        "Mutation.updateMessage": [ReadInbox.opString],
        "Mutation.addShare": [AddShare.opString],
        "Mutation.updateShare": [EditShare.opString],
        "Mutation.removeShare": [RemoveShare.opString],
        "Mutation.continueExternalSession": [ContinueExternalSession.opString],
        "Mutation.rebuildExternalSessionIndex": [RebuildExternalSessionIndex.opString],
        "Subscription.externalSessionUpdates": [ReadExternalSession.opString],
    ]

    /// The nested fields that give content, each with the operation that
    /// reads that content, by the coordinate of the field.
    ///
    /// - The transcript of a session: its messages, its export, its last
    ///   final message, its recap, the title and the text of a message of the
    ///   transcript, the text and the matched words of a hit of
    ///   `searchSessions`, and the snippet of a row of the unified search,
    ///   which is the text of the best hit: `read session`. The `ranges` of a
    ///   hit are places in the snippet, not text, so they run no read. The
    ///   `matchedKeys` of a hit and of a row are the names of metadata keys,
    ///   not text of the transcript, so they run no read.
    /// - The text of a message to a session, from `inbox`, `message` and
    ///   `updateMessage`: the GraphQL-only, read-only `read message`, because
    ///   a read of the text marks no message read, and `read session`, so that
    ///   a rule on the read of the sessions stops the text too. `read inbox`
    ///   marks the messages read, so its `change` fact is not true here.
    /// - The prompts and the entries of the session of another agent: `read
    ///   external session`.
    /// - The share of a session, below a session: `show share`, as
    ///   `Query.share`. It reads iCloud, so a rule about the network sees it.
    static let contentFieldOperations: [String: [String]] = [
        "Session.messages": [ReadSession.opString],
        "Session.export": [ReadSession.opString],
        "Session.lastSummary": [ReadSession.opString],
        "Session.recap": [ReadSession.opString],
        "Session.share": [ShowShare.opString],
        "TranscriptMessage.title": [ReadSession.opString],
        "TranscriptMessage.text": [ReadSession.opString],
        "SessionSearchHit.snippet": [ReadSession.opString],
        "SessionSearchHit.terms": [ReadSession.opString],
        "SearchRow.snippet": [ReadSession.opString],
        "Message.text": [ReadMessage.opString, ReadSession.opString],
        "ExternalSession.firstPrompt": [ReadExternalSession.opString],
        "ExternalSession.lastPrompt": [ReadExternalSession.opString],
        "ExternalSession.displayText": [ReadExternalSession.opString],
        "ExternalSessionEntry.payload": [ReadExternalSession.opString],
    ]

    /// The name in the tool, then the name in the endpoint, of each
    /// parameter with another name, by the coordinate of the field.
    /// `startSession` writes the agent and the folder of `add session` as
    /// `agentId` and `cwd`, and the pages of the lists and of the searches
    /// write `limit` and `cursor` as `first` and `after`. A hit of
    /// `searchSessions` and the snippet of a row get the session of the
    /// search, its argument `session`, as the `id` of `read session`.
    static let renamedParameters: [String: [String: String]] = [
        "Mutation.startSession": ["agent": "agentId", "folder": "cwd"],
        "Query.sessions": SessionNames.pageParameters,
        "Query.recentSessions": SessionNames.pageParameters,
        "Query.searchSessions": SessionNames.pageParameters,
        "Query.externalSessions": SessionNames.pageParameters,
        "Query.\(SessionNames.messagesField)": ["id": "sessionId"],
        "SessionSearchHit.snippet": ["id": "session"],
        "SessionSearchHit.terms": ["id": "session"],
        "SearchRow.snippet": ["id": "session"],
    ]

    /// The root fields that read and run no operation of the tool, each as
    /// `Type.field`: the cursor of the newest change, the feeds, and the
    /// messages to a session. `inbox` and `message` mark no message read.
    /// Only `updateMessage` does the work of `read inbox`. The text of a
    /// message is the nested field `Message.text`. Each one gets a mark with
    /// no operation.
    static let readFields = [
        "Query.cursor", "Query.inbox", "Query.message", "Subscription.changes",
        "Subscription.externalSessionChanges",
    ]

    /// The marks of each endpoint and of its group (``marks(of:tool:)``).
    /// The marks read only the static declarations of the operations of the
    /// `sessions` tool and the static shape of the group, so they are the
    /// same for each directory, and the process builds them one time, as it
    /// builds the schema. The build makes the operation tool of the
    /// `sessions` tool over an empty directory in memory
    /// (``SessionsTool/makeOperationTool(context:)``), and no endpoint, so it
    /// starts no change feed. ``SessionsTool/makeOperationTool(context:)``
    /// and ``describedGroup(marks:)`` must never read ``endpointFieldMarks``
    /// or ``fieldMarks``: a read during this build enters the build again and
    /// stops the process.
    static let endpointFieldMarks: GraphQLFieldMarks = {
        let tool = GraphQLToolFieldMarks.describingTool {
            try SessionsTool.makeOperationTool(context: SessionsToolContext(directory: InMemorySessionDirectory()))
        }
        return marks(of: describedGroup(marks: .none), tool: tool)
    }()

    /// The marks of the endpoint and of its group: the marks of
    /// ``rootFieldOperations``, of ``contentFieldOperations`` and of
    /// ``readFields``, and the marks that the group derives from the
    /// operations of the tool
    /// (`GraphQLCatalogGroup.derivedFieldMarks(tool:operations:selections:personOnly:parentOnly:)`)
    /// for each field that the table does not mark. Now the table marks each root
    /// field and each feed, so a derived mark goes only to a field of the
    /// group that comes later. The table wins: it names the renamed
    /// parameters of each field, for example `first` for the `limit` of
    /// `externalSessions`, and a derived mark of a declared field has none.
    /// The table takes the selections of the input of each derived mark
    /// (`GraphQLFieldMark.selections`): one input object of `updateSession`
    /// renames, pins and tags a session, so with only `addTags` it is `tag
    /// session`, with only `removeTags` it is `untag session`, and each other
    /// input gets the whole set (fail closed).
    ///
    /// - Parameters:
    ///   - group: The group of the endpoint with no marks.
    ///   - tool: The operation tool of the `sessions` tool
    ///     (``SessionsTool/makeOperationTool(context:)``).
    /// - Returns: The marks.
    static func marks(of group: GraphQLCatalogGroup, tool: any OperationDescribing) -> GraphQLFieldMarks {
        let operations = rootFieldOperations.merging(contentFieldOperations) { root, _ in root }
        let derived = GraphQLToolFieldMarks.derivedMarks(of: group, tool: tool)
        let selections = derived.compactMapValues { mark in mark.selections.isEmpty ? nil : mark.selections }
        let table = GraphQLToolFieldMarks.marks(
            operations, tool: tool, renamedParameters: renamedParameters, selections: selections
        )
        .merging(GraphQLToolFieldMarks.readMarks(of: readFields)) { operation, _ in operation }
        return GraphQLFieldMarks(table.merging(derived) { table, _ in table })
    }
}
