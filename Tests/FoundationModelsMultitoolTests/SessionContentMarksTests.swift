// `SessionContentMarksTests` — the field marks of the `sessions` endpoint
// that give the content of a transcript or of a message, through
// `GraphQLGate` (card 01M9BVKJY9BVE9ERWD154QHXKX): a field that gives the
// content of a transcript runs `read session`, a field that gives the text of
// a message to a session runs `read message` and `read session`, and a field
// that gives the content of the session of another agent runs `read external
// session`. Each such field runs its operation at each depth and in a
// fragment. A selection with no content, for example `session(id:) { id }`,
// runs no read.
//
// The gate reads the schema and the marks of the endpoint and runs no field,
// so no case needs a session.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the marks of the fields that give the content of a
/// session.
@Suite("SessionContentMarksTests")
struct SessionContentMarksTests {
    /// The op string of a read of the transcript of a session.
    private static let readSession = ReadSession.opString

    /// The op string of a read of the text of a message to a session.
    private static let readMessage = ReadMessage.opString

    /// The op string of a read of the session of another agent.
    private static let readExternalSession = ReadExternalSession.opString

    /// A text that is no session id and no message id.
    private static let invalidID = "x"

    /// The code of a denial of the check.
    private static let denied = FileContentMarksTests.DenyingCheck.deniedCode

