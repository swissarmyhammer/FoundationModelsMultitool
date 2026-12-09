// The object types, the enums and the input objects of the `sessions`
// GraphQL endpoint (MT-10, session.md section 11.2).
//
// Each enum has the GraphQL names as its raw values, in `UPPER_SNAKE`, and
// maps the value of the directory. Each object holds the values that its
// fields give; a field that reads the directory again resolves in
// `SessionsGraphSchema.swift`.

import Foundation
import FoundationModelsExtras
import ULID

// MARK: - Enums

/// The `SessionKind` enum: the kind of a session.
enum SessionsGraphKind: String, Codable, CaseIterable, Sendable {
    /// A root session.
    case root = "ROOT"

    /// A subagent of another session.
    case subagent = "SUBAGENT"

    /// A fork of another session.
    case fork = "FORK"

    /// Makes the enum value of a kind of the directory.
    ///
    /// - Parameter kind: The kind of the directory.
    init(_ kind: SessionKind) {
        switch kind {
        case .root: self = .root
        case .subagent: self = .subagent
        case .fork: self = .fork
        }
    }

    /// The kind of the directory.
    var kind: SessionKind {
        switch self {
        case .root: .root
        case .subagent: .subagent
        case .fork: .fork
        }
    }
}

/// The `SessionState` enum: the work state of a session.
enum SessionsGraphState: String, Codable, CaseIterable, Sendable {
    /// The session runs a turn.
    case working = "WORKING"

    /// The session waits for an answer.
    case needsInput = "NEEDS_INPUT"

    /// The session runs no turn.
    case idle = "IDLE"

    /// The session is in the Trash of the directory
    /// (`SessionState.trashed`).
    case trashed = "TRASHED"

    /// Makes the enum value of a state of the directory.
    ///
    /// - Parameter state: The state of the directory.
    init(_ state: SessionState) {
        switch state {
        case .working: self = .working
        case .needsInput: self = .needsInput
        case .idle: self = .idle
        case .trashed: self = .trashed
        }
    }

    /// The state of the directory.
    var state: SessionState {
        switch self {
        case .working: .working
        case .needsInput: .needsInput
        case .idle: .idle
        case .trashed: .trashed
        }
    }
}

/// The `SessionOrigin` enum: how a session started.
enum SessionsGraphOrigin: String, Codable, CaseIterable, Sendable {
    /// A client started it.
    case client = "CLIENT"

    /// The `sessions` tool of another session started it.
    case tool = "TOOL"

    /// A message to an agent started it.
    case message = "MESSAGE"

    /// A trigger started it.
    case trigger = "TRIGGER"

    /// A user forked another session.
    case fork = "FORK"

    /// An import of a session of another agent made it.
    case `import` = "IMPORT"

    /// Makes the enum value of an origin of the directory.
    ///
    /// - Parameter origin: The origin of the directory.
    init(_ origin: SessionDirectoryOrigin) {
        switch origin {
        case .client: self = .client
        case .tool: self = .tool
        case .message: self = .message
        case .trigger: self = .trigger
        case .fork: self = .fork
        case .import: self = .import
        }
    }
}

/// The `SessionExportFormat` enum: the format of the text of
/// `Session.export` (D202 (g)).
enum SessionsGraphExportFormat: String, Codable, CaseIterable, Sendable {
    /// A Markdown document.
    case markdown = "MARKDOWN"

    /// The format of the export.
    var format: SessionExportFormat {
        switch self {
        case .markdown: .markdown
        }
    }
}

// MARK: - Object types

/// The `Session` object: the facts of one session that the viewer can see.
struct SessionsGraphSession: Sendable {
    /// The session id, canonical: a ULID in upper case.
    let id: ToolkitID

    /// The short id: the last characters of the session id, in lower case.
    let shortId: String

    /// The slug of the name of the session. The directory gives the short id
    /// when the name gives no slug.
    let slug: String?

    /// The id of the agent in the agent catalog.
    let agentId: String

    /// The display name of the agent, or `nil`.
    let agentName: String?

    /// The absolute path of the working folder.
    let cwd: String

    /// The title, or `nil`.
    let title: String?

    /// The tags, sorted.
    let tags: [String]

    /// The kind.
    let kind: SessionsGraphKind

    /// The work state.
    let state: SessionsGraphState

    /// How the session started.
    let origin: SessionsGraphOrigin

    /// The time the session started.
    let createdAt: DateTime

