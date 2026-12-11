// `SessionsSecondDoorRuleTests` — a deny rule on a read of the sessions has no
// second door (card ^rcafsch): the content decides, not the door, and an id
// that the check cannot prove is never a reason to drop a rule.
//
// - A call that names no session acts on the caller session, so the check gets
//   that id.
// - A search with `@<session>` in its text, and a session that a call names
//   with a short form, are sessions that the check cannot prove: a rule that is
//   limited to one session selects the call.
// - Each other way to a hit count, a title, an unread count, a recap and a last
//   summary asks the read that guards it.
//
// Each case uses `PersonRule`, as the rule gate of a host selects a call, on
// the real tool and on the model tool `graphql` over the real group
// `sessions`. An operation that is in GraphQL only has no verb in a snippet,
// so its cases of the tool run only as a direct call, and the model reaches
// its content through `graphql`.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the rules on the sessions, through each way to their
/// content.
@Suite("SessionsSecondDoorRuleTests", .ownsTemporaryDirectories)
struct SessionsSecondDoorRuleTests {
    /// The text that each content of the protected session holds.
    private static let secret = "The key word is heliotrope."

    /// The title of the protected session.
    private static let secretTitle = "Heliotrope plan"

    /// The sessions of one case.
    struct World: Sendable {
        /// The `sessions` tool.
        let tool: SessionsTool

        /// The caller session, which got a message from ``secret``.
        let caller: ULID

        /// The session that the rules protect.
        let secret: SessionSummary

        /// A session that no rule protects: a subagent of ``secret``.
        let open: SessionSummary

        /// A text with the ids of the sessions in place of `$caller`,
        /// `$secret`, `$lower`, `$slug` and `$open`.
        ///
        /// - Parameter template: The text.
        /// - Returns: The text with the ids.
        func filled(_ template: String) -> String {
            template.replacingOccurrences(of: "$caller", with: caller.ulidString)
                .replacingOccurrences(of: "$secret", with: secret.id.ulidString)
                .replacingOccurrences(of: "$lower", with: secret.id.ulidString.lowercased())
                .replacingOccurrences(of: "$slug", with: "@\(secret.slug)")
                .replacingOccurrences(of: "$open", with: open.id.ulidString)
        }

        /// The session that a name of a case stands for.
        ///
        /// - Parameter name: `$caller`, `$secret` or `$open`.
        /// - Returns: Its id.
        func id(_ name: String) -> String {
            filled(name)
        }
    }

    /// Runs work as a caller session with two other sessions, whose contents
    /// each hold the secret text.
    ///
    /// - Parameter body: The work.
    /// - Returns: What the work gave.
    /// - Throws: A fault of the mount or of the work.
    private static func inWorld<Result>(_ body: (World) async throws -> Result) async throws -> Result {
        let folder = TestSupport.makeTemporaryDirectory(named: "SessionsSecondDoorRuleTests")
        let directory = InMemorySessionDirectory(now: { SessionsToolFixtures.fixedDate })
        var protected = SessionsToolFixtures.summary(title: secretTitle)
        protected.recap = secret
        protected.lastSummary = secret
        let open = SessionsToolFixtures.summary(kind: .subagent, parentID: protected.id)
        directory.register(protected)
        directory.register(open)
        return try await SessionsToolFixtures.asCaller(in: directory, folder: folder) { caller in
            _ = try await directory.send(
                OutgoingSessionMessage(from: .session(protected.id), to: .session(caller), text: secret))
            let hit = SessionSearchHit(
                entryID: "entry-1", kind: .agent, author: "Ann", date: SessionsToolFixtures.fixedDate,
                snippet: secret, ranges: [], terms: [])
            let page = SessionQueryPage(
                sessions: [SessionQueryResult(session: protected.id, hitCount: 1, hits: [hit])],
                externalSessions: [], nextCursor: nil, unavailableFolders: [], unknownKeys: [])
            let message = SessionTranscriptMessage(
                number: 1, entryID: "entry-1", kind: .user, author: "Ann", date: SessionsToolFixtures.fixedDate,
                title: "A question", text: secret)
            let tool = try SessionsTool(
                directory: directory,
                exporter: RecordingTranscriptExporter(text: secret),
                searcher: RecordingQuerySearcher(page: page),
                externalSessionHost: FakeExternalSessionHost(),
                messageSource: FakeTranscriptMessageSource(messages: [message]))
            return try await body(World(tool: tool, caller: caller, secret: protected, open: open))
        }
    }

