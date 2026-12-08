// `SessionsToolExternalTests` — the `list external sessions`,
// `count external sessions`, `read external session`, `continue external session` and
// `rebuild external session index` operations of the `sessions` tool (D212, design sections 5.8 and 7).
//
// Each case uses its own `InMemorySessionDirectory` and its own fake host
// from the fixtures. Each case reads the calls of the fake after the call of
// the tool, so it proves what the tool asked the host to do. No case waits
// for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the external session operations of ``SessionsTool``.
@Suite("SessionsToolExternalTests", .ownsTemporaryDirectories)
struct SessionsToolExternalTests {

    // MARK: - Constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The fake host type.
    private typealias Host = FakeExternalSessionHost

    /// The op string of `list external sessions`.
    private static let listOp = "list external sessions"

    /// The op string of `count external sessions`.
    private static let countOp = "count external sessions"

    /// The op string of `read external session`.
    private static let readOp = "read external session"

    /// The op string of `continue external session`.
    private static let continueOp = "continue external session"

    /// The op string of `rebuild external session index`.
    private static let rebuildOp = "rebuild external session index"

    /// The day and the time of ``Fixtures/fixedDate`` in the answers.
    private static let fixedDateText = "2027-01-15T08:00:00Z"

    /// The folder of a continue case: not the folder of the source.
    private static let otherFolder = URL(fileURLWithPath: "/work/other")

    /// The fields that name the typed session of the fake.
    private static var typedSessionFields: [(String, any ConvertibleToGeneratedContent)] {
        [("source", Host.claudeCode), ("id", Host.typedSession.sourceID)]
    }

    /// The line of the typed session of the fake.
    private static let typedLine = typedLine(continued: "")

    /// The line of the typed session of the fake.
    ///
    /// - Parameter continued: The sessions that a continue made from it, with
    ///   a comma and a space after each one.
    /// - Returns: The line.
    private static func typedLine(continued: String) -> String {
        "claude-code a1b2c3 \(fixedDateText) – \(continued)branch main (/work/project) \"Fix the parser\""
    }

    /// The text of the second time of a continuation of the fake.
    private static let laterDateText = "2027-01-15T09:00:00Z"

    /// The line of the automated session of the fake.
    private static let automatedLine = "codex rollout-42 \(fixedDateText) – automated, found (no folder) (no text)"

    /// The words of the corrective of a source with no access.
    private static let allowAccessWords = "Ask the user to run Allow Access to Claude Code Sessions… of the File menu."

    // MARK: - Helpers

