// `SessionsContentReadRuleTests` — a deny rule on `read message` stops each
// call of the `sessions` tool that gives the text of a message, as it stops the
// same text through GraphQL (card ^rcafsch). The content decides, not the
// door: `read session`, `read inbox`, `export session` and `search sessions`
// each give such text.
//
// Each case runs the two paths of the tool. A call inside a `runCode` snippet
// goes to the inner-call check of the registry. A direct call goes to the check
// that the host gives the tool. The rule reads `InnerCall.operation`, as the
// rule gate of a host does. A refused case also shows that the answer has no
// text, that no message is marked read, and that no file is written.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the rules on the reads of the content that a call of
/// the `sessions` tool gives.
@Suite("SessionsContentReadRuleTests", .ownsTemporaryDirectories)
struct SessionsContentReadRuleTests {
    /// The text of a message, which each content of a case holds.
    private static let secret = "The key word is heliotrope."

    /// The code of a denial of the rule.
    private static let denied = "RULE_DENIED"

    /// The op string of the read that the card is about.
    private static let readMessage = "read message"

    /// The op string of the read of a transcript.
    private static let readSession = "read session"

    /// The text that stands for the id of the caller session in a call.
    private static let callerPlaceholder = "$caller"

    /// A rule that denies one operation, and records each call that it sees.
    private final class Rule: Sendable {
        /// The calls, in order.
        private let calls = Mutex<[InnerCall]>([])

        /// The operation that the rule denies, or `nil` to allow each call.
        private let opString: String?

        /// Makes a rule.
        ///
        /// - Parameter opString: The operation to deny, or `nil` for none.
        init(denying opString: String?) {
            self.opString = opString
        }

        /// The calls that the rule saw.
        var seen: [InnerCall] {
            calls.withLock { $0 }
        }

        /// The check of the host: it denies a call that runs the operation.
        var check: InnerCallCheck {
            { [self] call in
                calls.withLock { $0.append(call) }
                guard let opString, call.operation?.opString == opString else {
                    return .allow
                }
                return .deny(code: SessionsContentReadRuleTests.denied, message: "A rule denies \(opString).")
            }
        }
    }

    /// One call of the tool that gives the text of a message.
    struct ContentCall: Sendable, CustomTestStringConvertible {
        /// The op string of the call.
        let op: String

        /// The verb of the call in a snippet.
        let verb: String

        /// The arguments of the call. ``callerPlaceholder`` stands for the id
        /// of the caller session.
        let arguments: [String: String]

        /// The name of the case in the test report.
        var testDescription: String { op }

        /// The arguments with the id of the caller session.
        ///
        /// - Parameter caller: The caller session.
        /// - Returns: The arguments, in the order of their names.
        func fields(for caller: ULID) -> [(String, String)] {
            arguments.sorted { $0.key < $1.key }.map { name, value in
                (name, value.replacingOccurrences(of: SessionsContentReadRuleTests.callerPlaceholder, with: caller.ulidString))
            }
        }
    }

    /// Each operation of the tool whose answer, or whose file, has the text of
    /// a message.
    static let contentCalls = [
        ContentCall(op: "read session", verb: "read", arguments: ["id": callerPlaceholder]),
        ContentCall(op: "read inbox", verb: "readInbox", arguments: [:]),
        ContentCall(op: "export session", verb: "export", arguments: ["id": callerPlaceholder]),
        ContentCall(op: "search sessions", verb: "search", arguments: ["query": "heliotrope"]),
    ]

    /// Each content call with each read that a rule on its content denies: the
    /// reads that the GraphQL field of the same content runs.
    static let deniedReads = contentCalls.flatMap { call in
        [readMessage, readSession].filter { $0 != call.op }.map { denied in (call, denied) }
    }

    /// The two paths of a call of the tool.
    enum Path: String, CaseIterable, Sendable {
        /// A call inside a `runCode` snippet.
        case snippet
        /// A direct call of the tool by the model.
        case direct
    }

    /// What one run of a call did.
    private struct Outcome {
        /// The answer of the call.
        let answer: String

