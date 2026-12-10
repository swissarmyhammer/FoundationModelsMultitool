import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for the read operations of ``SessionsTool`` — `list sessions`,
/// `show session` and `read inbox` — over an `InMemorySessionDirectory`.
///
/// The direct cases call ``SessionsTool/call(arguments:)`` with an `op`
/// payload, as a model does. The snippet case mounts the tool with
/// `MultiTool.Builder.withSessions(_:)` and calls each verb as
/// `tools.sessions.<verb>` in one `runCode` snippet.
///
/// A case that needs a caller session binds the context of a stub run, and
/// registers a session with the id of that run in the directory, so the
/// directory knows the caller.
@Suite("SessionsToolReadTests", .ownsTemporaryDirectories)
struct SessionsToolReadTests {
    // MARK: - Shared test constants

    /// The tag of the tagged session.
    private static let reviewTag = "review"

    /// The title of the tagged session.
    private static let reviewTitle = "Review the parser"

    /// The slug of ``reviewTitle``.
    private static let reviewSlug = "review-the-parser"

    /// The last summary of the checked session.
    private static let lastSummary = "The parser handles empty input now."

    /// The text of the message of the inbox cases.
    private static let messageText = "Please look at the failing test."

    /// A message text that holds a fence of its own, so the output fence must
    /// be longer than it.
    private static let fencedMessageText = "Run this:\n```\nswift test\n```"

    /// The label of the fence around each message text.
    private static let untrustedLabel = "untrusted message"

    /// The text that a list with no match gives.
    private static let noMatchText = "No sessions match."

    /// The text that an empty inbox gives.
    private static let emptyInboxText = "No unread messages."

    /// The call of the code-mode verb `list` that the corrective about a
    /// session id names. `listSessions` is no name of the verb.
    private static let listSessionsVerb = "Call list (op `list sessions`)"

    /// The mark of the caller session in a listing.
    private static let youMark = "(you)"

    /// A session id no session has.
    private static let absentID = ULID()

    /// A text that is not a session id.
    private static let malformedID = "not-a-session"

    /// Each spelling of the trashed state: the raw value, and two spellings
    /// in a different letter case.
    private static let trashedSpellings = ["trashed", "Trashed", "TRASHED"]

    // MARK: - Helpers

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// Sends ``messageText``, or `text`, from `sender` to `target`.
    ///
    /// - Parameters:
    ///   - text: The text of the message.
    ///   - sender: The sending session.
    ///   - target: The target session.
    ///   - directory: The directory.
    /// - Throws: What `send(_:)` throws.
    private static func send(
        _ text: String = messageText, from sender: ULID, to target: ULID, in directory: InMemorySessionDirectory
    ) async throws {
        try directory.startUserTurn(of: sender)
        _ = try await directory.send(OutgoingSessionMessage(from: .session(sender), to: .session(target), text: text))
    }

    // MARK: - list sessions

    @Test("list sessions gives one line for each session, and marks the caller with (you)")
    func listSessionsListsEachSessionAndMarksTheCaller() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary(tags: [Self.reviewTag], title: Self.reviewTitle)
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let (output, callerID) = try await Fixtures.asCaller(in: directory) { callerID in
            (try await tool.call(arguments: Fixtures.payload("list sessions")), callerID)
        }

