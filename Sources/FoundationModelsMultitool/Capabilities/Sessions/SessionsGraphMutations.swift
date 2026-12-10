// The mutations of the `sessions` GraphQL endpoint (MT-10, EXTRAS-9 rule 7):
// `addSession`, `startSession`, `updateSession`, `tagSession`, `untagSession`,
// `forkSession`, `sendMessage`, `replyMessage` and `updateMessage`. A change of
// the title and of the pin is a field of `updateSession` (TestudoApp D250).
// The Trash mutations `trashSession`, `restoreSession` and `emptyTrash` are in
// `SessionsGraphTrash.swift`. The share mutations
// `addShare`, `updateShare` and `removeShare` are in
// `SessionsGraphShare.swift`, and the `continueExternalSession` and
// `rebuildExternalSessionIndex` mutations are in
// `SessionsGraphExternal.swift`.
//
// Each mutation has the name of a tool op of the `sessions` tool, its verb
// and its noun in camel case, or the name of the catalog contract (`updateSession` for
// `editSession`, `updateShare` for `editShare`), and calls the work of that op in
// ``SessionsToolContext``:
// the op and the mutation change the directory the same way, and refuse a
// call with the same corrective (session.md section 11.4). The `id` of each
// change of one session reads `<id>`, `@<id>`, `<short id>`, `@<short id>`
// and `@<slug>` with the reader of its tool op (D200 (e)). A ``SessionsRefusal``
// is a coded error with that corrective; an id that the directory does not
// hold is the `NOT_FOUND` of the toolkit.
//
// Who acts (section 11.3): a client acts as its user, `user(clientID)`, and a
// call with no viewer acts as the agent of the caller session, as the tool
// does. There is one kind of connection: a client with a valid token has full
// access, so each client makes each change.

import Foundation
import FoundationModelsExtras
import GraphQL
import Graphiti
import Operations
import ULID

// MARK: - Names

/// One mutation of the endpoint: the verb and the noun of its work, and the
/// tool op whose rules it shares. A mutation whose work no tool op has, as
/// `updateMessage`, has only the verb and the noun.
///
/// The name of the mutation is the verb and the noun of the op in camel case
/// (`addSession`), or a name of the form
/// `verbNoun` that a mutation gives in its place. A mutation and the fields of
/// its input object have one name each: a document is strict.
struct SessionsGraphMutation: Sendable {
    /// The end of the name of the input object of a mutation.
    private static let inputSuffix = "Input"

    /// `addSession`.
    static let add = Self(AddSession.self)

    /// `startSession`: the old mutation of ``add``. Its input has the fields
    /// `agentId` and `cwd`, so it is not an alias (D86).
    static let start = Self(AddSession.self, oldVerb: SessionNames.startVerb)

    /// `updateSession`: the catalog contract gives this name to the mutation
    /// of `edit session`.
    static let edit = Self(EditSession.self, named: "updateSession")

    /// `tagSession`.
    static let tag = Self(TagSession.self)

    /// `untagSession`.
    static let untag = Self(UntagSession.self)

    /// `trashSession`: the move of a session to the Trash.
    static let trash = Self(TrashSession.self)

    /// `restoreSession`: the restore of a session from the Trash.
    static let restore = Self(RestoreSession.self)

    /// `emptyTrash`: the one delete of a session. Its input has the name of
    /// the shared rule (`GraphQLCatalogGroupConformance.emptyTrashInputName(of:)`),
    /// `EmptyTrashSessionsInput`. The name comes from
    /// ``SessionNames/trashCatalog``, not from ``SessionNames/session``: the
    /// table `session` reads ``all``, and a read of it here enters the build
    /// of this mutation again and stops the process.
    static let emptyTrash = Self(
        EmptyTrash.self,
        inputNamed: GraphQLCatalogGroupConformance.emptyTrashInputName(of: SessionNames.trashCatalog))

    /// `forkSession` (D205).
    static let fork = Self(ForkSession.self)

    /// `sendMessage`: its input has the source session, which the op does
    /// not have (D199 (f)).
    static let send = Self(SendMessage.self)

    /// `replyMessage`.
    static let reply = Self(ReplyMessage.self)

    /// `updateMessage`: the catalog contract gives this name to the mark of a
    /// message. No tool op has this work: a mark as read is only in the
    /// endpoint (the user, 2026-12-08).
    static let updateMessage = Self(verb: "edit", noun: "message", named: "updateMessage")

    /// `addShare` (D208 (k), TestudoApp D250).
    static let addShare = Self(AddShare.self)

    /// `updateShare`: the catalog contract gives this name to the mutation of
    /// `edit share`.
    static let updateShare = Self(EditShare.self, named: "updateShare")

    /// `removeShare`.
    static let removeShare = Self(RemoveShare.self)

    /// `continueExternalSession` (D212).
    static let continueExternalSession = Self(ContinueExternalSession.self)

    /// `rebuildExternalSessionIndex` (D212).
    static let rebuildExternalIndex = Self(RebuildExternalSessionIndex.self)