        /// The count of the unread messages to the caller after the call.
        let unread: Int

        /// The text of each file in the folder of the caller after the call.
        let files: [String]

        /// `true` when the answer or a file has the text of the message.
        var givesTheSecret: Bool {
            answer.contains("heliotrope.") || files.contains { $0.contains("heliotrope.") }
        }
    }

    /// Runs one call of the tool as the caller session.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - path: The path of the call.
    ///   - rule: The rule of the host.
    /// - Returns: What the run did.
    /// - Throws: A fault of the mount or of the call.
    private static func run(_ call: ContentCall, on path: Path, under rule: Rule) async throws -> Outcome {
        try await run { tool, caller in
            switch path {
            case .snippet:
                try await runSnippet(snippet(of: call, caller: caller), with: tool, under: rule)
            case .direct:
                try await tool.checkingContentReads(with: rule.check).call(
                    arguments: SessionsToolFixtures.payload(call.op, call.fields(for: caller)))
            }
        }
    }

    /// Runs a snippet over a registry with a tool and the check of a rule.
    ///
    /// - Parameters:
    ///   - code: The snippet.
    ///   - tool: The `sessions` tool of the registry.
    ///   - rule: The rule of the host.
    /// - Returns: The answer of `runCode`.
    /// - Throws: A fault of the mount or of the run.
    private static func runSnippet(_ code: String, with tool: SessionsTool, under rule: Rule) async throws -> String {
        let registry = try MultiTool.Builder(mode: .open)
            .withSessions(tool)
            .withInnerCallCheck(rule.check)
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    /// Runs work as the caller session, whose transcript and inbox each hold
    /// the secret text.
    ///
    /// - Parameter work: The work, with the `sessions` tool and the caller
    ///   session. It gives the answer of its call.
    /// - Returns: What the work did.
    /// - Throws: A fault of the mount or of the work.
    private static func run(
        _ work: (_ tool: SessionsTool, _ caller: ULID) async throws -> String
    ) async throws -> Outcome {
        let folder = TestSupport.makeTemporaryDirectory(named: "SessionsContentReadRuleTests")
        let directory = InMemorySessionDirectory(now: { SessionsToolFixtures.fixedDate })
        let sender = SessionsToolFixtures.summary()
        directory.register(sender)
        return try await SessionsToolFixtures.asCaller(in: directory, folder: folder) { caller in
            _ = try await directory.send(
                OutgoingSessionMessage(from: .session(sender.id), to: .session(caller), text: secret))
            let tool = try SessionsTool(
                directory: directory,
                exporter: RecordingTranscriptExporter(text: secret),
                searcher: RecordingQuerySearcher(page: searchPage(of: caller)),
                messageSource: FakeTranscriptMessageSource(messages: [message]))
            let answer = try await work(tool, caller)
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            return Outcome(
                answer: answer,
                unread: try await SessionsToolFixtures.unreadIDs(to: caller, in: directory).count,
                files: names.compactMap { name in
                    try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
                })
        }
    }

    /// The one message of the transcript of the caller session.
    private static var message: SessionTranscriptMessage {
        SessionTranscriptMessage(
            number: 1, entryID: "entry-1", kind: .user, author: "Ann", date: SessionsToolFixtures.fixedDate,
            title: "A question", text: secret)
    }

    /// The page of a search whose one hit has the secret text.
    ///
    /// - Parameter session: The session of the hit.
    /// - Returns: The page.
    private static func searchPage(of session: ULID) -> SessionQueryPage {
        let hit = SessionSearchHit(
            entryID: "entry-1", kind: .agent, author: "Ann", date: SessionsToolFixtures.fixedDate, snippet: secret,
            ranges: [], terms: [])
        return SessionQueryPage(
            sessions: [SessionQueryResult(session: session, hitCount: 1, hits: [hit])], externalSessions: [],
            nextCursor: nil, unavailableFolders: [], unknownKeys: [])
    }

    /// The snippet that makes one call, and gives its answer or the text of
    /// its error.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - caller: The caller session.
    /// - Returns: The snippet.
    private static func snippet(of call: ContentCall, caller: ULID) -> String {
        let fields = call.fields(for: caller).map { name, value in "\(name): \"\(value)\"" }.joined(separator: ", ")
        return """
            try { return await tools.sessions.\(call.verb)({ \(fields) }); } \
            catch (error) { return "refused: " + String(error); }
            """
    }

    @Test("a read message rule refuses each call that gives the text of a message", arguments: contentCalls, Path.allCases)
    func aReadMessageRuleRefusesTheCall(_ call: ContentCall, on path: Path) async throws {
        let outcome = try await Self.run(call, on: path, under: Rule(denying: Self.readMessage))

        #expect(outcome.answer.contains(Self.denied), "answer: \(outcome.answer)")
        #expect(!outcome.givesTheSecret, "answer: \(outcome.answer), files: \(outcome.files)")
        #expect(outcome.unread == 1, "a refused call marks no message read")
    }

    @Test("a rule on each read of the content refuses the call", arguments: deniedReads, Path.allCases)
    func aRuleOnEachReadOfTheContentRefusesTheCall(
        _ read: (call: ContentCall, denied: String), on path: Path
    ) async throws {
        let outcome = try await Self.run(read.call, on: path, under: Rule(denying: read.denied))

        #expect(outcome.answer.contains(Self.denied), "answer: \(outcome.answer)")
        #expect(!outcome.givesTheSecret, "answer: \(outcome.answer), files: \(outcome.files)")
    }

    @Test("a rule that denies nothing lets each call give its content", arguments: contentCalls, Path.allCases)
    func withNoDenialTheCallGivesTheContent(_ call: ContentCall, on path: Path) async throws {
        let outcome = try await Self.run(call, on: path, under: Rule(denying: nil))

        #expect(outcome.givesTheSecret, "answer: \(outcome.answer), files: \(outcome.files)")
    }

    @Test(
        "read message gets the session of the call as its sessionId, never as the id of a message",
        arguments: [contentCalls[0], contentCalls[2]], Path.allCases)
    func readMessageGetsTheSessionByItsName(_ call: ContentCall, on path: Path) async throws {
        let rule = Rule(denying: Self.readMessage)

        _ = try await Self.run(call, on: path, under: rule)

        let read = try #require(rule.seen.first { $0.operation?.opString == Self.readMessage })
        let arguments = try #require(
            try JSONSerialization.jsonObject(with: Data(read.argumentsJSON.utf8)) as? [String: Any])
        #expect(arguments["sessionId"] != nil && arguments["id"] == nil, "arguments: \(read.argumentsJSON)")
        #expect(read.facts == [.read] && read.isReadOnly)
    }

