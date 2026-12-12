// The message pages of the `sessions` GraphQL endpoint (cards ^aqf5fh4 and
// ^1jx1xzr): the `messages` query, which gives the read and unread messages to
// a session in pages, in the order of their delivery numbers
// (`SessionMessage.deliveryNumber`). The pages come from the page of the
// directory (`SessionDirectory.messages(of:after:first:)`), which gives no
// count, so the page of the query has no `total`.
//
// The cursor is a keyset on the delivery number. A read mark between two
// pages does not change the list, and a new message comes after each message
// that the cursor did not show. A session never gives one number two times,
// so the time and the id of a message never decide the order: two messages of
// one millisecond keep their delivery order. The endpoint keeps the order of
// the directory, and it does not sort.
//
// The filter is a query of the metadata registry (`SearchQuery`), which each
// message must pass as an item of `SearchQuery.listPage` does. Its keys are
// the names of the fields of the `Message` type, and the key `read`
// (`is:read`, `not:read`).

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
/// (``SessionsGraphMessage/FieldName``), and the key ``readKey``, for
/// `is:read` and `not:read`.
struct SessionMessageMetadata: SearchableMetadata {
    /// The number of the digits of the largest delivery number,
    /// `UInt64.max`.
    static let deliveryNumberDigits = String(UInt64.max).count

    /// The filter key of the read flag, for `is:read` and `not:read`. It is
    /// beside the key of the field `isRead`, and has the same value.
    static let readKey = "read"

    /// The order value of a delivery number, for the cursors of the pages.
    /// The order value is the number as a text of ``deliveryNumberDigits``
    /// digits, with zeros at the start, because an integer order value is an
    /// `Int64`: the text order of such texts is the order of each `UInt64`.
    ///
    /// - Parameter number: The delivery number.
    /// - Returns: The text of ``orderText(of:)``.
    static func orderValue(of number: UInt64) -> PageOrderValue {
        .text(orderText(of: number))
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
            Self.readKey: .bool(graphMessage.isRead),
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
    /// Resolves `Query.messages`: one page of the read and unread messages to
    /// a session, in the order of their delivery numbers. The query marks no
    /// message read, and it gives no `total`, because the page of the
    /// directory gives no count.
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
    ///   is not valid, `INVALID_PAGE_SIZE` for a page size that is not valid,
    ///   `INVALID_QUERY` for a filter that does not parse (before the check of
    ///   the cursor), `INVALID_CURSOR` for a cursor of another list, or an
    ///   error of the directory.
    func messages(
        context: SessionsGraphContext, arguments: SessionsGraphMessagePageArguments
    ) async throws -> Page<SessionsGraphMessage> {
        let id = try SessionsToolInput.requiredSessionID(
            arguments.sessionId.text, parameter: SessionsToolText.sessionIDParameter)
        let request = try PageRequest(size: arguments.first, cursor: arguments.after)
        let query = try CatalogListFilter.text(of: arguments.filter).map { text in
            try FoundationModelsMetadataRegistry.SearchQuery(parsing: text, timeZone: .current)
        }
        let list = PageList(SessionNames.messagesField, filter: arguments.filter, parts: [id.ulidString])
        let after = try Self.deliveryNumber(of: request.after(in: list))
        let scan = try await SessionMessageScan.make(
            from: SessionMessageSource.make(id, in: context), after: after, size: request.size, query: query)
        return scan.page(isFirst: request.after == nil, in: list).map(\.message)
    }

    /// The delivery number in a cursor of `Query.messages`.
    ///
    /// - Parameter cursor: The cursor, or `nil` for the first page.
    /// - Returns: The delivery number of the last message of the page before,
    ///   or `nil` for the first page.
    /// - Throws: `PageError.invalidCursor` for a cursor with no delivery
    ///   number.
    private static func deliveryNumber(of cursor: PageCursor?) throws(PageError) -> UInt64? {
        guard let cursor else {
            return nil
        }
        guard case .text(let text) = cursor.orderValue, let number = UInt64(text) else {
            throw .invalidCursor
        }
        return number
    }
}

// MARK: - The source of the messages

/// The pages of the directory of the messages to one session, for the scan of
/// `Query.messages`, and the metadata of each message of a page.
private struct SessionMessageSource {
    /// The session.
    let id: ULID

    /// The session as the endpoint gives it, or `nil` when the viewer cannot
    /// see it.
    let target: SessionsGraphSession?

    /// The context of the call, which gives the directory and the
    /// visibility.
    let context: SessionsGraphContext

