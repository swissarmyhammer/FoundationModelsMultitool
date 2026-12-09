// The message pages of the `sessions` GraphQL endpoint (card ^aqf5fh4): the
// `messages` query, which gives the unread messages to a session in pages, in
// the order of their delivery numbers (`SessionMessage.deliveryNumber`).
//
// The cursor is a keyset on the delivery number (Extras `ListPaging` with a
// `PageOrder`). A message that a read mark takes out of the list between two
// pages, the message of the cursor too, does not break the cursor, and a new
// message comes after each message that the cursor did not show. The order
// reads the delivery number first. A session never gives one number two times,
// so the time and the id of a message never decide the order: two messages of
// one millisecond keep their delivery order.
//
// The filter is a query of the metadata registry (`SearchQuery.listPage`).
// Its keys are the names of the fields of the `Message` type.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Graphiti
import ULID

// MARK: - Arguments

/// The arguments of `Query.messages`.
struct SessionsGraphMessagePageArguments: Codable, Sendable {
    /// The session whose messages the query reads, in any letter case.
    let sessionId: ToolkitID

    /// The query that each message must match, or `nil` for each message.
    let filter: String?

    /// The most messages of the page, or `nil` for the size of `ListPaging`.
    let first: Int?

    /// The cursor of the page before, or `nil` for the first page.
    let after: String?
}

// MARK: - The metadata of a message

/// The metadata of one message for the filter of `Query.messages`: one key
/// for each field of the `Message` type that has a value
/// (``SessionsGraphMessage/FieldName``).
struct SessionMessageMetadata: SearchableMetadata {
    /// The number of the digits of the largest delivery number,
    /// `UInt64.max`.
    static let deliveryNumberDigits = String(UInt64.max).count

    /// The order of the list: the delivery number, the oldest delivery
    /// first. The order value is the number as a text of
    /// ``deliveryNumberDigits`` digits, with zeros at the start, because an
    /// integer order value is an `Int64`: the text order of such texts is the
    /// order of each `UInt64`.
    static let deliveryOrder = PageOrder<SessionMessageMetadata> { metadata in
        .text(orderText(of: metadata.deliveryNumber))
    }

    /// The order text of a delivery number: ``deliveryNumberDigits`` digits,
    /// with zeros at the start.
    ///
    /// - Parameter number: The delivery number.
    /// - Returns: The text.
    static func orderText(of number: UInt64) -> String {
        let digits = String(number)
        return String(repeating: "0", count: deliveryNumberDigits - digits.count) + digits
    }

    /// The id of the message.
    let id: String

    /// The metadata of the message.
    let searchMetadata: SearchMetadata

    /// The message, as the endpoint gives it.
    let message: SessionsGraphMessage

    /// The place of the message in the delivery order of its session.
    let deliveryNumber: UInt64

    /// Makes the metadata of a message of the directory.
    ///
    /// The key `from` has the sending session only when the viewer can see
    /// it, as the field `Sender.session` does, so a filter does not tell of a
    /// session that the viewer cannot see. A message from a user has the
    /// client of the user.
    ///
    /// - Parameters:
    ///   - message: The message of the directory.
    ///   - target: The session that the message went to.
    ///   - visibleSenders: The sending sessions that the viewer can see.
    init(_ message: SessionMessage, to target: SessionsGraphSession, visibleSenders: Set<ULID>) {
        let graphMessage = SessionsGraphMessage(message, to: target)
        self.message = graphMessage
        deliveryNumber = message.deliveryNumber
        id = graphMessage.id.text
        let sender = graphMessage.from.sessionID.flatMap { visibleSenders.contains($0) ? $0.ulidString : nil }
        var facts: [String: MetadataValue] = [
            SessionsGraphMessage.FieldName.id: .text(id),
            SessionsGraphMessage.FieldName.to: .text(target.id.text),
            SessionsGraphMessage.FieldName.text: .text(graphMessage.text),
            SessionsGraphMessage.FieldName.sentAt: .date(message.sentAt),
            SessionsGraphMessage.FieldName.chainDepth: .number(Double(graphMessage.chainDepth)),
            SessionsGraphMessage.FieldName.isRead: .bool(graphMessage.isRead),
        ]
        facts[SessionsGraphMessage.FieldName.from] = (sender ?? graphMessage.from.clientId).map(MetadataValue.text)
        facts[SessionsGraphMessage.FieldName.inReplyTo] = graphMessage.inReplyTo.map { .text($0.text) }
        searchMetadata = SearchMetadata(facts)
    }

    /// The text of the message for the index.
    ///
    /// - Returns: The text.
    func renderBlock() -> String {
        message.text
    }
}

// MARK: - Resolver