    @Test("a direct call that names the session with an alias gives read message that session")
    func aDirectCallWithAnAliasNamesTheSession() async throws {
        let rule = Rule(denying: Self.readMessage)
        let call = ContentCall(op: "read session", verb: "read", arguments: ["session": Self.callerPlaceholder])

        let outcome = try await Self.run(call, on: .direct, under: rule)

        let read = try #require(rule.seen.first { $0.operation?.opString == Self.readMessage })
        #expect(read.argumentsJSON.contains("\"sessionId\""), "arguments: \(read.argumentsJSON)")
        #expect(!outcome.givesTheSecret)
    }

    /// Direct calls that write a content call in another form: a verb synonym,
    /// another spelling of the op, a wrapper, and an alias of the session beside
    /// an `id` with no value. ``callerPlaceholder`` stands for the caller.
    static let otherForms = [
        #"{"op": "read_session", "id": "$caller"}"#,
        #"{"op": "readSession", "id": "$caller"}"#,
        #"{"op": "save session", "id": "$caller"}"#,
        #"{"arguments": {"op": "read session", "id": "$caller"}}"#,
        #"{"arguments": "{\"op\": \"read session\", \"id\": \"$caller\"}"}"#,
        #"{"op": "read session", "id": null, "sessionId": "$caller"}"#,
        #"{"op": "read session", "id": " ", "session": "$caller"}"#,
        #"{"op": "export session", "id": null, "sessionID": "$caller"}"#,
    ]

