// `SessionsPageCostTests` — what one page of the lists of the `sessions` tool
// reads and counts, and what its marks tell (^p0ja6sb, the review of 2f7a4801).
//
// A page reads only the items that can be in the answer, and counts only the
// texts that can be the answer. An error of the host is the corrective of the
// call, and never a page over the budget.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool

/// The tests of the cost and of the marks of one page.
@Suite("SessionsPageCostTests")
struct SessionsPageCostTests {
    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The fake host of the external sessions.
    private typealias Host = FakeExternalSessionHost

    /// The fake message source.
    private typealias Source = FakeTranscriptMessageSource

    /// The fields of a call.
    private typealias Fields = [(String, any ConvertibleToGeneratedContent)]

    /// The number of items of a long list.
    private static let manyItems = 60

    /// The number of items of a short list.
    private static let fewItems = 8

    /// The number of turns that fit in the budget of the stop case.
    private static let fittingTurns = 3

    /// The text of an item that is longer than each budget of the cases.
    private static let longText = String(repeating: "long text ", count: 100)

    /// The words of the mark of a cut that send the model to the file of the
    /// session.
    private static let fileWords = "file tools"

    /// The fields of a read of the external session of the cases.
    private static var externalSession: Fields {
        [("source", Host.claudeCode), ("id", Host.typedSession.sourceID)]
    }

    /// The longest text that a budget counted.
    private final class LongestCount: Sendable {
        /// The UTF-16 length of the longest counted text.
        private let longest = Mutex(0)

        /// The length.
        var length: Int {
            longest.withLock { $0 }
        }

        /// A budget that counts one token for each UTF-16 unit, and records
        /// the longest text.
        ///
        /// - Parameter left: The free tokens.
        /// - Returns: The budget.
        func budget(_ left: Int) -> ModelTextBudget {
            ModelTextBudget(tokensLeft: { left }) { text in
                self.longest.withLock { $0 = max($0, text.utf16.count) }
                return text.utf16.count
            }
        }
    }

    /// Calls the tool as a host that mounts the tool directly does.
    ///
    /// - Parameters:
    ///   - tool: The tool.
    ///   - op: The op string.
    ///   - fields: The fields of the call.
    ///   - budget: The budget, or `nil` for none.
    /// - Returns: The answer.
    /// - Throws: What the tool throws.
    private static func call(
        _ tool: SessionsTool, _ op: String, _ fields: Fields, budget: ModelTextBudget? = nil
    ) async throws -> String {
        // No folder: the sessions tool has no root folder.
        try await withModelTextBudget(budget, workingDirectory: nil) {
            try await tool.call(arguments: Fixtures.payload(op, fields))
        }
    }

    /// The mark of the cut of an answer.
    ///
    /// - Parameter answer: The answer.
    /// - Returns: The text from the start of the mark, or `nil` when the
    ///   answer is not cut.
    private static func mark(of answer: String) -> Substring? {
        answer.range(of: "[cut: characters ").map { answer[$0.lowerBound...] }
    }

    /// A tool over a host with `batches`, and with external messages of
    /// `messageText`.
    ///
    /// - Parameters:
    ///   - host: The host.
    ///   - messageText: The text of each message of the message source.
    /// - Returns: The tool.
    /// - Throws: What the initializer of the tool throws.
    private static func tool(over host: Host, messageText: String = "answer") throws -> SessionsTool {
        let messages = (1...manyItems).map { Source.message($0, .agent, messageText) }
        return try SessionsTool(
            directory: InMemorySessionDirectory(), externalSessionHost: host,
            messageSource: Source(messages: messages, externalMessages: messages))
    }

    @Test("a read of turns with no count stops the stream of the host when the answer is full")
    func aReadOfTurnsStopsWhenTheAnswerIsFull() async throws {
        // The stream stays open after its last batch: only a stop of the read ends it.
        let host = Host(sessions: [Host.typedSession], batches: Host.turns(Self.manyItems), finishesUpdates: false)
        let tool = try Self.tool(over: host)
        let fitting = try await Self.call(
            tool, "read external session", Self.externalSession + [("turns", Self.fittingTurns)])
        var terminations = host.updateTerminations.makeAsyncIterator()
        _ = await terminations.next()

        // The count is each turn, so only the check of the room stops the read.
        let answer = try await Self.call(
            tool, "read external session", Self.externalSession + [("turns", Self.manyItems)],
            budget: .units(fitting.utf16.count))
        let stoppedByTheRead = await terminations.next()

        #expect(answer.contains("cursor t\(Self.fittingTurns + 1)."), "answer: \(answer)")
        #expect(stoppedByTheRead == true)
    }