    /// Each mutation of the endpoint.
    static let all = [
        add, start, edit, tag, untag, trash, restore, emptyTrash, fork, send, reply, updateMessage,
        addShare, updateShare, removeShare, continueExternalSession, rebuildExternalIndex,
    ]

    /// The verb of the work of the mutation, for example `edit`.
    let verb: String

    /// The noun of the work of the mutation, for example `session`.
    let noun: String

    /// The op string of the tool op whose rules the mutation shares, or `nil`
    /// for a mutation whose work no tool op has.
    let toolOpString: String?

    /// The name of the mutation: the verb and the noun of the op in camel
    /// case, or the name that the mutation gives in its place.
    let name: String

    /// The old verb of the op that the mutation keeps in its name, or `nil`
    /// for a mutation with the verb of the op.
    let oldVerb: String?

    /// The name of the input object of the mutation, for example
    /// `AddSessionInput`.
    let inputName: String

    /// Makes a mutation of a tool op.
    ///
    /// - Parameters:
    ///   - operation: The tool op.
    ///   - name: The name of the mutation, or `nil` for the verb and the
    ///     noun of the op in camel case.
    ///   - inputName: The name of the input object, or `nil` for the name of
    ///     the mutation with an upper-case first letter and `Input`.
    private init(
        _ operation: any Operations.OperationDefinition.Type, named name: String? = nil,
        inputNamed inputName: String? = nil
    ) {
        verb = operation.verb
        noun = operation.noun
        toolOpString = operation.opString
        self.name = name ?? OperationVerbTool.verbName(for: operation.opString)
        oldVerb = nil
        self.inputName = inputName ?? Self.inputName(of: self.name)
    }

    /// Makes a mutation whose work no tool op has.
    ///
    /// - Parameters:
    ///   - verb: The verb of the work.
    ///   - noun: The noun of the work.
    ///   - name: The name of the mutation.
    private init(verb: String, noun: String, named name: String) {
        self.verb = verb
        self.noun = noun
        toolOpString = nil
        self.name = name
        oldVerb = nil
        inputName = Self.inputName(of: name)
    }

    /// Makes a mutation that keeps the old verb of a tool op.
    ///
    /// - Parameters:
    ///   - operation: The tool op.
    ///   - oldVerb: The old verb.
    private init(_ operation: any Operations.OperationDefinition.Type, oldVerb: String) {
        verb = operation.verb
        noun = operation.noun
        toolOpString = operation.opString
        name = OperationVerbTool.verbName(for: "\(oldVerb) \(operation.noun)")
        self.oldVerb = oldVerb
        inputName = Self.inputName(of: name)
    }

    /// Gives the usual name of the input object of a mutation: the name of
    /// the mutation with an upper-case first letter and `Input`.
    ///
    /// - Parameter name: The name of the mutation, for example `addSession`.
    /// - Returns: The name of the input object, for example `AddSessionInput`.
    private static func inputName(of name: String) -> String {
        name.prefix(1).uppercased() + name.dropFirst() + inputSuffix
    }
}

// MARK: - Text

/// The correctives of the rules that only the endpoint has.
enum SessionsGraphText {
    /// The corrective of a call of the agent whose `fromSession` is not its
    /// caller session (D199 (f)).
    ///
    /// - Parameters:
    ///   - source: The session that `fromSession` names.
    ///   - caller: The caller session.
    /// - Returns: The corrective.
    static func sourceNotCaller(_ source: ULID, caller: ULID) -> String {
        """
        fromSession is \(source.ulidString), but a message of the agent comes from its own session \
        \(caller.ulidString). Remove fromSession, or give the id of your own session.
        """
    }
}

// MARK: - Who acts

extension SessionsGraphContext {
    /// The noun of a session in the text of a notice for the person.
    static let noticeNoun = "session"

    /// Notes a change of a session for the person (D78 (c)) after it is written. A change of a client, the person's
    /// own change, gives no notice.
    ///
    /// - Parameters:
    ///   - summary: The session after the change.
    ///   - kind: What the change did.
    func noteChange(of summary: SessionSummary, as kind: PersonNotice.Kind) {
        noteChange(ofSession: summary.id, named: SessionsToolText.name(of: summary), as: kind)
    }

    /// Notes a change of a session for the person (D78 (c)) after it is written. A change of a client, the person's
    /// own change, gives no notice.
    ///
    /// - Parameters:
    ///   - id: The id of the session.
    ///   - name: The name of the session that the person sees.
    ///   - kind: What the change did.
    func noteChange(ofSession id: ULID, named name: String, as kind: PersonNotice.Kind) {
        ResolverNotices.noteModelChange(
            viewer: sessions.viewer,
            PersonNotice(noun: Self.noticeNoun, itemID: id.ulidString, itemName: name, kind: kind))
    }

