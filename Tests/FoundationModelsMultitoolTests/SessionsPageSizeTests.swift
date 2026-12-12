// `SessionsPageSizeTests` — the size of a page of the lists of the sessions
// capability (^p0ja6sb).
//
// No list has a number of its own. A list of the tool or of the endpoint with
// no count gives a page of `ListPaging.defaultSize` and the cursor of the next
// page; a count has no maximum, and a count below 1 gives the shared
// `INVALID_PAGE_SIZE`. The tool gives the items that fit in the context of the
// model, and the next call that gives the rest. Two lists of the endpoint
// have no default, and state it: `inbox`, the legacy form of `read inbox`
// (the page form is `messages` with `not:read`), and the messages of a session
// transcript, which are the lines of one text from an offset.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// The tests of the size of a page.
@Suite("SessionsPageSizeTests")
struct SessionsPageSizeTests {
    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The fake host of the external sessions.
    private typealias Host = FakeExternalSessionHost

    /// The fake message source.
    private typealias Source = FakeTranscriptMessageSource

    /// The fields of a call.
    private typealias Fields = [(String, any ConvertibleToGeneratedContent)]

    /// The largest page that a list had before.
    private static let oldMaximum = 100

    /// A number of items over ``oldMaximum``.
    private static let manyItems = oldMaximum + 2

    /// A count over ``oldMaximum`` and under ``manyItems``.
    private static let largeLimit = oldMaximum + 1

    /// The number of items of the cases that read a list in parts.
    private static let fewItems = 12

    /// A page of the host that ends inside a page of the tool.
    private static let smallHostPage = 5

    /// The units between two budgets of the cases that read a list in parts.
    private static let budgetStep = 41

    /// The number of items of the first page of the cursor cases.
    private static let firstPage = 3

    /// The number of items of the first two pages of the cursor cases.
    private static let firstTwoPages = firstPage * 2

    /// The number of items that a transcript gets between two calls.
    private static let addedItems = 2

    /// The seconds from the fixed date to the date of a session that got one
    /// more record.
    private static let timeOfNewRecord: TimeInterval = 60

    /// The text of the messages and of the turns that a case repeats.
    private static let repeatedText = "continue"

    /// The messages of ``repeatedText``: the message before the cursor of the
    /// first page, and the message at it.
    private static let repeatedMessages: Set = [firstPage, firstPage + 1]

    /// The turns of ``repeatedText``: the last turn of the first page, and
    /// the turn before it. After a resume puts one more turn at the start,
    /// the last turn of the first page has the same text, and the turn before
    /// it has another text.
    private static let repeatedTurns: Set = [firstPage - 1, firstPage]

    /// The number of sessions before the cursor of the cursor cases.
    private static let sessionsBeforeCursor = 3

    /// The page of a list with no limit (the decision of the user of
    /// 2026-12-07).
    private static let defaultPage = 10

    /// A limit that is much larger than each list.
    private static let hugeLimit = Int(Int32.max)

    /// The text of a message that is longer than the mark of a cut.
    private static let longText = String(repeating: "long text ", count: 100)

    /// The id of the external session that the cases read.
    private static let externalID = "external-1"

    /// The sessions, the messages, the turns and the external sessions of a
    /// case, with the same count of each.
    private struct World {
        /// The directory.
        let directory = InMemorySessionDirectory(now: { Fixtures.fixedDate })

        /// The sessions, the newest first.
        let sessions: [SessionSummary]

        /// The host of the external sessions.
        let host: FakeExternalSessionHost

        /// The tool over the world.
        let tool: SessionsTool

        /// The endpoint over the world.
        let graph: SessionsGraph

        /// Makes a world.
        ///
        /// - Parameters:
        ///   - count: The number of items of each list.
        ///   - hostPageSize: The most sessions of one page of the host. The
        ///     default is each session.
        ///   - messageText: The text of each message and of the answer of each
        ///     turn, or `nil` for a short text.
        /// - Throws: What the initializer of the tool throws.
        init(_ count: Int, hostPageSize: Int = .max, messageText: String? = nil) throws {
            let oldestFirst = (1...count).map { number in
                let time = Fixtures.fixedDate.addingTimeInterval(TimeInterval(number))
                return Fixtures.summary(id: ULID(timestamp: time), lastUsedAt: time)
            }
            for summary in oldestFirst {
                directory.register(summary)
            }
            sessions = oldestFirst.reversed()
            host = Host(
                sessions: (1...count).map { number in
                    var session = Host.typedSession
                    session.sourceID = "external-\(number)"
                    session.path = "-work-project/external-\(number).jsonl"
                    // The rows come newest first: the first session is the newest.
                    session.lastDate = Fixtures.fixedDate.addingTimeInterval(-TimeInterval(number))
                    return session
                },
                hostPageSize: hostPageSize, cursorNamesLastRow: true,
                batches: Host.turns(count, answerText: messageText))
            let messages = (1...count).map { Source.message($0, .agent, messageText ?? "answer") }
            let source = Source(messages: messages, externalMessages: messages)
            tool = try SessionsTool(directory: directory, externalSessionHost: host, messageSource: source)
            graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host, messageSource: source)
        }