    /// The time of the last change of the facts or the state.
    let updatedAt: DateTime

    /// The last final message, cut to a fixed length, or `nil`.
    let lastSummary: String?

    /// One sentence about what the session did and where it stands now, or
    /// `nil` when the directory made no recap of the session (D206).
    let recap: String?

    /// The time that the directory made ``recap``, or `nil` when the session
    /// has no recap.
    let recapAt: DateTime?

    /// True when the session is in memory now.
    let isLive: Bool

    /// True when the session is in the Pinned list of this server (D118).
    let pinned: Bool

    /// The time of the pin, or `nil` when the session is not pinned. The
    /// Pinned list is in the order of this time, the first pin first.
    let pinnedAt: DateTime?

    /// The last time that a client opened the session on this server, or
    /// `nil` when no client opened it.
    let lastUsedAt: DateTime?

    /// The time that the session went to the Trash, or `nil` when it is not
    /// in the Trash.
    let trashedAt: DateTime?

    /// Where the session came from when an import made it, or `nil` when no
    /// import made it (D209).
    let importedFrom: SessionsGraphImportProvenance?

    /// The live session with the same id that a trash uncovered in a lower
    /// layer: always `nil`, because a session has no layers and keeps its id
    /// in the Trash (the `uncovered` field of the Trash of the catalog
    /// contract).
    var uncovered: SessionsGraphSession? {
        nil
    }

    /// The session id, as the directory reads it.
    let sessionID: ULID

    /// The parent of a subagent or the original of a fork, or `nil`.
    let parentID: ULID?

    /// The session that started this root session, or `nil`.
    let starterID: ULID?

    /// Makes the object of a summary of the directory.
    ///
    /// - Parameter summary: The summary.
    init(_ summary: SessionSummary) {
        sessionID = summary.id
        parentID = summary.parentID
        starterID = summary.startedBy
        id = ToolkitID(summary.id.ulidString)
        shortId = summary.shortID
        slug = summary.slug
        agentId = summary.agentID
        agentName = summary.agentName
        cwd = summary.workingDirectory.path
        title = summary.title
        tags = summary.tags.sorted()
        kind = SessionsGraphKind(summary.kind)
        state = SessionsGraphState(summary.state)
        origin = SessionsGraphOrigin(summary.origin)
        createdAt = DateTime(summary.createdAt)
        updatedAt = DateTime(summary.updatedAt)
        lastSummary = summary.lastSummary
        recap = summary.recap
        recapAt = summary.recapAt.map(DateTime.init)
        isLive = summary.isLive
        pinned = summary.isPinned
        pinnedAt = summary.pinnedAt.map(DateTime.init)
        lastUsedAt = summary.lastUsedAt.map(DateTime.init)
        trashedAt = summary.trashedAt.map(DateTime.init)
        importedFrom = summary.importedFrom.map(SessionsGraphImportProvenance.init)
    }
}

/// The `Sender` object: the session or the user that sent a message.
struct SessionsGraphSender: Sendable {
    /// The sending session, or `nil` for a message from a user.
    let sessionID: ULID?

    /// The client of the user that sent the message, or `nil` for a message
    /// from a session.
    let clientId: String?

    /// Makes the object of a sender of the directory.
    ///
    /// - Parameter sender: The sender.
    init(_ sender: SessionMessageSender) {
        switch sender {
        case .session(let id):
            sessionID = id
            clientId = nil
        case .user(let clientID):
            sessionID = nil
            clientId = clientID
        }
    }
}

/// The `Message` object: one message that the directory delivered to a
/// session.
struct SessionsGraphMessage: Sendable {
    /// The name of the type in the schema. Its page type, `MessagePage`,
    /// comes from it.
    static let typeName = "Message"

    /// The names of the fields of the `Message` type. The schema and the
    /// filter keys of `Query.messages` read these names, so a filter key is
    /// always the name of a field.
    enum FieldName {
        /// The message id.
        static let id = "id"

        /// The session or the user that sent the message.
        static let from = "from"

        /// The session that the message went to.
        static let to = "to"

        /// The text of the message.
        static let text = "text"

        /// The message that this message answers.
        static let inReplyTo = "inReplyTo"

        /// The time the directory delivered the message.
        static let sentAt = "sentAt"

        /// The depth of the message in its chain.
        static let chainDepth = "chainDepth"

        /// The read state of the message.
        static let isRead = "isRead"
    }

    /// The id of the message, canonical: a ULID in upper case.
    let id: ToolkitID

