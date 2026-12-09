// `SessionsGraphMessagePageTests` — the behavioral suite of the `messages`
// query of the `sessions` GraphQL endpoint (cards ^aqf5fh4 and ^1jx1xzr): the
// read and unread messages to a session in pages, in the order of their
// delivery numbers, with a cursor that a read mark and a new message do not
// break.
//
// Each case uses its own directory, with the fixed clock of the fixtures. A
// case that needs messages that the in-memory directory cannot make (two
// messages in one millisecond whose ids sort against their delivery numbers,
// or a message from a session that the directory does not have) gives fixed
// messages through `ForwardingSessionDirectory.inboxMessages`. No case waits.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for `Query.messages` of the `sessions` endpoint.
@Suite("SessionsGraphMessagePageTests")
struct SessionsGraphMessagePageTests {

    // MARK: - Constants

    /// The shared fixtures of the sessions tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The name of the field.
    private static let field = SessionNames.messagesField

    /// The count of the messages that each case of the in-memory directory
    /// sends: two pages of ``pageSize``.
    private static let sentCount = 4

    /// The size of each page of a case.
    private static let pageSize = 2

    /// The count of the first messages that a case of the read flags marks
    /// read. The other messages stay unread.
    private static let readCount = 2

    /// The count of the messages of the case of a filter that matches few
    /// messages: more than two pages of the directory, which reads
    /// ``pageSize`` + 1 messages for each page.
    private static let spreadCount = 8

    /// The places in the delivery order of the read messages of the case of
    /// a filter that matches few messages. The first two matches are on two
    /// pages of the directory, and the third match is on a third page.
    private static let spreadReadPlaces = [1, 5, 7]

    /// A filter whose key no message has.
    private static let unknownKeyFilter = "nokey:x"

    /// The key of ``unknownKeyFilter``.
    private static let unknownKey = "nokey"

    /// A filter that does not parse: a group with no end.
    private static let brokenFilter = "is:read ("

    /// The ids of the fixed messages, each with the same time part, so the
    /// three ids are of one millisecond. The id order is the opposite of the
    /// delivery order: the first id is of the newest delivery.
    private static let oneMillisecondIDs = [
        "01JZ0000000000000000000001", "01JZ0000000000000000000002", "01JZ0000000000000000000003",
    ]

    /// The client of the user that sends the first fixed message.
    private static let phoneClient = "phone"

    /// The client of the user that sends each other fixed message.
    private static let laptopClient = "laptop"

    /// A session that sends a message and that the directory does not have,
    /// so no viewer can see it.
    private static let unknownSender = "01JZ00000000000000000000S1"

    // MARK: - Helpers

    /// One page of a `messages` response.
    private struct Page {
        /// The message ids of the page, in order.
        let ids: [String]

        /// The `isRead` flag of each message of the page, in order.
        let readFlags: [Bool]

        /// The cursor of the next page, or `nil` on the last page.
        let nextCursor: String?

        /// The count of the messages of the whole list.
        let total: Int?

        /// The filter keys that no message of the list has.
        let unknownKeys: [String]

        /// The code of each error.
        let codes: [String]

        /// The count of the errors, with a code or not.
        let errorCount: Int
    }

