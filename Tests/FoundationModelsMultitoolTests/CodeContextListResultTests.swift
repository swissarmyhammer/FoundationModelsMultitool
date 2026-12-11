// `CodeContextListResultTests` — the result of each list-shaped verb of the
// `code` tool also acts as its list ("Postel's rule": be liberal in what you
// accept).
//
// SWE-bench run bench24-1023b, django__django-14752 (seq 19079):
// `refs.map(...)` on a `grepCode` result threw "refs.map is not a function".
// `grepCode` is now a field of the GraphQL group `code`; the snippet verbs of
// the `code` tool, `search` and `searchSymbols`, answer a page whose list is
// `items`.

import Foundation
import FoundationModels
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The arguments of the stand-in verbs.
@Generable
struct ListResultArguments {
    @Guide(description: "The query.")
    var query: String
}

/// The result of the stand-in `search`: a page of matches.
@Generable
struct ListResultMatches {
    @Guide(description: "The matches.")
    var items: [RepairMatch]
}

/// A stand-in for `code.search` that answers one match of its query.
struct ListResultSearchTool: Tool {
    let name = "search"
    let description = "Searches the indexed code."
    func call(arguments: ListResultArguments) async throws -> ListResultMatches {
        ListResultMatches(items: [RepairMatch(filePath: "tests/x.py", startLine: 1, text: arguments.query)])
    }
}

/// A 1-based position, as a `range` of the `code` tool carries it since
/// FoundationModelsCodeContext 223732b.
@Generable
struct ListResultPosition {
    @Guide(description: "The 1-based line.")
    var line: Int
    @Guide(description: "The 1-based character.")
    var character: Int
}

/// An LSP range.
@Generable
struct ListResultRange {
    @Guide(description: "The start.")
    var start: ListResultPosition
    @Guide(description: "The end.")
    var end: ListResultPosition
}

/// One location of a stand-in verb that answers an LSP range.
@Generable
struct ListResultRangedLocation {
    @Guide(description: "The file.")
    var filePath: String
    @Guide(description: "The range.")
    var range: ListResultRange
}

/// The result of the stand-in `searchSymbols`: a page of symbols that carry
/// only a range.
@Generable
struct ListResultRangedSymbols {
    @Guide(description: "The symbols.")
    var items: [ListResultRangedLocation]
}

/// A stand-in for `code.searchSymbols` whose items carry only a range.
struct ListResultRangedSymbolsTool: Tool {
    let name = "searchSymbols"
    let description = "Searches the symbols."
    func call(arguments: ListResultArguments) async throws -> ListResultRangedSymbols {
        let range = ListResultRange(
            start: ListResultPosition(line: 42, character: 5), end: ListResultPosition(line: 48, character: 1))
        return ListResultRangedSymbols(items: [ListResultRangedLocation(filePath: "d.py", range: range)])
    }
}

@Suite("CodeContextListResultTests")
struct CodeContextListResultTests {

    /// The snippet of the run, with the verb of today.
    private static let refsSnippet = """
        const file = await tools.files.read({ path: "django/contrib/admin/views/autocomplete.py", start: 88, end: 127 });
        const refs = await tools.code.search({ query: "AutocompleteJsonView" });
        return { file: file.lines, refs: refs.map(r => ({ file: r.filePath, line: r.line, text: r.text })) };
        """

    private struct Ref: Decodable, Equatable {
        let file: String
        let line: Int
        let text: String
    }

    private struct Answer: Decodable {
        let file: [String]
        let refs: [Ref]
    }

    /// Runs `code` with the files group over a root that holds the file of
    /// the run, beside the stand-in `code` verbs.
    private static func run(_ code: String) async throws -> String {
        let root = TestRunFolder.temporary.appendingPathComponent(UUID().uuidString)
        let url = root.appendingPathComponent("django/contrib/admin/views/autocomplete.py")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = (1...100).map { "line \($0)" }.joined(separator: "\n") + "\n"
        try Data(text.utf8).write(to: url)
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .addGroup(named: "code", [ListResultSearchTool(), ListResultRangedSymbolsTool()] as [any Tool])
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    @Test("the snippet of the run: a code.search result maps as its matches")
    func searchMapsAsItsMatches() async throws {
        let output = try await Self.run(Self.refsSnippet)
        let answer = try RunOutput.decoded(Answer.self, from: output)

        #expect(answer.refs == [Ref(file: "tests/x.py", line: 1, text: "AutocompleteJsonView")], "output was: \(output)")
        #expect(answer.file.count == 13, "output was: \(output)")
    }

    @Test("an item with only a range answers line, startLine, and endLine in the 1-based lines of files.read")
    func aRangeAnswersItsLines() async throws {
        // Every line of the code tool is 1-based since
        // FoundationModelsCodeContext 223732b, the same as files.search and
        // files.read, thus the range's lines pass through as they are: no +1
        // and no -1.
        let output = try await Self.run(
            #"const r = await tools.code.searchSymbols({ query: "X" }); return r.map((i) => [i.line, i.startLine, i.endLine]);"#)

        #expect(try RunOutput.decoded([[Int]].self, from: output) == [[42, 42, 48]], "output was: \(output)")
    }
}
