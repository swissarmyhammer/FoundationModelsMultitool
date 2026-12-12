// `SearchToolsPagesTests` — `searchTools` gives pages of `ListPaging.defaultSize`
// functions with a cursor, as each other list and each other search does
// (cards ^9w21dqj and ^7pwgsht).

import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Testing

@testable import FoundationModelsMultitool

/// The tests of the pages of `searchTools`.
@Suite("SearchToolsPagesTests")
struct SearchToolsPagesTests {
    /// One tool of the catalog of a case.
    private struct NumberedTool: Tool {
        /// The name of the tool, the last part of its path.
        let name: String

        /// The description of the tool.
        let description = "The cities on the trip."

        /// Gives a fixed itinerary.
        func call(arguments: NoArguments) async throws -> TripCitiesOutput {
            TripCitiesOutput(cities: ["ATX"])
        }
    }

    /// The task that each case searches for.
    private static let task = "the cities on the trip"

    /// The number of functions of the catalog of the cases that read pages.
    private static let catalogSize = ListPaging.defaultSize + 2

    /// A count of functions between 1 and the size of a page.
    private static let givenCount = 3

    /// The name of the function that a case adds between two calls: before each function of the catalog.
    private static let addedName = "added"

    /// The names of the functions of the catalog, in the order of the search.
    private static let names = (1...catalogSize).map { number in "trip\(number < 10 ? "0" : "")\(number)" }

