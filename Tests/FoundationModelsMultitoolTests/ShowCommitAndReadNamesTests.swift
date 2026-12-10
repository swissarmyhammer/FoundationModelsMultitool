// `ShowCommitAndReadNamesTests` — plain mistakes of a model that a `tools.*`
// call accepts ("Postel's rule": be liberal in what you accept). Git is a
// GraphQL group only, so the git cases of this suite went with the git verbs.
//
// SWE-bench run bench24-1023b, django__django-14999:
// 1. seq 23629: `tools.files.readFile({ path: "tox.ini" })`, and the other
//    usual names of `files.read`.
// 2. `tools.files.read("…", { offset: 300, limit: 110 })` named `tools.name`
//    in its error, and the hint then sent the model to `getRenameEdits`. The
//    path-and-options form now reads the range, with no hint text.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite(.ownsTemporaryDirectories) struct ShowCommitAndReadNamesTests {

    /// The name of the temporary directory of one test.
    private static let testDirectoryName = "ShowCommitAndReadNamesTests"

    // MARK: - files.read names and the path-and-options form

    /// Runs `code` on a surface with the files capability over a root that
    /// holds `tox.ini` and a 500-line `django/db/migrations/operations/models.py`.
    private static func runFiles(_ code: String) async throws -> String {
        let root = TestSupport.makeTemporaryDirectory(named: testDirectoryName)
        let files = [
            "tox.ini": "[tox]\nenvlist = py3\n",
            "django/db/migrations/operations/models.py": (1...500).map { "line \($0)" }.joined(separator: "\n") + "\n",
        ]
        for (path, content) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        let registry = try MultiTool.Builder(mode: .open).withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    /// The part of a read result the tests read.
    private struct ReadValue: Decodable {
        let lines: [String]
    }

    @Test("the snippet of seq 23629: readFile reads the file")
    func readFileReadsTheFile() async throws {
        let output = try await Self.runFiles(#"return await tools.files.readFile({ path: "tox.ini" });"#)

        let lines = try RunOutput.decoded(ReadValue.self, from: output).lines
        #expect(lines.first?.hasSuffix("[tox]") == true, "output was: \(output)")
    }

    @Test(
        "each usual name of files.read reads the file",
        arguments: ["readText", "cat", "open", "get", "view"])
    func eachNameOfReadReadsTheFile(name: String) async throws {
        let output = try await Self.runFiles(#"return await tools.files.\#(name)({ path: "tox.ini" });"#)

        let lines = try RunOutput.decoded(ReadValue.self, from: output).lines
        #expect(lines.first?.hasSuffix("[tox]") == true, "output was: \(output)")
    }

    @Test("the path-and-options snippet of django__django-14999 reads the range, with no hint text")
    func aPathAndOptionsReadTheRangeWithNoHint() async throws {
        let output = try await Self.runFiles(
            #"""
            return await tools.files.read("django/db/migrations/operations/models.py", { start: 300, end: 409 });
            """#)

        #expect(!output.contains("must be a JS object"), "output was: \(output)")
        #expect(!output.contains("tools.name"), "output was: \(output)")
        #expect(!output.contains("getRenameEdits"), "output was: \(output)")
        #expect(!output.contains("instead."), "output was: \(output)")
        let lines = try RunOutput.decoded(ReadValue.self, from: output).lines
        #expect(lines.count == 110, "output was: \(output)")
        #expect(lines.first?.hasSuffix("line 300") == true, "output was: \(output)")
    }
}