    @Test("an item that does not fit alone makes no count of the text of each item", arguments: [false, true])
    func aFirstItemThatDoesNotFitCountsNoLongList(_ isExternal: Bool) async throws {
        let directory = InMemorySessionDirectory(now: { Fixtures.fixedDate })
        let summary = Fixtures.summary(id: ULID(), lastUsedAt: Fixtures.fixedDate)
        directory.register(summary)
        let messages = (1...Self.manyItems).map { Source.message($0, .agent, Self.longText) }
        let tool = try SessionsTool(
            directory: directory, externalSessionHost: Host(sessions: [Host.typedSession]),
            messageSource: Source(messages: messages, externalMessages: messages))
        let op = isExternal ? "read external session" : "read session"
        let callFields = isExternal ? Self.externalSession + [("offset", 1)] : [("id", summary.id.ulidString)]
        let whole = try await Self.call(tool, op, callFields)
        let counter = LongestCount()

        let answer = try await Self.call(tool, op, callFields, budget: counter.budget(Self.longText.utf16.count / 2))

        #expect(shownPart(of: answer) != nil, "answer: \(answer)")
        #expect(counter.length < whole.utf16.count / 2)
    }

    @Test("an error of the host in the second call of list external sessions is the corrective of the call")
    func anErrorOfTheSecondCallIsTheCorrective() async throws {
        let sessions = (1...Self.fewItems).map { number in
            var session = Host.typedSession
            session.sourceID = "external-\(number)"
            return session
        }
        let tool = try Self.tool(over: Host(sessions: sessions, answeredQueries: 1))
        let whole = try await Self.call(
            try Self.tool(over: Host(sessions: sessions)), "list external sessions", [])

        let answer = try await Self.call(
            tool, "list external sessions", [], budget: .units(whole.utf16.count / 2))

        #expect(answer.contains("No access to the sessions of \(Host.claudeCode)."), "answer: \(answer)")
    }

    @Test("a count of turns that does not fit gives the turns that fit and the next turn")
    func aCountOfTurnsThatDoesNotFitGivesTheNextTurn() async throws {
        let tool = try Self.tool(over: Host(sessions: [Host.typedSession], batches: Host.turns(Self.fewItems)))
        let count: Fields = [("turns", Self.fewItems)]
        let whole = try await Self.call(tool, "read external session", Self.externalSession + count)

        let answer = try await Self.call(
            tool, "read external session", Self.externalSession + count, budget: .units(whole.utf16.count - 1))

        #expect(answer.contains("cursor t\(Self.fewItems)."), "answer: \(answer)")
    }

    @Test(
        "the mark of a turn that does not fit alone names the file only when the answer names it",
        arguments: [false, true])
    func aTurnThatDoesNotFitNamesTheFileOfTheAnswer(_ hasFile: Bool) async throws {
        let long = Host.entry("agent_message_chunk", text: Self.longText)
        let batches = (1...Self.fewItems).map { number in
            ExternalSessionUpdateBatch(entries: [Host.entry("user_message_chunk", text: "prompt \(number)"), long])
        }
        let session = hasFile ? Host.filedSession : Host.typedSession
        let tool = try Self.tool(over: Host(sessions: [session], batches: batches))

        let answer = try await Self.call(
            tool, "read external session", Self.externalSession, budget: .units(Self.longText.utf16.count / 2))

        #expect(Self.mark(of: answer)?.contains(Self.fileWords) == hasFile, "answer: \(answer)")
    }

    @Test(
        "the mark of an external message that does not fit alone names the file only when the answer names it",
        arguments: [false, true])
    func anExternalMessageThatDoesNotFitNamesTheFileOfTheAnswer(_ hasFile: Bool) async throws {
        let session = hasFile ? Host.filedSession : Host.typedSession
        let tool = try Self.tool(over: Host(sessions: [session]), messageText: Self.longText)

        let answer = try await Self.call(
            tool, "read external session", Self.externalSession + [("offset", 1)],
            budget: .units(Self.longText.utf16.count / 2))

        #expect(Self.mark(of: answer)?.contains(Self.fileWords) == hasFile, "answer: \(answer)")
    }

    @Test("a read of turns with a cursor and a large count stops when the answer is full")
    func aReadOfTurnsWithACursorStopsWhenTheAnswerIsFull() async throws {
        // The last turn of the first page is long, and each turn after it is short. The stream fails after its
        // last batch: only a read that stops before the end gives a page.
        var batches = Host.turns(Self.manyItems)
        batches[Self.fittingTurns - 1] = Host.turns(1, answerText: Self.longText)[0]
        let host = Host(sessions: [Host.typedSession], batches: batches, failsAfterUpdates: true)
        let tool = try Self.tool(over: host)
        let first = try await Self.call(
            tool, "read external session", Self.externalSession + [("turns", Self.fittingTurns)])
        let cursor = try #require(first.firstMatch(of: #/cursor (\S+?)\.(?:$|\s)/#)?.output.1, "answer: \(first)")

        // The count is more than each turn after the cursor, so only the check of the room stops the read. The
        // check does not count the long turn before the page, which does not fit.
        let answer = try await Self.call(
            tool, "read external session",
            Self.externalSession + [("cursor", String(cursor)), ("turns", Self.manyItems)],
            budget: .units(Self.longText.utf16.count / 2))

        #expect(!answer.contains(Host.brokenEnd), "answer: \(answer)")
        #expect(answer.contains("\nTurn \(Self.fittingTurns + 1)\n"), "answer: \(answer)")
        #expect(answer.contains(#/More turns follow\. .* cursor t\d+\./#), "answer: \(answer)")
    }
}