    /// Reads one page of the messages to a session.
    ///
    /// - Parameters:
    ///   - session: The session.
    ///   - first: The page size, or `nil` for the default.
    ///   - after: The cursor, or `nil` for the first page.
    ///   - filter: The filter, or `nil` for none.
    ///   - endpoint: The endpoint.
    /// - Returns: The page.
    /// - Throws: What the endpoint throws.
    private static func page(
        of session: ULID, first: Int? = nil, after: String? = nil, filter: String? = nil,
        on endpoint: SessionsGraph
    ) async throws -> Page {
        var variables: [String: Map] = ["sessionId": .string(session.ulidString)]
        variables["first"] = first.map { .number(Number($0)) }
        variables["after"] = after.map(Map.string)
        variables["filter"] = filter.map(Map.string)
        let reply = try await GraphQLReply.run(
            "query($sessionId: ID!, $first: Int, $after: String, $filter: String) { "
                + "\(field)(sessionId: $sessionId, first: $first, after: $after, filter: $filter) "
                + "{ items { id isRead } nextCursor total unknownKeys } }",
            variables: variables, viewer: GraphQLViewer(clientId: Fixtures.userClientID), on: endpoint)
        let object = reply.data?[field] as? [String: Any]
        let items = object?["items"] as? [[String: Any]] ?? []
        return Page(
            ids: items.compactMap { $0["id"] as? String }, readFlags: items.compactMap { $0["isRead"] as? Bool },
            nextCursor: object?["nextCursor"] as? String, total: object?["total"] as? Int,
            unknownKeys: object?["unknownKeys"] as? [String] ?? [], codes: reply.codes,
            errorCount: reply.messages.count)
    }

    /// A directory with the fixed clock of the fixtures.
    ///
    /// - Returns: The directory.
    private static func fixedClockDirectory() -> InMemorySessionDirectory {
        InMemorySessionDirectory(now: { Fixtures.fixedDate })
    }

    /// Registers a session and sends ``sentCount`` messages of the user to
    /// it.
    ///
    /// - Parameter directory: The directory.
    /// - Returns: The session and the ids of the messages, in the order of
    ///   delivery.
    /// - Throws: What the directory throws.
    private static func sessionWithMessages(
        in directory: InMemorySessionDirectory
    ) async throws -> (session: ULID, sent: [String]) {
        let (session, sent) = try await Fixtures.sessionWithUserMessages(sentCount, in: directory)
        return (session, sent.map(\.description))
    }

    /// Marks read the message at `index` of `sent` and each message before it.
    ///
    /// - Parameters:
    ///   - index: The place of the last message to mark, in `sent`.
    ///   - sent: The ids of the messages, in the order of delivery.
    ///   - session: The session that got them.
    ///   - directory: The directory.
    /// - Throws: What the directory throws, or an error when the id is not a
    ///   ULID.
    private static func markRead(
        through index: Int, of sent: [String], to session: ULID, in directory: InMemorySessionDirectory
    ) async throws {
        let id = try #require(ULID(ulidString: sent[index]))
        _ = try await directory.markRead(.throughMessage(MailID(id)), of: session)
    }

    /// A directory whose first ``readCount`` messages of ``sentCount`` are
    /// read.
    ///
    /// - Returns: The directory, the session, and the ids of the messages in
    ///   the order of delivery.
    /// - Throws: What the directory throws.
    private static func partlyReadSession() async throws -> (
        directory: InMemorySessionDirectory, session: ULID, sent: [String]
    ) {
        let directory = fixedClockDirectory()
        let (session, sent) = try await sessionWithMessages(in: directory)
        try await markRead(through: readCount - 1, of: sent, to: session, in: directory)
        return (directory, session, sent)
    }

    /// A forwarding directory over a directory with the fixed clock, with one
    /// registered session. A case then sets what the inbox of the session
    /// gives.
    ///
    /// - Returns: The directory and the session.
    private static func forwardingDirectory() -> (directory: ForwardingSessionDirectory, session: ULID) {
        let backing = fixedClockDirectory()
        let target = Fixtures.summary()
        backing.register(target)
        return (ForwardingSessionDirectory(backing: backing), target.id)
    }

    /// A directory whose inbox gives fixed messages to a registered session,
    /// in the order that `messages` gives them.
    ///
    /// - Parameter messages: Makes the messages to the session.
    /// - Returns: The directory and the session.
    /// - Throws: What `messages` throws.
    private static func inbox(
        of messages: (ULID) throws -> [SessionMessage]
    ) rethrows -> (directory: ForwardingSessionDirectory, session: ULID) {
        var (directory, session) = forwardingDirectory()
        directory.inboxMessages = try messages(session)
        return (directory, session)
    }