    /// The name of each session that the directory holds, for the notices of a change of the agent that deletes
    /// sessions: read before the delete, because a deleted session has no summary. A client's change gives no
    /// notice, so it reads nothing.
    ///
    /// - Returns: The name of each session by its id, or none for a client.
    /// - Throws: Each error of the directory.
    func sessionNamesForNotices() async throws -> [ULID: String] {
        guard sessions.viewer == nil else {
            return [:]
        }
        let all = try await sessions.sessions(matching: SessionQuery(trashed: nil, includesRecorded: true))
        return Dictionary(all.map { summary in (summary.id, SessionsToolText.name(of: summary)) }) { first, _ in first }
    }

    /// The work of the tool ops, over the directory of the call.
    var actions: SessionsToolContext {
        SessionsToolContext(directory: sessions.directory)
    }

    /// The session or the user that makes a mutation: the user of the client
    /// of the call, or the caller session for a call with no viewer.
    ///
    /// - Parameter mutation: The mutation, for the corrective of a call with
    ///   no caller session.
    /// - Returns: The sender.
    /// - Throws: ``SessionsRefusal`` for a call with no viewer and no caller
    ///   session. Only the `sessions` tool reaches this refusal: the endpoint
    ///   refuses a mutation with no viewer and no `ToolContext` before it runs
    ///   (`UNKNOWN_CALLER`).
    func actor(of mutation: SessionsGraphMutation) throws(SessionsRefusal) -> SessionMessageSender {
        guard let viewer = sessions.viewer else {
            return .session(try actions.callerID(for: mutation.toolOpString ?? mutation.name))
        }
        return .user(clientID: viewer.clientId)
    }

    /// The session of an id argument, which the directory must hold.
    ///
    /// - Parameter id: The id argument.
    /// - Returns: The session id.
    /// - Throws: ``SessionsRefusal`` for an id that is not a session id, the
    ///   `NOT_FOUND` of the toolkit for a session that the directory does not
    ///   hold, and each error of the directory.
    func existingSession(_ id: ToolkitID) async throws -> ULID {
        let sessionID = try SessionsToolInput.requiredSessionID(id.text, parameter: SessionsToolText.sessionIDParameter)
        try await requireExisting(sessionID)
        return sessionID
    }

    /// The session that the `id` of a session mutation names: `<id>`,
    /// `@<id>`, `<short id>`, `@<short id>` or `@<slug>`, read as its tool op
    /// reads it (D200 (e)). A call of the agent looks first in the folder of
    /// its caller session; a client looks in all the sessions at once.
    ///
    /// - Parameters:
    ///   - id: The `id` argument.
    ///   - scope: The sessions that a short id and a slug look at. The
    ///     default is the sessions that are not in the Trash.
    /// - Returns: The session id. A full id is not checked against the
    ///   directory: the caller checks it.
    /// - Throws: ``SessionsRefusal`` for a reference that names no session
    ///   or more than one session, and each error of the directory.
    func referencedSession(_ id: ToolkitID, scope: SessionsReferenceScope = .outsideTrash) async throws -> ULID {
        try await sessions.sessionID(referencedBy: id.text, callerID: lookupCallerID, scope: scope)
    }

    /// The sessions that the `ids` of a mutation name, in order, each read as
    /// ``referencedSession(_:scope:)`` reads one.
    ///
    /// - Parameters:
    ///   - ids: The `ids` argument, in order.
    ///   - scope: The sessions that a short id and a slug look at.
    /// - Returns: The session ids, in the order of `ids`.
    /// - Throws: ``SessionsRefusal`` for a reference that names no session
    ///   or more than one session, and each error of the directory.
    func referencedSessions(_ ids: [ToolkitID], scope: SessionsReferenceScope) async throws -> [ULID] {
        try await sessions.sessionIDs(referencedBy: ids.map(\.text), callerID: lookupCallerID, scope: scope)
    }

    /// The caller session whose folder a short id and a slug look at first:
    /// the caller session of a call of the agent, and `nil` for a client,
    /// which looks in all the sessions at once.
    private var lookupCallerID: ULID? {
        sessions.viewer == nil ? actions.callerID : nil
    }

    /// The summary of a session that the directory must hold.
    ///
    /// - Parameter id: The session id.
    /// - Returns: The summary.
    /// - Throws: The `NOT_FOUND` of the toolkit for a session that the
    ///   directory does not hold, and each error of the directory.
    func existingSummary(_ id: ULID) async throws -> SessionSummary {
        guard let summary = try await sessions.summary(of: id) else {
            throw GraphQLToolkitError.notFound(kind: SessionsGraphResolver.sessionKind, id: id.ulidString)
        }
        return summary
    }