        /// A tool over the same sessions, with another transcript of each
        /// session.
        ///
        /// - Parameters:
        ///   - count: The number of messages and of turns.
        ///   - inserted: True when the transcript has one more message and one
        ///     more turn at its start, as after a resume that wrote the history
        ///     again.
        ///   - addsExternalSession: True when the host has one more session at
        ///     the start of its list, as after a new record of another agent.
        /// - Returns: The tool.
        /// - Throws: What the initializer of the tool throws.
        func tool(count: Int, inserted: Bool = false, addsExternalSession: Bool = false) throws -> SessionsTool {
            let first = Source.message(1, .user, "inserted")
            let messages = (1...count).map { Source.message($0, .agent, "answer") }
            let shifted =
                inserted
                ? [first] + messages.map { message in
                    var moved = message
                    moved.number += 1
                    return moved
                } : messages
            let insertedTurn = ExternalSessionUpdateBatch(entries: [
                Host.entry("user_message_chunk", text: "inserted"), Host.entry("agent_message_chunk", text: "inserted"),
            ])
            let turns = (inserted ? [insertedTurn] : []) + Host.turns(count)
            let sessions = (addsExternalSession ? [Host.addedSession] : []) + host.sessions
            let host = Host(sessions: sessions, cursorNamesLastRow: true, batches: turns)
            return try SessionsTool(
                directory: directory, externalSessionHost: host,
                messageSource: Source(messages: shifted, externalMessages: shifted))
        }
    }

    // MARK: - The lists of the tool

    /// One list operation of the tool.
    enum ToolList: String, CaseIterable, Sendable {
        /// `list sessions`.
        case sessions

        /// `list external sessions`.
        case externalSessions

        /// `read session`.
        case messages

        /// `read external session` with turns.
        case turns

        /// `read external session` with messages.
        case externalMessages

        /// The op string.
        var opString: String {
            switch self {
            case .sessions: "list sessions"
            case .externalSessions: "list external sessions"
            case .messages: "read session"
            case .turns, .externalMessages: "read external session"
            }
        }

        /// The ids of the items in an answer.
        ///
        /// - Parameter answer: The answer.
        /// - Returns: The ids, in order.
        func items(in answer: String) -> [String] {
            let pattern =
                switch self {
                case .sessions: #/(?m)^- .*?([0-9A-HJKMNP-TV-Z]{26})/#
                case .externalSessions: #/(?m)^claude-code (\S+) /#
                case .messages, .externalMessages: #/(?m)^Message (\d+): /#
                case .turns: #/(?m)^Turn (\d+)$/#
                }
            return answer.matches(of: pattern).map { String($0.output.1) }
        }

        /// The field of the next call that an answer names.
        ///
        /// - Parameter answer: The answer.
        /// - Returns: The field, or `nil` when the answer names none.
        func next(in answer: String) -> (String, any ConvertibleToGeneratedContent)? {
            answer.firstMatch(of: #/\bcursor (\S+?)\.(?:$|\s|\])/#).map { ("cursor", String($0.output.1)) }
        }
    }

    /// The fields of the first call of a list.
    ///
    /// - Parameters:
    ///   - list: The list.
    ///   - world: The world.
    /// - Returns: The fields.
    private static func fields(of list: ToolList, in world: World) -> Fields {
        let externalSession: Fields = [("source", Host.claudeCode), ("id", externalID)]
        return switch list {
        case .sessions, .externalSessions: []
        case .messages: [("id", world.sessions[0].id.ulidString)]
        case .turns: externalSession
        case .externalMessages: externalSession + [("offset", 1)]
        }
    }

    /// The ids of the items that a list must have.
    ///
    /// - Parameters:
    ///   - list: The list.
    ///   - world: The world.
    /// - Returns: The ids, in order.
    private static func expected(of list: ToolList, in world: World) -> [String] {
        switch list {
        case .sessions: world.sessions.map(\.id.ulidString)
        case .externalSessions: world.host.sessions.map(\.sourceID)
        case .messages, .turns, .externalMessages: (1...world.sessions.count).map(String.init)
        }
    }

    /// A tool over the sessions of a world, with other messages or other
    /// turns.
    ///
    /// - Parameters:
    ///   - world: The world.
    ///   - messages: The messages of each session. The default is none.
    ///   - batches: The batches of each external session. The default is
    ///     none.
    ///   - sessionDate: The date of each entry of the external sessions. The
    ///     default is ``SessionsToolFixtures/fixedDate``.
    /// - Returns: The tool.
    /// - Throws: What the initializer of the tool throws.
    private static func tool(
        over world: World, messages: [SessionTranscriptMessage] = [], batches: [ExternalSessionUpdateBatch] = [],
        sessionDate: Date = Fixtures.fixedDate
    ) throws -> SessionsTool {
        let host = Host(sessions: world.host.sessions, batches: batches, sessionDate: sessionDate)
        return try SessionsTool(
            directory: world.directory, externalSessionHost: host,
            messageSource: Source(messages: messages, externalMessages: messages))
    }

    /// Calls a list of the tool as a host that mounts the tool directly does.
    ///
    /// - Parameters:
    ///   - list: The list.
    ///   - world: The world.
    ///   - extra: The other fields. They win over the fields of the first
    ///     call. The default is none.
    ///   - budget: The free tokens, or `nil` for no budget.
    /// - Returns: The answer.
    /// - Throws: What the tool throws.
    private static func call(
        _ list: ToolList, in world: World, _ extra: Fields = [], budget: Int? = nil
    ) async throws -> String {
        // No folder: the sessions tool has no root folder.
        try await withModelTextBudget(budget.map { .units($0) }, workingDirectory: nil) {
            try await world.tool.run(
                Fixtures.payload(list.opString, fields(of: list, in: world) + extra))
        }
    }

    @Test(
        "a list of the tool with no limit gives a page of 10 and the cursor of the next page",
        arguments: ToolList.allCases)
    func aListWithNoLimitGivesAPageOfTen(_ list: ToolList) async throws {
        let world = try World(Self.manyItems)

        let answer = try await Self.call(list, in: world)
        let next = try await Self.call(list, in: world, [try #require(list.next(in: answer), "answer: \(answer)")])

        let expected = Self.expected(of: list, in: world)
        #expect(list.items(in: answer) == Array(expected.prefix(Self.defaultPage)))
        #expect(list.items(in: next) == Array(expected.dropFirst(Self.defaultPage).prefix(Self.defaultPage)))
    }

    @Test("a limit of the tool over the old maximum gives that count, then the rest", arguments: ToolList.allCases)
    func aLargeLimitOfTheToolGivesThatCount(_ list: ToolList) async throws {
        let world = try World(Self.manyItems)

        let answer = try await Self.call(list, in: world, [("limit", Self.largeLimit)])
        let rest = try await Self.call(list, in: world, [try #require(list.next(in: answer), "answer: \(answer)")])

        let expected = Self.expected(of: list, in: world)
        #expect(list.items(in: answer) == Array(expected.prefix(Self.largeLimit)))
        #expect(list.items(in: rest) == Array(expected.dropFirst(Self.largeLimit)))
    }

    @Test("a limit of the tool over the number of items gives each item", arguments: ToolList.allCases)
    func aHugeLimitGivesEachItem(_ list: ToolList) async throws {
        let world = try World(Self.fewItems)

        let answer = try await Self.call(list, in: world, [("limit", Self.hugeLimit)])

        #expect(list.items(in: answer) == Self.expected(of: list, in: world))
    }

    @Test(
        "the parts of the tool with a small budget are equal to the full list",
        arguments: ToolList.allCases, [Int.max, smallHostPage])
    func thePartsAreEqualToTheFullList(_ list: ToolList, _ hostPageSize: Int) async throws {
        let world = try World(Self.fewItems, hostPageSize: hostPageSize)
        let expected = Self.expected(of: list, in: world)
        let whole = try await Self.call(list, in: try World(Self.fewItems)).utf16.count

        for budget in stride(from: whole / 2, to: whole, by: Self.budgetStep) {
            var items: [String] = []
            var answerCount = 0
            var next: Fields = []
            // A loop and not a `map`: each call needs the answer before. The
            // bound stops a list that never ends.
            repeat {
                let answer = try await Self.call(list, in: world, next, budget: budget)
                #expect(answer.utf16.count <= budget)
                #expect(shownPart(of: answer) == nil, "answer: \(answer)")
                items += list.items(in: answer)
                next = list.next(in: answer).map { [$0] } ?? []
                answerCount += 1
            } while !next.isEmpty && answerCount <= expected.count

            #expect(items == expected, "budget: \(budget)")
            #expect(answerCount > 1)
        }
    }

    @Test("an item that does not fit is cut, and the mark names the next call", arguments: ToolList.allCases)
    func anItemThatDoesNotFitIsCut(_ list: ToolList) async throws {
        let world = try World(Self.fewItems, messageText: Self.longText)
        let one = try await Self.call(list, in: world, [("limit", 1)])

        let answer = try await Self.call(list, in: world, budget: one.utf16.count - 1)
        let next = try #require(list.next(in: answer), "answer: \(answer)")
        let second = try await Self.call(list, in: world, [next, ("limit", 1)])

        #expect(shownPart(of: answer) != nil, "answer: \(answer)")
        #expect(list.items(in: second) == [Self.expected(of: list, in: world)[1]])
    }

    @Test(
        "a count that does not fit gives its first items that fit, and the next call starts at the first one cut",
        arguments: ToolList.allCases)
    func aCountThatDoesNotFitGivesTheFirstItems(_ list: ToolList) async throws {
        let world = try World(Self.fewItems)
        let count: Fields = [("limit", Self.fewItems)]
        let whole = try await Self.call(list, in: world, count)

        let answer = try await Self.call(list, in: world, count, budget: whole.utf16.count - 1)
        let cursor = try #require(list.next(in: answer), "answer: \(answer)")
        let next = try await Self.call(list, in: world, count + [cursor])

        let given = list.items(in: answer)
        #expect(given == Array(Self.expected(of: list, in: world).prefix(given.count)))
        #expect(list.items(in: next).first == Self.expected(of: list, in: world)[given.count])
    }

    // MARK: - The cursors of the tool

    @Test("a cursor keeps its place when its session no longer matches, and when no session has its id")
    func aCursorKeepsItsPlace() async throws {
        let world = try World(Self.fewItems)
        let first = try await Self.call(.sessions, in: world, [("limit", Self.sessionsBeforeCursor)])
        let cursor = try #require(ToolList.sessions.next(in: first), "answer: \(first)")
        let expected = Array(Self.expected(of: .sessions, in: world).dropFirst(Self.sessionsBeforeCursor))
        let last = world.sessions[Self.sessionsBeforeCursor - 1]
        // No session has this id. Its time is half a second before the time of the last session of the first page.
        let unknown = ULID(timestamp: try #require(last.lastUsedAt).addingTimeInterval(-0.5)).ulidString
        let unknownCursor = PageCursor(
            id: unknown, orderValue: .text(unknown), list: PageList(SessionsList.name, filter: nil).key)

        _ = try await world.directory.trash(last.id, by: .session(last.id))
        let afterTrash = try await Self.call(.sessions, in: world, [cursor])
        let afterUnknown = try await Self.call(.sessions, in: world, [("cursor", unknownCursor.text)])

        #expect(ToolList.sessions.items(in: afterTrash) == expected)
        #expect(ToolList.sessions.items(in: afterUnknown) == expected)
    }

    @Test(
        "a cursor of a read that is not a cursor of the read gives INVALID_CURSOR",
        arguments: [(ToolList.messages, "t2"), (.messages, "page two"), (.turns, "m0"), (.externalMessages, "x1")])
    func aWrongCursorOfAReadGivesInvalidCursor(_ list: ToolList, _ cursor: String) async throws {
        let world = try World(Self.fewItems)

        let answer = try await Self.call(list, in: world, [("cursor", cursor)])

        #expect(answer.hasPrefix("INVALID_CURSOR"), "answer: \(answer)")
    }

    @Test(
        "a cursor wins over entry, fromTurn and offset",
        arguments: [
            (ToolList.messages, "entry"), (.externalMessages, "fromTurn"), (.turns, "offset"), (.turns, "fromTurn"),
        ])
    func aCursorWins(_ list: ToolList, _ field: String) async throws {
        let other: (String, any ConvertibleToGeneratedContent) =
            field == "entry" ? (field, Source.entryID(1)) : (field, 1)
        let world = try World(Self.fewItems)
        let page: Fields = [("limit", Self.firstPage)]
        let first = try await Self.call(list, in: world, page)
        let cursor = try #require(list.next(in: first), "answer: \(first)")

        let second = try await Self.call(list, in: world, page + [cursor, other])

        let expected = Self.expected(of: list, in: world)
        #expect(list.items(in: second) == Array(expected[Self.firstPage..<Self.firstTwoPages]), "\(second)")
    }

    @Test("an item that comes between two calls does not move the next page", arguments: ToolList.allCases)
    func aNewItemDoesNotMoveThePage(_ list: ToolList) async throws {
        let world = try World(Self.fewItems)
        let page: Fields = [("limit", Self.firstPage)]
        let first = try await Self.call(list, in: world, page)
        let cursor = try #require(list.next(in: first), "answer: \(first)")
        let expected = Self.expected(of: list, in: world)
        // The new session is newer than each session of the world, so it is the first one of the list.
        let newest = Fixtures.fixedDate.addingTimeInterval(TimeInterval(Self.fewItems + 1))
        world.directory.register(Fixtures.summary(id: ULID(timestamp: newest), lastUsedAt: newest))
        let grown = try world.tool(count: Self.fewItems + Self.addedItems, addsExternalSession: true)

        let second = try await grown.run(
            Fixtures.payload(list.opString, Self.fields(of: list, in: world) + page + [cursor]))

        #expect(list.items(in: second) == Array(expected[Self.firstPage..<Self.firstTwoPages]), "\(second)")
    }

    @Test(
        "a cursor of a transcript that a resume wrote again gives INVALID_CURSOR",
        arguments: ToolList.allCases.filter { $0 != .sessions && $0 != .externalSessions })
    func aCursorOfAChangedTranscriptIsRefused(_ list: ToolList) async throws {
        let world = try World(Self.fewItems)
        let first = try await Self.call(list, in: world, [("limit", Self.firstPage)])
        let cursor = try #require(list.next(in: first), "answer: \(first)")
        let rewritten = try world.tool(count: Self.fewItems, inserted: true)

        let second = try await rewritten.call(
            arguments: Fixtures.payload(list.opString, Self.fields(of: list, in: world) + [cursor]))

        #expect(second.hasPrefix("INVALID_CURSOR"), "answer: \(second)")
    }

    @Test(
        "the refusal of a cursor of a transcript that a resume wrote again does not tell to give that cursor again",
        arguments: ToolList.allCases.filter { $0 != .sessions && $0 != .externalSessions })
    func theRefusalOfARewrittenTranscriptStartsAgain(_ list: ToolList) async throws {
        let world = try World(Self.fewItems)
        let first = try await Self.call(list, in: world, [("limit", Self.firstPage)])
        let cursor = try #require(list.next(in: first), "answer: \(first)")
        let rewritten = try world.tool(count: Self.fewItems, inserted: true)

        let second = try await rewritten.call(
            arguments: Fixtures.payload(list.opString, Self.fields(of: list, in: world) + [cursor]))

        #expect(!second.contains("the cursor that the answer before gives"), "answer: \(second)")
    }

    @Test("a cursor of a message with no entry id is refused after a resume wrote the transcript again")
    func aCursorOfAMessageWithNoEntryIsRefused() async throws {
        let world = try World(Self.fewItems)
        let texts = (1...Self.fewItems).map { number in
            Self.repeatedMessages.contains(number) ? Self.repeatedText : "message \(number)"
        }
        let messages = texts.enumerated().map { place, text in
            SessionTranscriptMessage(
                number: place + 1, entryID: nil, kind: .user, author: nil, date: nil, title: nil, text: text)
        }
        let inserted = SessionTranscriptMessage(
            number: 1, entryID: nil, kind: .user, author: nil, date: nil, title: nil, text: "inserted")
        let rewritten = [inserted] + messages.map { message in
            var moved = message
            moved.number += 1
            return moved
        }
        let id: (String, any ConvertibleToGeneratedContent) = ("id", world.sessions[0].id.ulidString)
        let first = try await Self.tool(over: world, messages: messages).call(
            arguments: Fixtures.payload("read session", [id, ("limit", Self.firstPage)]))
        let cursor = try #require(ToolList.messages.next(in: first), "answer: \(first)")

        let second = try await Self.tool(over: world, messages: rewritten).call(
            arguments: Fixtures.payload("read session", [id, cursor]))

        #expect(second.hasPrefix("INVALID_CURSOR"), "answer: \(second)")
    }

    @Test("a cursor of a turn is refused after a resume wrote an equal turn in its place")
    func aCursorOfAnEqualTurnAtAnotherPlaceIsRefused() async throws {
        let world = try World(Self.fewItems)
        let batches = (1...Self.fewItems).map { number in
            let text = Self.repeatedTurns.contains(number) ? Self.repeatedText : "prompt \(number)"
            return ExternalSessionUpdateBatch(entries: [
                Host.entry("user_message_chunk", text: text), Host.entry("agent_message_chunk", text: text),
            ])
        }
        let inserted = ExternalSessionUpdateBatch(entries: [
            Host.entry("user_message_chunk", text: "inserted"), Host.entry("agent_message_chunk", text: "inserted"),
        ])
        let fields = Self.fields(of: .turns, in: world)
        let first = try await Self.tool(over: world, batches: batches).call(
            arguments: Fixtures.payload("read external session", fields + [("turns", Self.firstPage)]))
        let cursor = try #require(ToolList.turns.next(in: first), "answer: \(first)")

        let second = try await Self.tool(over: world, batches: [inserted] + batches).call(
            arguments: Fixtures.payload("read external session", fields + [cursor]))

        #expect(second.hasPrefix("INVALID_CURSOR"), "answer: \(second)")
    }

    @Test("a cursor of a turn stays valid when the session gets one more record and a new date")
    func aCursorOfATurnStaysWhenTheSessionGrows() async throws {
        let world = try World(Self.fewItems)
        let batches = Host.turns(Self.fewItems)
        let record = ExternalSessionUpdateBatch(entries: [Host.entry("agent_message_chunk", text: "one more record")])
        let fields = Self.fields(of: .turns, in: world)
        let first = try await Self.tool(over: world, batches: batches).call(
            arguments: Fixtures.payload("read external session", fields + [("turns", Self.firstPage)]))
        let cursor = try #require(ToolList.turns.next(in: first), "answer: \(first)")
        let later = Fixtures.fixedDate.addingTimeInterval(Self.timeOfNewRecord)

        let second = try await Self.tool(over: world, batches: batches + [record], sessionDate: later).call(
            arguments: Fixtures.payload("read external session", fields + [cursor, ("turns", Self.firstPage)]))

        let expected = Self.expected(of: .turns, in: world)
        #expect(ToolList.turns.items(in: second) == Array(expected[Self.firstPage..<Self.firstTwoPages]), "\(second)")
    }

    /// One real change of the message at the cursor.
    enum MessageChange: CaseIterable, Sendable {
        /// The message has another text.
        case text

        /// The message has another author.
        case author

        /// The message has another kind.
        case kind

        /// The message with the change.
        ///
        /// - Parameter message: The message.
        /// - Returns: The changed message.
        func applied(to message: SessionTranscriptMessage) -> SessionTranscriptMessage {
            var changed = message
            switch self {
            case .text: changed.text += " changed"
            case .author: changed.author = "another author"
            case .kind: changed.kind = .user
            }
            return changed
        }
    }

    /// The messages of an external session with no entry id, as a host gives
    /// them: each message has the date of the whole session.
    ///
    /// - Parameters:
    ///   - count: The number of messages.
    ///   - sessionDate: The date of the session.
    /// - Returns: The messages.
    private static func externalMessages(_ count: Int, sessionDate: Date) -> [SessionTranscriptMessage] {
        (1...count).map { number in
            SessionTranscriptMessage(
                number: number, entryID: nil, kind: .agent, author: "agent", date: sessionDate, title: nil,
                text: "message \(number)")
        }
    }

    /// Reads the first page of the external messages, then reads with its
    /// cursor after the session got one more record and a new date.
    ///
    /// - Parameter change: The change of the message at the cursor, or `nil`
    ///   for no change.
    /// - Returns: The answer of the second read.
    /// - Throws: What the tool throws.
    private static func readAfterOneMoreRecord(change: MessageChange?) async throws -> String {
        let world = try World(Self.fewItems)
        let fields = Self.fields(of: .externalMessages, in: world)
        let first = try await Self.tool(
            over: world, messages: Self.externalMessages(Self.fewItems, sessionDate: Fixtures.fixedDate)
        ).run(Fixtures.payload("read external session", fields + [("limit", Self.firstPage)]))
        let cursor = try #require(ToolList.externalMessages.next(in: first), "answer: \(first)")
        let later = Fixtures.fixedDate.addingTimeInterval(Self.timeOfNewRecord)
        var grown = Self.externalMessages(Self.fewItems + 1, sessionDate: later)
        if let change {
            grown[Self.firstPage] = change.applied(to: grown[Self.firstPage])
        }

        return try await Self.tool(over: world, messages: grown).call(
            arguments: Fixtures.payload("read external session", fields + [cursor, ("limit", Self.firstPage)]))
    }

    @Test("a cursor of a message with no entry id stays valid when the session gets one more record and a new date")
    func aCursorOfAMessageStaysWhenTheSessionGrows() async throws {
        let second = try await Self.readAfterOneMoreRecord(change: nil)

        let expected = (Self.firstPage + 1...Self.firstTwoPages).map { String($0) }
        #expect(ToolList.externalMessages.items(in: second) == expected, "answer: \(second)")
    }

    @Test(
        "a cursor of a message with no entry id is refused when its message changed",
        arguments: MessageChange.allCases)
    func aCursorOfAChangedMessageIsRefused(_ change: MessageChange) async throws {
        let second = try await Self.readAfterOneMoreRecord(change: change)

        #expect(second.hasPrefix("INVALID_CURSOR"), "answer: \(second)")
    }

    @Test("a cursor of a turn with the largest count gives each turn after the cursor")
    func aTurnCursorWithTheLargestCountGivesTheRest() async throws {
        let world = try World(Self.fewItems)
        let first = try await Self.call(.turns, in: world, [("turns", Self.firstPage)])
        let cursor = try #require(ToolList.turns.next(in: first)?.1 as? String, "answer: \(first)")
        // The generated content of a call holds no Int.max, so the case gives it to the operation itself.
        let read = ReadExternalSession(
            source: Host.claudeCode, id: Self.externalID, fromTurn: nil, turns: .max, offset: nil, entry: nil,
            limit: nil,
            cursor: cursor)

        let rest = try await read.execute(
            in: SessionsToolContext(directory: world.directory, externalSessionHost: world.host))

        #expect(
            ToolList.turns.items(in: rest) == Array(Self.expected(of: .turns, in: world).dropFirst(Self.firstPage)),
            "answer: \(rest)")
    }

    @Test("a cursor of one session is refused for another session")
    func aCursorOfAnotherSessionIsRefused() async throws {
        let world = try World(Self.fewItems)
        let first = try await Self.call(.messages, in: world, [("limit", Self.firstPage)])
        let cursor = try #require(ToolList.messages.next(in: first), "answer: \(first)")

        let other = try await world.tool.run(
            Fixtures.payload("read session", [("id", world.sessions[1].id.ulidString), cursor]))

        #expect(other.hasPrefix("INVALID_CURSOR"), "answer: \(other)")
    }

    @Test("a cursor of list sessions that is not an id gives INVALID_CURSOR")
    func aWrongCursorGivesInvalidCursor() async throws {
        let answer = try await Self.call(.sessions, in: try World(1), [("cursor", "page two")])

        #expect(answer.hasPrefix("INVALID_CURSOR"), "answer: \(answer)")
    }

    @Test("a cursor that the host does not know gives INVALID_CURSOR")
    func aWrongExternalCursorGivesInvalidCursor() async throws {
        let tool = try SessionsTool(
            directory: InMemorySessionDirectory(), externalSessionHost: Host(invalidCursor: "bad"))

        let answer = try await tool.run(
            Fixtures.payload("list external sessions", [("cursor", "bad")]))

        #expect(answer.hasPrefix("INVALID_CURSOR"), "answer: \(answer)")
    }

    // MARK: - The lists of the endpoint

    /// One list of the endpoint.
    struct EndpointList: Sendable, CustomTestStringConvertible {
        /// Makes the document, from the id of the newest session and the count
        /// argument. The argument is an empty text for a call with no count.
        let document: @Sendable (_ id: String, _ count: String) -> String

        /// The name of the count argument.
        var count = "limit"

        /// The names from the data of the response to the items.
        let path: [String]

        /// The name of the cursor beside the items, or `nil` for a list with
        /// no cursor.
        var cursor: String?

        /// True when a call with no count gives each item. A list of the page
        /// standard gives `ListPaging.defaultSize` items.
        var givesEachItemWithNoCount = true

        /// The name of the case.
        var testDescription: String {
            path.joined(separator: ".")
        }
    }

    /// Each list of the endpoint.
    static let endpointLists = [
        EndpointList(
            document: { _, count in "{ sessions\(count.isEmpty ? "" : "(\(count))") { items { id } nextCursor } }" },
            count: "first", path: ["sessions", "items"], cursor: "nextCursor", givesEachItemWithNoCount: false),
        EndpointList(
            document: { _, count in
                "{ recentSessions\(count.isEmpty ? "" : "(\(count))") { items { id } nextCursor } }"
            },
            count: "first", path: ["recentSessions", "items"], cursor: "nextCursor", givesEachItemWithNoCount: false),
        EndpointList(document: { id, count in "{ inbox(sessionId: \"\(id)\" \(count)) { id } }" }, path: ["inbox"]),
        EndpointList(
            document: { _, count in
                "{ externalSessions(automated: false \(count)) { sessions { sourceId } nextCursor } }"
            },
            count: "first", path: ["externalSessions", "sessions"], cursor: "nextCursor",
            givesEachItemWithNoCount: false),
        EndpointList(
            document: { id, count in
                "{ session(id: \"\(id)\") { messages(offset: 1 \(count)) { messages { number } nextOffset } } }"
            },
            path: ["session", "messages", "messages"], cursor: "nextOffset"),
    ]

    /// Reads a list of the endpoint that has ``manyItems`` items.
    ///
    /// - Parameters:
    ///   - list: The list.
    ///   - count: The count of the call, or `nil` for none.
    /// - Returns: The number of items, and true when the list gives the cursor
    ///   of a next page.
    /// - Throws: What the directory and the endpoint throw, or an error when
    ///   the response has no list.
    private static func read(_ list: EndpointList, count: Int?) async throws -> (items: Int, hasNext: Bool) {
        let world = try World(manyItems)
        let target = world.sessions[0].id
        for number in 1...manyItems {
            _ = try await world.directory.send(
                OutgoingSessionMessage(
                    from: .user(clientID: "device"), to: .session(target), text: "message \(number)"))
        }
        let argument = count.map { "\(list.count): \($0)" } ?? ""
        let reply = try await GraphQLReply.run(list.document(target.ulidString, argument), on: world.graph)
        var parent: [String: Any] = try #require(reply.data, "errors: \(reply.messages)")
        for name in list.path.dropLast() {
            parent = try #require(parent[name] as? [String: Any], "errors: \(reply.messages)")
        }
        let items = try #require(parent[list.path[list.path.count - 1]] as? [Any], "errors: \(reply.messages)")
        let cursor = list.cursor.flatMap { parent[$0] }
        return (items.count, cursor != nil && !(cursor is NSNull))
    }

    @Test(
        "a list of the endpoint with no count gives each item",
        arguments: endpointLists.filter(\.givesEachItemWithNoCount))
    func theEndpointWithNoCountGivesEachItem(_ list: EndpointList) async throws {
        let result = try await Self.read(list, count: nil)

        #expect(result.items == Self.manyItems)
        #expect(!result.hasNext)
    }

    @Test(
        "a list of the endpoint with no count gives a page of 10 and the cursor of the next page",
        arguments: endpointLists.filter { !$0.givesEachItemWithNoCount })
    func theEndpointWithNoCountGivesAPageOfTen(_ list: EndpointList) async throws {
        let result = try await Self.read(list, count: nil)

        #expect(result.items == Self.defaultPage)
        #expect(result.hasNext)
    }

    @Test("a count of the endpoint over the old maximum gives that count", arguments: endpointLists)
    func aLargeCountOfTheEndpointGivesThatCount(_ list: EndpointList) async throws {
        let result = try await Self.read(list, count: Self.largeLimit)

        #expect(result.items == Self.largeLimit)
        #expect(result.hasNext == (list.cursor != nil))
    }

    // MARK: - A count below 1

    @Test(
        "a limit of the tool below 1 gives INVALID_PAGE_SIZE, and no page",
        arguments: ToolList.allCases, [0, -1])
    func aLimitBelowOneOfTheToolIsInvalidPageSize(_ list: ToolList, _ limit: Int) async throws {
        let world = try World(Self.fewItems)

        let answer = try await Self.call(list, in: world, [("limit", limit)])

        #expect(answer.hasPrefix("INVALID_PAGE_SIZE"), "answer: \(answer)")
    }

    @Test("a limit below 1 is refused also when turns wins")
    func aLimitBelowOneIsRefusedBesideTurns() async throws {
        let world = try World(Self.fewItems)

        let answer = try await Self.call(.turns, in: world, [("turns", Self.firstPage), ("limit", 0)])

        #expect(answer.hasPrefix("INVALID_PAGE_SIZE"), "answer: \(answer)")
    }

    @Test("a count of the endpoint below 1 gives INVALID_PAGE_SIZE", arguments: endpointLists)
    func aCountBelowOneOfTheEndpointIsInvalidPageSize(_ list: EndpointList) async throws {
        let world = try World(Self.fewItems)
        let document = list.document(world.sessions[0].id.ulidString, "\(list.count): 0")

        let reply = try await GraphQLReply.run(document, on: world.graph)

        #expect(reply.codes == ["INVALID_PAGE_SIZE"], "errors: \(reply.messages)")
    }

    // MARK: - A host whose cursor names the last row (card ^ws6qak9)

    /// The date of the session that gets a new record between two pages: after the date of each row of the world.
    private static let dateOfNewRecord = Fixtures.fixedDate.addingTimeInterval(TimeInterval(1))

    /// The ids of the external sessions of an answer of `list external sessions`.
    ///
    /// - Parameter answer: The answer.
    /// - Returns: The ids, in order.
    private static func externalIDs(in answer: String) -> [String] {
        ToolList.externalSessions.items(in: answer)
    }

    /// Reads the first page of the external sessions, then changes the index of the host, then reads the second page.
    ///
    /// - Parameters:
    ///   - world: The world.
    ///   - change: What happens to the index of the host between the two calls.
    /// - Returns: The ids of the first page, and of the second page.
    /// - Throws: What the tool throws.
    private static func pagesAround(
        _ world: World, change: (FakeExternalSessionHost) -> Void
    ) async throws -> ([String], [String]) {
        let page: Fields = [("limit", firstPage)]
        let first = try await call(.externalSessions, in: world, page)
        let cursor = try #require(ToolList.externalSessions.next(in: first), "answer: \(first)")

        change(world.host)
        let second = try await call(.externalSessions, in: world, page + [cursor])

        return (externalIDs(in: first), externalIDs(in: second))
    }

    @Test("the row of the cursor goes away between two pages: the second page loses no row")
    func theRowOfTheCursorGoesAway() async throws {
        let world = try World(Self.fewItems)
        let ids = world.host.sessions.map(\.sourceID)
        let last = world.host.sessions[Self.firstPage - 1]

        let (first, second) = try await Self.pagesAround(world) { host in
            host.send(ExternalSessionChange(changed: [], removed: [last.id], indexState: FakeExternalSessionHost.completeIndex))
        }

        #expect(first.last == last.sourceID)
        #expect(second == Array(ids[Self.firstPage..<Self.firstTwoPages]))
    }

    @Test("a row that goes away before the cursor between two pages moves no row of the second page")
    func aRowBeforeTheCursorGoesAway() async throws {
        let world = try World(Self.fewItems)
        let ids = world.host.sessions.map(\.sourceID)
        let before = world.host.sessions[0]

        let (_, second) = try await Self.pagesAround(world) { host in
            host.send(ExternalSessionChange(changed: [], removed: [before.id], indexState: FakeExternalSessionHost.completeIndex))
        }

        #expect(second == Array(ids[Self.firstPage..<Self.firstTwoPages]))
    }

    @Test("an older session that gets a new record goes to the start, and the second page repeats no row of the first")
    func anOlderSessionWithANewRecordRepeatsNoRow() async throws {
        let world = try World(Self.fewItems)
        let ids = world.host.sessions.map(\.sourceID)
        var renewed = try #require(world.host.sessions.last)
        renewed.lastDate = Self.dateOfNewRecord

        let (first, second) = try await Self.pagesAround(world) { host in
            host.send(ExternalSessionChange(changed: [renewed], indexState: FakeExternalSessionHost.completeIndex))
        }

        #expect(Set(first).isDisjoint(with: second))
        #expect(second == Array(ids[Self.firstPage..<Self.firstTwoPages]))
    }
}