    /// A `searchTools` tool over a scripted selection that answers `names` in order.
    ///
    /// - Parameter names: The names of the functions of the catalog, in the order that the selection answers.
    /// - Returns: The tool.
    /// - Throws: What the build of the catalog throws.
    private static func tool(answering names: [String]) throws -> SearchToolsTool {
        let builder = MultiTool.Builder(mode: .open)
        for name in names {
            _ = builder.addTool(NumberedTool(name: name))
        }
        let surface = try builder.build()
        let ids = names.map { #""\#($0)""# }.joined(separator: ",")
        let searcher = MetadataSearcher(
            items: surface.entries, mode: .selection,
            selection: SelectionConfig(
                model: ScriptedLanguageModel([#"{"ids":[\#(ids)]}"#]), capacityCharacterLimit: .max))
        return SearchToolsTool(searcher: searcher, limit: surface.entries.count)
    }

    /// The names of the functions in an answer, in order.
    ///
    /// - Parameter answer: The answer of a call.
    /// - Returns: The names.
    private static func shown(in answer: String) -> [String] {
        answer.matches(of: #/(?m)^// tools\.(\w+)$/#).map { String($0.output.1) }
    }

    /// The cursor that an answer names for the next call.
    ///
    /// - Parameter answer: The answer of a call.
    /// - Returns: The cursor, or `nil` when the answer names none.
    private static func cursor(in answer: String) -> String? {
        answer.firstMatch(of: #/cursor "([^"]+)"/#).map { String($0.output.1) }
    }

    @Test("a call with no limit gives a page of 10 functions and the cursor of the next page")
    func noLimitGivesAPageOfTen() async throws {
        let answer = try await Self.tool(answering: Self.names).call(arguments: SearchToolsArguments(task: Self.task))

        #expect(Self.shown(in: answer) == Array(Self.names.prefix(ListPaging.defaultSize)))
        #expect(Self.cursor(in: answer) != nil, "answer: \(answer)")
    }

    @Test("a limit gives that many functions")
    func aLimitGivesThatCount() async throws {
        let arguments = SearchToolsArguments(task: Self.task, limit: Self.givenCount)

        let answer = try await Self.tool(answering: Self.names).call(arguments: arguments)

        #expect(Self.shown(in: answer) == Array(Self.names.prefix(Self.givenCount)))
    }

    @Test("a limit over the size of a page gives that many functions, with no maximum")
    func aLargeLimitGivesThatCount() async throws {
        let arguments = SearchToolsArguments(task: Self.task, limit: Self.catalogSize)

        let answer = try await Self.tool(answering: Self.names).call(arguments: arguments)

        #expect(Self.shown(in: answer) == Self.names)
        #expect(Self.cursor(in: answer) == nil)
    }

    @Test("the cursor of a page gives the rest of the functions, and the last page has no cursor")
    func theCursorGivesTheNextPage() async throws {
        let first = try await Self.tool(answering: Self.names).call(arguments: SearchToolsArguments(task: Self.task))
        let cursor = try #require(Self.cursor(in: first), "answer: \(first)")

        let second = try await Self.tool(answering: Self.names).call(
            arguments: SearchToolsArguments(task: Self.task, cursor: cursor))

        #expect(Self.shown(in: second) == Array(Self.names.dropFirst(ListPaging.defaultSize)))
        #expect(Self.cursor(in: second) == nil)
    }

    @Test("a function that the search finds between two calls, before the cursor, moves no function of the next page")
    func aNewFunctionMovesNoPage() async throws {
        let first = try await Self.tool(answering: Self.names).call(arguments: SearchToolsArguments(task: Self.task))
        let cursor = try #require(Self.cursor(in: first), "answer: \(first)")
        let grown = try Self.tool(answering: [Self.addedName] + Self.names)

        let second = try await grown.call(arguments: SearchToolsArguments(task: Self.task, cursor: cursor))

        #expect(Self.shown(in: second) == Array(Self.names.dropFirst(ListPaging.defaultSize)))
    }

    @Test("a page that does not fit the budget gives the functions that fit, and the cursor gives the first one cut")
    func aCutPageCursorGivesTheFirstCutFunction() async throws {
        let whole = try await Self.tool(answering: Self.names).call(arguments: SearchToolsArguments(task: Self.task))

        // No folder: the discovery tool has no root folder.
        let cut = try await withModelTextBudget(.units(whole.utf16.count / 2), workingDirectory: nil) {
            try await Self.tool(answering: Self.names).call(arguments: SearchToolsArguments(task: Self.task))
        }
        let cursor = try #require(Self.cursor(in: cut), "answer: \(cut)")
        let next = try await Self.tool(answering: Self.names).call(
            arguments: SearchToolsArguments(task: Self.task, cursor: cursor))

        let shown = Self.shown(in: cut)
        #expect(!shown.isEmpty && shown.count < ListPaging.defaultSize)
        #expect(Self.shown(in: next).first == Self.names[shown.count])
    }

    @Test("a limit below 1 gives INVALID_PAGE_SIZE", arguments: [0, -1])
    func aLimitBelowOneIsInvalidPageSize(_ limit: Int) async throws {
        let arguments = SearchToolsArguments(task: Self.task, limit: limit)

        let answer = try await Self.tool(answering: Self.names).call(arguments: arguments)

        #expect(answer.hasPrefix(PageError.pageSizeBelowOne.code), "answer: \(answer)")
    }

    @Test("a cursor that is not a cursor gives INVALID_CURSOR")
    func aWrongCursorIsInvalidCursor() async throws {
        let arguments = SearchToolsArguments(task: Self.task, cursor: "page two")

        let answer = try await Self.tool(answering: Self.names).call(arguments: arguments)

        #expect(answer.hasPrefix(PageError.invalidCursor.code), "answer: \(answer)")
    }

    @Test("a cursor of the search of another task gives INVALID_CURSOR")
    func aCursorOfAnotherTaskIsInvalidCursor() async throws {
        let first = try await Self.tool(answering: Self.names).call(arguments: SearchToolsArguments(task: Self.task))
        let cursor = try #require(Self.cursor(in: first), "answer: \(first)")

        let answer = try await Self.tool(answering: Self.names).call(
            arguments: SearchToolsArguments(task: "another task", cursor: cursor))

        #expect(answer.hasPrefix(PageError.invalidCursor.code), "answer: \(answer)")
    }

    @Test("a cursor whose function the next search no longer returns gives INVALID_CURSOR, and skips nothing")
    func aGoneCursorFunctionIsInvalidCursor() async throws {
        let first = try await Self.tool(answering: Self.names).call(arguments: SearchToolsArguments(task: Self.task))
        let cursor = try #require(Self.cursor(in: first), "answer: \(first)")
        let withoutLast = Self.names.filter { $0 != Self.names[ListPaging.defaultSize - 1] }

        let answer = try await Self.tool(answering: withoutLast).call(
            arguments: SearchToolsArguments(task: Self.task, cursor: cursor))

        #expect(answer.hasPrefix(PageError.invalidCursor.code), "answer: \(answer)")
    }
}