        let lines = output.split(separator: "\n").map(String.init)
        let callerLine = try #require(lines.first { $0.contains(callerID.ulidString) })
        let otherLine = try #require(lines.first { $0.contains(other.id.ulidString) })
        #expect(callerLine.contains(Self.youMark))
        #expect(!otherLine.contains(Self.youMark))
        #expect(otherLine.contains(Self.reviewTitle))
        #expect(otherLine.contains(Self.reviewTag))
        #expect(otherLine.contains(Fixtures.agentID))
        #expect(otherLine.contains(Fixtures.workingFolder.path))
    }

    @Test("list sessions gives the short id and the slug of each session")
    func listSessionsGivesTheShortIDAndTheSlug() async throws {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary(title: Self.reviewTitle)
        directory.register(session)
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.call(arguments: Fixtures.payload("list sessions"))

        #expect(output.contains("short id \(session.shortID)"), "output was: \(output)")
        #expect(output.contains("slug \(Self.reviewSlug)"), "output was: \(output)")
    }

    @Test("list sessions with a tag no session has gives \"No sessions match.\"")
    func listSessionsWithNoMatchSaysSo() async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary())
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.call(arguments: Fixtures.payload("list sessions", [("tag", Self.reviewTag)]))

        #expect(output == Self.noMatchText)
    }

    @Test("list sessions with a relative cwd gives a corrective and lists nothing")
    func listSessionsWithARelativeFolderIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary()
        directory.register(session)
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.call(arguments: Fixtures.payload("list sessions", [("cwd", "project")]))

        #expect(output.contains("absolute"), "output was: \(output)")
        #expect(!output.contains(session.id.ulidString))
    }

    @Test(
        "list sessions with state trashed, in any letter case, also finds the recorded sessions, with no includeRecorded",
        arguments: trashedSpellings
    )
    func listSessionsOfTrashedStateIncludesRecordedSessions(_ spelling: String) async throws {
        let directory = InMemorySessionDirectory()
        let live = Fixtures.summary()
        directory.register(live)
        let trashed = Fixtures.summary()
        directory.register(trashed)
        _ = try await directory.trash(trashed.id, by: .user(clientID: "test"))
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.call(arguments: Fixtures.payload("list sessions", [("state", spelling)]))

        #expect(output.contains(trashed.id.ulidString), "output was: \(output)")
        #expect(!output.contains(live.id.ulidString))
    }

    @Test("list sessions with state archived, the old name, gives a corrective and no session")
    func listSessionsWithTheOldStateNameIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let trashed = Fixtures.summary()
        directory.register(trashed)
        _ = try await directory.trash(trashed.id, by: .user(clientID: "test"))
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.call(arguments: Fixtures.payload("list sessions", [("state", "archived")]))

        #expect(!output.contains(trashed.id.ulidString), "output was: \(output)")
    }

    // MARK: - show session

    @Test("show session gives the state, the agent, the folder, the tags, the last summary and the unread count")
    func showSessionGivesTheFactsOfTheSession() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary(tags: [Self.reviewTag], title: Self.reviewTitle)
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { callerID in
            try await Self.send(from: other.id, to: callerID, in: directory)
            try directory.finishTurn(of: other.id, lastSummary: Self.lastSummary)
            return try await tool.call(arguments: Fixtures.payload("show session", [("id", other.id.ulidString)]))
        }

        #expect(output.contains(SessionState.idle.rawValue), "output was: \(output)")
        #expect(output.contains(Fixtures.agentID))
        #expect(output.contains(Fixtures.workingFolder.path))
        #expect(output.contains(Self.reviewTag))
        #expect(output.contains(Self.lastSummary))
        #expect(output.contains("Unread messages from it to you: 1"), "output was: \(output)")
    }

    @Test("show session reads a session id in lower case")
    func showSessionReadsALowerCaseID() async throws {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary(title: Self.reviewTitle)
        directory.register(session)
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.call(
            arguments: Fixtures.payload("show session", [("id", session.id.ulidString.lowercased())]))

        #expect(output.contains(session.id.ulidString), "output was: \(output)")
        #expect(output.contains(Self.reviewTitle))
    }

    @Test("show session of an unknown id gives a corrective that names list")
    func showSessionOfAnUnknownIDNamesListSessions() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())

        let output = try await tool.call(
            arguments: Fixtures.payload("show session", [("id", Self.absentID.ulidString)]))

        #expect(output.contains(Self.absentID.ulidString), "output was: \(output)")
        #expect(output.contains(Self.listSessionsVerb), "output was: \(output)")
    }

    @Test("show session of a text that is not a session id gives a corrective that names list")
    func showSessionOfAMalformedIDNamesListSessions() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())

        let output = try await tool.call(arguments: Fixtures.payload("show session", [("id", Self.malformedID)]))

        #expect(output.contains(Self.malformedID), "output was: \(output)")
        #expect(output.contains(Self.listSessionsVerb), "output was: \(output)")
    }

    /// The text that starts the corrective of an id that names no session.
    private static let notFoundPrefix = "NOT_FOUND: "

    @Test(
        "show session and check session of an id that names no session start with NOT_FOUND",
        arguments: ["show session", "check session"], [absentID.ulidString, malformedID, "@\(malformedID)"])
    func anIDThatNamesNoSessionGivesNotFound(_ op: String, _ id: String) async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())

        let output = try await tool.call(arguments: Fixtures.payload(op, [("id", id)]))

        #expect(output.hasPrefix(Self.notFoundPrefix), "output was: \(output)")
        #expect(output.contains(Self.listSessionsVerb), "output was: \(output)")
    }

    /// The ops that show a session, in the forms that a model writes.
    static let showOps = [
        "show sessions", "show session", "get sessions", "check session", "sessions show", "show_sessions",
        "showSessions", "show",
    ]

    @Test("an op that shows a session gives the list when it has no id", arguments: showOps)
    func showWithNoIDGivesTheList(_ op: String) async throws {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary(title: Self.reviewTitle)
        directory.register(session)
        let tool = try SessionsTool(directory: directory)

        let expected = try await tool.call(arguments: Fixtures.payload("list sessions"))

        #expect(expected.contains(session.id.ulidString), "output was: \(expected)")
        #expect(try await tool.call(arguments: Fixtures.payload(op)) == expected)
    }

    /// Calls a tool over a directory with one session, which has the title
    /// ``reviewTitle``.
    ///
    /// - Parameter payload: Gives the payload of the call from the id of the
    ///   session.
    /// - Returns: The answer of the tool.
    /// - Throws: What the payload or the tool throws.
    private static func callWithOneSession(_ payload: (ULID) throws -> GeneratedContent) async throws -> String {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary(title: reviewTitle)
        directory.register(session)
        return try await SessionsTool(directory: directory).call(arguments: try payload(session.id))
    }

    /// The blank texts of an `id`: empty, and only space.
    static let blankIDTexts = ["", "  "]

    @Test(
        "an op that shows a session gives the refusal of show for a blank id", arguments: showOps, blankIDTexts)
    func showWithABlankIDGivesTheRefusal(_ op: String, _ blankID: String) async throws {
        let output = try await Self.callWithOneSession { _ in Fixtures.payload(op, [("id", blankID)]) }

        #expect(output.hasPrefix(Self.notFoundPrefix), "output was: \(output)")
    }

    @Test("an op that shows a session gives the list when its id is null", arguments: showOps)
    func showWithANullIDGivesTheList(_ op: String) async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(title: Self.reviewTitle))
        let tool = try SessionsTool(directory: directory)
        let expected = try await tool.call(arguments: Fixtures.payload("list sessions"))

        let output = try await tool.call(arguments: try GeneratedContent(json: #"{"op": "\#(op)", "id": null}"#))

        #expect(output == expected)
    }

    /// The blank values of an `id`, as JSON.
    static let blankIDs = [#""""#, #"" ""#, "null"]

    @Test(
        "a blank id does not hide an alias of the id that has a value", arguments: showOps, blankIDs)
    func showWithAnIDGivesTheFacts(_ op: String, _ blankID: String) async throws {
        let output = try await Self.callWithOneSession { id in
            try GeneratedContent(json: #"{"op": "\#(op)", "id": \#(blankID), "sessionId": "\#(id.ulidString)"}"#)
        }

        #expect(output.contains("Title: \"\(Self.reviewTitle)\""), "output was: \(output)")
    }

    /// Puts a payload into one `arguments` key, as an object and as JSON text.
    ///
    /// - Parameter json: The payload.
    /// - Returns: The two payloads.
    private static func wrapped(_ json: String) -> [GeneratedContent] {
        ["arguments", "Arguments"].flatMap { key in
            [
                try? GeneratedContent(json: #"{"\#(key)": \#(json)}"#),
                GeneratedContent(properties: [key: json]),
            ].compactMap(\.self)
        }
    }

    @Test("a show in one arguments key follows the same rule")
    func showInAWrapperFollowsTheRule() async throws {
        let directory = InMemorySessionDirectory()
        let tagged = Fixtures.summary(tags: [Self.reviewTag], title: Self.reviewTitle)
        directory.register(tagged)
        directory.register(Fixtures.summary())
        let tool = try SessionsTool(directory: directory)
        let all = try await tool.call(arguments: Fixtures.payload("list sessions"))
        let filtered = try await tool.call(arguments: Fixtures.payload("list sessions", [("tag", Self.reviewTag)]))
        let facts = try await tool.call(arguments: Fixtures.payload("show session", [("id", tagged.id.ulidString)]))
        let refusal = try await tool.call(arguments: Fixtures.payload("show session", [("id", " ")]))
        let firstPage = try Fixtures.answer(all, ignoring: "tag", of: ListSessions.opString)
        let cases = [
            (#"{"op": "show sessions", "tag": "\#(Self.reviewTag)"}"#, firstPage),
            (#"{"op": "list sessions", "tag": "\#(Self.reviewTag)"}"#, filtered),
            (#"{"op": "show session", "id": " "}"#, refusal),
            (#"{"op": "show session", "id": "\#(tagged.id.ulidString)"}"#, facts),
        ]

        #expect(all != filtered)
        #expect(refusal.hasPrefix(Self.notFoundPrefix), "output was: \(refusal)")
        for (json, expected) in cases {
            for payload in Self.wrapped(json) {
                #expect(try await tool.call(arguments: payload) == expected, "payload was: \(payload)")
            }
        }
    }

    @Test(
        "two keys that read as op give the op that the resolver uses",
        arguments: [
            (#"{"OP": "", "op": "show sessions", "tag": "review"}"#, true),
            (#"{"op": "", "OP": "show sessions", "tag": "review"}"#, true),
            (#"{"op": "show sessions", "OP": "read inbox", "tag": "review"}"#, true),
            (#"{"Op": "read inbox", "OP": "show sessions", "tag": "review"}"#, true),
            (#"{"op": "list sessions", "OP": "show session", "tag": "review"}"#, false),
        ])
    func showReadsTheOpOfTheResolver(_ json: String, _ resolvesToShow: Bool) async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(tags: ["review"]))
        directory.register(Fixtures.summary())
        let tool = try SessionsTool(directory: directory)
        let all = try await tool.call(arguments: Fixtures.payload("list sessions"))

        let expected =
            resolvesToShow
            ? try Fixtures.answer(all, ignoring: "tag", of: ListSessions.opString)
            : try await tool.call(arguments: Fixtures.payload("list sessions", [("tag", "review")]))

        #expect(try await tool.call(arguments: GeneratedContent(json: json)) == expected)
    }

    @Test("an operation that is not show session gives NOT_FOUND for an unknown id")
    func trashOfAnUnknownSessionGivesNotFound() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let calls: [(String, [(String, any ConvertibleToGeneratedContent)])] = [
            ("trash session", [("id", Self.absentID.ulidString)]),
            ("edit session", [("id", Self.absentID.ulidString), ("pinned", true)]),
        ]
        for (op, fields) in calls {
            let output = try await Fixtures.asCaller(in: directory) { _ in
                try await tool.call(arguments: Fixtures.payload(op, fields))
            }
            #expect(output.hasPrefix(Self.notFoundPrefix), "output was: \(output)")
        }
    }

    @Test(
        "show sessions with no id gives the first page with no filter, and the note of each ignored filter",
        arguments: showOps)
    func showWithNoIDIgnoresTheFilters(_ op: String) async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(tags: [Self.reviewTag]))
        directory.register(Fixtures.summary())
        let tool = try SessionsTool(directory: directory)
        let all = try await tool.call(arguments: Fixtures.payload("list sessions"))

        let output = try await tool.call(arguments: Fixtures.payload(op, [("tag", Self.reviewTag)]))

        #expect(output == (try Fixtures.answer(all, ignoring: "tag", of: ListSessions.opString)))
    }

    // MARK: - read inbox

    @Test("read inbox gives each unread message in an untrusted fence, and a second read gives none")
    func readInboxMarksTheMessagesRead() async throws {
        let directory = InMemorySessionDirectory()
        let sender = Fixtures.summary(title: Self.reviewTitle)
        directory.register(sender)
        let tool = try SessionsTool(directory: directory)

        let (first, second) = try await Fixtures.asCaller(in: directory) { callerID in
            try await Self.send(from: sender.id, to: callerID, in: directory)
            let first = try await tool.call(arguments: Fixtures.payload("read inbox"))
            let second = try await tool.call(arguments: Fixtures.payload("read inbox"))
            return (first, second)
        }

        #expect(first.contains(Self.messageText), "output was: \(first)")
        #expect(first.contains(Self.untrustedLabel))
        #expect(first.contains(sender.id.ulidString))
        #expect(first.contains(Self.reviewTitle))
        #expect(second == Self.emptyInboxText)
    }

    @Test("read inbox fences a message that holds a fence of its own with a longer fence")
    func readInboxFenceOutlastsTheFenceOfTheMessage() async throws {
        let directory = InMemorySessionDirectory()
        let sender = Fixtures.summary()
        directory.register(sender)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { callerID in
            try await Self.send(Self.fencedMessageText, from: sender.id, to: callerID, in: directory)
            return try await tool.call(arguments: Fixtures.payload("read inbox"))
        }

        #expect(output.contains("````\(Self.untrustedLabel)\n\(Self.fencedMessageText)\n````"), "output was: \(output)")
    }

    @Test("read inbox with no ToolContext gives a corrective, because it has no caller session")
    func readInboxWithNoCallerIsACorrective() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())

        let output = try await tool.call(arguments: Fixtures.payload("read inbox"))

        #expect(output != Self.emptyInboxText)
        #expect(output.contains("session"), "output was: \(output)")
    }

    // MARK: - The snippet through withSessions

    /// What the snippet reports about the three verbs.
    private struct SnippetReport: Decodable {
        /// What `list` gave.
        let listed: String

        /// What `checkSession` gave.
        let checked: String

        /// What the first `readInbox` gave.
        let firstRead: String

        /// What the second `readInbox` gave.
        let secondRead: String
    }

    @Test("tools.sessions.list, checkSession and readInbox work in one runCode snippet through withSessions")
    func theReadVerbsWorkInASnippet() async throws {
        let directory = InMemorySessionDirectory()
        let sender = Fixtures.summary(title: Self.reviewTitle)
        directory.register(sender)
        let tool = try SessionsTool(directory: directory)
        let multiTool = MultiTool(registry: try MultiTool.Builder(mode: .open).withSessions(tool).buildRegistry())

        let output = try await Fixtures.asCaller(in: directory) { callerID in
            try await Self.send(from: sender.id, to: callerID, in: directory)
            return try await multiTool.call(
                arguments: RunCodeArguments(
                    code: """
                        const listed = await tools.sessions.list({});
                        const checked = await tools.sessions.checkSession({ id: "\(sender.id.ulidString)" });
                        const firstRead = await tools.sessions.readInbox({});
                        const secondRead = await tools.sessions.readInbox({});
                        return { listed, checked, firstRead, secondRead };
                        """))
        }

        let report = try RunOutput.decoded(SnippetReport.self, from: output)
        #expect(report.listed.contains(sender.id.ulidString), "listed was: \(report.listed)")
        #expect(report.checked.contains(Self.reviewTitle), "checked was: \(report.checked)")
        #expect(report.firstRead.contains(Self.messageText), "firstRead was: \(report.firstRead)")
        #expect(report.secondRead == Self.emptyInboxText)
    }

    /// What the snippet of the names of `show session` reports.
    private struct NamesReport: Decodable {
        /// What `showSession` gave for the session.
        let shown: String

        /// What `checkSession` gave for the session.
        let checked: String

        /// The documentation of `showSession`.
        let documentation: String

        /// The documentation of `checkSession`.
        let oldDocumentation: String
    }

    @Test("in a snippet, checkSession and its documentation are the same as show")
    func theOldVerbNameWorksInASnippet() async throws {
        let directory = InMemorySessionDirectory()
        let session = Fixtures.summary(title: Self.reviewTitle)
        directory.register(session)
        let tool = try SessionsTool(directory: directory)
        let multiTool = MultiTool(registry: try MultiTool.Builder(mode: .open).withSessions(tool).buildRegistry())

        let output = try await multiTool.call(
            arguments: RunCodeArguments(
                code: """
                    const id = "\(session.id.ulidString)";
                    return {
                      shown: await tools.sessions.show({ id }),
                      checked: await tools.sessions.checkSession({ id }),
                      documentation: docs("sessions.show"),
                      oldDocumentation: docs("tools.sessions.checkSession"),
                    };
                    """))

        let report = try RunOutput.decoded(NamesReport.self, from: output)
        #expect(report.shown.contains(Self.reviewTitle), "shown was: \(report.shown)")
        #expect(report.checked == report.shown)
        #expect(report.documentation.contains("function show("), "docs were: \(report.documentation)")
        #expect(report.oldDocumentation == report.documentation)
    }

    /// The refusal of the code-mode bridge of Extras for a call with no
    /// required `id`.
    private static let missingIDInSnippet = #"is missing its required argument "id""#

    /// This test pins the current code-mode rule of Extras. The bridge of a
    /// snippet refuses a call with no required argument before the tool gets
    /// the call. Thus `show` with no id gives no first page in a snippet. When
    /// Extras gives the first page there, this test changes.
    @Test("the current code-mode rule of Extras: show with no id in a snippet is refused for its missing id")
    func showWithNoIDInASnippetPinsTheCurrentCodeModeRuleOfExtras() async throws {
        let directory = InMemorySessionDirectory()
        directory.register(Fixtures.summary(title: Self.reviewTitle))
        let tool = try SessionsTool(directory: directory)
        let multiTool = MultiTool(registry: try MultiTool.Builder(mode: .open).withSessions(tool).buildRegistry())

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "return await tools.sessions.show({}).catch((error) => String(error));"))

        let refusal = try RunOutput.decoded(String.self, from: output)
        #expect(refusal.contains(Self.missingIDInSnippet), "output was: \(output)")
    }
}
