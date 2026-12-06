// `FilesGraphSearchTests` — the behavioral suite of the search queries of the
// `files` GraphQL endpoint (D251 (i)): `glob` and `grep` do the work of the
// verbs of `tools.files` with the same names, over the same file context.
//
// Each case uses its own temporary session folder.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the `glob` and `grep` queries of ``FilesGraph``.
@Suite("FilesGraphSearchTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesGraphSearchTests {

    /// A session folder and its endpoint.
    typealias Setup = FilesGraphTests.Setup

    /// A session folder with two Swift files and one Markdown file.
    ///
    /// - Returns: The setup.
    private static func sourceTree() throws -> Setup {
        let setup = Setup()
        try setup.write("Sources/main.swift", text: "let answer = 42\n")
        try setup.write("Sources/util.swift", text: "func help() {}\n")
        try setup.write("README.md", text: "The answer is here.\n")
        return setup
    }

    // MARK: - glob

    @Test("glob gives the files whose path matches the pattern, as the glob verb does")
    func globGivesTheMatchingFiles() async throws {
        let result = try await Self.sourceTree().run(
            #"{ glob(pattern: "*.swift", path: "Sources") { pattern files total capped } }"#
        ).object("glob")

        #expect(
            Set(result["files"] as? [String] ?? []) == ["Sources/main.swift", "Sources/util.swift"]
                && result["total"] as? Int == 2 && result["capped"] as? Bool == false)
    }

    @Test("glob with a broad pattern and no path gives INVALID_FILE with the correction of the glob verb")
    func globWithABroadPatternIsInvalid() async throws {
        let reply = try await Self.sourceTree().run(#"{ glob(pattern: "*") { files } }"#)

        #expect(reply.codes == ["INVALID_FILE"])
    }

    @Test("glob with a path outside the session folder gives PATH_REFUSED")
    func globOutsideTheRootIsRefused() async throws {
        let reply = try await Self.sourceTree().run(#"{ glob(pattern: "*.swift", path: "/etc") { files } }"#)

        #expect(reply.codes == ["PATH_REFUSED"])
    }

    // MARK: - grep

    @Test("grep gives each matched line with its file and its 1-based line, as the grep verb does")
    func grepGivesTheMatchedLines() async throws {
        let result = try await Self.sourceTree().run(
            #"{ grep(pattern: "answer", contextLines: 0) { matches { file line text isMatch } matchCount fileCount } }"#
        ).object("grep")
        let matches = (result["matches"] as? [[String: Any]] ?? []).map { match in
            [match["file"] as? String, (match["line"] as? Int).map(String.init), match["text"] as? String]
        }

        #expect(
            Set(matches)
                == [["README.md", "1", "The answer is here."], ["Sources/main.swift", "1", "let answer = 42"]])
    }

    @Test("grep in the filesWithMatches mode gives only the files")
    func grepGivesTheFilesWithMatches() async throws {
        let result = try await Self.sourceTree().run(
            #"{ grep(pattern: "answer", glob: "*.swift", outputMode: "filesWithMatches") { files matches { file } } }"#
        ).object("grep")

        #expect(result["files"] as? [String] == ["Sources/main.swift"] && result["matches"] is NSNull)
    }

    @Test("grep takes query, an alias of pattern in the grep verb, for pattern")
    func grepTakesThePatternAliasOfTheVerb() async throws {
        let reply = try await Self.sourceTree().run(#"{ grep(query: "help") { fileCount } }"#)

        #expect(try reply.object("grep")["fileCount"] as? Int == 1)
    }

    @Test("grep with a pattern that is not a regular expression gives INVALID_FILE")
    func grepWithABadPatternIsInvalid() async throws {
        let reply = try await Self.sourceTree().run(#"{ grep(pattern: "(unclosed") { matchCount } }"#)

        #expect(reply.codes == ["INVALID_FILE"])
    }

    @Test("an external client can search: glob and grep are queries")
    func anExternalClientCanSearch() async throws {
        let reply = try await Self.sourceTree().run(#"{ grep(pattern: "help") { fileCount } }"#, viewer: .external())

        #expect(reply.codes.isEmpty)
    }
}