    /// Makes the source of the messages to a session. It reads the summary
    /// of the session, to know if the viewer can see it.
    ///
    /// - Parameters:
    ///   - id: The session.
    ///   - context: The context of the call.
    /// - Returns: The source.
    /// - Throws: An error of the directory.
    static func make(_ id: ULID, in context: SessionsGraphContext) async throws -> SessionMessageSource {
        SessionMessageSource(
            id: id, target: try await SessionsGraphSession.visible(id, in: context), context: context)
    }

    /// One page of the directory, in the order of the delivery numbers.
    ///
    /// The session can go away after the check that the viewer can see it,
    /// so a session that the directory does not have now gives an empty page
    /// with no more messages, as `Session.unreadCount` gives 0 for it. A
    /// session that the viewer cannot see gives the same page.
    ///
    /// - Parameters:
    ///   - after: The delivery number of the last message of the page before,
    ///     or `nil` for the first page.
    ///   - first: The most messages of the page.
    /// - Returns: The page.
    /// - Throws: Each error of the directory other than
    ///   ``SessionDirectoryError/unknownSession(_:)`` of the session.
    func page(after: UInt64?, first: Int) async throws -> SessionMessagePage {
        let empty = SessionMessagePage(messages: [], hasMoreMessages: false)
        guard target != nil else {
            return empty
        }
        do {
            return try await context.sessions.directory.messages(of: id, after: after, first: first)
        } catch SessionDirectoryError.unknownSession(let unknown) where unknown == id {
            return empty
        }
    }

    /// The metadata of each message of a page of the directory, in the same
    /// order.
    ///
    /// - Parameter messages: The messages.
    /// - Returns: The metadata, or none when the viewer cannot see the
    ///   session.
    /// - Throws: An error of the directory.
    func metadata(of messages: [SessionMessage]) async throws -> [SessionMessageMetadata] {
        guard let target else {
            return []
        }
        let senders = try await ReadMessage.senderSummaries(of: messages) { sender in
            try await context.sessions.summary(of: sender)
        }
        let visibleSenders = Set(senders.keys)
        return messages.map { SessionMessageMetadata($0, to: target, visibleSenders: visibleSenders) }
    }
}

// MARK: - The scan

/// The messages that match the filter of one page of `Query.messages`, read
/// from the pages of the directory.
///
/// The scan asks the directory for pages of the size of the request plus one,
/// and stops when it has more matches than the request, or when the
/// directory has no more messages. The extra match tells that a next page
/// exists. A filter that matches few messages can thus read many pages of the
/// directory for one page of the result. The scan keeps the order of
/// the directory, and it does not sort.
private struct SessionMessageScan {
    /// The messages that match the filter, in the order of the directory.
    /// There are more than ``size`` of them only when a next page exists.
    let matches: [SessionMessageMetadata]

    /// The most messages of the page.
    let size: Int

    /// The keys of the filter that no scanned message has.
    let unknownKeys: Set<String>

    /// Reads the pages of the directory until the scan has more matches
    /// than `size`, or until no more messages follow.
    ///
    /// The query is a query of the metadata registry. Each message must pass
    /// it as an item of a list passes the filter of `SearchQuery.listPage`:
    /// with no default query.
    ///
    /// A page of the directory with no message and with more messages after
    /// it breaks the contract of the directory, and the scan could then read
    /// the same page with no end. The scan logs it, stops a debug build, and
    /// ends there.
    ///
    /// - Parameters:
    ///   - source: The pages of the directory.
    ///   - after: The delivery number of the last message of the page before,
    ///     or `nil` for the first page.
    ///   - size: The most messages of the page.
    ///   - query: The query that each message must match, or `nil` for each
    ///     message.
    /// - Returns: The scan.
    /// - Throws: An error of the directory.
    static func make(
        from source: SessionMessageSource, after: UInt64?, size: Int,
        query: FoundationModelsMetadataRegistry.SearchQuery?
    ) async throws -> SessionMessageScan {
        let scanSize = size + 1
        var matches: [SessionMessageMetadata] = []
        var unknownKeys = Set(query?.unknownKeys(in: [] as [SessionMessageMetadata]) ?? [])
        var keyset = after
        var hasMoreMessages = true
        // A loop and not a `map`: each page of the directory starts after the
        // page before it.
        while hasMoreMessages, matches.count < scanSize {
            let page = try await source.page(after: keyset, first: scanSize)
            let metadata = try await source.metadata(of: page.messages)
            matches += metadata.filter { item in query?.matches(item, defaultQuery: nil) ?? true }
            unknownKeys.formIntersection(query?.unknownKeys(in: metadata) ?? [])
            keyset = page.messages.last?.deliveryNumber ?? keyset
            hasMoreMessages = Self.hasMoreMessages(after: page, of: source)
        }
        return SessionMessageScan(matches: matches, size: size, unknownKeys: unknownKeys)
    }

