// `SessionsPageSizeTests` — the size of a page of the lists of the sessions
// capability (^p0ja6sb).
//
// No list has a number of its own. The endpoint gives each item when the call
// names no count. The tool gives the items that fit in the context of the
// model, and the next call that gives the rest.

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

    /// The number of sessions before the cursor of the cursor cases.
    private static let sessionsBeforeCursor = 3

    /// The page of a list of sessions with no limit (the decision of the user
    /// of 2026-12-07).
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
                    return session
                },
                hostPageSize: hostPageSize, batches: Host.turns(count, answerText: messageText))
            let messages = (1...count).map { Source.message($0, .agent, messageText ?? "answer") }
            let source = Source(messages: messages, externalMessages: messages)
            tool = try SessionsTool(directory: directory, externalSessionHost: host, messageSource: source)
            graph = SessionsGraph.endpoint(of: directory, externalSessionHost: host, messageSource: source)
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

        /// True for a list of sessions: with no limit, it gives a page of
        /// ``SessionsPageSizeTests/defaultPage``. A read gives what fits.
        var isSessionList: Bool {
            self == .sessions || self == .externalSessions
        }

        /// The op string.
        var opString: String {
            switch self {
            case .sessions: "list sessions"
            case .externalSessions: "list external sessions"
            case .messages: "read session"
            case .turns, .externalMessages: "read external session"
            }
        }

        /// The field that the next call has.
        private var nextField: String {
            switch self {
            case .sessions, .externalSessions: "cursor"
            case .messages, .externalMessages: "offset"
            case .turns: "fromTurn"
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
                case .externalSessions: #/(?m)^claude-code (external-\d+) /#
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
            guard let match = answer.firstMatch(of: #/\b(cursor|offset|fromTurn) (\w+)\./#) else {
                return nil
            }
            let value = String(match.output.2)
            return (nextField, Int(value).flatMap { nextField == "cursor" ? nil : $0 } ?? value)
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
        try await withModelTextBudget(budget.map { .units($0) }) {
            try await world.tool.call(
                arguments: Fixtures.payload(list.opString, fields(of: list, in: world) + extra))
        }
    }

    @Test(
        "a read of the tool with no limit and no budget gives each item",
        arguments: ToolList.allCases.filter { !$0.isSessionList })
    func theToolWithNoBudgetGivesEachItem(_ list: ToolList) async throws {
        let world = try World(Self.manyItems)

        let answer = try await Self.call(list, in: world)

        #expect(list.items(in: answer) == Self.expected(of: list, in: world))
        #expect(list.next(in: answer) == nil)
    }

    @Test(
        "a list of sessions of the tool with no limit gives a page of 10 and the cursor of the next page",
        arguments: ToolList.allCases.filter(\.isSessionList))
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

        _ = try await world.directory.archive(last.id, by: .session(last.id))
        let afterArchive = try await Self.call(.sessions, in: world, [cursor])
        let afterUnknown = try await Self.call(.sessions, in: world, [("cursor", unknown.lowercased())])

        #expect(ToolList.sessions.items(in: afterArchive) == expected)
        #expect(ToolList.sessions.items(in: afterUnknown) == expected)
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

        let answer = try await tool.call(
            arguments: Fixtures.payload("list external sessions", [("cursor", "bad")]))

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

        /// The name of the case.
        var testDescription: String {
            path.joined(separator: ".")
        }
    }

    /// Each list of the endpoint.
    static let endpointLists = [
        EndpointList(document: { _, count in "{ sessions(filter: {\(count)}) { id } }" }, path: ["sessions"]),
        EndpointList(
            document: { _, count in "{ sessionPage(filter: {\(count)}) { sessions { id } nextCursor } }" },
            path: ["sessionPage", "sessions"], cursor: "nextCursor"),
        EndpointList(
            document: { _, count in "{ recentSessions\(count.isEmpty ? "" : "(\(count))") { id } }" },
            path: ["recentSessions"]),
        EndpointList(document: { id, count in "{ inbox(sessionId: \"\(id)\" \(count)) { id } }" }, path: ["inbox"]),
        EndpointList(
            document: { _, count in
                "{ externalSessions(automated: false \(count)) { items { sourceId } nextCursor } }"
            },
            count: "first", path: ["externalSessions", "items"], cursor: "nextCursor"),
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

    @Test("a list of the endpoint with no count gives each item", arguments: endpointLists)
    func theEndpointWithNoCountGivesEachItem(_ list: EndpointList) async throws {
        let result = try await Self.read(list, count: nil)

        #expect(result.items == Self.manyItems)
        #expect(!result.hasNext)
    }

    @Test("a count of the endpoint over the old maximum gives that count", arguments: endpointLists)
    func aLargeCountOfTheEndpointGivesThatCount(_ list: EndpointList) async throws {
        let result = try await Self.read(list, count: Self.largeLimit)

        #expect(result.items == Self.largeLimit)
        #expect(result.hasNext == (list.cursor != nil))
    }
}
