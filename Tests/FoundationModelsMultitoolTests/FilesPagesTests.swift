// `FilesPagesTests` — each list of the `files` tool gives pages of
// `ListPaging.defaultSize` items with a cursor: `list files`, `search files`
// by name and `search files` by text (cards ^5q8wzr9 and ^9w21dqj). A page
// has the default size, a given count, a cursor for the next page, no move
// when a file comes between two calls, and the first items that fit the
// text budget of the call, with the cursor of the first item that was cut.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The tests of the pages of the lists of the `files` tool.
@Suite("FilesPagesTests", .ownsTemporaryDirectories)
struct FilesPagesTests {
    /// One list of the tool.
    enum Kind: String, CaseIterable, Sendable {
        /// `list files`.
        case list

        /// `search files` with a glob and no pattern.
        case name

        /// `search files` with a pattern.
        case text

        /// The op string of the list.
        var op: String {
            self == .list ? "list files" : "search files"
        }

        /// The fields of the first call.
        var fields: [(String, any ConvertibleToGeneratedContent)] {
            switch self {
            case .list: []
            case .name: [("glob", "*.txt")]
            case .text: [("pattern", "needle"), ("contextLines", 0)]
            }
        }
    }

    /// The name of the temporary directory of one test.
    private static let testDirectoryName = "FilesPagesTests"

    /// The number of files of a case: more than one page.
    private static let fileCount = ListPaging.defaultSize + 2

    /// The size of the small pages of the cursor cases.
    private static let smallPage = 3

    /// The name of the file that comes between two calls: it comes before each other name, and it is the newest.
    private static let newName = "a-new.txt"

    /// One item of a page: the path of a file, or the file and the line of a matched line.
    private struct Item: Decodable {
        /// The id of the item.
        let id: String

        /// One matched line.
        private struct Line: Decodable {
            let file: String
            let line: Int
        }

        /// Reads a path or a line.
        ///
        /// - Parameter decoder: The decoder.
        /// - Throws: The error of the decoder.
        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let path = try? container.decode(String.self) {
                id = path
            } else {
                let line = try container.decode(Line.self)
                id = "\(line.file):\(line.line)"
            }
        }
    }

    /// One page of an answer.
    private struct ListPage: Decodable {
        /// The items.
        let items: [Item]

        /// The cursor of the next page.
        let nextCursor: String?
    }

    /// The tool over one session root.
    private struct Setup {
        /// The session root.
        let root: URL

        /// The tool.
        let tool: FilesTool

        /// Makes a root with `fileCount` files that each hold the searched text.
        ///
        /// - Throws: When a file does not write, or the tool does not build.
        init() throws {
            root = TestSupport.makeTemporaryDirectory(named: FilesPagesTests.testDirectoryName)
            for number in 0..<FilesPagesTests.fileCount {
                try Self.write(String(format: "f%02d.txt", number), in: root)
            }
            tool = try FilesTool(root: root, readOnly: false, deniedPaths: .none)
        }

        /// Writes a file that holds the searched text.
        ///
        /// - Parameter name: The name of the file.
        /// - Throws: When the file does not write.
        func add(_ name: String) throws {
            try Self.write(name, in: root)
        }

        /// Writes a file that holds the searched text.
        ///
        /// - Parameters:
        ///   - name: The name of the file.
        ///   - root: The session root.
        /// - Throws: When the file does not write.
        private static func write(_ name: String, in root: URL) throws {
            try Data("needle\n".utf8).write(to: root.appendingPathComponent(name))
        }

        /// Calls a list.
        ///
        /// - Parameters:
        ///   - kind: The list.
        ///   - extra: The fields of the page.
        ///   - budget: The units of the budget, or `nil` for no budget.
        /// - Returns: The text of the answer, and its page.
        /// - Throws: What the tool throws, or the error of the decoder.
        func page(_ kind: Kind, _ extra: [(String, any ConvertibleToGeneratedContent)] = [], budget: Int? = nil)
            async throws -> (text: String, page: ListPage)
        {
            let payload = SessionsToolFixtures.payload(kind.op, kind.fields + extra)
            // No folder: the session root is the root of the tool.
            let text = try await withModelTextBudget(budget.map { .units($0) }, workingDirectory: nil) {
                try await tool.call(arguments: payload)
            }
            return (text, try JSONDecoder().decode(ListPage.self, from: Data(text.utf8)))
        }
    }

    @Test("a list with no limit gives a page of 10 and the cursor of the next page", arguments: Kind.allCases)
    func noLimitGivesAPageOfTen(_ kind: Kind) async throws {
        let page = try await Setup().page(kind).page

        #expect(page.items.count == ListPaging.defaultSize)
        #expect(page.nextCursor != nil)
    }

    @Test("a limit gives that many items, with no maximum", arguments: Kind.allCases)
    func aLimitGivesThatCount(_ kind: Kind) async throws {
        let setup = try Setup()

        let small = try await setup.page(kind, [("limit", Self.smallPage)]).page
        let large = try await setup.page(kind, [("limit", Self.fileCount)]).page

        #expect(small.items.count == Self.smallPage)
        #expect(large.items.count == Self.fileCount)
        #expect(large.nextCursor == nil)
    }

    @Test("the cursor of a page gives the next items", arguments: Kind.allCases)
    func theCursorGivesTheNextPage(_ kind: Kind) async throws {
        let setup = try Setup()
        let whole = try await setup.page(kind, [("limit", Self.fileCount)]).page.items.map(\.id)
        let first = try await setup.page(kind, [("limit", Self.smallPage)]).page
        let cursor = try #require(first.nextCursor)

        let second = try await setup.page(kind, [("limit", Self.smallPage), ("cursor", cursor)]).page

        #expect(second.items.map(\.id) == Array(whole[Self.smallPage..<(Self.smallPage * 2)]))
    }

    @Test("a file that comes between two calls moves no item of the next page", arguments: Kind.allCases)
    func aNewFileMovesNoPage(_ kind: Kind) async throws {
        let setup = try Setup()
        let whole = try await setup.page(kind, [("limit", Self.fileCount)]).page.items.map(\.id)
        let first = try await setup.page(kind, [("limit", Self.smallPage)]).page
        let cursor = try #require(first.nextCursor)
        try setup.add(Self.newName)

        let second = try await setup.page(kind, [("limit", Self.smallPage), ("cursor", cursor)]).page

        #expect(second.items.map(\.id) == Array(whole[Self.smallPage..<(Self.smallPage * 2)]))
    }

    @Test(
        "a page that does not fit the budget gives the items that fit, and the cursor gives the first one cut",
        arguments: Kind.allCases)
    func aCutPageCursorGivesTheFirstCutItem(_ kind: Kind) async throws {
        let setup = try Setup()
        let whole = try await setup.page(kind, [("limit", Self.fileCount)])
        let ids = whole.page.items.map(\.id)

        let cut = try await setup.page(kind, [("limit", Self.fileCount)], budget: whole.text.utf16.count / 2).page
        let cursor = try #require(cut.nextCursor)
        let next = try await setup.page(kind, [("limit", Self.fileCount), ("cursor", cursor)]).page

        #expect(!cut.items.isEmpty && cut.items.count < Self.fileCount)
        #expect(cut.items.map(\.id) == Array(ids.prefix(cut.items.count)))
        #expect(next.items.first?.id == ids[cut.items.count])
    }
}
