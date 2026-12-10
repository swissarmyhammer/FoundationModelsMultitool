// `SessionsInboxRuleTests` — a deny rule on a read of the messages of a
// session stops that read through the model tool `graphql`, the one endpoint
// `sah` of a session (card 01M9GW7CBCZEV8R1AFE6TS85GZ): `read inbox` stops
// `inbox` and `messages`, `read message` stops `message`, and `show share`
// stops the share below a session. The facts of a message (its id, its sender
// and its dates) are data too, so a document with no text is stopped.
//
// Each case runs the real group `sessions` over a directory in memory with one
// message, so a denied case also shows that the answer has no text of it.

import Foundation
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for the rules on the reads of the messages of a session,
/// through the tool `graphql`.
@Suite("SessionsInboxRuleTests")
struct SessionsInboxRuleTests {
    /// The text of the one message of each case.
    private static let text = "Please look at the failing test."

    /// The code of a denial of the check.
    private static let denied = FileContentMarksTests.DenyingCheck.deniedCode

    /// A directory with one session that got one message.
    private struct Mail {
        /// The directory.
        let directory: InMemorySessionDirectory

        /// The id of the session that got the message.
        let recipient: String

        /// The id of the message.
        let message: String
    }

    /// Makes a directory with one message from one session to another.
    ///
    /// - Returns: The directory and the ids.
    /// - Throws: The error of the send.
    private static func mail() async throws -> Mail {
        let directory = InMemorySessionDirectory(now: { SessionsToolFixtures.fixedDate })
        let sender = SessionsToolFixtures.summary()
        let recipient = SessionsToolFixtures.summary()
        directory.register(sender)
        directory.register(recipient)
        _ = try await directory.send(
            OutgoingSessionMessage(from: .session(sender.id), to: .session(recipient.id), text: text))
        let message = try #require(try await directory.inbox(of: recipient.id, markRead: false).first)
        return Mail(directory: directory, recipient: recipient.id.ulidString, message: message.id.description)
    }

    /// Calls the tool `graphql` of a session whose registry has the sessions
    /// of a directory.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - mail: The directory of the sessions.
    ///   - checks: The field checks of the host.
    /// - Returns: The JSON text of the response.
    /// - Throws: A fault of the mount or of the call.
    private static func answer(
        to document: String, of mail: Mail, checks: [any GraphQLFieldCheck]
    ) async throws -> String {
        let registry = try MultiTool.Builder(mode: .open)
            .withSessions(try SessionsTool(directory: mail.directory))
            .withGraphQLFieldChecks(checks)
            .buildRegistry()
        let tool = try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
        return try await tool.call(arguments: GraphQLArguments(query: document))
    }

    /// One read that a rule on one operation must stop.
    struct DeniedRead: Sendable, CustomTestStringConvertible {
        /// The operation that the rule denies.
        let opString: String

        /// The selection below the group `sessions`. `$recipient` stands for
        /// the id of the session that got the message, and `$message` for the
        /// id of the message.
        let selection: String

        /// The name of the case in the test report.
        var testDescription: String { "\(opString): \(selection)" }
    }

    /// Each read of a message that a rule must stop, with its text and with
    /// its facts only, and the share below a session.
    static let deniedReads = [
        DeniedRead(opString: "read inbox", selection: #"inbox(sessionId: "$recipient") { text }"#),
        DeniedRead(opString: "read inbox", selection: #"inbox(sessionId: "$recipient") { id sentAt isRead }"#),
        DeniedRead(
            opString: "read inbox", selection: #"inbox(sessionId: "$recipient") { from { session { id } } }"#),
        DeniedRead(opString: "read inbox", selection: #"messages(sessionId: "$recipient") { items { text } }"#),
        DeniedRead(opString: "read inbox", selection: #"messages(sessionId: "$recipient") { items { id sentAt } }"#),
        DeniedRead(
            opString: "read message", selection: #"message(id: "$message", sessionId: "$recipient") { text }"#),
        DeniedRead(
            opString: "read message",
            selection: #"message(id: "$message", sessionId: "$recipient") { id sentAt isRead }"#),
        DeniedRead(opString: "read message", selection: #"inbox(sessionId: "$recipient") { text }"#),
        DeniedRead(opString: "read message", selection: #"messages(sessionId: "$recipient") { items { text } }"#),
        // The filter reads the text, so a page of ids alone tells what a message says.
        DeniedRead(
            opString: "read message",
            selection: #"messages(sessionId: "$recipient", filter: "failing") { items { id } }"#),
        DeniedRead(opString: "show share", selection: #"show(id: "$recipient") { share { url } }"#),
    ]

    /// Gives the document of a selection below the group `sessions`.
    ///
    /// - Parameters:
    ///   - selection: The selection, with `$recipient` and `$message`.
    ///   - mail: The ids.
    /// - Returns: The document.
    private static func document(of selection: String, in mail: Mail) -> String {
        let filled = selection.replacingOccurrences(of: "$recipient", with: mail.recipient)
            .replacingOccurrences(of: "$message", with: mail.message)
        return "{ sessions { \(filled) } }"
    }

    @Test("a rule on the read of the messages refuses the query through the tool graphql", arguments: deniedReads)
    func aRuleRefusesTheRead(_ read: DeniedRead) async throws {
        let mail = try await Self.mail()
        let check = FileContentMarksTests.DenyingCheck(opString: read.opString)

        let json = try await Self.answer(to: Self.document(of: read.selection, in: mail), of: mail, checks: [check])

        let response = try JSONDecoder().decode(ComposedGraphQLPrePassTests.Response.self, from: Data(json.utf8))
        #expect(response.firstCode == Self.denied, "response: \(json)")
        #expect(!json.contains(Self.text))
    }

    @Test(
        "with no rule, each read of the messages gives the text and keeps it unread",
        arguments: [
            #"inbox(sessionId: "$recipient") { text }"#,
            #"message(id: "$message", sessionId: "$recipient") { text }"#,
            #"messages(sessionId: "$recipient") { items { text } }"#,
        ])
    func withNoRuleTheReadGivesTheText(_ selection: String) async throws {
        let mail = try await Self.mail()

        let json = try await Self.answer(to: Self.document(of: selection, in: mail), of: mail, checks: [])

        #expect(json.contains(Self.text), "response: \(json)")
        let recipient = try #require(ULID(ulidString: mail.recipient))
        #expect(try await mail.directory.inbox(of: recipient, markRead: false).count == 1)
    }

    @Test(
        "the query inbox runs read inbox as a read, so no rule reads it as a change",
        arguments: ["Query.inbox", "Query.messages"])
    func theQueryOfTheInboxIsARead(_ coordinate: String) throws {
        let operations = try #require(SessionsGraph.endpointFieldMarks[coordinate]).operations

        let inbox = try #require(operations.first { $0.op == "read inbox" })

        #expect(inbox.isReadOnly && inbox.facts == [.read])
    }

    @Test("updateMessage keeps read inbox as a change, which also reads: it marks messages read and gives them")
    func theMarkOfAMessageIsAReadAndAChange() throws {
        let operations = try #require(SessionsGraph.endpointFieldMarks["Mutation.updateMessage"]).operations

        #expect(operations.map(\.facts) == [[.read, .change]])
    }
}
