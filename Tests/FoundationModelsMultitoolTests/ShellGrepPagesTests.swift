// `ShellGrepPagesTests` — the pages of `tools.shell.grepHistory` (cards
// `^wr2qbrd` and `01M988B2M8R3ZCWRV2Z9W21DQJ`).
//
// Each list gives pages of `ListPaging.defaultSize` items with a cursor: the
// decision of the user of 2026-12-07. The suite reads the default page, a given
// limit, the cursor of the next page, new output between two calls, a page that
// the text budget cuts, the errors of the shared pages, and the cancel of the
// scan.

import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("ShellGrepPagesTests")
struct ShellGrepPagesTests {

    /// Owns the temporary directories of one test.
    private let scratch = TestScratch()

    /// The name prefix of the temporary directory of one test.
    private static let testDirectoryNamePrefix = "shellgreppages-tests"

    /// The name of the store folder inside the directory of one test.
    private static let shellStoreDirectoryName = ".shell"

    /// The text of each matching line.
    private static let match = "MARK"

    /// The number of words of a line that does not fit in ``smallRoom``.
    private static let longLineWords = 400

    /// A text budget, in UTF-16 units, that holds one short match and not a
    /// line of ``longLineWords`` words.
    private static let smallRoom = 600

    // MARK: - Pages

    /// With no limit, the search gives a page of the size of `ListPaging` and
    /// a cursor.
    @Test("with no limit the search gives a page of the size of ListPaging")
    func withNoLimitTheSearchGivesAPageOfTheSizeOfListPaging() async throws {
        let state = try makeState()
        _ = try await record(Array(repeating: Self.match, count: ListPaging.defaultSize + 1), in: state)

        let result = try await Self.grep(in: state)

        #expect(result.shown == ListPaging.defaultSize)
        #expect(result.nextCursor != nil)
    }

    /// A given limit has no maximum: the largest integer gives each match and
    /// no cursor.
    @Test("the largest integer as limit gives each match")
    func theLargestIntegerAsLimitGivesEachMatch() async throws {
        let state = try makeState()
        _ = try await record(Array(repeating: Self.match, count: ListPaging.defaultSize + 1), in: state)

        let result = try await Self.grep(in: state, limit: Int.max)

        #expect(result.shown == ListPaging.defaultSize + 1)
        #expect(result.nextCursor == nil)
    }

    /// The pages hold each match one time, in the order of the scan: the
    /// commands in the order they started, the lines in order.
    @Test("the pages hold each match one time")
    func thePagesHoldEachMatchOneTime() async throws {
        let state = try makeState()
        let first = try await record([Self.match, "other", Self.match], in: state)
        let second = try await record([Self.match, Self.match], in: state)

        let places = try await Self.allPages(in: state, size: 2)

        #expect(places == ["\(first):1", "\(first):3", "\(second):1", "\(second):2"])
    }

    /// New output between two calls does not move the pages: the next page
    /// starts after the last match of the page before.
    @Test("new output between two calls does not move the pages")
    func newOutputBetweenTwoCallsDoesNotMoveThePages() async throws {
        let state = try makeState()
        let first = try await record([Self.match, Self.match], in: state)
        let page = try await Self.grep(in: state, limit: 1)
        _ = try await record([Self.match], in: state)

        let next = try await Self.grep(in: state, limit: 1, cursor: page.nextCursor)

        #expect(next.matches.map { "\($0.commandID):\($0.lineNumber)" } == ["\(first):2"])
    }

    /// A page that does not fit in the budget of a direct call gives the
    /// matches that fit, and the cursor names the first match that was cut.
    @Test("a page that does not fit gives the matches that fit and the cursor of the first cut match")
    func aPageThatDoesNotFitGivesTheMatchesThatFit() async throws {
        let state = try makeState()
        _ = try await record([Self.match, Self.match, Self.match, Self.match], in: state)
        let twoMatches = try await Self.grep(in: state, limit: 2)
        let room = twoMatches.generatedContent.jsonString.utf16.count

        // No folder: the grep of a stored output has no root folder.
        let result = try await withModelTextBudget(.units(room), workingDirectory: nil) {
            try await Self.grep(in: state, limit: 3)
        }

        #expect(result.matches.map(\.lineNumber) == [1, 2])
        #expect(result.nextCursor == twoMatches.nextCursor)
    }

    /// A first match whose line alone does not fit in the budget of a direct
    /// call gives the line cut with a mark.
    @Test("a match whose line does not fit gives the line cut with a mark")
    func aMatchWhoseLineDoesNotFitGivesTheLineCutWithAMark() async throws {
        let state = try makeState()
        let longLine = Self.match + String(repeating: " word", count: Self.longLineWords)
        _ = try await record([longLine], in: state)

        // No folder: the grep of a stored output has no root folder.
        let result = try await withModelTextBudget(.units(Self.smallRoom), workingDirectory: nil) {
            try await Self.grep(in: state)
        }

        let text = try #require(result.matches.first?.text)
        #expect(shownPart(of: text) != nil, "text was: \(text)")
    }