    /// The session in which the user wrote a message (D199 (f)), from the
    /// `fromSession` of a send. A client names a session that the directory
    /// holds; a call of the agent sends from its caller session, thus only
    /// that session is a correct `fromSession`.
    ///
    /// - Parameters:
    ///   - id: The `fromSession` argument, or `nil`.
    ///   - sender: The sender of the message.
    /// - Returns: The source session of a user sender, or `nil` when the
    ///   call names none or the sender is a session.
    /// - Throws: ``SessionsRefusal`` for an id that is not a session id and
    ///   for a call of the agent that names an other session, and what
    ///   ``existingSummary(_:)`` throws.
    func sourceSession(_ id: ToolkitID?, of sender: SessionMessageSender) async throws -> SessionSummary? {
        guard let id else {
            return nil
        }
        let sourceID = try SessionsToolInput.requiredSessionID(id.text, parameter: "fromSession")
        switch sender {
        case .session(let caller):
            guard sourceID == caller else {
                throw SessionsRefusal(.sourceNotCaller, SessionsGraphText.sourceNotCaller(sourceID, caller: caller))
            }
            return nil
        case .user:
            return try await existingSummary(sourceID)
        }
    }

    /// Checks that the directory holds a session.
    ///
    /// - Parameter id: The session id.
    /// - Throws: The `NOT_FOUND` of the toolkit for a session that the
    ///   directory does not hold, and each error of the directory.
    func requireExisting(_ id: ULID) async throws {
        guard try await sessions.summary(of: id) != nil else {
            throw GraphQLToolkitError.notFound(kind: SessionsGraphResolver.sessionKind, id: id.ulidString)
        }
    }

    /// The target of a message address, read by the one reader of the tool
    /// (D100, D199): a session that the directory holds, or each other form
    /// of address.
    ///
    /// - Parameters:
    ///   - text: The address.
    ///   - sender: The session or the user that sends the message.
    ///   - sourceFolder: The working folder of the session in which the user
    ///     wrote the message, in which a short id and a slug look first, or
    ///     `nil`.
    /// - Returns: The target.
    /// - Throws: ``SessionsRefusal`` for a text in no form, or for a reference
    ///   that names more than one session; the `NOT_FOUND` of the toolkit for
    ///   a session that the directory does not hold.
    func address(
        _ text: String, from sender: SessionMessageSender, sourceFolder: URL?
    ) async throws -> SessionAddress {
        let address = try await sessions.messageAddress(text, from: sender, sourceFolder: sourceFolder)
        if case .session(let id) = address {
            try await requireExisting(id)
        }
        return address
    }
}

// MARK: - Notices

extension SessionChanges {
    /// What these changes do to the session, for the notice for the person: a trash moves it to the Trash, a restore
    /// puts it back, and each other change changes it.
    var noticeKind: PersonNotice.Kind {
        switch trash?.trashed {
        case true?: .movedToTrash
        case false?: .putBack
        case nil: .changed
        }
    }
}

// MARK: - Resolvers

extension SessionsGraphResolver {
    /// The kind that `NOT_FOUND` names for a session.
    static let sessionKind = "session"

    /// The kind that `NOT_FOUND` names for a message.
    static let messageKind = "message"

    /// Resolves `Mutation.addSession`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The new session.
    /// - Throws: What ``startedSession(of:with:in:)`` throws.
    func addSession(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionStartArguments>
    ) async throws -> SessionsGraphSession {
        try await Self.startedSession(of: .add, with: arguments.input, in: context)
    }

    /// Resolves `Mutation.startSession`, the old name of `addSession`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The new session.
    /// - Throws: What ``startedSession(of:with:in:)`` throws.
    func startSession(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphStartInput>
    ) async throws -> SessionsGraphSession {
        try await Self.startedSession(of: .start, with: arguments.input.arguments, in: context)
    }

