// The field marks of the `sessions` endpoint (Extras `GraphQLFieldMarks`; card
// 01M9BVKJY9BVE9ERWD154QHXKX): the operation of the `sessions` tool that does
// the work of each root field, and the read of each nested field that gives
// content. The endpoint has no group yet, so the table names each root field
// by its coordinate.
//
// The content of a transcript (`Session.messages` and each other field that
// gives the text of the transcript) runs `read session`, the text of a message
// to a session runs `read inbox`, and the content of the session of another
// agent runs `read external session`. Thus a rule on one of these operations
// stops a read of that content through the endpoint, at each depth of a
// document and in a fragment. The facts of a session (its id, its title, its
// state and its dates) run no read.

import Foundation
import FoundationModelsExtras
import Operations

extension SessionsGraph {
    /// The operations of the `sessions` tool whose work each root field
    /// does, the main operation first, by the coordinate of the field.
    ///
    /// `updateSession` does the work of `edit session`, `tag session` and
    /// `untag session` (its `addTags` and `removeTags`). `updateMessage`
    /// marks messages read, which is the change of `read inbox`: no other
    /// operation of the tool marks a message read. `unreadableFolders` is a
    /// part of the answer of `list sessions`.
    static let rootFieldOperations: [String: [String]] = [
        "Query.sessions": [ListSessions.opString],
        "Query.sessionPage": [ListSessions.opString],
        "Query.pinnedSessions": [ListSessions.opString],
        "Query.recentSessions": [ListSessions.opString],
        "Query.unreadableFolders": [ListSessions.opString],
        "Query.searchSessions": [SearchSessions.opString],
        "Query.session": [ShowSession.opString],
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
    ///   final message, its recap, and the title and the text of a message of
    ///   the transcript, `read session`.
    /// - The text of a message to a session, from `inbox`, `message` and
    ///   `updateMessage`: `read inbox`, the operation that reads the messages
    ///   to a session. `read session` reads the transcript, not the inbox.
    /// - The prompts and the entries of the session of another agent: `read
    ///   external session`.
    ///
    /// The `snippet` of a hit of `searchSessions` is the text of a message
    /// too. The search fields are not in this table: the search of the
    /// sessions marks them.
    static let contentFieldOperations: [String: [String]] = [
        "Session.messages": [ReadSession.opString],
        "Session.export": [ReadSession.opString],
        "Session.lastSummary": [ReadSession.opString],
        "Session.recap": [ReadSession.opString],
        "TranscriptMessage.title": [ReadSession.opString],
        "TranscriptMessage.text": [ReadSession.opString],
        "Message.text": [ReadInbox.opString],
        "ExternalSession.firstPrompt": [ReadExternalSession.opString],
        "ExternalSession.lastPrompt": [ReadExternalSession.opString],
        "ExternalSession.displayText": [ReadExternalSession.opString],
        "ExternalSessionEntry.payload": [ReadExternalSession.opString],
    ]

    /// The root fields that read and run no operation of the tool, each as
    /// `Type.field`: the cursor of the newest change, the feeds, and the
    /// messages to a session. `inbox` and `message` mark no message read, so
    /// they do not do the work of `read inbox`, which does; the text of a
    /// message is the nested field `Message.text`. Each one gets a mark with
    /// no operation.
    static let readFields = [
        "Query.cursor", "Query.inbox", "Query.message", "Subscription.changes",
        "Subscription.externalSessionChanges",
    ]

    /// Makes the operation tool of the `sessions` tool over a directory, so
    /// that the marks read the declarations of its operations. The marks run
    /// no operation.
    ///
    /// - Parameter directory: The directory of the endpoint.
    /// - Returns: The operation tool.
    static func describingTool(of directory: any SessionDirectory) -> OperationTool<SessionsToolContext> {
        do {
            return try SessionsTool.operationTool(context: SessionsToolContext(directory: directory))
        } catch {
            // The operations of the tool are a static list, and the tests of the
            // tool build it: a schema that does not fuse is an error of the code.
            preconditionFailure("The operations of the sessions tool do not fuse into one schema: \(error)")
        }
    }

    /// The marks of the endpoint: the marks of ``rootFieldOperations``, of
    /// ``contentFieldOperations`` and of ``readFields``.
    ///
    /// - Parameter tool: The operation tool of the `sessions` tool.
    /// - Returns: The marks.
    static func marks(tool: any OperationDescribing) -> GraphQLFieldMarks {
        let operations = rootFieldOperations.merging(contentFieldOperations) { root, _ in root }
        return GraphQLFieldMarks(
            GraphQLToolFieldMarks.marks(operations, tool: tool)
                .merging(GraphQLToolFieldMarks.readMarks(of: readFields)) { operation, _ in operation })
    }
}