    @Test("a read message rule refuses each other form of a direct call, with its session", arguments: otherForms)
    func aRuleRefusesEachFormOfADirectCall(_ form: String) async throws {
        let rule = Rule(denying: Self.readMessage)
        var callerID = ""

        let outcome = try await Self.run { tool, caller in
            callerID = caller.ulidString
            let json = form.replacingOccurrences(of: Self.callerPlaceholder, with: callerID)
            return try await tool.checkingContentReads(with: rule.check).call(arguments: GeneratedContent(json: json))
        }

        #expect(outcome.answer.contains(Self.denied), "answer: \(outcome.answer)")
        #expect(!outcome.givesTheSecret, "answer: \(outcome.answer), files: \(outcome.files)")
        #expect(try Self.sessionID(ofTheReadMessageOf: rule) == callerID)
    }

    @Test("in a snippet, an alias of the session beside an id with no value names the session of read message")
    func aSnippetCallWithABlankIDNamesTheSession() async throws {
        let rule = Rule(denying: Self.readMessage)
        var callerID = ""

        let outcome = try await Self.run { tool, caller in
            callerID = caller.ulidString
            let code = """
                try { return await tools.sessions.read({ id: null, sessionId: "\(callerID)" }); } \
                catch (error) { return "refused: " + String(error); }
                """
            return try await Self.runSnippet(code, with: tool, under: rule)
        }

        #expect(!outcome.givesTheSecret, "answer: \(outcome.answer)")
        #expect(try Self.sessionID(ofTheReadMessageOf: rule) == callerID)
    }

    @Test("a snippet call of a tool with a check of its direct calls asks each read one time")
    func aSnippetCallAsksEachReadOneTime() async throws {
        let rule = Rule(denying: nil)

        _ = try await Self.run { tool, caller in
            try await Self.runSnippet(
                Self.snippet(of: Self.contentCalls[0], caller: caller),
                with: tool.checkingContentReads(with: rule.check), under: rule)
        }

        #expect(rule.seen.map { $0.operation?.opString } == [Self.readSession, Self.readMessage])
    }

    @Test("a verb below a decorator still tells the reads of its content")
    func aDecoratedVerbTellsItsReads() throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory(now: { SessionsToolFixtures.fixedDate }))
        let read = try #require(tool.operationDescriptors.first { $0.opString == Self.readSession })
        let verb = try OperationVerbTool(parent: tool, descriptor: read)

        let reader = try #require(ContentReads.tool(in: RunToCompletionInnerTool(wrapped: verb)))

        let reads = reader.contentReads(of: read, argumentsJSON: "{}", caller: nil)
        #expect(reads.map(\.operation.opString) == [Self.readMessage])
    }

    /// The `sessionId` that the rule got with `read message`.
    ///
    /// - Parameter rule: The rule.
    /// - Returns: The session, or `nil` when the arguments name none.
    /// - Throws: An error when the rule saw no `read message`, or when its
    ///   arguments are not JSON.
    private static func sessionID(ofTheReadMessageOf rule: Rule) throws -> String? {
        let read = try #require(rule.seen.first { $0.operation?.opString == readMessage })
        let arguments = try JSONSerialization.jsonObject(with: Data(read.argumentsJSON.utf8)) as? [String: Any]
        return arguments?["sessionId"] as? String
    }

    @Test("a call with no content asks no read", arguments: Path.allCases)
    func aCallWithNoContentAsksNoRead(_ path: Path) async throws {
        let rule = Rule(denying: nil)

        let send = ContentCall(
            op: "send message", verb: "sendMessage", arguments: ["to": Self.callerPlaceholder, "message": "hello"])

        _ = try await Self.run(send, on: path, under: rule)

        // The check of a direct call asks only for the reads of its content: the host checks the call itself.
        #expect(rule.seen.map { $0.operation?.opString } == (path == .snippet ? ["send message"] : []))
    }
}