extension SessionsGraphResolver {
    /// Resolves `Query.messages`: one page of the unread messages to a
    /// session, in the order of their delivery numbers. The query marks no
    /// message read.
    ///
    /// The session is a part of the identity of the list, so a cursor of the
    /// messages of another session gives `INVALID_CURSOR`.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the visibility.
    ///   - arguments: The session, the filter and the page.
    /// - Returns: The page. A session that the viewer cannot see, or that
    ///   the directory does not have, gives an empty page.
    /// - Throws: ``SessionsRefusal`` (`INVALID_SESSION`) for a session id that
    ///   is not valid, `INVALID_CURSOR` or `INVALID_PAGE_SIZE` for a page that
    ///   is not valid, `INVALID_QUERY` for a filter that does not parse, or an
    ///   error of the directory.
    func messages(
        context: SessionsGraphContext, arguments: SessionsGraphMessagePageArguments
    ) async throws -> Page<SessionsGraphMessage> {
        let id = try SessionsToolInput.requiredSessionID(
            arguments.sessionId.text, parameter: SessionsToolText.sessionIDParameter)
        let request = try PageRequest(size: arguments.first, cursor: arguments.after)
        let page = try FoundationModelsMetadataRegistry.SearchQuery.listPage(
            of: try await Self.messageMetadata(to: id, in: context), filter: arguments.filter,
            order: SessionMessageMetadata.deliveryOrder, request: request, list: SessionNames.messagesField,
            parts: [id.ulidString])
        return page.map(\.message)
    }

    /// The metadata of each unread message to a session, in the order of the
    /// delivery numbers. The protocol of the directory does not state the
    /// order of the inbox, so the list sorts it.
    ///
    /// - Parameters:
    ///   - id: The session.
    ///   - context: The context of the call, which gives the visibility.
    /// - Returns: The metadata, or none when the viewer cannot see the
    ///   session.
    /// - Throws: An error of the directory.
    private static func messageMetadata(
        to id: ULID, in context: SessionsGraphContext
    ) async throws -> [SessionMessageMetadata] {
        guard let target = try await SessionsGraphSession.visible(id, in: context) else {
            return []
        }
        let messages = try await unreadMessages(to: id, in: context).sorted { earlier, later in
            (earlier.deliveryNumber, earlier.id.description) < (later.deliveryNumber, later.id.description)
        }
        let senders = try await ReadInbox.senderSummaries(of: messages) { sender in
            try await context.sessions.summary(of: sender)
        }
        let visibleSenders = Set(senders.keys)
        return messages.map { SessionMessageMetadata($0, to: target, visibleSenders: visibleSenders) }
    }

    /// The unread messages to a session, in the order of the directory.
    ///
    /// The session can go away after the check that the viewer can see it,
    /// so a session that the directory does not have now gives no message,
    /// as `Session.unreadCount` gives 0 for it.
    ///
    /// - Parameters:
    ///   - id: The session.
    ///   - context: The context of the call, which gives the directory.
    /// - Returns: The messages.
    /// - Throws: Each error of the directory other than
    ///   ``SessionDirectoryError/unknownSession(_:)`` of the session.
    private static func unreadMessages(to id: ULID, in context: SessionsGraphContext) async throws -> [SessionMessage] {
        do {
            return try await context.sessions.directory.inbox(of: id, markRead: false)
        } catch SessionDirectoryError.unknownSession(let unknown) where unknown == id {
            return []
        }
    }
}

// MARK: - Schema

extension SessionsGraphAPI {
    /// The `Query.messages` field: the pages of the unread messages to a
    /// session. `messagesField()` is the `messages` field of a session.
    ///
    /// - Returns: The field.
    static func messagePagesField() -> SchemaField {
        Field(SessionNames.messagesField, at: SessionsGraphResolver.messages) {
            Argument("sessionId", at: \.sessionId)
                .description("The session whose messages to read, in any letter case.")
            Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                .description(ListPaging.firstText)
            Argument(GraphQLPage.afterArgument, at: \.after).description(ListPaging.afterText)
            Argument(PageList.filterArgument, at: \.filter)
                .description(
                    "Optional. Only the messages that match this query; none gives each unread message. The keys are "
                        + "the fields of Message. INVALID_QUERY for a filter that does not parse, INVALID_CURSOR for "
                        + "a cursor of another filter or session. "
                        + FoundationModelsMetadataRegistry.SearchQuery.syntaxSummary)
        }
        .description(
            "One page of the unread messages to a session, in the order of their delivery. The query does not mark "
                + "them read. A read mark or a new message between two pages does not break the cursor. A session "
                + "that you cannot see gives an empty page.")
    }

    /// The `MessagePage` type: the page type of Extras for the `Message`
    /// items, with the four page fields and their texts.
    ///
    /// - Returns: The type.
    static func messagePageType() -> SchemaType {
        let page: Graphiti.`Type`<SessionsGraphResolver, SessionsGraphContext, Page<SessionsGraphMessage>> =
            GraphQLPage.objectType(of: SessionsGraphMessage.self, itemType: SessionsGraphMessage.typeName)
        return page.description("One page of the unread messages to a session.")
    }
}
