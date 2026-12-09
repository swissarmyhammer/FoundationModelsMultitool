// `SessionsGraphMessagePageTests` — the behavioral suite of the `messages`
// query of the `sessions` GraphQL endpoint (card ^aqf5fh4): the unread
// messages to a session in pages, in the order of their delivery numbers,
// with a cursor that a read mark and a new message do not break.
//
// Each case uses its own directory, with the fixed clock of the fixtures. A
// case that needs messages that the in-memory directory cannot make (two
// messages in one millisecond whose ids sort against their delivery numbers,
// or a message from a session that the directory does not have) gives fixed
// messages through `ForwardingSessionDirectory.inboxMessages`. No case waits.

import Foundation
import FoundationModelsExtras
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

        /// The cursor of the next page, or `nil` on the last page.
        let nextCursor: String?

        /// The count of the messages of the whole list.
        let total: Int?

        /// The code of each error.
        let codes: [String]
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
                + "{ items { id } nextCursor total } }",
            variables: variables, viewer: GraphQLViewer(clientId: Fixtures.userClientID), on: endpoint)
        let object = reply.data?[field] as? [String: Any]
        let items = object?["items"] as? [[String: Any]] ?? []
        return Page(
            ids: items.compactMap { $0["id"] as? String }, nextCursor: object?["nextCursor"] as? String,
            total: object?["total"] as? Int, codes: reply.codes)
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

    /// A directory whose inbox gives three fixed messages of one millisecond
    /// to a registered session, in the order of their ids. The id order is the
    /// opposite of the delivery order, so neither the time nor the id gives
    /// the delivery order. The first id is from ``phoneClient``, and each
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
            ids.enumerated().map { index, id in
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

    @Test("messages of one millisecond keep the order of their delivery numbers, not of their ids")
    func oneMillisecondKeepsTheDeliveryOrder() async throws {
        let (directory, session, deliveryOrder) = try Self.oneMillisecondInbox()

        let page = try await Self.page(of: session, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == deliveryOrder, "codes: \(page.codes)")
    }

    @Test("delivery numbers above the largest Int64 keep their order, not the order of their ids")
    func aLargeDeliveryNumberKeepsItsOrder() async throws {
        let ids = try Self.oneMillisecondMailIDs()
        let (directory, session) = Self.inbox { target in
            [
                Self.message(id: ids[0], from: .user(clientID: Self.phoneClient), to: target, deliveryNumber: .max),
                Self.message(
                    id: ids[1], from: .user(clientID: Self.phoneClient), to: target, deliveryNumber: .max - 1),
            ]
        }

        let page = try await Self.page(of: session, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids == [ids[1].description, ids[0].description], "codes: \(page.codes)")
    }

    // MARK: - The page

    @Test("total counts each unread message to the session, on each page")
    func totalCountsEachMessage() async throws {
        let directory = Self.fixedClockDirectory()
        let (session, _) = try await Self.sessionWithMessages(in: directory)
        let endpoint = SessionsGraph.endpoint(of: directory)
        let firstPage = try await Self.page(of: session, first: Self.pageSize, on: endpoint)
        let cursor = try #require(firstPage.nextCursor, "codes: \(firstPage.codes)")

        let secondPage = try await Self.page(of: session, first: Self.pageSize, after: cursor, on: endpoint)

        #expect([firstPage.total, secondPage.total] == [Self.sentCount, Self.sentCount])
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

        #expect(page.ids.isEmpty && page.total == 0 && page.codes.isEmpty, "codes: \(page.codes)")
    }

    @Test("a session that goes away between the check of the session and the read of its inbox gives an empty page")
    func aSessionThatGoesAwayGivesAnEmptyPage() async throws {
        var (directory, session) = Self.forwardingDirectory()
        directory.inboxError = .unknownSession(session)

        let page = try await Self.page(of: session, on: SessionsGraph.endpoint(of: directory))

        #expect(page.ids.isEmpty && page.total == 0 && page.codes.isEmpty, "codes: \(page.codes)")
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
