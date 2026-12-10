// `EmptyListResultTests` — a list-shaped result with no match reads as an
// empty list, and each match answers the field names of the other search
// verb ("Postel's rule": be liberal in what you accept).
//
// SWE-bench run bench24-1023b, django__django-14608 (seq 15808): `files.grep`
// on a file with no match answered `matches: null`, thus `r2.matches.map(...)`
// threw "null is not an object" and the good `grepCode` call was lost too.
// `files.grep` is now a name of `files.search`, whose page holds `items`;
// `grepCode` is a field of the GraphQL group `code`, thus the snippet here
// keeps only the files call.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("EmptyListResultTests")
struct EmptyListResultTests {

    /// The snippet of the run; the run elided the first mapper, which here
    /// reads the same names as the second.
    private static func snippet(path: String) -> String {
        """
        const r2 = await tools.files.grep({ pattern: "ErrorList|non_form_errors", path: "\(path)", maxResults: 30 });
        return { r2: r2.items.map(m=>({f:m.file, l:m.line, t:m.text})) };
        """
    }

    /// The answer of the snippet when the search finds no line: an empty
    /// list carries nothing of the call, thus the notice of `runCode`
    /// follows it.
    private static let emptyAnswer = #"{"r2":[]}"#

    /// Runs `code` with the files group over a root that holds a
    /// `docs/ref/forms.txt` with no match.
    private static func run(_ code: String) async throws -> String {
        let root = TestRunFolder.temporary.appendingPathComponent(UUID().uuidString)
        let url = root.appendingPathComponent("docs/ref/forms.txt")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("Forms\n=====\n".utf8).write(to: url)
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    @Test("the snippet of the run, on a file with no match, gives r2: []")
    func noMatchGivesAnEmptyList() async throws {
        let output = try await Self.run(Self.snippet(path: "docs/ref/forms.txt"))
        #expect(output.hasPrefix(Self.emptyAnswer), "output was: \(output)")
    }

    @Test("the snippet of the run, on a path that is not there, gives r2: []")
    func aMissingPathGivesAnEmptyList() async throws {
        let output = try await Self.run(Self.snippet(path: "docs/ref/nothere.txt"))
        #expect(output.hasPrefix(Self.emptyAnswer), "output was: \(output)")
    }

    @Test("a missing path still says why, beside the empty list")
    func aMissingPathKeepsItsCorrection() async throws {
        let output = try await Self.run(
            #"const r = await tools.files.grep({ pattern: "x", path: "nothere.txt" }); return { n: r.items.length, c: r.correction };"#)

        #expect(output.contains(#""n":0"#) || output.contains(#""n" : 0"#), "output was: \(output)")
        #expect(output.contains("nothere"), "output was: \(output)")
    }

    @Test("a files.grep match answers the other names of its file and its line")
    func aGrepMatchAnswersOtherNames() async throws {
        let output = try await Self.run(
            #"const r = await tools.files.grep({ pattern: "Forms", path: "docs" }); const m = r.items[0]; return [m.filePath, m.path, String(m.startLine), String(m.lineNumber)];"#)

        #expect(
            try RunOutput.decoded([String].self, from: output) == ["docs/ref/forms.txt", "docs/ref/forms.txt", "1", "1"],
            "output was: \(output)")
    }
}