    /// Calls one operation as the caller, with a tool over a new directory.
    ///
    /// - Parameters:
    ///   - op: The op string.
    ///   - fields: The fields of the operation.
    ///   - host: The external session host of the tool, or `nil` for none.
    ///   - messageSource: The message source of the tool. The default is none.
    /// - Returns: The answer of the tool.
    /// - Throws: What the tool throws.
    private static func callAsCaller(
        _ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)] = [],
        host: (any ExternalSessionHost)?, messageSource: (any SessionTranscriptMessageSource)? = nil
    ) async throws -> String {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory, externalSessionHost: host, messageSource: messageSource)
        return try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload(op, fields))
        }
    }

    /// The fields of a read of the typed session.
    ///
    /// - Parameter extra: The other fields.
    /// - Returns: The fields.
    private static func readFields(
        _ extra: [(String, any ConvertibleToGeneratedContent)] = []
    ) -> [(String, any ConvertibleToGeneratedContent)] {
        typedSessionFields + extra
    }

    /// The text of one turn of ``FakeExternalSessionHost/turns(_:)`` in the
    /// answer of a read: the thought does not show.
    ///
    /// - Parameter number: The number of the turn.
    /// - Returns: The text.
    private static func turnText(_ number: Int) -> String {
        """
        Turn \(number)
        user: "prompt \(number)"
        agent: "answer \(number)"
        tool: "Read file\(number).swift"
        tool result (completed): "contents \(number)"
        """
    }

    // MARK: - list external sessions

    @Test("list external sessions gives one line for each typed session, and the advice")
    func theListGivesOneLineForEachTypedSession() async throws {
        let output = try await Self.callAsCaller(Self.listOp, host: Host())

        #expect(
            output == """
                \(Self.typedLine)
                \(SessionsToolText.externalListAdvice)
                """)
    }

    @Test("list external sessions gives each session that a continue made from a session, the oldest first")
    func theListGivesTheContinuedSessions() async throws {
        let output = try await Self.callAsCaller(Self.listOp, host: Host(sessions: [Host.continuedSession]))

        let first = Host.firstContinuation.sessionID.ulidString
        let second = Host.secondContinuation.sessionID.ulidString
        let continued = "continued \(Self.fixedDateText) as \(first), continued \(Self.laterDateText) as \(second), "
        #expect(
            output == """
                \(Self.typedLine(continued: continued))
                \(SessionsToolText.externalListAdvice)
                """)
    }

    @Test("list external sessions with automated true also gives the automated sessions")
    func theListWithAutomatedGivesTheAutomatedSessions() async throws {
        let output = try await Self.callAsCaller(Self.listOp, [("automated", true)], host: Host())

        #expect(
            output == """
                \(Self.typedLine)
                \(Self.automatedLine)
                \(SessionsToolText.externalListAdvice)
                """)
    }

    @Test("list external sessions with no argument asks the host for a page of 10 typed sessions of each source and folder")
    func theListWithNoArgumentAsksForTheDefaults() async throws {
        let host = Host()

        _ = try await Self.callAsCaller(Self.listOp, host: host)

        #expect(host.queries == [ExternalSessionQuery(limit: SessionsToolInput.defaultPageSize)])
    }

    @Test("list external sessions with folder . asks for the sessions of the folder of the caller")
    func theListWithTheDotFolderAsksForTheCallerFolder() async throws {
        let host = Host()

        _ = try await Self.callAsCaller(Self.listOp, [("folder", ".")], host: host)

        #expect(host.queries.map(\.folder?.path) == [Fixtures.workingFolder.path])
    }

    @Test("list external sessions gives the source and the limit to the host")
    func theListGivesTheSourceAndTheLimit() async throws {
        let host = Host()

        _ = try await Self.callAsCaller(Self.listOp, [("source", Host.codex), ("limit", 5)], host: host)

        #expect(host.queries == [ExternalSessionQuery(source: Host.codex, limit: 5)])
    }

    @Test("list external sessions gives the index state in one line when the index is not complete")
    func theListGivesTheIndexStateWhenTheIndexIsNotComplete() async throws {
        let index = ExternalSessionIndexState(filesFound: 400, filesRead: 120, isComplete: false)

        let output = try await Self.callAsCaller(Self.listOp, host: Host(indexState: index))

        #expect(
            output == """
                \(Self.typedLine)
                \(SessionsToolText.incompleteIndexLine(index))
                \(SessionsToolText.externalListAdvice)
                """)
        #expect(SessionsToolText.incompleteIndexLine(index).contains("it read 120 of 400 session files"))
    }

    @Test("list external sessions of a folder gives the progress of that folder, not of each root")
    func theListOfAFolderGivesTheFolderIndexState() async throws {
        let index = ExternalSessionIndexState(filesFound: 400, filesRead: 120, isComplete: false)
        let folder = ExternalSessionIndexState(filesFound: 12, filesRead: 5, isComplete: false)

        let output = try await Self.callAsCaller(
            Self.listOp, [("folder", ".")], host: Host(indexState: index, folderIndexState: folder))

        #expect(output.contains(SessionsToolText.incompleteIndexLine(folder)), "\(output)")
        #expect(!output.contains(SessionsToolText.incompleteIndexLine(index)), "\(output)")
    }

    @Test("list external sessions gives the Allow Access corrective for each source with no access")
    func theListGivesTheAccessLineOfEachUnreadableSource() async throws {
        let output = try await Self.callAsCaller(Self.listOp, host: Host(unreadableSources: [Host.claudeCode]))

        #expect(
            output == """
                \(Self.typedLine)
                \(SessionsToolText.noExternalSourceAccess(Host.claudeCode))
                \(SessionsToolText.externalListAdvice)
                """)
        #expect(output.contains(Self.allowAccessWords))
    }

    @Test("list external sessions with a relative folder gives the corrective and asks the host nothing")
    func theListWithARelativeFolderGivesTheCorrective() async throws {
        let host = Host()

        let output = try await Self.callAsCaller(Self.listOp, [("folder", "work/project")], host: host)

        #expect(output.contains("work/project"))
        #expect(host.queries.isEmpty)
    }

    // MARK: - count external sessions

    @Test("count external sessions with no argument counts each source and each folder")
    func theCountWithNoArgumentCountsEachScope() async throws {
        let host = Host()

        let output = try await Self.callAsCaller(Self.countOp, host: host)

        #expect(output == "Sessions in the index: 1 typed, 1 automated.")
        #expect(host.countScopes == [Host.CountScope(source: nil, folder: nil)])
    }

    @Test("count external sessions gives the source and the folder of the caller for folder .")
    func theCountGivesTheSourceAndTheDotFolder() async throws {
        let host = Host()

        let output = try await Self.callAsCaller(
            Self.countOp, [("agent", Host.claudeCode), ("folder", ".")], host: host)

        #expect(output == "Sessions in the index of claude-code in /work/project: 1 typed, 0 automated.")
        #expect(host.countScopes.map(\.source) == [Host.claudeCode])
        #expect(host.countScopes.map(\.folder?.path) == [Fixtures.workingFolder.path])
    }

    @Test("count external sessions gives the progress of the scope when the index is not complete")
    func theCountGivesTheProgressWhenTheIndexIsNotComplete() async throws {
        let folder = ExternalSessionIndexState(filesFound: 12, filesRead: 5, isComplete: false)

        let output = try await Self.callAsCaller(
            Self.countOp, [("folder", ".")], host: Host(folderIndexState: folder))

        #expect(
            output == """
                Sessions in the index in /work/project: 1 typed, 0 automated.
                \(SessionsToolText.incompleteIndexLine(folder))
                """)
    }

    @Test("count external sessions with a relative folder gives the corrective and asks the host nothing")
    func theCountWithARelativeFolderGivesTheCorrective() async throws {
        let host = Host()

        let output = try await Self.callAsCaller(Self.countOp, [("folder", "work/project")], host: host)

        #expect(output.contains("work/project"))
        #expect(host.countScopes.isEmpty)
    }

    // MARK: - read external session

    @Test("read external session with a count gives the first turns, and stops the host stream after the range")
    func theReadGivesTheFirstTurnsAndStopsTheHostStream() async throws {
        let host = Host(batches: Host.turns(12), finishesUpdates: false)
        var terminations = host.updateTerminations.makeAsyncIterator()

        let output = try await Self.callAsCaller(Self.readOp, Self.readFields([("turns", 10)]), host: host)
        let stoppedByTheRead = await terminations.next()

        #expect(
            Fixtures.withoutCursorChecks(output)
                == (["The session a1b2c3 of claude-code: turns 1 to 10."] + (1...10).map(Self.turnText) + [
                    "More turns follow. To read more, use read external session with cursor t11."
                ]).joined(separator: "\n\n"))
        #expect(stoppedByTheRead == true)
        #expect(host.updateSessions == [Host.typedSession.id])
    }

    @Test("read external session gives each session that a continue made from it, after the first line")
    func theReadGivesTheContinuedSessions() async throws {
        let host = Host(sessions: [Host.continuedSession], batches: Host.turns(1))

        let output = try await Self.callAsCaller(Self.readOp, Self.readFields(), host: host)

        let first = Host.firstContinuation.sessionID.ulidString
        let second = Host.secondContinuation.sessionID.ulidString
        #expect(
            output
                == [
                    "The session a1b2c3 of claude-code: turns 1 to 1.",
                    """
                    Continued \(Self.fixedDateText) as the session \(first).
                    Continued \(Self.laterDateText) as the session \(second).
                    """,
                    Self.turnText(1), "This is the last turn of the session.",
                ].joined(separator: "\n\n"))
        #expect(host.lookupSessions == [Host.typedSession.id])
        #expect(host.queries.isEmpty)
    }

    @Test("read external session gives the absolute path of the file after the first line")
    func theReadGivesTheFilePath() async throws {
        let host = Host(sessions: [Host.filedSession], batches: Host.turns(1))

        let output = try await Self.callAsCaller(Self.readOp, Self.readFields(), host: host)

        #expect(
            output
                == [
                    "The session a1b2c3 of claude-code: turns 1 to 1.",
                    "The file of the session is /Users/user/.claude/projects/-work-project/a1b2c3.jsonl.",
                    Self.turnText(1), "This is the last turn of the session.",
                ].joined(separator: "\n\n"))
        #expect(host.lookupSessions == [Host.filedSession.id])
        #expect(host.queries.isEmpty)
    }

    @Test("read external session after the last turn also gives the sessions that a continue made")
    func theReadAfterTheLastTurnGivesTheContinuedSessions() async throws {
        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("fromTurn", 9)]),
            host: Host(sessions: [Host.continuedSession], batches: Host.turns(3)))

        #expect(
            output.hasPrefix(
                "The session a1b2c3 of claude-code has 3 turns. Give a fromTurn from 1 to 3.\n\nContinued "))
    }

    @Test("read external session finds its entry with one lookup of the host, and reads no page of the index")
    func theReadFindsItsEntryWithOneLookup() async throws {
        let host = Host(sessions: [Host.typedSession], nextCursor: "page-2", batches: Host.turns(1))

        let output = try await Self.callAsCaller(Self.readOp, Self.readFields(), host: host)

        #expect(output.hasPrefix("The session a1b2c3 of claude-code: turns 1 to 1.\n\nTurn 1"))
        #expect(host.lookupSessions == [Host.typedSession.id])
        #expect(host.queries.isEmpty)
    }

    @Test("read external session gives the range of fromTurn and turns, and tells the last turn")
    func theReadGivesTheRangeOfTheArguments() async throws {
        let host = Host(batches: Host.turns(3))

        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("fromTurn", 2), ("turns", 5)]), host: host)

        #expect(
            output
                == [
                    "The session a1b2c3 of claude-code: turns 2 to 3.", Self.turnText(2), Self.turnText(3),
                    "This is the last turn of the session.",
                ].joined(separator: "\n\n"))
    }

    @Test("read external session after the last turn tells the number of turns")
    func theReadAfterTheLastTurnTellsTheCount() async throws {
        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("fromTurn", 9)]), host: Host(batches: Host.turns(3)))

        #expect(output == "The session a1b2c3 of claude-code has 3 turns. Give a fromTurn from 1 to 3.")
    }

    @Test("read external session gives a turn of the range whose entries the text does not show")
    func theReadGivesATurnWithNoShownEntry() async throws {
        let batches = [
            ExternalSessionUpdateBatch(entries: [
                Host.entry("agent_thought_chunk", text: "a thought before the first prompt"),
                Host.entry("user_message_chunk", text: "prompt 2"),
                Host.entry("agent_message_chunk", text: "answer 2"),
            ])
        ]

        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("turns", 1)]), host: Host(batches: batches))

        #expect(
            Fixtures.withoutCursorChecks(output)
                == [
                    "The session a1b2c3 of claude-code: turns 1 to 1.", "Turn 1",
                    "More turns follow. To read more, use read external session with cursor t2.",
                ].joined(separator: "\n\n"))
    }

    @Test("read external session gives a long turn and a long tool result in full")
    func theReadGivesALongTurnInFull() async throws {
        let longAnswer = String(repeating: "a", count: 40_000)
        let longResult = String(repeating: "r", count: 1_000)
        let batches = [
            ExternalSessionUpdateBatch(entries: [
                Host.entry("user_message_chunk", text: "prompt 1"),
                Host.entry("agent_message_chunk", text: longAnswer),
                Host.entry("tool_call_update", text: longResult, status: "completed"),
            ])
        ]

        let output = try await Self.callAsCaller(Self.readOp, Self.readFields(), host: Host(batches: batches))

        #expect(
            output
                == [
                    "The session a1b2c3 of claude-code: turns 1 to 1.",
                    "Turn 1\nuser: \"prompt 1\"\nagent: \"\(longAnswer)\"\ntool result (completed): \"\(longResult)\"",
                    "This is the last turn of the session.",
                ].joined(separator: "\n\n"))
    }

    /// One item of a plan, in the payload form of the host.
    ///
    /// - Parameters:
    ///   - content: The text of the item.
    ///   - status: The status of the item.
    /// - Returns: The item.
    private static func planItem(_ content: String, _ status: String) -> OperationValue {
        .object(["content": .string(content), "priority": .string("high"), "status": .string(status)])
    }

    @Test("read external session gives the text and the status of each item of a plan")
    func theReadGivesTheItemsOfAPlan() async throws {
        // The payload form of the host: an array is an object with the index of each element as its key.
        let items = OperationValue.object([
            "1": Self.planItem("Run the tests", "pending"), "0": Self.planItem("Fix the build", "in_progress"),
        ])
        let plan = OperationValue.object(["entries": items, "planId": .string("plan-1"), "type": .string("items")])
        let batches = [
            ExternalSessionUpdateBatch(entries: [
                Host.entry("user_message_chunk", text: "prompt 1"),
                SessionTranscriptEntry(
                    kind: "plan_update", timestamp: Fixtures.fixedDate, payload: .object(["plan": plan])),
                SessionTranscriptEntry(
                    kind: "plan", timestamp: Fixtures.fixedDate, payload: .object(["entries": items])),
            ])
        ]
        let line = "plan: \"Fix the build\" (in_progress); \"Run the tests\" (pending)"

        let output = try await Self.callAsCaller(Self.readOp, Self.readFields(), host: Host(batches: batches))

        #expect(output.contains("\n\nTurn 1\nuser: \"prompt 1\"\n\(line)\n\(line)\n\n"), "output: \(output)")
    }

    @Test("read external session with a limit and no offset counts turns", arguments: ["limit", "first", "turns", "count"])
    func theReadWithALimitCountsTurns(_ name: String) async throws {
        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields([(name, 2)]), host: Host(batches: Host.turns(3)))

        #expect(output.hasPrefix("The session a1b2c3 of claude-code: turns 1 to 2."), "\(output)")
    }

    @Test("read external session with an offset gives messages, with the facts of the index")
    func theReadWithAnOffsetGivesMessages() async throws {
        let source = FakeTranscriptMessageSource(externalMessages: FakeTranscriptMessageSource.transcript)

        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("offset", 2), ("limit", 1)]), host: Host(sessions: [Host.filedSession]),
            messageSource: source)

        #expect(
            Fixtures.withoutCursorChecks(output) == """
                The session a1b2c3 of claude-code: messages 3 to 3 of 5. Message 2 is a thought of the agent, and this \
                read gives no thoughts.

                The file of the session is /Users/user/.claude/projects/-work-project/a1b2c3.jsonl.

                Message 3: agent, \(Self.fixedDateText), author "Coder"
                ```
                I run the tests.
                ```

                More messages follow. To read more, use \(Self.readOp) with source claude-code and id a1b2c3, cursor m4.
                """)
        #expect(await source.externalSessions == [Host.filedSession.id])
    }

    @Test("read external session with an offset and turns gives the corrective", arguments: ["fromTurn", "turns"])
    func theReadWithAnOffsetAndTurnsGivesTheCorrective(_ name: String) async throws {
        let source = FakeTranscriptMessageSource(externalMessages: FakeTranscriptMessageSource.transcript)

        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("offset", 2), (name, 1)]), host: Host(), messageSource: source)

        #expect(output == "INVALID_SESSION: \(SessionsToolText.mixedMessagesAndTurns)")
        #expect(await source.externalSessions.isEmpty)
    }

    @Test("read external session with an entry gives the messages from that entry")
    func theReadWithAnEntryGivesMessages() async throws {
        let source = FakeTranscriptMessageSource(externalMessages: FakeTranscriptMessageSource.transcript)

        let byEntry = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("entry", "entry-4"), ("limit", 1)]), host: Host(), messageSource: source)
        let byOffset = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("offset", 4), ("limit", 1)]), host: Host(), messageSource: source)

        #expect(byEntry == byOffset)
        #expect(byEntry.contains("\n\nMessage 4: tool"), "output: \(byEntry)")
    }

    @Test("read external session with an entry that the session does not have gives no message")
    func theReadWithAnUnknownEntryGivesNoMessage() async throws {
        let source = FakeTranscriptMessageSource(externalMessages: FakeTranscriptMessageSource.transcript)

        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("offset", 1), ("entry", "entry-99")]), host: Host(), messageSource: source)

        #expect(
            output.hasPrefix("NOT_FOUND: The session a1b2c3 of claude-code has no entry entry-99, "),
            "output: \(output)")
        #expect(!output.contains("Message "))
    }

    @Test("read external session with an entry and turns gives the corrective", arguments: ["fromTurn", "turns"])
    func theReadWithAnEntryAndTurnsGivesTheCorrective(_ name: String) async throws {
        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("entry", "entry-4"), (name, 1)]), host: Host(),
            messageSource: FakeTranscriptMessageSource())

        #expect(output == "INVALID_SESSION: \(SessionsToolText.mixedMessagesAndTurns)")
    }

    @Test("read external session with an empty entry gives turns")
    func theReadWithAnEmptyEntryGivesTurns() async throws {
        let host = Host(batches: Host.turns(1))

        let output = try await Self.callAsCaller(Self.readOp, Self.readFields([("entry", "")]), host: host)

        #expect(output.contains(Self.turnText(1)), "output: \(output)")
    }

    /// The message sources that cannot count the messages of an external
    /// session.
    static let sourcesWithNoExternalMessages: [FakeTranscriptMessageSource?] = [nil, FakeTranscriptMessageSource()]

    @Test(
        "read external session by message names fromTurn and turns when the host cannot count the messages",
        arguments: sourcesWithNoExternalMessages)
    func theReadWithNoExternalMessagesNamesTheTurns(_ source: FakeTranscriptMessageSource?) async throws {
        let byOffset = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("offset", 2)]), host: Host(), messageSource: source)
        let byEntry = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("entry", "entry-2")]), host: Host(), messageSource: source)

        #expect(byOffset == SessionsToolText.noExternalMessages(Host.typedSession.id))
        #expect(byOffset.hasSuffix("Give fromTurn and turns."))
        #expect(byEntry == byOffset)
    }

    @Test("read external session with an offset gives the corrective of an error of the host")
    func theReadWithAnOffsetGivesTheHostCorrective() async throws {
        let failure = ExternalSessionError.unknownSession(Host.typedSession.id)

        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields([("offset", 2)]), host: Host(),
            messageSource: FakeTranscriptMessageSource(failure: failure))

        #expect(output == SessionsToolText.unknownExternalSession(Host.typedSession.id))
    }

    @Test("read external session of a source with no access gives the Allow Access corrective")
    func theReadOfASourceWithNoAccessGivesTheCorrective() async throws {
        let output = try await Self.callAsCaller(
            Self.readOp, Self.readFields(), host: Host(unreadableSources: [Host.claudeCode]))

        #expect(output == SessionsToolText.unreadableExternalSource(Host.claudeCode))
        #expect(output.contains(Self.allowAccessWords))
    }

    @Test("read external session of a session that the index does not have gives the corrective")
    func theReadOfAnUnknownSessionGivesTheCorrective() async throws {
        let output = try await Self.callAsCaller(
            Self.readOp, [("source", Host.claudeCode), ("id", "no-such-session")], host: Host())

        #expect(
            output
                == SessionsToolText.unknownExternalSession(
                    ExternalSessionID(source: Host.claudeCode, sourceID: "no-such-session")))
    }

    // MARK: - continue external session

    @Test("continue external session calls the host one time with the folder and the name")
    func theContinueCallsTheHostOneTime() async throws {
        let host = Host()

        let output = try await Self.callAsCaller(
            Self.continueOp, Self.typedSessionFields + [("folder", Self.otherFolder.path), ("name", "parser-fix")],
            host: host)

        let requests = host.continueRequests
        #expect(requests.count == 1)
        #expect(requests.first?.session == Host.typedSession.id)
        #expect(requests.first?.folder?.path == Self.otherFolder.path)
        #expect(requests.first?.name == "parser-fix")
        #expect(output.hasPrefix("Continued the session a1b2c3 of claude-code as the new session @"))
        #expect(output.hasSuffix(" in /work/other with the name \"parser-fix\". The source did not change."))
    }

    @Test("continue external session with folder . makes the session in the folder of the caller")
    func theContinueWithTheDotFolderUsesTheCallerFolder() async throws {
        let host = Host()

        _ = try await Self.callAsCaller(Self.continueOp, Self.typedSessionFields + [("folder", ".")], host: host)

        #expect(host.continueRequests.map(\.folder?.path) == [Fixtures.workingFolder.path])
    }

    @Test("continue external session of a source with no access gives the Allow Access corrective")
    func theContinueOfASourceWithNoAccessGivesTheCorrective() async throws {
        let output = try await Self.callAsCaller(
            Self.continueOp, Self.typedSessionFields, host: Host(unreadableSources: [Host.claudeCode]))

        #expect(output == SessionsToolText.unreadableExternalSource(Host.claudeCode))
        #expect(output.contains(Self.allowAccessWords))
    }

    @Test("continue external session with a blank id gives the corrective and calls the host no time")
    func theContinueWithABlankIDGivesTheCorrective() async throws {
        let host = Host()

        let output = try await Self.callAsCaller(
            Self.continueOp, [("source", Host.claudeCode), ("id", "  ")], host: host)

        #expect(output == "INVALID_SESSION: \(SessionsToolText.blankText(SessionsToolText.externalIDParameter))")
        #expect(host.continueRequests.isEmpty)
    }

    // MARK: - rebuild external session index

    @Test("rebuild external session index calls the host one time with the source, and tells that the read continues")
    func theRebuildCallsTheHostOneTime() async throws {
        let host = Host()

        let output = try await Self.callAsCaller(Self.rebuildOp, [("source", " \(Host.codex) ")], host: host)

        #expect(host.rebuildSources == [Host.codex])
        #expect(output == SessionsToolText.startedExternalIndexRebuild(Host.codex))
        #expect(output.hasPrefix("The rebuild of the index of the sessions of codex started."))
    }

    @Test("rebuild external session index takes the alias agent for the source")
    func theRebuildTakesTheAgentAlias() async throws {
        let host = Host()

        _ = try await Self.callAsCaller(Self.rebuildOp, [("agent", Host.claudeCode)], host: host)

        #expect(host.rebuildSources == [Host.claudeCode])
    }

    @Test("rebuild external session index of a source with no access gives the Allow Access corrective")
    func theRebuildOfASourceWithNoAccessGivesTheCorrective() async throws {
        let output = try await Self.callAsCaller(
            Self.rebuildOp, [("source", Host.claudeCode)], host: Host(unreadableSources: [Host.claudeCode]))

        #expect(output == SessionsToolText.unreadableExternalSource(Host.claudeCode))
        #expect(output.contains(Self.allowAccessWords))
    }

    @Test("rebuild external session index of a source that the host does not know gives the access corrective")
    func theRebuildOfAnUnknownSourceGivesTheCorrective() async throws {
        let output = try await Self.callAsCaller(Self.rebuildOp, [("source", "gemini")], host: Host())

        #expect(output == SessionsToolText.unreadableExternalSource("gemini"))
    }

    @Test("rebuild external session index with a blank source gives the corrective and calls the host no time")
    func theRebuildWithABlankSourceGivesTheCorrective() async throws {
        let host = Host()

        let output = try await Self.callAsCaller(Self.rebuildOp, [("source", "  ")], host: host)

        #expect(output == "INVALID_SESSION: \(SessionsToolText.blankText(SessionsToolText.externalSourceParameter))")
        #expect(host.rebuildSources.isEmpty)
    }

    // MARK: - With no host

    @Test(
        "with no host, each external session operation of one session gives the corrective",
        arguments: [readOp, continueOp])
    func eachOperationWithNoHostGivesTheCorrective(op: String) async throws {
        let output = try await Self.callAsCaller(op, Self.typedSessionFields, host: nil)

        #expect(output == SessionsToolText.noExternalSessionHost)
    }

    @Test(
        "with no host, each external session operation with no id gives the corrective and names the ignored id",
        arguments: [listOp, countOp, rebuildOp])
    func eachOperationWithNoIDAndNoHostGivesTheCorrective(op: String) async throws {
        let output = try await Self.callAsCaller(op, Self.typedSessionFields, host: nil)

        #expect(output == (try Fixtures.answer(SessionsToolText.noExternalSessionHost, ignoring: "id", of: op)))
    }
}