    /// Starts a session: a client starts a session of the origin `client`
    /// that only that client opens in a tab, and the agent starts a
    /// session of the origin `tool` (D90).
    ///
    /// - Parameters:
    ///   - mutation: The mutation, for the corrective of a call with no caller
    ///     session.
    ///   - arguments: The arguments of the start.
    ///   - context: The context of the call.
    /// - Returns: The new session.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    private static func startedSession(
        of mutation: SessionsGraphMutation, with arguments: SessionStartArguments, in context: SessionsGraphContext
    ) async throws -> SessionsGraphSession {
        try await coding {
            let starter = try context.actor(of: mutation)
            let started = try await context.actions.start(with: arguments, by: starter)
            context.noteChange(of: started, as: .added)
            return SessionsGraphSession(started)
        }
    }

    /// Resolves `Mutation.updateSession`: each field that the input gives
    /// changes.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The session after the call.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    func updateSession(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphEditInput>
    ) async throws -> SessionsGraphSession {
        let input = arguments.input
        return try await Self.changedSession(input.id, in: context) {
            SessionChanges(
                title: input.title, tags: SessionChanges.Tags(add: input.addTags, remove: input.removeTags),
                pinned: input.pinned)
        }
    }

    /// Resolves `Mutation.tagSession`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The session after the call.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    func tagSession(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphTagInput>
    ) async throws -> SessionsGraphSession {
        try await Self.changedSession(arguments.input.id, in: context) {
            SessionChanges(tags: SessionChanges.Tags(add: arguments.input.tags, remove: nil))
        }
    }

    /// Resolves `Mutation.untagSession`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The session after the call.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    func untagSession(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphUntagInput>
    ) async throws -> SessionsGraphSession {
        try await Self.changedSession(arguments.input.id, in: context) {
            SessionChanges(tags: SessionChanges.Tags(add: nil, remove: arguments.input.tags))
        }
    }

    /// Resolves `Mutation.forkSession` (D205): the fork has the history of
    /// the source up to its last completed turn. A running turn is not
    /// copied, and it continues in the source. A fork from a client opens a
    /// tab only on that client, and a fork by the agent opens no tab.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The fork.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    func forkSession(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphForkInput>
    ) async throws -> SessionsGraphSession {
        try await Self.coding {
            let forker = try context.actor(of: .fork)
            let source = try await context.existingSummary(try await context.referencedSession(arguments.input.id)).id
            let fork = try await context.actions.fork(
                session: source, at: .lastCompletedTurn, firstPrompt: arguments.input.message, by: forker)
            context.noteChange(of: fork, as: .added)
            return SessionsGraphSession(fork)
        }
    }

    /// Resolves `Mutation.sendMessage`. The message of a client is input of
    /// its user; the directory applies the same rules as for the tool.
    ///
    /// The `fromSession` of a user sender is the source session of the
    /// message, and its working folder is the lookup folder of the address
    /// (D199 (f)). The check of `fromSession` comes before the address, thus
    /// a source that does not exist stops the send first.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: One receipt for each target.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    func sendMessage(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphSendInput>
    ) async throws -> [SessionsGraphReceipt] {
        try await Self.coding {
            let input = arguments.input
            let sender = try context.actor(of: .send)
            let source = try await context.sourceSession(input.fromSession, of: sender)
            let address = try await context.address(input.to, from: sender, sourceFolder: source?.workingDirectory)
            let receipts = try await context.actions.send(
                text: input.message, to: address, from: sender, sourceSession: source?.id)
            return receipts.map(SessionsGraphReceipt.init)
        }
    }

    /// Resolves `Mutation.replyMessage`: the reply goes to the session that
    /// sent the message, which the directory must hold too.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: One receipt for each target.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    func replyMessage(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphReplyInput>
    ) async throws -> [SessionsGraphReceipt] {
        let input = arguments.input
        return try await Self.coding {
            let sender = try context.actor(of: .reply)
            let recipient = try await context.existingSession(input.sessionId)
            let original = try await context.actions.replyTarget(of: input.inReplyTo.text, to: recipient)
            guard try await context.sessions.summary(of: original.sender) != nil else {
                throw SessionsUnknownMessage(id: original.id)
            }
            let receipts = try await context.actions.send(
                text: input.message, to: .session(original.sender), inReplyTo: original.id, from: sender)
            return receipts.map(SessionsGraphReceipt.init)
        }
    }

    /// Resolves `Mutation.updateMessage`: marks a message read, or that
    /// message and each unread message before it.
    ///
    /// A client marks the messages of each session. A call of the agent marks
    /// only the messages to its caller session.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The messages that the call marked read, the oldest first.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    func updateMessage(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphEditMessageInput>
    ) async throws -> [SessionsGraphMessage] {
        let input = arguments.input
        return try await Self.coding {
            let reader = try context.actor(of: .updateMessage)
            let recipient = try SessionsToolInput.requiredSessionID(
                input.sessionId.text, parameter: SessionsToolText.sessionIDParameter)
            if case .session(let callerID) = reader {
                try SessionsToolContext.requireCaller(recipient, callerID: callerID)
            }
            guard let target = try await SessionsGraphSession.visible(recipient, in: context) else {
                throw GraphQLToolkitError.notFound(kind: Self.sessionKind, id: recipient.ulidString)
            }
            let mark = try SessionsToolContext.readMark(of: input.id.text, read: input.read, upTo: input.upTo)
            return try await context.actions.markRead(mark, of: recipient).map { SessionsGraphMessage($0, to: target) }
        }
    }

    /// Makes the changes of a mutation on the session of an id argument.
    ///
    /// The directory must hold the session. The actor of `changes` comes
    /// first, then the reference, then the check of the session.
    ///
    /// - Parameters:
    ///   - id: The id argument.
    ///   - context: The context of the call.
    ///   - changes: The changes of the mutation.
    /// - Returns: The session after the changes.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    static func changedSession(
        _ id: ToolkitID, in context: SessionsGraphContext, _ changes: () throws -> SessionChanges
    ) async throws -> SessionsGraphSession {
        try await coding {
            let changes = try changes()
            let target = try await context.referencedSession(id, scope: changes.scope)
            try await context.requireExisting(target)
            let changed = try await context.actions.change(session: target, with: changes)
            context.noteChange(of: changed, as: changes.noticeKind)
            return SessionsGraphSession(changed)
        }
    }

    // MARK: Coded errors

    /// Runs the work of a mutation, and gives each error that the tool
    /// answers as a corrective as a coded error: a ``SessionsRefusal`` stays,
    /// an unknown session or message is the `NOT_FOUND` of the toolkit, and
    /// each other error of the directory is the refusal with its corrective.
    ///
    /// - Parameter work: The work.
    /// - Returns: What `work` gave.
    /// - Throws: The coded error, or each other error of `work`.
    static func coding<Result>(_ work: () async throws -> Result) async throws -> Result {
        do {
            return try await work()
        } catch let error as SessionDirectoryError {
            throw codedError(of: error)
        } catch let unknown as SessionsUnknownMessage {
            throw GraphQLToolkitError.notFound(kind: messageKind, id: unknown.id.description)
        }
    }

    /// The coded error of an error of the directory, with the corrective that
    /// the tool gives for it.
    ///
    /// - Parameter error: The error.
    /// - Returns: The `NOT_FOUND` of the toolkit for an unknown session or
    ///   message, and a ``SessionsRefusal`` for each other error.
    private static func codedError(of error: SessionDirectoryError) -> any CodedError {
        // Each case is named, so a new case of the directory is a compile error here, and not a trap.
        switch error {
        case .unknownSession(let id):
            return GraphQLToolkitError.notFound(kind: sessionKind, id: id.ulidString)
        case .unknownMessage(let id):
            return GraphQLToolkitError.notFound(kind: messageKind, id: id.description)
        case .unknownAgent, .notADirectory, .invalidTag, .chainTooDeep, .messageTooLong, .noLauncher, .trashedSession,
            .notInTrash, .liveSession, .forkCutOutOfRange, .forkUnsupported, .importUnsupported:
            return SessionsRefusal(refusalKind(of: error) ?? .invalidSession, SessionsToolText.corrective(for: error))
        }
    }

    /// The kind of the refusal of an error of the directory.
    ///
    /// - Parameter error: The error.
    /// - Returns: The kind, or `nil` for an unknown session or message, which
    ///   is the `NOT_FOUND` of the toolkit.
    static func refusalKind(of error: SessionDirectoryError) -> SessionsRefusal.Kind? {
        switch error {
        case .unknownSession, .unknownMessage:
            nil
        case .unknownAgent:
            .unknownAgent
        case .notADirectory, .invalidTag, .liveSession:
            .invalidSession
        case .chainTooDeep:
            .deepChain
        case .messageTooLong:
            .longMessage
        case .noLauncher:
            .missingLauncher
        case .trashedSession:
            .trashedSession
        case .notInTrash:
            .notInTrash
        case .forkCutOutOfRange:
            .forkCutOutOfRange
        case .forkUnsupported:
            .forkUnsupported
        case .importUnsupported:
            .importUnsupported
        }
    }
}

