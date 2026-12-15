// `ShellRunReadsOutputTests` — a `shell.run` call that names the output of an
// earlier command, and no command, reads that output (default24b
// django__django-14155: `tools.shell.run({ op: "read", commandID, start: 1,
// end: 60 })` failed the whole snippet on the missing `command`).

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("shell.run with a commandID and no command reads the output", .ownsTemporaryDirectories)
struct ShellRunReadsOutputTests {
    /// A command that prints `line 1` to `line 100`.
    private static let hundredLines = #"i=1; while [ $i -le 100 ]; do echo \"line $i\"; i=$((i+1)); done"#

    /// Runs a snippet with the shell capability in a new root folder.
    ///
    /// - Parameter code: The snippet.
    /// - Returns: The answer of `runCode`.
    private static func run(_ code: String) async throws -> String {
        let root = TestSupport.makeTemporaryDirectory(named: "ShellRunReadsOutputTests")
        let registry = try MultiTool.Builder(mode: .open)
            .withShell(storeDirectory: root.appendingPathComponent(".shell"), defaultWorkingDirectory: root)
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    /// The snippet that runs the command, then calls `shell.run` with the arguments of a read.
    ///
    /// - Parameter readArguments: The JavaScript source of the members of the read call after `commandID`.
    /// - Returns: The snippet, which returns the result of the read call.
    private static func snippet(readArguments: String) -> String {
        "const first = await tools.shell.run({ command: \"\(hundredLines)\" }); "
            + "const r = await tools.shell.run({ commandID: first.commandID\(readArguments) }); return r;"
    }

    @Test("django-14155: op read, commandID, start and end read those lines of the output, with a note")
    func runWithCommandIDReadsTheLines() async throws {
        let output = try await Self.run(Self.snippet(readArguments: #", op: "read", start: 1, end: 60"#))

        #expect(!output.contains("missing its required argument"), "output was: \(output)")
        #expect(output.contains("line 1"), "output was: \(output)")
        #expect(output.contains("line 60"), "output was: \(output)")
        #expect(!output.contains("line 61"), "output was: \(output)")
        #expect(output.contains("shell.read"), "output was: \(output)")
    }

    @Test("from and to read as start and end")
    func fromAndToReadAsStartAndEnd() async throws {
        let output = try await Self.run(Self.snippet(readArguments: ", from: 5, to: 6"))

        #expect(output.contains("line 5"), "output was: \(output)")
        #expect(output.contains("line 6"), "output was: \(output)")
        #expect(!output.contains("line 7\""), "output was: \(output)")
        #expect(!output.contains("line 4\""), "output was: \(output)")
    }

    @Test("offset and limit read from the line after the offset, as many lines as the limit")
    func offsetAndLimitReadAWindow() async throws {
        let output = try await Self.run(Self.snippet(readArguments: ", offset: 10, limit: 2"))

        #expect(output.contains("line 11"), "output was: \(output)")
        #expect(output.contains("line 12"), "output was: \(output)")
        #expect(!output.contains("line 13\""), "output was: \(output)")
        #expect(!output.contains("line 10\""), "output was: \(output)")
    }

    @Test("a shell.run call with a command and a commandID still runs the command")
    func runWithACommandStillRuns() async throws {
        let output = try await Self.run(
            #"const r = await tools.shell.run({ command: "echo ran", commandID: "x" }); return r.text;"#)

        #expect(output.contains("ran"), "output was: \(output)")
    }
}