    /// The session or the user that sent the message.
    let from: SessionsGraphSender

    /// The session that the message went to.
    let to: SessionsGraphSession

    /// The text of the message.
    let text: String

    /// The id of the message that this message answers, or `nil`.
    let inReplyTo: ToolkitID?

    /// The time the directory delivered the message.
    let sentAt: DateTime

    /// The depth of the message in its chain.
    let chainDepth: Int

    /// True when the message is read, for each viewer
    /// (``isReadOnEachDevice(_:)``).
    let isRead: Bool

    /// Makes the object of a message of the directory.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - target: The session that the message went to.
    init(_ message: SessionMessage, to target: SessionsGraphSession) {
        id = ToolkitID(message.id.description)
        from = SessionsGraphSender(message.from)
        to = target
        text = message.text
        inReplyTo = message.inReplyTo.map { ToolkitID($0.description) }
        sentAt = DateTime(message.sentAt)
        chainDepth = message.chainDepth
        isRead = Self.isReadOnEachDevice(message)
    }

    /// Whether a message is read, for each device of the user and for the
    /// session.
    ///
    /// The rule (the user, 2026-12-08: "Yes, one state for the account"): a
    /// read mark is one state for the account. A message that one device or
    /// the session marked read is read on each device. Thus the value is the
    /// read flag of the directory, which the account has one time. This
    /// function is the one place of the rule: each read state that the
    /// endpoint gives comes from it.
    ///
    /// - Parameter message: The message of the directory.
    /// - Returns: The read flag of the account.
    static func isReadOnEachDevice(_ message: SessionMessage) -> Bool {
        message.isRead
    }
}

// MARK: - Input objects and arguments

/// The `SessionFilter` input object of `Query.sessions`: each field that is
/// set must match. The value with no field set is the filter of a call that
/// gives no filter.
struct SessionsGraphFilter: Codable, Sendable {
    /// The absolute path of the working folder; `~` expands.
    var cwd: String?

    /// The agent id.
    var agentId: String?

    /// A tag that each session has.
    var tag: String?

    /// The kind.
    var kind: SessionsGraphKind?

    /// The work state.
    var state: SessionsGraphState?

    /// The parent of a subagent, or the original of a fork.
    var parentId: ToolkitID?

    /// The session that started the sessions.
    var startedById: ToolkitID?

    /// True to also find the sessions that are not live.
    var includeRecorded: Bool?

    /// The most sessions to give.
    var limit: Int?
}

/// The arguments of `Query.sessions`.
struct SessionsGraphSessionsArguments: Codable, Sendable {
    /// The filter, or `nil` for each live session.
    let filter: SessionsGraphFilter?
}

/// The arguments of `Query.session`.
struct SessionsGraphSessionArguments: Codable, Sendable {
    /// The session: its id in any letter case, its short id or its slug.
    let id: ToolkitID
}

/// The arguments of `Session.export`.
struct SessionsGraphExportArguments: Codable, Sendable {
    /// The format of the text, or `nil` for Markdown.
    let format: SessionsGraphExportFormat?

    /// True to include the thoughts of the agent, or `nil` for false.
    let thoughts: Bool?
}

/// The arguments of `Query.inbox`.
struct SessionsGraphInboxArguments: Codable, Sendable {
    /// The session whose messages the query reads, in any letter case.
    let sessionId: ToolkitID

    /// The most messages to give, or `nil` for the default.
    let limit: Int?
}

/// The arguments of `Query.message`.
struct SessionsGraphMessageArguments: Codable, Sendable {
    /// The id of the message.
    let id: ToolkitID

    /// The session that got the message, in any letter case.
    let sessionId: ToolkitID
}

// MARK: - Mutations

/// The `SendOutcome` enum: what happened to a message at one target.
enum SessionsGraphOutcome: String, Codable, CaseIterable, Sendable {
    /// The target was idle: the message starts a turn.
    case delivered = "DELIVERED"

    /// The target works: the message waits for the end of its turn.
    case queued = "QUEUED"

    /// An agent address started a new session with the message.
    case started = "STARTED"

    /// A loop guard or no match refused the message.
    case refused = "REFUSED"

    /// The message is written to the inbox of a session that is not live, and
    /// is not yet delivered.
    case sent = "SENT"

    /// Makes the enum value of an outcome of the directory.
    ///
    /// - Parameter outcome: The outcome of the directory.
    init(_ outcome: SessionSendReceipt.Outcome) {
        switch outcome {
        case .delivered: self = .delivered
        case .queued: self = .queued
        case .started: self = .started
        case .refused: self = .refused
        case .sent: self = .sent
        }
    }
}