extension SessionsGraphReceipt {
    /// Resolves `SendReceipt.target`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The target session, or `nil` when no session matched the
    ///   address or the viewer cannot see it.
    /// - Throws: An error of the directory.
    func target(context: SessionsGraphContext, arguments _: NoArguments) async throws -> SessionsGraphSession? {
        try await SessionsGraphSession.visible(targetID, in: context)
    }
}

// MARK: - Schema

extension SessionsGraphAPI {
    /// The text of the forms of the `id` of an input object (D200 (e)).
    private static let referenceDescription =
        "The session: its id in any letter case or its short id, with or without @, or @ and its slug. A short id "
        + "or a slug names only a session that you can see."

    /// The text of the description of the `id` of an input object.
    static let idDescription = "\(referenceDescription) An id of a session that you cannot see is NOT_FOUND."

    /// The text of the description of the `message` of a send or a reply.
    private static let messageDescription = "The full text. The target sees only this text."

    /// The text of the description of each mutation that gives receipts.
    private static let receiptsDescription = "Gives what happened at each target."

    /// The `SendOutcome` enum.
    ///
    /// - Returns: The enum.
    static func outcomeEnum() -> SchemaType {
        Enum(SessionsGraphOutcome.self, as: "SendOutcome") {
            Value(.delivered).description("The target was idle: the message starts a turn.")
            Value(.queued).description("The target works: the message waits for the end of its turn.")
            Value(.started).description("An agent with no live session started one with the message.")
            Value(.refused).description("A loop guard or no match refused the message.")
            Value(.sent).description(
                "The target is not live: the message is written to its inbox and not yet delivered.")
        }
        .description("What happened to a message at one target.")
    }

    /// The `SendReceipt` type.
    ///
    /// - Returns: The type.
    static func receiptType() -> SchemaType {
        Type(SessionsGraphReceipt.self, as: "SendReceipt") {
            Field("messageId", at: \.messageId).description("The id of the message, or null when none was made.")
            Field("target", at: SessionsGraphReceipt.target)
                .description("The target session, or null for no match or a session that you cannot see.")
            Field("outcome", at: \.outcome).description("What happened to the message.")
            Field("reason", at: \.reason).description(
                "Why the message was refused, or a note of a SENT receipt, for example `trashed` for a target in the "
                    + "Trash. Null when there is no reason and no note.")
        }
        .description("What happened to a message at one target.")
    }

    /// The text of the description of the agent of a start.
    private static let startAgentDescription =
        "The agent id. With none, the AGENT.md of the folder, else the default agent."

