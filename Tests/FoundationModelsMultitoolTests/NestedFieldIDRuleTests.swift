// `NestedFieldIDRuleTests` — the check of a nested field gets an id only when
// the field is on the object that the id names (card
// 01M9GW7CBCZEV8R1AFE6TS85GZ). The gate gives the check of a nested field the
// arguments of its root field. Below `parent`, `children`, `startedBy` or the
// sender of a message, the read is of another session, so the id of the root
// field would tell a rule the wrong session. The check then gets no id, and a
// rule that is scoped to one session selects the call: it fails closed.
//
// Each case runs through the model tool `graphql` over the real group
// `sessions`. The gate runs before any field, so no case needs a transcript.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the ids of the checks of nested fields.
@Suite("NestedFieldIDRuleTests")
struct NestedFieldIDRuleTests {
    /// The code of a denial of the rule.
    private static let denied = "DENIED"

    /// A rule that denies one read of one session: it selects a call whose
    /// arguments name that session, and a call whose arguments name none.
    private struct SessionRule: GraphQLFieldCheck {
        /// The operation that the rule is about.
        let opString: String

        /// The session that the rule protects.
        let session: String

        /// Denies a field of the operation that can be a read of ``session``.
        ///
        /// - Parameter work: The field and its operations.
        /// - Returns: The denial, or `nil`.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            guard work.operations.contains(where: { $0.op == opString }) else {
                return nil
            }
            // Each of the two texts is read apart: a name in one of them can be another session than a name in the other.
            let named = work.argumentObjects.compactMap { arguments in
                (arguments["id"] ?? arguments["sessionId"]) as? String
            }
            guard named.isEmpty || named.contains(session) else {
                return nil
            }
            return GraphQLFieldDenial(code: NestedFieldIDRuleTests.denied, message: work.argumentTexts.joined(separator: " "))
        }
    }

    /// One document and the operation that the rule is about. `$open` stands
    /// for a session that the rule does not protect, and `$secret` for the
    /// session that it protects.
    struct Read: Sendable, CustomTestStringConvertible {
        /// The operation of the rule.
        let opString: String

        /// The document.
        let document: String

        /// The name of the case in the test report.
        var testDescription: String { "\(opString): \(document)" }
    }

    /// Reads that name only the open session, and that read another session or
    /// one that nothing proves.
    static let unprovenReads = [
        Read(opString: "read session", document: #"{ sessions { show(id: "$open") { parent { recap } } } }"#),
        Read(opString: "read session", document: #"{ sessions { show(id: "$open") { children { lastSummary } } } }"#),
        Read(
            opString: "read session",
            document: #"{ sessions { show(id: "$open") { startedBy { messages { total } } } } }"#),
        // The same field on the named session and on its parent: the parent decides.
        Read(opString: "read session", document: #"{ sessions { show(id: "$open") { recap parent { recap } } } }"#),
        Read(
            opString: "read session",
            document: #"""
                { sessions { show(id: "$open") { ...Up } } }
                fragment Up on Session { uncovered { recap } }
                """#),
        // Two selections of one field of the group: one of them reads another session.
        Read(
            opString: "read session",
            document: #"{ sessions { a: show(id: "$open") { recap } b: show(id: "$open") { parent { recap } } } }"#),
        Read(
            opString: "read session",
            document: #"{ sessions { messages(sessionId: "$open") { items { to { recap } } } } }"#),
        Read(
            opString: "read session",
            document: #"{ sessions { search(query: "a", session: "$open") { results { session { parent { recap } } } } } }"#),
        // A fork is a new session: the id of the input names the source, not the result.
        Read(opString: "read session", document: #"mutation { sessions { fork(input: { id: "$open" }) { recap } } }"#),
        // The id of `message` names a message, not the session that read session reads.
        Read(
            opString: "read session",
            document: #"{ sessions { message(id: "$open", sessionId: "$secret") { text } } }"#),
    ]

    /// Reads of the open session, on the object that the id names.
    static let provenReads = [
        Read(opString: "read session", document: #"{ sessions { show(id: "$open") { recap } } }"#),
        Read(opString: "read session", document: #"{ sessions { show(id: "$open") { messages { messages { text } } } } }"#),
        Read(opString: "read session", document: #"{ sessions { messages(sessionId: "$open") { items { text } } } }"#),
        Read(
            opString: "read session",
            document: #"{ sessions { search(query: "a", session: "$open") { results { hits { snippet } } } } }"#),
        Read(
            opString: "read session",
            document: #"mutation { sessions { update(input: { id: "$open", title: "t" }) { recap } } }"#),
    ]

    /// A rule on `read message` of the messages of one session. It reads the
    /// arguments with the names of that operation: `id` is a message, and
    /// `sessionId` is a session. It denies with ``wrongID`` a call that gives
    /// it an `id`, which no case here has a message for.
    private struct MessagesOfSessionRule: GraphQLFieldCheck {
        /// The code of a call that names a message that is none.
        static let wrongID = "WRONG_ID"

        /// The session that the rule protects.
        let session: String

        /// Denies a read of a message of ``session``.
        ///
        /// - Parameter work: The field and its operations.
        /// - Returns: The denial, or `nil`.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            guard work.operations.contains(where: { $0.op == "read message" }) else {
                return nil
            }
            // Each of the two texts is read apart: the field text must not hide an id of the root text.
            let objects = work.argumentObjects
            if objects.contains(where: { arguments in arguments["id"] != nil }) {
                return GraphQLFieldDenial(code: Self.wrongID, message: work.argumentTexts.joined(separator: " "))
            }
            guard objects.contains(where: { arguments in arguments["sessionId"] as? String == session }) else {
                return nil
            }
            return GraphQLFieldDenial(code: NestedFieldIDRuleTests.denied, message: work.argumentTexts.joined(separator: " "))
        }
    }

    /// Reads of the transcript and of the messages of one session, which each
    /// run `read message`.
    static let messageReads = [
        #"{ sessions { show(id: "$open") { messages { messages { text } } } } }"#,
        #"{ sessions { show(id: "$open") { export } } }"#,
        #"{ sessions { messages(sessionId: "$open", filter: "a") { items { id } } } }"#,
        #"{ sessions { search(query: "a", session: "$open") { results { hits { snippet } } } } }"#,
    ]

    /// Calls the tool `graphql` of a session with a check, and gives the code
    /// of the first error.
    ///
    /// - Parameters:
    ///   - template: The document, with `$open` and `$secret`.
    ///   - makeCheck: Makes the check from the ids of the two sessions.
    /// - Returns: The code, or `nil` when the response has no error.
    /// - Throws: A fault of the mount or of the call.
    private static func code(
        of template: String, check makeCheck: (_ open: String, _ secret: String) -> any GraphQLFieldCheck
    ) async throws -> String? {
        let directory = InMemorySessionDirectory(now: { SessionsToolFixtures.fixedDate })
        let open = SessionsToolFixtures.summary()
        let secret = SessionsToolFixtures.summary()
        directory.register(open)
        directory.register(secret)
        let registry = try MultiTool.Builder(mode: .open)
            .withSessions(try SessionsTool(directory: directory))
            .withGraphQLFieldChecks([makeCheck(open.id.ulidString, secret.id.ulidString)])
            .buildRegistry()
        let tool = try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
        let document = template.replacingOccurrences(of: "$open", with: open.id.ulidString)
            .replacingOccurrences(of: "$secret", with: secret.id.ulidString)
        let json = try await tool.call(arguments: GraphQLArguments(query: document))
        return try JSONDecoder().decode(ComposedGraphQLPrePassTests.Response.self, from: Data(json.utf8)).firstCode
    }

    @Test("a document with a field that the walk does not know proves no id")
    func anUnknownFieldProvesNothing() throws {
        let schema = try buildSchema(
            source: SessionsGraph.endpoint(of: InMemorySessionDirectory(now: { SessionsToolFixtures.fixedDate }))
                .schema)
        let path = "query.sessions.show"
        // `elder` is no field of the schema: the walk cannot know what it reads below it.
        let proof = NestedFieldProof(
            document: #"{ session(id: "a") { recap elder { recap } } }"#, schema: schema,
            fieldPaths: ["session": path])
        let operation = try #require(SessionsGraph.endpointFieldMarks["Session.recap"]?.operations.first)

        let work = proof.provenWork(
            of: GraphQLFieldWork(
                endpoint: "sessions", field: "Session.recap", operation: operation,
                fieldArgumentsJSON: #"{"id":"a"}"#, rootArgumentsJSON: #"{"id":"a"}"#, viewer: nil, groupPath: path))

        #expect(work.fieldArgumentsJSON == "{}", "field: \(work.fieldArgumentsJSON)")
        #expect(work.rootArgumentsJSON == "{}", "root: \(work.rootArgumentsJSON)")
    }

    /// Calls the tool `graphql` with the rule on one read of the secret
    /// session, and gives the code of the first error.
    ///
    /// - Parameter read: The document and the operation of the rule.
    /// - Returns: The code, or `nil` when the response has no error.
    /// - Throws: A fault of the mount or of the call.
    private static func code(of read: Read) async throws -> String? {
        try await code(of: read.document) { _, secret in SessionRule(opString: read.opString, session: secret) }
    }

    @Test("read message gets a session as its sessionId, never as the id of a message", arguments: messageReads)
    func readMessageGetsTheSessionByItsName(_ document: String) async throws {
        let code = try await Self.code(of: document) { open, _ in MessagesOfSessionRule(session: open) }

        #expect(code == Self.denied)
    }

    @Test("a rule of one session selects a read that nothing proves to be of another", arguments: unprovenReads)
    func anUnprovenReadIsSelected(_ read: Read) async throws {
        #expect(try await Self.code(of: read) == Self.denied)
    }

    @Test("a rule of one session does not select a read of the other session that the id names", arguments: provenReads)
    func aProvenReadIsNotSelected(_ read: Read) async throws {
        #expect(try await Self.code(of: read) != Self.denied)
    }
}