    /// Tells if more messages follow a page of the directory.
    ///
    /// - Parameters:
    ///   - page: The page.
    ///   - source: The source of the page, for the log.
    /// - Returns: The flag of the page, or false for a page with no message
    ///   that tells of more messages: the keyset of the scan cannot move after
    ///   such a page.
    private static func hasMoreMessages(after page: SessionMessagePage, of source: SessionMessageSource) -> Bool {
        guard page.messages.isEmpty, page.hasMoreMessages else {
            return page.hasMoreMessages
        }
        let message = "the directory gave an empty page of the messages to \(source.id) with more messages after it"
        MultitoolTelemetry.logger.error("\(message)")
        assertionFailure(message)
        return false
    }

    /// The page of the scan: the first `size` matches. The cursor of the next
    /// page is the delivery number of the last match of the page, never of
    /// the last scanned message, so the next page reads again from there and
    /// misses no match.
    ///
    /// The page does not come from `ListPaging.page`, because that function
    /// always sets `total` to the count of the items, and this page gives
    /// `total` null. It uses `Page.init` and `PageCursor`, the public API of
    /// Extras for a store that makes its own pages.
    ///
    /// - Parameters:
    ///   - isFirst: True for the first page, which gives the unknown keys of
    ///     the filter when it is empty.
    ///   - list: The identity of the list, which each cursor holds.
    /// - Returns: The page, with no `total`.
    func page(isFirst: Bool, in list: PageList) -> Page<SessionMessageMetadata> {
        let shown = Array(matches.prefix(size))
        let cursors = shown.map { metadata in
            PageCursor(
                id: metadata.id, orderValue: SessionMessageMetadata.orderValue(of: metadata.deliveryNumber),
                list: list.key
            ).text
        }
        let page = Page(items: shown, nextCursor: matches.count > size ? cursors.last : nil, cursors: cursors)
        guard isFirst, shown.isEmpty else {
            return page
        }
        return page.withUnknownKeys(Array(unknownKeys))
    }
}

// MARK: - Schema

extension SessionsGraphAPI {
    /// The text of the argument `filter` of `Query.messages`. It names the
    /// keys of ``SessionMessageMetadata``: the fields of `Message`, and
    /// `read`. A message has no tag, no `created` and no `updated`.
    static let messagesFilterText =
        "Optional. Only the messages that match this query; none gives each message. `is:read` and `not:read` "
        + "test the read flag. A filter that matches few messages can read "
        + "many messages for one page. INVALID_QUERY for a filter that does not parse, INVALID_CURSOR for "
        + "a cursor of another filter or session. "
        + FoundationModelsMetadataRegistry.SearchQuery.syntaxText(
            keys: [
                SessionsGraphMessage.FieldName.id, SessionsGraphMessage.FieldName.from,
                SessionsGraphMessage.FieldName.to, SessionsGraphMessage.FieldName.text,
                SessionsGraphMessage.FieldName.inReplyTo, SessionsGraphMessage.FieldName.chainDepth,
                SessionsGraphMessage.FieldName.isRead, SessionMessageMetadata.readKey,
            ],
            dateKeys: [SessionsGraphMessage.FieldName.sentAt])

    /// The `Query.messages` field: the pages of the read and unread messages
    /// to a session. `messagesField()` is the `messages` field of a session.
    ///
    /// - Returns: The field.
    static func messagePagesField() -> SchemaField {
        Field(SessionNames.messagesField, at: SessionsGraphResolver.messages) {
            Argument("sessionId", at: \.sessionId)
                .description("The session whose messages to read, in any letter case.")
            Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                .description(ListPaging.firstText)
            Argument(GraphQLPage.afterArgument, at: \.after).description(ListPaging.afterText)
            Argument(PageList.filterArgument, at: \.filter).description(messagesFilterText)
        }
        .description(
            "One page of the read and unread messages to a session, in the order of their delivery, each with "
                + "isRead. The query does not mark them read. total is null. A read mark or a new message between two "
                + "pages does not break the cursor. A session that you cannot see gives an empty page.")
    }

    /// The `MessagePage` type: the page type of Extras for the `Message`
    /// items, with the four page fields and their texts.
    ///
    /// - Returns: The type.
    static func messagePageType() -> SchemaType {
        let page: Graphiti.`Type`<SessionsGraphResolver, SessionsGraphContext, Page<SessionsGraphMessage>> =
            GraphQLPage.objectType(of: SessionsGraphMessage.self, itemType: SessionsGraphMessage.typeName)
        return page.description("One page of the read and unread messages to a session.")
    }
}