    /// One message of the fixed time of the fixtures, with the text of the
    /// user.
    ///
    /// - Parameters:
    ///   - id: The id of the message.
    ///   - sender: The session or the user that sent it.
    ///   - session: The session that got it.
    ///   - deliveryNumber: Its place in the delivery order of the session.
    /// - Returns: The message.
    private static func message(
        id: MailID = MailID(), from sender: SessionMessageSender, to session: ULID, deliveryNumber: UInt64
    ) -> SessionMessage {
        SessionMessage(
            id: id, from: sender, to: session, text: Fixtures.userMessageText, sentAt: Fixtures.fixedDate,
            deliveryNumber: deliveryNumber, chainDepth: 1)
    }

    /// The ids of ``oneMillisecondIDs``.
    ///
    /// - Returns: The ids, in the order of their text.
    /// - Throws: An error when a fixed id is not a ULID.
    private static func oneMillisecondMailIDs() throws -> [MailID] {
        try oneMillisecondIDs.map { MailID(try #require(ULID(ulidString: $0))) }
    }

    /// A directory that gives three fixed messages of one millisecond to a
    /// registered session, in the order of their delivery numbers. The id
    /// order is the opposite of the delivery order, so an endpoint that sorts
    /// by the time or by the id changes the order of the directory. The first
    /// id, which is of the newest delivery, is from ``phoneClient``, and each
    /// other one from ``laptopClient``.
    ///
    /// - Returns: The directory, the session, and the message ids in the order
    ///   of delivery.
    /// - Throws: An error when a fixed id is not a ULID.
    private static func oneMillisecondInbox() throws -> (
        directory: ForwardingSessionDirectory, session: ULID, deliveryOrder: [String]
    ) {
        let ids = try oneMillisecondMailIDs()
        let (directory, session) = inbox { target in
            ids.enumerated().reversed().map { index, id in
                message(
                    id: id, from: .user(clientID: index == 0 ? phoneClient : laptopClient), to: target,
                    deliveryNumber: UInt64(ids.count - index))
            }
        }
        return (directory, session, oneMillisecondIDs.reversed())
    }

    // MARK: - The cursor

    @Test("a read mark between two pages keeps the cursor: the second page gives the next messages")
    func aReadMarkKeepsTheCursor() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, sent) = try await Self.sessionWithMessages(in: directory)
        let endpoint = SessionsGraph.endpoint(of: directory)
        let firstPage = try await Self.page(of: session, first: Self.pageSize, on: endpoint)
        let cursor = try #require(firstPage.nextCursor, "codes: \(firstPage.codes)")
        let lastShown = try #require(firstPage.ids.last.flatMap(ULID.init(ulidString:)))
        _ = try await directory.markRead(.throughMessage(MailID(lastShown)), of: session)

        let secondPage = try await Self.page(of: session, first: Self.pageSize, after: cursor, on: endpoint)

        #expect(secondPage.ids == Array(sent.dropFirst(Self.pageSize)), "codes: \(secondPage.codes)")
    }