    /// The text of the description of the folder of a start.
    private static let startFolderDescription =
        "The absolute path of an existing folder. ~ expands. With none, the default folder."

    /// The text of the description of the first message of a start.
    private static let startMessageDescription = "The first message. The new agent sees only this text."

    /// The text of the description of the tags of a start.
    private static let startTagsDescription = "The tags of the new session."

    /// The text of the description of the title of a start.
    private static let startTitleDescription = "The title of the new session."

    /// The text of the description of the `input` argument of a start.
    private static let startArgumentDescription = "The agent, the folder and the first message."

    /// The text of the description of the input of a start.
    private static let startInputDescription = "A new root session of an agent, with its first message."

    /// The `AddSessionInput` input object.
    ///
    /// - Returns: The input object.
    static func addInput() -> SchemaType {
        Input(SessionStartArguments.self, as: SessionsGraphMutation.add.inputName) {
            InputField("agent", at: \.agent).description(startAgentDescription)
            InputField("folder", at: \.folder).description(startFolderDescription)
            InputField("message", at: \.message).description(startMessageDescription)
            InputField("tags", at: \.tags).description(startTagsDescription)
            InputField("title", at: \.title).description(startTitleDescription)
        }
        .description(startInputDescription)
    }

    /// The `StartSessionInput` input object.
    ///
    /// - Returns: The input object.
    static func startInput() -> SchemaType {
        Input(SessionsGraphStartInput.self, as: SessionsGraphMutation.start.inputName) {
            InputField("agentId", at: \.agentId).description(startAgentDescription)
            InputField("cwd", at: \.cwd).description(startFolderDescription)
            InputField("message", at: \.message).description(startMessageDescription)
            InputField("tags", at: \.tags).description(startTagsDescription)
            InputField("title", at: \.title).description(startTitleDescription)
        }
        .description(startInputDescription)
    }

    /// The `UpdateSessionInput` input object.
    ///
    /// - Returns: The input object.
    static func editInput() -> SchemaType {
        Input(SessionsGraphEditInput.self, as: SessionsGraphMutation.edit.inputName) {
            InputField("id", at: \.id).description(idDescription)
            InputField("title", at: \.title).description("The new title.")
            InputField("addTags", at: \.addTags).description(
                "The tags to add. The other tags stay. \(SessionsToolText.tagRule)")
            InputField("removeTags", at: \.removeTags).description(
                "The tags to remove. The other tags stay. A tag in addTags and in removeTags is INVALID_SESSION.")
            InputField("pinned", at: \.pinned).description("True to pin the session, false to unpin it.")
        }
        .description("The fields of a session to change. A field that is absent or null does not change.")
    }

    /// The `TagSessionInput` input object.
    ///
    /// - Returns: The input object.
    static func tagInput() -> SchemaType {
        Input(SessionsGraphTagInput.self, as: SessionsGraphMutation.tag.inputName) {
            InputField("id", at: \.id).description(idDescription)
            InputField("tags", at: \.tags).description("The tags to add. \(SessionsToolText.tagRule)")
        }
        .description("The tags to add to a session.")
    }

    /// The `UntagSessionInput` input object.
    ///
    /// - Returns: The input object.
    static func untagInput() -> SchemaType {
        Input(SessionsGraphUntagInput.self, as: SessionsGraphMutation.untag.inputName) {
            InputField("id", at: \.id).description(idDescription)
            InputField("tags", at: \.tags).description("The tags to remove.")
        }
        .description("The tags to remove from a session.")
    }

    /// The `ForkSessionInput` input object.
    ///
    /// - Returns: The input object.
    static func forkInput() -> SchemaType {
        Input(SessionsGraphForkInput.self, as: SessionsGraphMutation.fork.inputName) {
            InputField("id", at: \.id).description(idDescription)
            InputField("message", at: \.message)
                .description("The first prompt of the fork. With none, the fork waits for a message.")
        }
        .description("The session to fork, and the first prompt of the fork.")
    }

    /// The `SendMessageInput` input object.
    ///
    /// - Returns: The input object.
    static func sendInput() -> SchemaType {
        Input(SessionsGraphSendInput.self, as: SessionsGraphMutation.send.inputName) {
            InputField("to", at: \.to)
                .description(
                    "The address: a session id, a short id, @<slug>, @<agent name>, or #tag. A session that you "
                        + "cannot see is NOT_FOUND.")
            InputField("message", at: \.message).description(messageDescription)
            InputField("fromSession", at: \.fromSession)
                .description(
                    "The session in which you wrote the message, in any letter case. Its folder is where a short id "
                        + "or a slug of the address looks first. A session that you cannot see is NOT_FOUND. A call of the "
                        + "agent gives only its own session.")
        }
        .description("A message and its address.")
    }

