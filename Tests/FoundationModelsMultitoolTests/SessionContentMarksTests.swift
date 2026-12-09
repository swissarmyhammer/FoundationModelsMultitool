// `SessionContentMarksTests` — the field marks of the `sessions` endpoint
// that give the content of a transcript or of a message, through
// `GraphQLGate` (card 01M9BVKJY9BVE9ERWD154QHXKX): a field that gives the
// content of a transcript runs `read session`, a field that gives the text of
// a message to a session runs `read inbox`, and a field that gives the
// content of the session of another agent runs `read external session`. Each
// such field runs its operation at each depth and in a fragment. A selection
// with no content, for example `session(id:) { id }`, runs no read.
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

    /// The op string of a read of the messages to a session.
    private static let readInbox = ReadInbox.opString

    /// The op string of a read of the session of another agent.
    private static let readExternalSession = ReadExternalSession.opString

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
        "{ sessions { messages { total } } }",
        "{ sessionPage { sessions { recap } } }",
        "{ pinnedSessions { lastSummary } }",
        "{ recentSessions { export } }",
        #"{ session(id: "s") { parent { messages { total } } } }"#,
        #"{ session(id: "s") { startedBy { recap } } }"#,
        #"{ session(id: "s") { children { lastSummary } } }"#,
        #"{ session(id: "s") { uncovered { recap } } }"#,
        #"{ searchSessions(query: "a") { results { session { messages { total } } } } }"#,
        #"{ inbox(sessionId: "s") { to { recap } } }"#,
        #"{ message(id: "m", sessionId: "s") { from { session { lastSummary } } } }"#,
        #"mutation { addSession(input: { agent: "a", message: "m" }) { recap } }"#,
        #"mutation { updateSession(input: { id: "s", title: "t" }) { messages { total } } }"#,
        #"mutation { forkSession(input: { id: "s" }) { export } }"#,
        #"mutation { sendMessage(input: { to: "s", message: "m" }) { target { recap } } }"#,
        #"mutation { continueExternalSession(input: { source: "codex", id: "x" }) { lastSummary } }"#,
    ].map { document in ContentCase(opString: readSession, document: document) }

    /// Each field that gives the text of a message to a session, through each
    /// root field that gives a message.
    static let inboxCases = [
        #"{ inbox(sessionId: "s") { text } }"#,
        #"{ message(id: "m", sessionId: "s") { text } }"#,
        #"mutation { updateMessage(input: { id: "m", sessionId: "s", read: true }) { text } }"#,
    ].map { document in ContentCase(opString: readInbox, document: document) }

    /// Each field that gives the content of the session of another agent,
    /// through each root field that gives one.
    static let externalCases = [
        "{ externalSessions { sessions { firstPrompt } } }",
        "{ externalSessions { sessions { lastPrompt } } }",
        "{ externalSessions { sessions { displayText } } }",
        #"{ searchSessions(query: "a") { externalSessions { session { firstPrompt } } } }"#,
        "subscription { externalSessionChanges { changed { lastPrompt } } }",
        #"subscription { externalSessionUpdates(source: "codex", id: "x") { entries { payload } } }"#,
    ].map { document in ContentCase(opString: readExternalSession, document: document) }

    @Test(
        "each field that gives content runs its read, through each root field",
        arguments: transcriptCases + inboxCases + externalCases)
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

    @Test("an inline fragment that selects the text of a message runs read inbox")
    func anInlineFragmentWithTheTextIsARead() async {
        let document = #"{ inbox(sessionId: "s") { ... on Message { text } } }"#

        #expect(await Self.denialCode(of: document, denying: Self.readInbox) == Self.denied)
    }

    @Test("session(id:) { id } runs no read session")
    func theFactsOfASessionAreNoRead() async throws {
        let document = #"{ session(id: "s") { id title state createdAt updatedAt } }"#
        try FileContentMarksTests.requireValid(document, on: Self.sessions)

        #expect(await Self.denialCode(of: document, denying: Self.readSession) == nil)
    }

    @Test("inbox(sessionId:) { id } runs no read inbox")
    func theFactsOfAMessageAreNoRead() async throws {
        let document = #"{ inbox(sessionId: "s") { id sentAt isRead } }"#
        try FileContentMarksTests.requireValid(document, on: Self.sessions)

        #expect(await Self.denialCode(of: document, denying: Self.readInbox) == nil)
    }

    @Test("externalSessions { sessions { title } } runs no read external session")
    func theFactsOfAnExternalSessionAreNoRead() async throws {
        let document = "{ externalSessions { sessions { source sourceId title lastDate } } }"
        try FileContentMarksTests.requireValid(document, on: Self.sessions)

        #expect(await Self.denialCode(of: document, denying: Self.readExternalSession) == nil)
    }
}
