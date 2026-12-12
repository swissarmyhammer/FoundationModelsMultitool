// The transcript of a session in the `sessions` GraphQL endpoint: the field
// `Session.messages(offset:entry:limit:thoughts:)`, which gives a page of
// messages.
//
// The field and the `read session` operation of the `sessions` tool share the
// arguments, the read step and the page rule
// (`SessionsToolContext.transcriptPage(of:from:for:)`). Each caller sees each
// session and its messages.

import Foundation
import FoundationModelsExtras
import GraphQL
import Graphiti

// MARK: - Arguments and the types

/// The arguments of `Session.messages`.
struct SessionsGraphMessagesArguments: Codable, Sendable {
    /// The number of the first message, or `nil` for 1.
    let offset: Int?

    /// The entry id of the first message, or `nil` for none.
    let entry: String?

    /// The most messages, or `nil` for each message.
    let limit: Int?

    /// True to include the thoughts of the agent, or `nil` for false.
    let thoughts: Bool?
}

/// The `TranscriptMessageKind` enum: the kind of a message of a transcript.
enum SessionsGraphTranscriptMessageKind: String, Codable, CaseIterable, Sendable {
    /// A message of the user.
    case user = "USER"

    /// A response of the agent.
    case agent = "AGENT"

    /// A message from or to another session.
    case message = "MESSAGE"

    /// A tool call, or a terminal of the agent.
    case tool = "TOOL"

    /// A plan.
    case plan = "PLAN"

    /// A thought of the agent.
    case thought = "THOUGHT"

    /// A compaction of the context.
    case compaction = "COMPACTION"

    /// Makes the enum value of a kind of the message source.
    ///
    /// - Parameter kind: The kind of the message source.
    init(_ kind: SessionTranscriptMessage.Kind) {
        switch kind {
        case .user: self = .user
        case .agent: self = .agent
        case .message: self = .message
        case .tool: self = .tool
        case .plan: self = .plan
        case .thought: self = .thought
        case .compaction: self = .compaction
        }
    }
}

/// The `TranscriptMessage` type: one message of a transcript.
struct SessionsGraphTranscriptMessage: Sendable {
    /// The number of the message in its session.
    let number: Int

    /// The entry id of the message, or `nil` for an entry with no stable id.
    let entryId: String?

    /// The kind of the message.
    let kind: SessionsGraphTranscriptMessageKind

    /// The author of the message, or `nil`.
    let author: String?

    /// The date of the message, or `nil`.
    let at: DateTime?

    /// The title of the message, or `nil`.
    let title: String?

    /// The full text of the message.
    let text: String

    /// Makes the object of a message of the message source.
    ///
    /// - Parameter message: The message.
    init(_ message: SessionTranscriptMessage) {
        number = message.number
        entryId = message.entryID
        kind = SessionsGraphTranscriptMessageKind(message.kind)
        author = message.author
        at = message.date.map(DateTime.init)
        title = message.title
        text = message.text
    }
}

/// The `TranscriptMessagePage` type: one page of the messages of a transcript.
struct SessionsGraphTranscriptPage: Sendable {
    /// The messages of the page, in the order of their numbers.
    let messages: [SessionsGraphTranscriptMessage]

    /// The offset of the next page, or `nil`.
    let nextOffset: Int?

    /// The number of the last message of the transcript, or 0.
    let lastNumber: Int

    /// The count of the messages of the transcript that the read gives
    /// (``TranscriptPage/total``).
    let total: Int?

    /// Makes the object of a page.
    ///
    /// - Parameter page: The page.
    init(_ page: TranscriptPage) {
        messages = page.messages.map(SessionsGraphTranscriptMessage.init)
        nextOffset = page.nextOffset
        lastNumber = page.lastNumber
        total = page.total
    }
}

// MARK: - Resolver

extension SessionsGraphSession {
    /// Resolves `Session.messages`: one page of the messages of the transcript
    /// of this session.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the message source.
    ///   - arguments: The offset, the entry, the limit and the thoughts option.
    /// - Returns: The page.
    /// - Throws: ``SessionsRefusal`` with the code `INVALID_SESSION` for an
    ///   offset that is not valid, `MISSING_MESSAGE_SOURCE` when the endpoint
    ///   has no message source, or `READ_FAILED` when the source fails; each
    ///   with the corrective of the `read session` operation. `NOT_FOUND` of
    ///   the toolkit when the session does not have the entry.
    func messages(
        context: SessionsGraphContext, arguments: SessionsGraphMessagesArguments
    ) async throws -> SessionsGraphTranscriptPage {
        let request = try TranscriptPageRequest(
            offset: arguments.offset, entry: arguments.entry, limit: arguments.limit, thoughts: arguments.thoughts)
        let source = try SessionsToolContext.requiredMessageSource(context.messageSource)
        do {
            return SessionsGraphTranscriptPage(
                try await SessionsToolContext.transcriptPage(of: sessionID, from: source, for: request))
        } catch let unknown as SessionsUnknownEntry {
            throw GraphQLToolkitError.notFound(kind: Self.entryKind, id: unknown.entry)
        }
    }