    @Test("a read mark of a message of the next page keeps that message on the next page, with isRead true")
    func aReadMarkKeepsTheNextPage() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, sent) = try await Self.sessionWithMessages(in: directory)
        let endpoint = SessionsGraph.endpoint(of: directory)
        let firstPage = try await Self.page(of: session, first: Self.pageSize, on: endpoint)
        let cursor = try #require(firstPage.nextCursor, "codes: \(firstPage.codes)")
        try await Self.markRead(through: Self.pageSize, of: sent, to: session, in: directory)

        let secondPage = try await Self.page(of: session, first: Self.pageSize, after: cursor, on: endpoint)

        #expect(
            secondPage.ids == Array(sent.dropFirst(Self.pageSize)) && secondPage.readFlags == [true, false],
            "codes: \(secondPage.codes)")
    }

    @Test("a new message between two pages comes after the messages that the first page did not show")
    func aNewMessageComesLast() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, sent) = try await Self.sessionWithMessages(in: directory)
        let endpoint = SessionsGraph.endpoint(of: directory)
        let cursor = try #require(try await Self.page(of: session, first: Self.pageSize, on: endpoint).nextCursor)
        let newMessage = try #require(try await Fixtures.sendUserMessages(1, to: session, in: directory).first)

        let secondPage = try await Self.page(of: session, after: cursor, on: endpoint)

        #expect(secondPage.ids == Array(sent.dropFirst(Self.pageSize)) + [newMessage.description])
    }

    @Test("a cursor of the messages of another session gives INVALID_CURSOR")
    func aCursorOfAnotherSessionIsRefused() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, _) = try await Self.sessionWithMessages(in: directory)
        let (otherSession, _) = try await Self.sessionWithMessages(in: directory)
        let endpoint = SessionsGraph.endpoint(of: directory)
        let cursor = try #require(try await Self.page(of: session, first: Self.pageSize, on: endpoint).nextCursor)

        let page = try await Self.page(of: otherSession, after: cursor, on: endpoint)

        #expect(page.codes == [PageError.invalidCursor.code])
    }

    // MARK: - The order

    @Test("the endpoint keeps the order of the directory for messages of one millisecond, and does not sort by id")
    func oneMillisecondKeepsTheDirectoryOrder() async throws {
        let (directory, session, deliveryOrder) = try Self.oneMillisecondInbox()

        let page = try await Self.page(of: session, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == deliveryOrder, "codes: \(page.codes)")
    }

    @Test("the endpoint keeps the order of the directory for delivery numbers above the largest Int64, over a cursor")
    func aLargeDeliveryNumberKeepsTheDirectoryOrder() async throws {
        let ids = try Self.oneMillisecondMailIDs()
        let (directory, session) = Self.inbox { target in
            [
                Self.message(
                    id: ids[1], from: .user(clientID: Self.phoneClient), to: target, deliveryNumber: .max - 1),
                Self.message(id: ids[0], from: .user(clientID: Self.phoneClient), to: target, deliveryNumber: .max),
            ]
        }

        let endpoint = SessionsGraph.endpoint(of: directory)
        let firstPage = try await Self.page(of: session, first: 1, on: endpoint)
        let cursor = try #require(firstPage.nextCursor, "codes: \(firstPage.codes)")

        let lastPage = try await Self.page(of: session, first: 1, after: cursor, on: endpoint)

        #expect(
            firstPage.ids + lastPage.ids == [ids[1].description, ids[0].description] && lastPage.nextCursor == nil,
            "codes: \(lastPage.codes)")
    }

    // MARK: - The page

    @Test("total is null on each page, because the page of the directory gives no count")
    func totalIsNull() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, _) = try await Self.sessionWithMessages(in: directory)
        let endpoint = SessionsGraph.endpoint(of: directory)
        let firstPage = try await Self.page(of: session, first: Self.pageSize, on: endpoint)
        let cursor = try #require(firstPage.nextCursor, "codes: \(firstPage.codes)")

        let secondPage = try await Self.page(of: session, first: Self.pageSize, after: cursor, on: endpoint)

        #expect([firstPage.total, secondPage.total] == [nil, nil], "codes: \(secondPage.codes)")
    }

    @Test("the last page, of read messages, has no nextCursor")
    func theLastPageHasNoCursor() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, sent) = try await Self.sessionWithMessages(in: directory)
        try await Self.markRead(through: Self.sentCount - 1, of: sent, to: session, in: directory)
        let endpoint = SessionsGraph.endpoint(of: directory)
        let firstPage = try await Self.page(of: session, first: Self.pageSize, on: endpoint)
        let cursor = try #require(firstPage.nextCursor, "codes: \(firstPage.codes)")

        let lastPage = try await Self.page(of: session, first: Self.pageSize, after: cursor, on: endpoint)

        #expect(
            lastPage.ids == Array(sent.dropFirst(Self.pageSize)) && lastPage.nextCursor == nil,
            "codes: \(lastPage.codes)")
    }

    @Test("the pages of messages conform, and a cursor of one session or filter opens no other list")
    func thePagesConform() async throws {
        let directory = Self.fixedClockDirectory()
        let target = Fixtures.summary()
        let other = Fixtures.summary()
        directory.register(target)
        directory.register(other)
        _ = try await Fixtures.sendUserMessages(GraphQLPageConformance.itemCount, to: target.id, in: directory)
        // The check sends the cursor of the first page of messages to each
        // other list. A real searcher and a real host refuse a cursor that they
        // did not give: the searcher of this case gives no cursor, so it
        // refuses each one, and the host refuses that cursor.
        let firstCursor = try #require(
            try await Self.page(of: target.id, on: SessionsGraph.endpoint(of: directory)).nextCursor)
        let endpoint = SessionsGraph.endpoint(
            of: directory, searcher: RecordingQuerySearcher(failure: SessionSearchError.invalidCursor(firstCursor)),
            externalSessionHost: FakeExternalSessionHost(invalidCursor: firstCursor))

        let problems = await GraphQLPageConformance.problems(
            ofList: Self.field, on: endpoint, arguments: #"sessionId: "\#(target.id.ulidString)""#,
            otherValues: ["sessionId": #""\#(other.id.ulidString)""#, "filter": #""isRead:false""#],
            otherLists: ["searchSessions": #"query: "a""#])

        #expect(problems == [])
    }

    @Test("a session that the directory does not have gives an empty page")
    func anUnknownSessionGivesAnEmptyPage() async throws {
        let directory = Self.fixedClockDirectory()

        let page = try await Self.page(of: ULID(), on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids.isEmpty && page.total == nil && page.codes.isEmpty, "codes: \(page.codes)")
    }

    @Test("a session that goes away between the check of the session and the read of its inbox gives an empty page")
    func aSessionThatGoesAwayGivesAnEmptyPage() async throws {
        var (directory, session) = Self.forwardingDirectory()
        directory.inboxError = .unknownSession(session)

        let page = try await Self.page(of: session, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids.isEmpty && page.total == nil && page.codes.isEmpty, "codes: \(page.codes)")
    }

    // MARK: - The read flags

    @Test("a page gives the read and the unread messages, each with its isRead flag")
    func aPageGivesReadAndUnreadMessages() async throws {
        let (directory, session, sent) = try await Self.partlyReadSession()

        let page = try await Self.page(of: session, on: SessionsGraph.endpoint(of: directory))

        #expect(
            page.ids == sent && page.readFlags == sent.indices.map { $0 < Self.readCount }, "codes: \(page.codes)")
    }

    @Test("the filter is:read gives only the read messages")
    func isReadGivesTheReadMessages() async throws {
        let (directory, session, sent) = try await Self.partlyReadSession()

        let page = try await Self.page(of: session, filter: "is:read", on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == Array(sent.prefix(Self.readCount)), "codes: \(page.codes)")
    }

    @Test("a filter that matches few messages over more pages of the directory gives a full page, then the rest")
    func aSparseFilterGivesAFullPage() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, mailIDs) = try await Fixtures.sessionWithUserMessages(Self.spreadCount, in: directory)
        for place in Self.spreadReadPlaces {
            _ = try await directory.markRead(.message(mailIDs[place]), of: session)
        }
        let read = Self.spreadReadPlaces.map { mailIDs[$0].description }
        let endpoint = SessionsGraph.endpoint(of: directory)
        let firstPage = try await Self.page(of: session, first: Self.pageSize, filter: "is:read", on: endpoint)
        let cursor = try #require(firstPage.nextCursor, "codes: \(firstPage.codes)")

        let nextPage = try await Self.page(
            of: session, first: Self.pageSize, after: cursor, filter: "is:read", on: endpoint)

        #expect(
            firstPage.ids + nextPage.ids == read && firstPage.ids.count == Self.pageSize
                && nextPage.nextCursor == nil, "codes: \(nextPage.codes)")
    }

    @Test("the filter not:read gives only the unread messages")
    func notReadGivesTheUnreadMessages() async throws {
        let (directory, session, sent) = try await Self.partlyReadSession()

        let page = try await Self.page(of: session, filter: "not:read", on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == Array(sent.dropFirst(Self.readCount)), "codes: \(page.codes)")
    }

    @Test("the filter isRead:true gives the same messages as is:read")
    func theFieldKeyStaysBesideTheReadKey() async throws {
        let (directory, session, _) = try await Self.partlyReadSession()
        let endpoint = SessionsGraph.endpoint(of: directory)
        let byReadKey = try await Self.page(of: session, filter: "is:read", on: endpoint)

        let byFieldKey = try await Self.page(of: session, filter: "isRead:true", on: endpoint)

        #expect(!byReadKey.ids.isEmpty && byFieldKey.ids == byReadKey.ids, "codes: \(byFieldKey.codes)")
    }

    @Test("a filter that matches exactly first messages, with no match after them, gives no nextCursor")
    func exactlyFirstMatchesGiveNoCursor() async throws {
        let (directory, session, sent) = try await Self.partlyReadSession()

        let page = try await Self.page(
            of: session, first: Self.readCount, filter: "is:read", on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == Array(sent.prefix(Self.readCount)) && page.nextCursor == nil, "codes: \(page.codes)")
    }

    @Test("the scan asks the directory for pages of first + 1, each after the last message of the page before")
    func theScanReadsPagesOfFirstPlusOne() async throws {
        let backing = Self.fixedClockDirectory()
        let (session, mailIDs) = try await Fixtures.sessionWithUserMessages(Self.spreadCount, in: backing)
        for place in Self.spreadReadPlaces {
            _ = try await backing.markRead(.message(mailIDs[place]), of: session)
        }
        let recorder = SessionDirectoryPageRequests()
        let endpoint = SessionsGraph.endpoint(
            of: ForwardingSessionDirectory(backing: backing, pageRequests: recorder))
        let scanSize = Self.pageSize + 1

        _ = try await Self.page(of: session, first: Self.pageSize, filter: "is:read", on: endpoint)

        // The in-memory directory gives the delivery numbers 1, 2, 3, … in
        // the order of the sends, so each page of the directory ends at a
        // multiple of `scanSize`.
        let expected = [nil, UInt64(scanSize), UInt64(2 * scanSize)].map { after in
            SessionDirectoryPageRequests.Request(after: after, first: scanSize)
        }
        #expect(recorder.requests == expected)
    }

    // MARK: - The filter

    @Test("a key that no message has, over more than one page of the directory, is an unknown key of the page")
    func anUnknownKeyOverManyPagesIsReported() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, _) = try await Self.sessionWithMessages(in: directory)

        let page = try await Self.page(
            of: session, first: 1, filter: Self.unknownKeyFilter, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids.isEmpty && page.unknownKeys == [Self.unknownKey], "codes: \(page.codes)")
    }

    @Test("is:read on a session with no read message gives an empty page, and read is not an unknown key")
    func theReadKeyIsKnownWithNoReadMessage() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, _) = try await Self.sessionWithMessages(in: directory)

        let page = try await Self.page(of: session, filter: "is:read", on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids.isEmpty && page.unknownKeys.isEmpty && page.codes.isEmpty, "codes: \(page.codes)")
    }

    @Test("a filter on a session with no message gives its key as an unknown key")
    func aFilterOnAnEmptySessionGivesItsKey() async throws {
        let (directory, session) = Self.forwardingDirectory()

        let page = try await Self.page(
            of: session, filter: Self.unknownKeyFilter, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids.isEmpty && page.unknownKeys == [Self.unknownKey], "codes: \(page.codes)")
    }

    @Test("a filter that does not parse gives INVALID_QUERY on a session with no message")
    func aBrokenFilterIsRefusedOnAnEmptySession() async throws {
        let (directory, session) = Self.forwardingDirectory()

        let page = try await Self.page(
            of: session, filter: Self.brokenFilter, on: SessionsGraph.endpoint(of: directory))

        #expect(page.codes == [SearchQueryError.code])
    }

    @Test("a filter that does not parse gives INVALID_QUERY on a session that the viewer cannot see")
    func aBrokenFilterIsRefusedOnAnUnknownSession() async throws {
        let directory = Self.fixedClockDirectory()

        let page = try await Self.page(
            of: ULID(), filter: Self.brokenFilter, on: SessionsGraph.endpoint(of: directory))

        #expect(page.codes == [SearchQueryError.code])
    }

    @Test("a filter that does not parse, with a cursor of the list with no filter, gives INVALID_QUERY")
    func aBrokenFilterIsRefusedBeforeTheCursor() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, _) = try await Self.sessionWithMessages(in: directory)
        let endpoint = SessionsGraph.endpoint(of: directory)
        let cursor = try #require(try await Self.page(of: session, first: Self.pageSize, on: endpoint).nextCursor)

        let page = try await Self.page(of: session, after: cursor, filter: Self.brokenFilter, on: endpoint)

        #expect(page.codes == [SearchQueryError.code])
    }

    // MARK: - The errors of the directory

    @Test("an unknownSession error of another session is an error of the query, not an empty page")
    func anErrorOfAnotherSessionIsAnError() async throws {
        var (directory, session) = Self.forwardingDirectory()
        directory.inboxError = .unknownSession(ULID())

        let page = try await Self.page(of: session, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids.isEmpty && page.errorCount == 1, "codes: \(page.codes)")
    }

    // MARK: - The names

    @Test("messages takes session for sessionId and cursor for after, as the other fields of the noun do")
    func messagesTakesTheAliasesOfTheNoun() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, sent) = try await Self.sessionWithMessages(in: directory)
        let endpoint = SessionsGraph.endpoint(of: directory)
        let cursor = try #require(try await Self.page(of: session, first: Self.pageSize, on: endpoint).nextCursor)

        let reply = try await GraphQLReply.run(
            #"{ \#(Self.field)(session: "\#(session.ulidString)", cursor: "\#(cursor)") { items { id } } }"#,
            on: endpoint)

        let ids = (try reply.object(Self.field)["items"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
        #expect(ids == Array(sent.dropFirst(Self.pageSize)), "errors: \(reply.messages)")
    }

    @Test("the filter key from does not find a sending session that the viewer cannot see")
    func theFilterHidesASenderThatTheViewerCannotSee() async throws {
        let sender = try #require(ULID(ulidString: Self.unknownSender))
        let (directory, session) = Self.inbox { [Self.message(from: .session(sender), to: $0, deliveryNumber: 1)] }

        let page = try await Self.page(
            of: session, filter: "from:\(Self.unknownSender)", on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids.isEmpty && page.codes.isEmpty, "codes: \(page.codes)")
    }

    @Test("the filter key from finds a sending session that the viewer can see")
    func theFilterFindsAVisibleSender() async throws {
        let sender = Fixtures.summary()
        let message = MailID()
        let (directory, session) = Self.inbox {
            [Self.message(id: message, from: .session(sender.id), to: $0, deliveryNumber: 1)]
        }
        directory.backing.register(sender)

        let page = try await Self.page(
            of: session, filter: "from:\(sender.id.ulidString)", on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == [message.description], "codes: \(page.codes)")
    }

    @Test("the filter key from finds the messages of one client of the user")
    func theFilterReadsTheFieldNames() async throws {
        let (directory, session, deliveryOrder) = try Self.oneMillisecondInbox()

        let page = try await Self.page(
            of: session, filter: "from:\(Self.phoneClient)", on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == Array(deliveryOrder.suffix(1)), "codes: \(page.codes)")
    }
}
