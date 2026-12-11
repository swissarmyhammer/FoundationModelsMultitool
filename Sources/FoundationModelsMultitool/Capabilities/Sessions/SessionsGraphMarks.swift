// The field marks of the `sessions` endpoint (Extras `GraphQLFieldMarks`; card
// 01M9BVKJY9BVE9ERWD154QHXKX): the operation of the `sessions` tool that does
// the work of each root field, and the read of each nested field that gives
// content. The table names each root field by its coordinate in the endpoint.
// The group `sessions` (`SessionsGraphGroup.swift`) gives the same marks.
//
// The content of a transcript (`Session.messages` and each other field that
// gives the text of the transcript) runs `read session`, and `read message`
// too when it can hold a message, the text of a message
// to a session runs `read message` and `read session`, and the content of the
// session of another agent runs `read external session`. Thus a rule on one
// of these operations stops a read of that content through the endpoint, at
// each depth of a document and in a fragment. A read of the messages to a
// session runs its operation also with no text: the id, the sender and the
// date of a message are data too. `inbox` and `messages` run `read inbox`,
// and `message` runs `read message`. The answer of a search (its sessions, its
// rows and its counts) tells what a transcript says, so it runs `read session`
// and `read message` too. The facts of a session (its id, its title, its state
// and its dates) run no read of their own when a root field gives the session
// itself. A session that a field gives beside another item (the sender and the
// target of a message, the parent, the starter and the children of a session)
// runs `show session`, and the count of its unread messages runs `read inbox`.
//
// A mutation that returns a session or a share also runs the read of each field
// that it selects (`MutationReturnReads`).
//
// The tool gives the same content as the endpoint, so a call of the tool runs
// the same reads (``SessionsGraph/toolContentFields``): the content decides,
// not the door.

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
    /// `addShare` and `updateShare` give the link of a share, `addShare` also
    /// in its error for a share that exists, so each one runs `show share`
    /// too. The link of a share gives the transcript, so `addShare`, which
    /// makes that link, runs `read session` and `read message` too.
    /// `forkSession` copies the transcript of its source to a new session,
    /// which no rule of the source names, so it runs the same two reads.
    /// `continueExternalSession` copies the session of another agent so too:
    /// `read external session`.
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
        "Mutation.forkSession": [ForkSession.opString, ReadSession.opString, ReadMessage.opString],
        "Mutation.sendMessage": [SendMessage.opString],
        "Mutation.replyMessage": [ReplyMessage.opString],
        "Mutation.updateMessage": [ReadInbox.opString],
        "Mutation.addShare": [
            AddShare.opString, ShowShare.opString, ReadSession.opString, ReadMessage.opString,
        ],
        "Mutation.updateShare": [EditShare.opString, ShowShare.opString],
        "Mutation.removeShare": [RemoveShare.opString],
        "Mutation.continueExternalSession": [ContinueExternalSession.opString, ReadExternalSession.opString],
        "Mutation.rebuildExternalSessionIndex": [RebuildExternalSessionIndex.opString],
        "Subscription.externalSessionUpdates": [ReadExternalSession.opString],
    ]

    /// The operations of a field that gives content of a transcript: `read
    /// session`, and `read message`, because a transcript holds the messages
    /// to and from a session. The content decides, not the field that gives
    /// it (the coordinator).
    private static let transcriptContent = [ReadSession.opString, ReadMessage.opString]

    /// The nested fields that give content, each with the operations that
    /// read that content, by the coordinate of the field.
    ///
    /// - The transcript of a session: its messages, its export, its last
    ///   final message, its recap, the title and the text of a message of the
    ///   transcript, the text and the matched words of a hit of
    ///   `searchSessions`, and the snippet of a row of the unified search,
    ///   which is the text of the best hit: `read session`. The `ranges` of a
    ///   hit are places in the snippet, not text, so they run no read. The
    ///   `matchedKeys` of a hit and of a row are the names of metadata keys,
    ///   not text of the transcript, so they run no read. The transcript, its
    ///   export, the text of a message and the text of a hit run `read
    ///   message` too (``transcriptContent``). The last final message and the
    ///   recap are texts of the agent, so they run `read session` only.
    /// - The answer of `searchSessions`: its items, with their hit counts, its
    ///   rows, its total, its next cursor and its folders. Each of them tells
    ///   if a text is in a transcript.
    /// - The text of a message to a session, from `inbox`, `message`,
    ///   `messages` and `updateMessage`: the GraphQL-only, read-only `read
    ///   message`, because a read of the text marks no message read, and
    ///   `read session`, so that a rule on the read of the sessions stops the
    ///   text too.
    /// - The prompts and the entries of the session of another agent: `read
    ///   external session`. So do its title and the title that an import
    ///   found, which can be the first prompt, and the matches of a search in
    ///   those sessions, which tell what a prompt says.
    static let contentFieldOperations: [String: [String]] = [
        "Session.messages": transcriptContent,
        "Session.export": transcriptContent,
        "Session.lastSummary": [ReadSession.opString],
        "Session.recap": [ReadSession.opString],
        "TranscriptMessage.title": transcriptContent,
        "TranscriptMessage.text": transcriptContent,
        "SessionSearchHit.snippet": transcriptContent,
        "SessionSearchHit.terms": transcriptContent,
        "SearchRow.snippet": transcriptContent,
        "SessionSearchConnection.items": transcriptContent,
        "SessionSearchConnection.rows": transcriptContent,
        "SessionSearchConnection.total": transcriptContent,
        "SessionSearchConnection.nextCursor": transcriptContent,
        "SessionSearchConnection.unavailableFolders": transcriptContent,
        "Message.text": [ReadMessage.opString, ReadSession.opString],
        "ExternalSession.title": [ReadExternalSession.opString],
        "ExternalSession.firstPrompt": [ReadExternalSession.opString],
        "ExternalSession.lastPrompt": [ReadExternalSession.opString],
        "ExternalSession.displayText": [ReadExternalSession.opString],
        "ExternalSessionEntry.payload": [ReadExternalSession.opString],
        "SessionImportProvenance.sourceTitle": [ReadExternalSession.opString],
        "SessionSearchConnection.externalSessions": [ReadExternalSession.opString],
    ]

    /// The fields whose content a call of an operation of the tool gives, by
    /// the op string of the operation: the transcript of `read session`, the
    /// file of `export session`, the snippets and the sessions of other agents
    /// of `search sessions`, the texts and the senders of the messages of
    /// `read inbox`, the recap and the unread count of `show session`, the
    /// recaps of `list sessions`, the titles of `list external sessions`, the
    /// copy that `fork session` and `continue external session` make, and the
    /// link of a share, which gives the transcript, from `add share` and `edit
    /// share`. `add share` thus runs `read session` and `read message`.
    ///
    /// A call of such an operation runs each operation that
    /// ``rootFieldOperations``, ``contentFieldOperations`` or
    /// ``otherReadOperations`` gives for those fields (``contentReads(ofToolOperation:)``), so that this table holds no
    /// second list of reads.
    static let toolContentFields: [String: [String]] = [
        ReadSession.opString: ["Session.messages"],
        ExportSession.opString: ["Session.export"],
        SearchSessions.opString: ["SessionSearchHit.snippet", "SessionSearchConnection.externalSessions"],
        ReadInbox.opString: ["Message.text", "Sender.session"],
        ShowSession.opString: ["Session.recap", "Session.unreadCount"],
        ListSessions.opString: ["Session.recap"],
        ListExternalSessions.opString: ["ExternalSession.title"],
        ForkSession.opString: ["Mutation.forkSession"],
        ContinueExternalSession.opString: ["Mutation.continueExternalSession"],
        AddShare.opString: ["Mutation.addShare"],
        EditShare.opString: ["Mutation.updateShare"],
    ]

    /// The other operations whose content a call of an operation of the tool
    /// gives: the operations of its content fields (``toolContentFields``),
    /// but not the operation of the call, which a check of the host sees as
    /// the call itself.
    ///
    /// - Parameter opString: The op string of the operation of the call.
    /// - Returns: The op strings, each one time, or none for an operation that
    ///   gives no content of another read.
    static func contentReads(ofToolOperation opString: String) -> [String] {
        let reads = (toolContentFields[opString] ?? []).flatMap { field in
            rootFieldOperations[field] ?? contentFieldOperations[field] ?? otherReadOperations[field] ?? []
        }
        return reads.enumerated().filter { index, read in read != opString && !reads[..<index].contains(read) }
            .map(\.element)
    }

    /// The name in the tool, then the name in the endpoint, of each
    /// parameter with another name, by the coordinate of the field.
    /// `startSession` writes the agent and the folder of `add session` as
    /// `agentId` and `cwd`, and the pages of the lists and of the searches
    /// write `limit` and `cursor` as `first` and `after`. A hit of
    /// `searchSessions` and the snippet of a row get the session of the
    /// search, its argument `session`, as the `id` of `read session`. So does
    /// each field of the answer of a search (``searchAnswerParameters``).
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
        "SessionSearchConnection.items": searchAnswerParameters,
        "SessionSearchConnection.rows": searchAnswerParameters,
        "SessionSearchConnection.total": searchAnswerParameters,
        "SessionSearchConnection.nextCursor": searchAnswerParameters,
        "SessionSearchConnection.unavailableFolders": searchAnswerParameters,
    ]

    /// The renamed parameters of a field of the answer of a search: its page,
    /// as `Query.searchSessions` names it, and its session as the `id` of
    /// `read session`.
    private static let searchAnswerParameters = SessionNames.pageParameters.merging(["id": "session"]) { page, _ in page }

    /// The fields that read under the name of an operation and are not its
    /// field, each with that operation, by the coordinate of the field
    /// (``GraphQLToolFieldMarks/addingReads(_:tool:renamedParameters:to:)``).
    ///
    /// - `inbox` and `messages` give the messages to a session: `read inbox`.
    ///   They mark no message read, so they have the fact `read` only. Only
    ///   `updateMessage` does the change of `read inbox`.
    /// - The filter of `messages` reads the text of each message, so a page
    ///   with no text tells what a message says: `read message` too.
    /// - `message` gives one message: `read message`.
    /// - The share of a session, below a session: `show share`, as
    ///   `Query.share`.
    /// - The two feeds of changes give the ids and the facts that the lists
    ///   give: `list sessions` and `list external sessions`.
    /// - The sender and the target of a message, and the parent, the starter
    ///   and the children of a session, give the facts of a session that the
    ///   root field does not name: `show session`.
    /// - The unread count of a session is a count of its inbox: `read inbox`.
    ///   It marks no message read.
    /// - The target of a receipt of a sent message gives the facts of a
    ///   session too: `show session`.
    static let otherReadOperations: [String: [String]] = [
        "Query.inbox": [ReadInbox.opString],
        "Query.message": [ReadMessage.opString],
        "Query.\(SessionNames.messagesField)": [ReadInbox.opString, ReadMessage.opString],
        "Session.share": [ShowShare.opString],
        "Session.parent": [ShowSession.opString],
        "Session.startedBy": [ShowSession.opString],
        "Session.children": [ShowSession.opString],
        "Session.unreadCount": [ReadInbox.opString],
        "Message.to": [ShowSession.opString],
        "Sender.session": [ShowSession.opString],
        "SendReceipt.target": [ShowSession.opString],
        "Subscription.changes": [ListSessions.opString],
        "Subscription.externalSessionChanges": [ListExternalSessions.opString],
    ]

    /// The root fields that give no data, each as `Type.field`: the cursor of
    /// the newest change. Each one gets a mark with no operation.
    static let readFields = ["Query.cursor"]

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
    /// ``rootFieldOperations``, of ``contentFieldOperations``, of
    /// ``otherReadOperations`` and of ``readFields``, and the marks that the
    /// group derives from the operations of the tool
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
        let reads = GraphQLToolFieldMarks.addingReads(
            otherReadOperations, tool: tool, renamedParameters: renamedParameters, to: table)
        return GraphQLFieldMarks(reads.merging(derived) { table, _ in table })
    }
}