    /// The two paths of a call of the tool.
    enum Path: String, CaseIterable, Sendable {
        /// A call inside a `runCode` snippet.
        case snippet
        /// A direct call of the tool by the model.
        case direct
    }

    /// One call of the tool.
    struct Call: Sendable, CustomTestStringConvertible {
        /// The op string.
        let op: String

        /// The verb of the call in a snippet.
        let verb: String

        /// The arguments, with the names of ``World/filled(_:)``.
        var arguments: [String: String] = [:]

        /// The name of the case in the test report.
        var testDescription: String { "\(op) \(arguments)" }
    }

    /// Runs one call of the tool with a check.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - path: The path of the call.
    ///   - check: The check of the host.
    ///   - world: The sessions.
    /// - Returns: The answer.
    /// - Throws: A fault of the mount or of the call.
    private static func answer(
        to call: Call, on path: Path, checkedBy check: @escaping InnerCallCheck, in world: World
    ) async throws -> String {
        let fields = call.arguments.sorted { $0.key < $1.key }.map { ($0.key, world.filled($0.value)) }
        switch path {
        case .direct:
            return try await world.tool.checkingContentReads(with: check)
                .call(arguments: SessionsToolFixtures.payload(call.op, fields))
        case .snippet:
            let object = fields.map { name, value in "\(name): \"\(value)\"" }.joined(separator: ", ")
            let code = """
                try { return await tools.sessions.\(call.verb)({ \(object) }); } \
                catch (error) { return "refused: " + String(error); }
                """
            let registry = try MultiTool.Builder(mode: .open)
                .withSessions(world.tool)
                .withInnerCallCheck(check)
                .buildRegistry()
            return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
        }
    }

    /// Calls the tool `graphql` of a session with a rule.
    ///
    /// - Parameters:
    ///   - selection: The selection below the group `sessions`, with the names
    ///     of ``World/filled(_:)``.
    ///   - rule: The rule.
    ///   - world: The sessions.
    /// - Returns: The JSON text of the response.
    /// - Throws: A fault of the mount or of the call.
    private static func response(to selection: String, under rule: PersonRule, in world: World) async throws -> String {
        try await response(toDocument: "{ sessions { \(selection) } }", under: rule, in: world)
    }