    /// The `ReplyMessageInput` input object.
    ///
    /// - Returns: The input object.
    static func replyInput() -> SchemaType {
        Input(SessionsGraphReplyInput.self, as: SessionsGraphMutation.reply.inputName) {
            InputField("sessionId", at: \.sessionId)
                .description("The session that got the message. A session that you cannot see is NOT_FOUND.")
            InputField("inReplyTo", at: \.inReplyTo)
                .description(
                    "The id of the message to answer. The reply goes to its sender: a sender that you cannot see "
                        + "makes the message NOT_FOUND.")
            InputField("message", at: \.message).description(messageDescription)
        }
        .description("A reply to a message that a session got. It goes to the session that sent the message.")
    }

    /// The `UpdateMessageInput` input object.
    ///
    /// - Returns: The input object.
    static func editMessageInput() -> SchemaType {
        Input(SessionsGraphEditMessageInput.self, as: SessionsGraphMutation.updateMessage.inputName) {
            InputField("id", at: \.id).description("The id of the message to mark.")
            InputField("sessionId", at: \.sessionId)
                .description(
                    "The session that got the message, in any letter case. A session that you cannot see is "
                        + "NOT_FOUND. A call of the agent gives only its own session.")
            InputField("read", at: \.read)
                .description(
                    "True marks the message read: it never starts a turn. False is INVALID_SESSION: a read message "
                        + "cannot become unread.")
            InputField("upTo", at: \.upTo)
                .description(
                    "True also marks each unread message that came before this one. A message that came after it "
                        + "stays unread. None: false.")
        }
        .description("A message to mark read, and the session that got it.")
    }

    /// The fields of the `Mutation` type: one for each mutation, in the order
    /// of ``SessionsGraphMutation/all``.
    ///
    /// - Returns: The fields.
    static func mutationFields() -> [SchemaField] {
        [
            mutationField(
                .add, at: SessionsGraphResolver.addSession, input: startArgumentDescription,
                description: "Starts a new root session of an agent. It works in the background, and only your client "
                    + "opens it in a tab. Gives the session."),
            mutationField(
                .start, at: SessionsGraphResolver.startSession, input: startArgumentDescription,
                description: "The old name of addSession, with agentId and cwd in its input. It does the same work. "
                    + "Use addSession."),
            mutationField(
                .edit, at: SessionsGraphResolver.updateSession, input: "The session and the fields to change.",
                description: "Changes a session: its title, its tags and its pin, each field that "
                    + "the input gives, in one call. pinned: true puts it into the Pinned list of this server, after "
                    + "the other pins, and a second pin keeps its place. An input with no field to change gives INVALID_SESSION. Gives "
                    + "the session."),
            mutationField(
                .tag, at: SessionsGraphResolver.tagSession, input: "The session and the tags.",
                description: "Adds tags to a session. Gives the session with its tags."),
            mutationField(
                .untag, at: SessionsGraphResolver.untagSession, input: "The session and the tags.",
                description: "Removes tags from a session. Gives the session with the tags that stay."),
        ] + trashMutationFields() + [
            mutationField(
                .fork, at: SessionsGraphResolver.forkSession, input: "The session and the first prompt of the fork.",
                description: "Forks a session: a new session of the kind FORK, in the folder of the source, with the "
                    + "history of the source up to its last completed turn. With a message, the fork starts work at "
                    + "once and can change files. A fork of a source that is not live opens the source too, and the "
                    + "messages that wait in its inbox can then start a turn of the source. A source in the Trash gives "
                    + "TRASHED_SESSION, and a server that cannot fork gives FORK_UNSUPPORTED. Gives the fork."),
            mutationField(
                .send, at: SessionsGraphResolver.sendMessage, input: "The address and the text.",
                description: "Sends a message from you to a session, an agent, a folder or a tag. "
                    + receiptsDescription),
            mutationField(
                .reply, at: SessionsGraphResolver.replyMessage,
                input: "The session that got the message, the message and the text.",
                description: "Replies to a message that a session got, from you. \(receiptsDescription)"),
            mutationField(
                .updateMessage, at: SessionsGraphResolver.updateMessage,
                input: "The message, the session that got it, and the mark.",
                description: "Marks a message to a session read, and with upTo also each unread message before it: a "
                    + "marked message never starts a turn. Gives the messages that the call marked read, the oldest "
                    + "first; a message that was read already is not in the list."),
        ] + shareMutationFields() + [continueExternalMutationField(), rebuildExternalIndexMutationField()]
    }

    /// The field of one mutation: its name, its resolver, and its one
    /// `input` argument.
    ///
    /// - Parameters:
    ///   - mutation: The mutation, which gives the name of the field.
    ///   - resolve: The resolver of the field.
    ///   - input: The description of the `input` argument.
    ///   - description: The description of the field.
    /// - Returns: The field.
    static func mutationField<Input: Codable & Sendable, Output: Sendable>(
        _ mutation: SessionsGraphMutation,
        at resolve:
            @escaping AsyncResolve<
                SessionsGraphResolver, SessionsGraphContext, SessionsGraphMutationArguments<Input>, Output
            >,
        input: String,
        description: String
    ) -> SchemaField {
        Field(mutation.name, at: resolve) {
            Argument("input", at: \.input).description(input)
        }
        .description(description)
    }
}