/// The `SendReceipt` object: what happened to a message at one target.
struct SessionsGraphReceipt: Sendable {
    /// The id of the message, or `nil` when the directory made none.
    let messageId: ToolkitID?

    /// What happened to the message.
    let outcome: SessionsGraphOutcome

    /// Why the message was refused, or a note of a `sent` receipt, for
    /// example "trashed" for a target in the Trash (D204). `nil` when there is
    /// no reason and no note.
    let reason: String?

    /// The target session, or `nil` when no session matched the address.
    let targetID: ULID?

    /// Makes the object of a receipt of the directory.
    ///
    /// - Parameter receipt: The receipt.
    init(_ receipt: SessionSendReceipt) {
        messageId = receipt.messageID.map { ToolkitID($0.description) }
        outcome = SessionsGraphOutcome(receipt.outcome)
        reason = receipt.reason
        targetID = receipt.target
    }
}

/// The arguments of each mutation: one input object.
struct SessionsGraphMutationArguments<Input: Codable & Sendable>: Codable, Sendable {
    /// The input object of the mutation.
    let input: Input
}

/// The `StartSessionInput` input object of `Mutation.startSession`: the
/// arguments of a start with the old names of the agent and of the folder.
struct SessionsGraphStartInput: Codable, Sendable {
    /// The agent id, as it is written, or `nil` for the default agent.
    let agentId: String?

    /// The working folder, or `nil` for the default folder.
    let cwd: String?

    /// The first message.
    let message: String

    /// The tags, or `nil` for none.
    let tags: [String]?

    /// The title, or `nil` for none.
    let title: String?

    /// The arguments of `addSession` that do the same start.
    var arguments: SessionStartArguments {
        SessionStartArguments(agent: agentId, folder: cwd, message: message, tags: tags, title: title)
    }
}

/// The `UpdateSessionInput` input object of `Mutation.updateSession`. A field
/// that is `nil` does not change.
struct SessionsGraphEditInput: Codable, Sendable {
    /// The session to change, in any letter case.
    let id: ToolkitID

    /// The new title.
    let title: String?

    /// The tags to add.
    let addTags: [String]?

    /// The tags to remove, after the add.
    let removeTags: [String]?

    /// True to pin the session, false to unpin it.
    let pinned: Bool?
}

/// The `TagSessionInput` input object of `Mutation.tagSession`.
struct SessionsGraphTagInput: Codable, Sendable {
    /// The session to tag, in any letter case.
    let id: ToolkitID

    /// The tags to add.
    let tags: [String]
}

/// The `UntagSessionInput` input object of `Mutation.untagSession`.
struct SessionsGraphUntagInput: Codable, Sendable {
    /// The session to untag, in any letter case.
    let id: ToolkitID

    /// The tags to remove.
    let tags: [String]
}

/// The `ForkSessionInput` input object of `Mutation.forkSession` (D205).
struct SessionsGraphForkInput: Codable, Sendable {
    /// The session to fork, in any letter case.
    let id: ToolkitID

    /// The first prompt of the fork, or `nil` for none.
    let message: String?
}

/// The `SendMessageInput` input object of `Mutation.sendMessage`.
struct SessionsGraphSendInput: Codable, Sendable {
    /// The address of the message, in a form of session.md section 9.
    let to: String

    /// The text of the message.
    let message: String

    /// The session in which the user wrote the message, in any letter case,
    /// or `nil` when the user wrote it in no session (D199 (f)).
    let fromSession: ToolkitID?
}

/// The `UpdateMessageInput` input object of `Mutation.updateMessage`.
struct SessionsGraphEditMessageInput: Codable, Sendable {
    /// The id of the message to mark.
    let id: ToolkitID

    /// The session that got the message, in any letter case.
    let sessionId: ToolkitID

    /// True to mark the message read. False is refused.
    let read: Bool

    /// True to mark each unread message before the message too, or `nil`
    /// for false.
    let upTo: Bool?
}

/// The `ReplyMessageInput` input object of `Mutation.replyMessage`.
struct SessionsGraphReplyInput: Codable, Sendable {
    /// The session that got the message, in any letter case.
    let sessionId: ToolkitID

    /// The id of the message to answer.
    let inReplyTo: ToolkitID

    /// The text of the reply.
    let message: String
}