    /// The `sessions` endpoint over an empty directory. The directory has a
    /// fixed time, so no case reads a clock.
    private static var sessions: SessionsGraph {
        SessionsGraph.endpoint(of: InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) }))
    }

    /// Runs the gate on a document with a check that denies one operation.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - opString: The operation that the check denies.
    /// - Returns: The code of the denial, or `nil` when the document can run.
    private static func denialCode(of document: String, denying opString: String) async -> String? {
        await FileContentMarksTests.denialCode(
            of: document, on: sessions, denying: opString, deniesUnresolved: false)
    }

    /// One field that gives content, through one root field.
    struct ContentCase: Sendable, CustomTestStringConvertible {
        /// The operation that the field runs.
        let opString: String

        /// The document that selects the field.
        let document: String

        /// The name of the case in the test report.
        var testDescription: String { "\(opString): \(document)" }
    }

    /// Each field that gives the content of a transcript, through each root
    /// field that gives a session.
    static let transcriptCases = [
        #"{ session(id: "s") { messages { messages { text } } } }"#,
        #"{ session(id: "s") { messages(limit: 1) { total } } }"#,
        #"{ session(id: "s") { export } }"#,
        #"{ session(id: "s") { lastSummary } }"#,
        #"{ session(id: "s") { recap } }"#,
        "{ sessions { items { messages { total } } } }",
        "{ sessions { items { recap } } }",
        "{ pinnedSessions { lastSummary } }",
        "{ recentSessions { items { export } } }",
        #"{ session(id: "s") { parent { messages { total } } } }"#,
        #"{ session(id: "s") { startedBy { recap } } }"#,
        #"{ session(id: "s") { children { lastSummary } } }"#,
        #"{ session(id: "s") { uncovered { recap } } }"#,
        #"{ searchSessions(query: "a") { items { session { messages { total } } } } }"#,
        #"{ searchSessions(query: "a") { items { hits { snippet } } } }"#,
        #"{ searchSessions(query: "a") { items { hits { terms } } } }"#,
        #"{ inbox(sessionId: "s") { to { recap } } }"#,
        #"{ message(id: "m", sessionId: "s") { from { session { lastSummary } } } }"#,
        #"mutation { addSession(input: { agent: "a", message: "m" }) { recap } }"#,
        #"mutation { updateSession(input: { id: "s", title: "t" }) { messages { total } } }"#,
        #"mutation { forkSession(input: { id: "s" }) { export } }"#,
        #"mutation { sendMessage(input: { to: "s", message: "m" }) { target { recap } } }"#,
        #"mutation { continueExternalSession(input: { source: "codex", id: "x" }) { lastSummary } }"#,
    ].map { document in ContentCase(opString: readSession, document: document) }

    /// The documents that select the text of a message to a session, through
    /// each root field that gives a message.
    static let messageTextDocuments = [
        #"{ inbox(sessionId: "s") { text } }"#,
        #"{ message(id: "m", sessionId: "s") { text } }"#,
        #"mutation { updateMessage(input: { id: "m", sessionId: "s", read: true }) { text } }"#,
    ]

    /// Each field that gives the text of a message to a session, through each
    /// root field that gives a message: it runs `read message`, and `read
    /// session` too, so a rule on each one stops the text.
    static let inboxCases = [readMessage, readSession].flatMap { opString in
        messageTextDocuments.map { document in ContentCase(opString: opString, document: document) }
    }

    /// Each field that gives the content of the session of another agent,
    /// through each root field that gives one.
    static let externalCases = [
        "{ externalSessions { sessions { firstPrompt } } }",
        "{ externalSessions { sessions { lastPrompt } } }",
        "{ externalSessions { sessions { displayText } } }",
        #"{ searchSessions(query: "a") { externalSessions { session { firstPrompt } } } }"#,
        // A search matches the prompts, so a match with no text tells what a prompt says.
        #"{ searchSessions(query: "a") { externalSessions { field session { sourceId } } } }"#,
        // The title that an import found can be the first prompt.
        #"{ session(id: "s") { importedFrom { sourceTitle } } }"#,
        "subscription { externalSessionChanges { changed { lastPrompt } } }",
        #"subscription { externalSessionUpdates(source: "codex", id: "x") { entries { payload } } }"#,
    ].map { document in ContentCase(opString: readExternalSession, document: document) }

    /// Each field that gives content of a transcript that can hold a message:
    /// it runs `read message` too, because the content decides, not the field
    /// that gives it.
    static let transcriptMessageCases = [
        #"{ session(id: "s") { messages { total } } }"#,
        #"{ session(id: "s") { messages { messages { title } } } }"#,
        #"{ session(id: "s") { messages { messages { text } } } }"#,
        #"{ session(id: "s") { export } }"#,
        #"{ searchSessions(query: "a") { items { hits { snippet } } } }"#,
        #"{ searchSessions(query: "a") { items { hits { terms } } } }"#,
        #"{ searchSessions(query: "a") { rows { snippet } } }"#,
    ].map { document in ContentCase(opString: readMessage, document: document) }

    /// The mutations that give the link of a share: they run `show share`
    /// too, also when `addShare` gives the link of a share that exists in its
    /// error.
    static let shareLinkCases = [
        #"mutation { addShare(input: { id: "s" }) { __typename } }"#,
        #"mutation { updateShare(input: { id: "s" }) { url } }"#,
    ].map { document in ContentCase(opString: ShowShare.opString, document: document) }

    @Test(
        "each field that gives content runs its read, through each root field",
        arguments: transcriptCases + inboxCases + externalCases + shareLinkCases + transcriptMessageCases)
    func eachContentFieldIsARead(_ contentCase: ContentCase) async throws {
        try FileContentMarksTests.requireValid(contentCase.document, on: Self.sessions)
        let code = await Self.denialCode(of: contentCase.document, denying: contentCase.opString)

        #expect(code == Self.denied)
    }

    @Test("session(id:) { messages } runs read session")
    func theMessagesOfASessionAreARead() async {
        let document = #"{ session(id: "s") { messages { messages { number } } } }"#

        #expect(await Self.denialCode(of: document, denying: Self.readSession) == Self.denied)
    }

    @Test("a fragment that selects the messages of a session runs read session")
    func aFragmentWithTheMessagesIsARead() async {
        let document = #"""
            { session(id: "s") { ...Transcript } }
            fragment Transcript on Session { messages { total } }
            """#

        #expect(await Self.denialCode(of: document, denying: Self.readSession) == Self.denied)
    }

    @Test("an inline fragment that selects the text of a message runs read message")
    func anInlineFragmentWithTheTextIsARead() async {
        let document = #"{ inbox(sessionId: "s") { ... on Message { text } } }"#

        #expect(await Self.denialCode(of: document, denying: Self.readMessage) == Self.denied)
    }

    @Test("the text of a message has the fact read only: a read marks no message read")
    func theTextOfAMessageIsARead() {
        let operations = Self.sessions.fieldMarks["Message.text"]?.operations ?? []

        #expect(Set(operations.flatMap(\.facts)) == [.read])
    }

    @Test("read message is a read-only operation of GraphQL only")
    func readMessageIsAGraphQLOnlyRead() throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) }))
        let readMessage = tool.operationDescriptors.first { $0.opString == Self.readMessage }

        #expect(readMessage?.exposure == .graphQL && readMessage?.isReadOnly == true)
    }

    @Test("perform of read message gives the text of a message and keeps it unread")
    func performOfReadMessageGivesTheTextAndMarksNothing() async throws {
        let directory = InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) })
        let sender = SessionsToolFixtures.summary()
        let target = SessionsToolFixtures.summary()
        directory.register(sender)
        directory.register(target)
        let text = "Please look at the failing test."
        _ = try await directory.send(
            OutgoingSessionMessage(from: .session(sender.id), to: .session(target.id), text: text))
        let message = try #require(try await directory.inbox(of: target.id, markRead: false).first)
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.perform(
            SessionsToolFixtures.payload(
                Self.readMessage, [("id", message.id.description), ("sessionId", target.id.ulidString)]))

        #expect(output.contains(text), "output was: \(output)")
        #expect(try await directory.inbox(of: target.id, markRead: false).count == 1)
    }

    @Test("perform of read message with a message id that no message to the session has gives noMessage")
    func performOfReadMessageWithAnUnknownIdGivesNoMessage() async throws {
        let directory = InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) })
        let target = SessionsToolFixtures.summary()
        directory.register(target)
        let sender = SessionsToolFixtures.summary()
        directory.register(sender)
        _ = try await directory.send(
            OutgoingSessionMessage(from: .session(sender.id), to: .session(target.id), text: "A message."))
        let other = try #require(try await directory.inbox(of: target.id, markRead: false).first)
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.perform(
            SessionsToolFixtures.payload(
                Self.readMessage, [("id", other.id.description), ("sessionId", sender.id.ulidString)]))

        #expect(output == SessionsToolText.noMessage)
    }

    @Test("perform of read message with a session id that is not valid gives the corrective of the id")
    func performOfReadMessageWithABadSessionIdGivesTheCorrective() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) }))
        let refusal = try #require(throws: SessionsRefusal.self) {
            try SessionsToolInput.requiredSessionID(Self.invalidID, parameter: SessionsToolText.sessionIDParameter)
        }

        let output = try await tool.perform(
            SessionsToolFixtures.payload(Self.readMessage, [("id", Self.invalidID), ("sessionId", Self.invalidID)]))

        #expect(output == SessionsToolText.corrective(for: refusal))
    }

    @Test("a fragment that selects the snippet of a search hit runs read session")
    func aFragmentWithTheSnippetIsARead() async {
        let document = #"""
            { searchSessions(query: "a") { items { hits { ...Hit } } } }
            fragment Hit on SessionSearchHit { snippet }
            """#

        #expect(await Self.denialCode(of: document, denying: Self.readSession) == Self.denied)
    }

    @Test("a search that selects only ids and places runs read session: they tell what a transcript says")
    func aSearchOfIdsIsARead() async throws {
        let document = #"""
            { searchSessions(query: "a") {
                items { session { id } hitCount hits { entryId messageNumber ranges { start end } } }
            } }
            """#
        try FileContentMarksTests.requireValid(document, on: Self.sessions)

        #expect(await Self.denialCode(of: document, denying: Self.readSession) == Self.denied)
    }

    @Test("session(id:) { id } runs no read session")
    func theFactsOfASessionAreNoRead() async throws {
        let document = #"{ session(id: "s") { id title state createdAt updatedAt } }"#
        try FileContentMarksTests.requireValid(document, on: Self.sessions)

        #expect(await Self.denialCode(of: document, denying: Self.readSession) == nil)
    }

    @Test("inbox(sessionId:) { id } runs no read message")
    func theFactsOfAMessageAreNoRead() async throws {
        let document = #"{ inbox(sessionId: "s") { id sentAt isRead } }"#
        try FileContentMarksTests.requireValid(document, on: Self.sessions)

        #expect(await Self.denialCode(of: document, denying: Self.readMessage) == nil)
    }

    @Test("externalSessions { sessions { sourceId } } runs no read external session")
    func theFactsOfAnExternalSessionAreNoRead() async throws {
        let document = "{ externalSessions { sessions { source sourceId lastDate } } }"
        try FileContentMarksTests.requireValid(document, on: Self.sessions)

        #expect(await Self.denialCode(of: document, denying: Self.readExternalSession) == nil)
    }
}