    // MARK: - Errors

    /// A limit below 1 is the error of the shared pages.
    @Test("a limit below 1 is the error of the shared pages")
    func aLimitBelowOneIsTheErrorOfTheSharedPages() async throws {
        let state = try makeState()
        _ = try await record([Self.match], in: state)

        let message = try await Self.errorText { _ = try await Self.grep(in: state, limit: 0) }

        #expect(message.contains(PageError.pageSizeBelowOne.message), "was: \(message)")
    }

    /// A text that is not a cursor is the error of the shared pages.
    @Test("a wrong cursor is the error of the shared pages")
    func aWrongCursorIsTheErrorOfTheSharedPages() async throws {
        let state = try makeState()
        _ = try await record([Self.match], in: state)

        let message = try await Self.errorText { _ = try await Self.grep(in: state, cursor: "not a cursor") }

        #expect(message.contains(PageError.invalidCursor.message), "was: \(message)")
    }

    /// The cursor of a search for another pattern does not open this search.
    @Test("the cursor of another pattern is the error of the shared pages")
    func theCursorOfAnotherPatternIsTheErrorOfTheSharedPages() async throws {
        let state = try makeState()
        _ = try await record([Self.match, Self.match], in: state)
        let other = try await GrepHistory(state: state).call(
            arguments: GrepHistoryArguments(pattern: "M", limit: 1))

        let message = try await Self.errorText {
            _ = try await Self.grep(in: state, limit: 1, cursor: other.nextCursor)
        }

        #expect(message.contains(PageError.invalidCursor.message), "was: \(message)")
    }

    // MARK: - The cancel

    /// The scan over the lines stops at a cancel of its task.
    @Test("the scan over the lines stops at a cancel")
    func theScanOverTheLinesStopsAtACancel() async throws {
        let state = try makeState()
        _ = try await record([Self.match], in: state)

        let isCancellation = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try await state.grep(pattern: Self.match)
                return false
            } catch {
                return error is CancellationError
            }
        }.value

        #expect(isCancellation)
    }

    // MARK: - Helpers

    /// Makes a store in a temporary directory this test owns.
    ///
    /// - Returns: The store.
    /// - Throws: When the directory or the store does not prepare.
    private func makeState() throws -> ShellState {
        let directory = try scratch.makeDirectory(prefix: Self.testDirectoryNamePrefix)
        return try ShellState(preferredDirectory: directory.appendingPathComponent(Self.shellStoreDirectoryName))
    }

    /// Records one command that ended, with the lines it wrote.
    ///
    /// - Parameters:
    ///   - lines: The standard-output lines of the command.
    ///   - state: The store.
    /// - Returns: The completion token of the command.
    /// - Throws: What the store throws.
    private func record(_ lines: [String], in state: ShellState) async throws -> String {
        let token = ToolContext.makeCompletionToken()
        try await state.startCommand("echo", commandID: token)
        try await state.appendLines(commandID: token, stdout: lines)
        await state.completeCommand(commandID: token)
        return token
    }

    /// Calls the verb with the pattern ``match``.
    ///
    /// - Parameters:
    ///   - state: The store.
    ///   - limit: The limit, or `nil` for the default.
    ///   - cursor: The cursor of a page before, or `nil`.
    /// - Returns: The result.
    /// - Throws: The error of the verb.
    private static func grep(in state: ShellState, limit: Int? = nil, cursor: String? = nil) async throws
        -> GrepHistoryResult
    {
        try await GrepHistory(state: state).call(
            arguments: GrepHistoryArguments(pattern: match, limit: limit, cursor: cursor))
    }

    /// Reads each page of the search, as the result of each page tells the
    /// next call.
    ///
    /// - Parameters:
    ///   - state: The store.
    ///   - size: The number of matches on each page.
    /// - Returns: The command and the line of each match, in order.
    private static func allPages(in state: ShellState, size: Int) async throws -> [String] {
        var page = try await grep(in: state, limit: size)
        var places = page.matches.map { "\($0.commandID):\($0.lineNumber)" }
        while let cursor = page.nextCursor {
            page = try await grep(in: state, limit: size, cursor: cursor)
            places += page.matches.map { "\($0.commandID):\($0.lineNumber)" }
        }
        return places
    }

    /// The text of the error of a call that must throw.
    ///
    /// - Parameter call: The call.
    /// - Returns: The text of the error.
    private static func errorText(_ call: () async throws -> Void) async throws -> String {
        let error = await #expect(throws: (any Error).self) { try await call() }
        return try #require(error).localizedDescription
    }
}