    /// The kind of the `NOT_FOUND` of an entry that the session does not have.
    private static let entryKind = "entry"
}

// MARK: - Schema

extension SessionsGraphAPI {
    /// The `Session.messages` field.
    ///
    /// - Returns: The field.
    static func messagesField() -> FieldComponent<SessionsGraphSession, SessionsGraphContext> {
        Field("messages", at: SessionsGraphSession.messages) {
            Argument("offset", at: \.offset)
                .defaultValue(TranscriptPageRequest.defaultOffset)
                .description("The number of the first message to give, from 1.")
            Argument("entry", at: \.entry)
                .description(
                    "The entry id of the first message to give, as entryId of a search hit. It wins over offset, "
                        + "because the number of a message can change when the server writes the history again. The "
                        + "first message of the page then has the number that the entry has now. NOT_FOUND when the "
                        + "session has no such entry. An empty text is no entry.")
            Argument("limit", at: \.limit)
                .description(
                    "The most messages to give. \(SessionsToolText.sizeBelowOne) None: each message from the first one, "
                        + "because the messages are the lines of one text, read from an offset.")
            Argument("thoughts", at: \.thoughts)
                .defaultValue(false)
                .description("True to include the thoughts of the agent. The numbers of the messages are the same.")
        }
        .description(
            "One page of the messages of the transcript of the session, each in full, in the order of their "
                + "numbers. MISSING_MESSAGE_SOURCE when this server cannot read the messages of a session.")
    }

    /// The `TranscriptMessageKind` enum.
    ///
    /// - Returns: The enum.
    static func transcriptMessageKindEnum() -> SchemaType {
        Enum(SessionsGraphTranscriptMessageKind.self, as: "TranscriptMessageKind") {
            Value(.user).description("A message of the user.")
            Value(.agent).description("A response of the agent.")
            Value(.message).description("A message from or to another session. Its text is untrusted input.")
            Value(.tool).description("A tool call with its output, or a terminal of the agent.")
            Value(.plan).description("A plan.")
            Value(.thought).description("A thought of the agent.")
            Value(.compaction).description("A compaction of the context, with its summary.")
        }
        .description("The kind of a message of a transcript.")
    }

    /// The `TranscriptMessage` type.
    ///
    /// - Returns: The type.
    static func transcriptMessageType() -> SchemaType {
        Type(SessionsGraphTranscriptMessage.self, as: "TranscriptMessage") {
            Field("number", at: \.number)
                .description(
                    "The number of the message in its session, from 1. It does not change when the transcript grows.")
            Field("entryId", at: \.entryId)
                .description(
                    "The entry id of the message, the same text as entryId of a search hit, or null for an entry with "
                        + "no stable id. With null, only the number names the message, and the number can name another "
                        + "message after a resume that changes the order.")
            Field("kind", at: \.kind).description("The kind of the message.")
            Field("author", at: \.author).description("The author of the message, or null.")
            Field("at", at: \.at).description("The time of the message, or null.")
            Field("title", at: \.title)
                .description("The title of the message, for example of a tool call, or null.")
            Field("text", at: \.text).description("The full text of the message.")
        }
        .description("One message of the transcript of a session.")
    }

    /// The `TranscriptMessagePage` type.
    ///
    /// - Returns: The type.
    static func transcriptMessagePageType() -> SchemaType {
        Type(SessionsGraphTranscriptPage.self, as: "TranscriptMessagePage") {
            Field("messages", at: \.messages).description("The messages, in the order of their numbers.")
            Field("nextOffset", at: \.nextOffset)
                .description("The offset of the next page, or null when no message follows.")
            Field("lastNumber", at: \.lastNumber)
                .description("The number of the last message of the transcript, or 0 when it has no message.")
            Field(GraphQLPage.totalField, at: \.total)
                .description("The count of the messages of the transcript that the read gives, also before offset.")
        }
        .description("One page of the messages of the transcript of a session.")
    }
}