    /// Calls the tool `graphql` of a session with a rule, with a whole
    /// document.
    ///
    /// - Parameters:
    ///   - template: The document, with the names of ``World/filled(_:)``.
    ///   - rule: The rule.
    ///   - world: The sessions.
    /// - Returns: The JSON text of the response.
    /// - Throws: A fault of the mount or of the call.
    private static func response(toDocument template: String, under rule: PersonRule, in world: World) async throws
        -> String
    {
        let registry = try MultiTool.Builder(mode: .open)
            .withSessions(world.tool)
            .withGraphQLFieldChecks([rule.fieldCheck])
            .buildRegistry()
        let tool = try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
        let document = world.filled(template)
        return try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: document)) }
    }

    /// The code of the first error of a response.
    ///
    /// - Parameter json: The response.
    /// - Returns: The code, or `nil` for a response with no error.
    /// - Throws: A response that is not JSON.
    private static func firstCode(of json: String) throws -> String? {
        try JSONDecoder().decode(ComposedGraphQLPrePassTests.Response.self, from: Data(json.utf8)).firstCode
    }

    // MARK: - A call that names no session

    /// The calls that name no session, and so read the caller session.
    static let callsOfTheCaller = [
        Call(op: "read session", verb: "read"),
        Call(op: "read inbox", verb: "readInbox"),
        Call(op: "export session", verb: "export"),
    ]

    @Test("a rule of the caller session selects a call that names no session", arguments: callsOfTheCaller, Path.allCases)
    func aRuleOfTheCallerSelectsTheCall(_ call: Call, on path: Path) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["read message"], sessions: [world.caller.ulidString])

            let answer = try await Self.answer(to: call, on: path, checkedBy: rule.check, in: world)

            #expect(answer.contains(PersonRule.deniedCode), "answer: \(answer)")
        }
    }

    @Test(
        "a rule of another session does not select a call that names no session", arguments: callsOfTheCaller,
        Path.allCases)
    func aRuleOfAnotherSessionDoesNotSelectTheCall(_ call: Call, on path: Path) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["read message", "read session"], sessions: [world.open.id.ulidString])

            let answer = try await Self.answer(to: call, on: path, checkedBy: rule.check, in: world)

            #expect(!answer.contains(PersonRule.deniedCode), "answer: \(answer)")
        }
    }

    @Test("each check of a call that names no session names the caller session", arguments: callsOfTheCaller, Path.allCases)
    func eachCheckNamesTheCaller(_ call: Call, on path: Path) async throws {
        try await Self.inWorld { world in
            let seen = Mutex<[InnerCall]>([])
            let check: InnerCallCheck = { inner in
                seen.withLock { $0.append(inner) }
                return .allow
            }

            _ = try await Self.answer(to: call, on: path, checkedBy: check, in: world)

            let calls = seen.withLock { $0 }
            let own = calls.filter { $0.operation?.opString == call.op }
            #expect(!own.isEmpty, "the check gets \(call.op) with the caller session")
            // The sender of a message is another session, which `show session` of `read inbox` reads with no id.
            for inner in calls where inner.operation?.opString != "show session" {
                #expect(inner.argumentsJSON.contains(world.caller.ulidString), "arguments: \(inner.argumentsJSON)")
            }
        }
    }

    // MARK: - A session that the check cannot prove

    /// Calls that name the protected session in a form that is not its id.
    static let otherNamesOfTheSecret = [
        Call(op: "read session", verb: "read", arguments: ["id": "$lower"]),
        Call(op: "read session", verb: "read", arguments: ["id": "$slug"]),
        Call(op: "export session", verb: "export", arguments: ["id": "$slug"]),
    ]

    @Test(
        "a rule of one session selects a call that names it in another form", arguments: otherNamesOfTheSecret,
        Path.allCases)
    func aRuleSelectsAnotherNameOfItsSession(_ call: Call, on path: Path) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["read session"], sessions: [world.secret.id.ulidString])

            let answer = try await Self.answer(to: call, on: path, checkedBy: rule.check, in: world)

            #expect(answer.contains(PersonRule.deniedCode), "answer: \(answer)")
            #expect(!answer.contains(Self.secret), "answer: \(answer)")
        }
    }

    @Test("a rule of one session selects a search with that session in its text, also with another id beside it")
    func aRuleSelectsAToolSearchThatNamesASession() async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["read session"], sessions: [world.secret.id.ulidString])
            let call = Call(op: "search sessions", verb: "search", arguments: ["query": "@$secret", "id": "$open"])

            let answer = try await Self.answer(to: call, on: .direct, checkedBy: rule.check, in: world)

            #expect(answer.contains(PersonRule.deniedCode), "answer: \(answer)")
            #expect(!answer.contains(Self.secret), "answer: \(answer)")
        }
    }

    /// GraphQL reads that name the protected session in a form that is not its
    /// proven id.
    static let unprovenSelections = [
        #"search(query: "@$secret", session: "$open") { items { hits { snippet } } }"#,
        #"search(query: "@$secret heliotrope", session: "$open") { total }"#,
        #"search(query: "heliotrope", filter: "@$secret", session: "$open") { items { hitCount } }"#,
        #"search(query: "a || $slug", session: "$open") { items { session { recap } } }"#,
    ]

    @Test("a rule of one session selects a GraphQL search with that session in its text", arguments: unprovenSelections)
    func aRuleSelectsAGraphQLSearchThatNamesASession(_ selection: String) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["read session"], sessions: [world.secret.id.ulidString])

            let json = try await Self.response(to: selection, under: rule, in: world)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
        }
    }

    @Test("a rule of one session does not select a GraphQL search of another session whose text names none")
    func aSearchOfAnotherSessionRuns() async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["read session"], sessions: [world.secret.id.ulidString])

            let json = try await Self.response(
                to: #"search(query: "heliotrope", session: "$open") { total items { hitCount } }"#, under: rule,
                in: world)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
        }
    }

    @Test("a rule of one session selects a mutation that names it in another form and reads its recap")
    func aRuleSelectsAMutationByAnotherName() async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["read session"], sessions: [world.secret.id.ulidString])
            let json = try await Self.response(
                toDocument: #"mutation { sessions { update(input: { id: "$slug", title: "t" }) { recap } } }"#,
                under: rule, in: world)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
        }
    }

    // MARK: - One response key for two fields

    /// Documents that give one response key two different fields or
    /// arguments. The engine runs the arguments of the first node with the
    /// selections of each node, and the gate checks each node with its own
    /// arguments, so such a document must not run.
    static let conflictingDocuments = [
        #"{ sessions { s: show(id: "$secret") { id } s: show(id: "$open") { recap } } }"#,
        #"{ sessions { s: show(id: "$secret") { id } } sessions { s: show(id: "$open") { recap } } }"#,
        #"{ sessions { s: show(id: "$secret") { id } ...Other } } fragment Other on SessionsQuery { s: show(id: "$open") { recap } }"#,
        #"{ sessions { s: show(id: "$secret") { id } ... on SessionsQuery { s: show(id: "$open") { recap } } } }"#,
        #"{ sessions { s: search(query: "a", session: "$secret") { __typename } s: search(query: "a", session: "$open") { items { hits { snippet } } } } }"#,
        #"{ sessions { show(id: "$secret") { a: recap } show(id: "$secret") { a: lastSummary } } }"#,
    ]

    @Test("a document whose response key has two meanings gives no content", arguments: conflictingDocuments)
    func aConflictingResponseKeyDoesNotRun(_ document: String) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["read session"], sessions: [world.secret.id.ulidString])

            let json = try await Self.response(toDocument: document, under: rule, in: world)

            #expect(try Self.firstCode(of: json) == "GRAPHQL_VALIDATION_FAILED", "response: \(json)")
            #expect(!json.contains(Self.secret), "response: \(json)")
        }
    }

    @Test("one field two times with the same arguments runs")
    func theSameFieldTwoTimesRuns() async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["empty trash"])

            let json = try await Self.response(
                to: #"s: show(id: "$open") { id } s: show(id: "$open") { recap }"#, under: rule, in: world)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
        }
    }

    // MARK: - The defaults of the variables

    /// Documents that give an argument as the default of a variable, with the
    /// operation of a rule of the protected session.
    static let defaultedDocuments = [
        Guarded(
            opString: "read session",
            selection: #"query($q: String = "@$secret") { sessions { search(query: $q, session: "$open") { items { hitCount } } } }"#),
        Guarded(
            opString: "read session",
            selection: #"query($s: ID = "$secret") { sessions { show(id: $s) { recap } } }"#),
        Guarded(
            opString: "read message",
            selection: #"query($s: ID = "$secret") { sessions { message(id: "$caller", sessionId: $s) { id sentAt } } }"#),
    ]

    @Test("a check gets the default of a variable as the argument", arguments: defaultedDocuments)
    func aDefaultOfAVariableIsChecked(_ guarded: Guarded) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: [guarded.opString], sessions: [world.secret.id.ulidString])

            let json = try await Self.response(toDocument: guarded.selection, under: rule, in: world)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
        }
    }

    @Test("a search rule of one session selects a search that names it in lower case")
    func aSearchRuleReadsTheSessionInOneForm() async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["search sessions"], sessions: [world.secret.id.ulidString])

            let json = try await Self.response(
                to: #"search(query: "a", session: "$lower") { unknownKeys }"#, under: rule, in: world)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
        }
    }

    @Test("the id of a message that a mutation marks read is never the session of read inbox")
    func theIDOfAMarkedMessageIsNoSession() {
        let arguments = SessionCheckArguments.ofField(
            "read inbox", field: "updateMessage", argumentsJSON: #"{"id":"01J0000000000000000000000A"}"#)

        #expect(!arguments.contains("sessionId"), "arguments: \(arguments)")
    }

    // MARK: - A copy of a session

    /// Changes that copy the content of the protected session to a session
    /// that no rule names, with the operation of the rule.
    static let copyingDocuments = [
        Guarded(opString: "read session", selection: #"mutation { sessions { fork(input: { id: "$secret" }) { id } } }"#),
        Guarded(opString: "read message", selection: #"mutation { sessions { fork(input: { id: "$secret" }) { id } } }"#),
        Guarded(
            opString: "read external session",
            selection: #"mutation { sessions { continueExternalSession(input: { source: "claude-code", id: "a1b2c3" }) { id } } }"#),
        Guarded(
            opString: "show session",
            selection: #"mutation { sessions { sendMessage(input: { to: "$secret", message: "hi" }) { target { title } } } }"#),
        Guarded(opString: "show share", selection: #"mutation { sessions { addShare(input: { id: "$secret" }) { url } } }"#),
        Guarded(opString: "show share", selection: #"mutation { sessions { updateShare(input: { id: "$secret" }) { url } } }"#),
    ]

    @Test("a rule on a read refuses a change that gives its content", arguments: copyingDocuments)
    func aRuleRefusesTheCopy(_ guarded: Guarded) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: [guarded.opString])

            let json = try await Self.response(toDocument: guarded.selection, under: rule, in: world)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
            #expect(!json.contains(Self.secretTitle), "response: \(json)")
        }
    }

    // MARK: - The reads of GraphQL

    /// One GraphQL read and the operation of the rule that must stop it.
    struct Guarded: Sendable, CustomTestStringConvertible {
        /// The operation of the rule.
        let opString: String

        /// The selection below the group `sessions`.
        let selection: String

        /// The name of the case in the test report.
        var testDescription: String { "\(opString): \(selection)" }
    }

    /// Each way to a hit count, a title or an unread count.
    static let guardedSelections = [
        Guarded(opString: "read session", selection: #"search(query: "heliotrope") { items { hitCount } }"#),
        Guarded(opString: "read session", selection: #"search(query: "heliotrope") { items { session { id } } }"#),
        Guarded(opString: "read session", selection: #"search(query: "heliotrope") { total }"#),
        Guarded(opString: "read session", selection: #"search(query: "heliotrope") { rows { id } }"#),
        Guarded(opString: "read session", selection: #"search(query: "heliotrope") { nextCursor }"#),
        Guarded(opString: "read session", selection: #"search(query: "heliotrope") { unavailableFolders }"#),
        Guarded(opString: "read message", selection: #"search(query: "heliotrope") { items { hitCount } }"#),
        Guarded(opString: "show session", selection: #"inbox(sessionId: "$caller") { to { title } }"#),
        Guarded(opString: "show session", selection: #"inbox(sessionId: "$caller") { from { session { title } } }"#),
        Guarded(
            opString: "show session",
            selection: #"messages(sessionId: "$caller") { items { from { session { title } } } }"#),
        Guarded(opString: "show session", selection: #"list { items { parent { title } } }"#),
        Guarded(opString: "show session", selection: #"list { items { children { title } } }"#),
        Guarded(opString: "show session", selection: #"list { items { startedBy { title } } }"#),
        Guarded(opString: "read inbox", selection: #"show(id: "$caller") { unreadCount }"#),
        Guarded(opString: "read inbox", selection: #"list { items { unreadCount } }"#),
        Guarded(opString: "read external session", selection: #"externalSessions { sessions { title } }"#),
        Guarded(opString: "read session", selection: #"list { items { recap } }"#),
        Guarded(opString: "read session", selection: #"show(id: "$secret") { recap }"#),
    ]

    @Test("a rule on the read that guards a field refuses the query", arguments: guardedSelections)
    func aRuleRefusesTheField(_ guarded: Guarded) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: [guarded.opString])

            let json = try await Self.response(to: guarded.selection, under: rule, in: world)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
            #expect(!json.contains(Self.secretTitle), "response: \(json)")
        }
    }

    @Test("with a rule on another operation, each guarded field gives its answer", arguments: guardedSelections)
    func withNoRuleTheFieldRuns(_ guarded: Guarded) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["empty trash"])

            let json = try await Self.response(to: guarded.selection, under: rule, in: world)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
        }
    }

    /// Reads whose nested field is of the session that the root field names:
    /// the check gets that session, so a rule of another one lets them run.
    static let provenSelections = [
        Guarded(opString: "show session", selection: #"inbox(sessionId: "$caller") { to { title } }"#),
        Guarded(opString: "show session", selection: #"messages(sessionId: "$caller") { items { to { title } } }"#),
        Guarded(opString: "read inbox", selection: #"show(id: "$open") { unreadCount }"#),
        Guarded(opString: "read session", selection: #"search(query: "a", session: "$open") { total }"#),
    ]

    @Test("a rule of another session lets a read of the named session run", arguments: provenSelections)
    func aRuleOfAnotherSessionLetsTheReadRun(_ guarded: Guarded) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: [guarded.opString], sessions: [world.secret.id.ulidString])

            let json = try await Self.response(to: guarded.selection, under: rule, in: world)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
        }
    }

    // MARK: - The reads of the tool

    /// One call of the tool and the operation of the rule that must stop it.
    struct GuardedCall: Sendable, CustomTestStringConvertible {
        /// The operation of the rule.
        let opString: String

        /// The call.
        let call: Call

        /// The name of the case in the test report.
        var testDescription: String { "\(opString): \(call.testDescription)" }
    }

    /// Each call of a verb of a snippet whose answer has the content of
    /// another read.
    static let guardedCalls = [
        GuardedCall(opString: "show session", call: Call(op: "read inbox", verb: "readInbox")),
        GuardedCall(
            opString: "read external session",
            call: Call(op: "search sessions", verb: "search", arguments: ["query": "heliotrope"])),
    ]

    /// Each call of an operation that is in GraphQL only whose answer has the
    /// content of another read.
    static let guardedGraphQLOnlyCalls = [
        GuardedCall(opString: "read session", call: Call(op: "show session", verb: "show", arguments: ["id": "$secret"])),
        GuardedCall(opString: "read session", call: Call(op: "list sessions", verb: "list")),
        GuardedCall(opString: "read inbox", call: Call(op: "show session", verb: "show", arguments: ["id": "$secret"])),
        GuardedCall(
            opString: "read external session", call: Call(op: "list external sessions", verb: "listExternalSessions")),
        GuardedCall(opString: "read session", call: Call(op: "fork session", verb: "fork", arguments: ["id": "$secret"])),
        GuardedCall(opString: "read message", call: Call(op: "fork session", verb: "fork", arguments: ["id": "$secret"])),
        GuardedCall(
            opString: "read external session",
            call: Call(
                op: "continue external session", verb: "continueExternalSession",
                arguments: ["source": "claude-code", "id": "a1b2c3"])),
        GuardedCall(opString: "show share", call: Call(op: "add share", verb: "addShare", arguments: ["id": "$secret"])),
        GuardedCall(opString: "show share", call: Call(op: "edit share", verb: "editShare", arguments: ["id": "$secret"])),
    ]

    @Test("a list sessions rule refuses show session with no id, which gives the list")
    func showWithNoIDRunsTheList() async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["list sessions"])

            let answer = try await Self.answer(
                to: Call(op: "show session", verb: "show"), on: .direct, checkedBy: rule.check, in: world)

            #expect(answer.contains(PersonRule.deniedCode), "answer: \(answer)")
        }
    }

    @Test("a rule on a read refuses each call that gives its content", arguments: guardedCalls, Path.allCases)
    func aRuleRefusesTheCall(_ guarded: GuardedCall, on path: Path) async throws {
        try await Self.expectDenial(of: guarded, on: path)
    }

    @Test(
        "a rule on a read refuses a direct call of a GraphQL-only operation that gives its content",
        arguments: guardedGraphQLOnlyCalls)
    func aRuleRefusesTheDirectCall(_ guarded: GuardedCall) async throws {
        try await Self.expectDenial(of: guarded, on: .direct)
    }

    /// Checks that a rule on the read of a call refuses the call, and that the
    /// answer has no content of the protected session.
    ///
    /// - Parameters:
    ///   - guarded: The call and the operation of the rule.
    ///   - path: The path of the call.
    /// - Throws: A fault of the mount or of the call.
    private static func expectDenial(of guarded: GuardedCall, on path: Path) async throws {
        try await inWorld { world in
            let rule = PersonRule(commands: [guarded.opString])

            let answer = try await answer(to: guarded.call, on: path, checkedBy: rule.check, in: world)

            #expect(answer.contains(PersonRule.deniedCode), "answer: \(answer)")
            #expect(!answer.contains(secret) && !answer.contains(secretTitle), "answer: \(answer)")
        }
    }

    @Test("a rule of one session lets show session of another one run")
    func showSessionOfAnotherSessionRuns() async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["read session"], sessions: [world.secret.id.ulidString])
            let call = Call(op: "show session", verb: "show", arguments: ["id": "$open"])

            let answer = try await Self.answer(to: call, on: .direct, checkedBy: rule.check, in: world)

            #expect(!answer.contains(PersonRule.deniedCode), "answer: \(answer)")
        }
    }

    @Test("the unread count of show session is a read, which a rule about a change does not select")
    func theUnreadCountIsARead() async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(actions: [.change])

            let json = try await Self.response(to: #"show(id: "$secret") { unreadCount }"#, under: rule, in: world)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
        }
    }
}
