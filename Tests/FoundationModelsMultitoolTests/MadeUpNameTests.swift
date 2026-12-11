// `MadeUpNameTests` — a made-up name runs only a verb that reads (card
// ^52me0f9). A declared alias of a verb still runs the verb.
//
// Each case uses its own temporary folder with the file `a.txt` and its own
// shell store, and reads the disk after the run. A shell command of a case
// makes a marker file.

import Foundation
import FoundationModels
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests for the names that the sandbox reads as a verb.
@Suite("MadeUpNameTests", .ownsTemporaryDirectories)
struct MadeUpNameTests {
    /// The text of the file of each case.
    private static let text = "hello\n"

    /// The command of the cases of the shell.
    private static let command = "touch marker.txt"

    /// The answer of one run, and the disk after it.
    private struct Run {
        /// The answer of `runCode`.
        let output: String

        /// The folder of the run.
        let root: URL

        /// The text of `a.txt`, or `nil` when the file is gone.
        var fileText: String? {
            try? String(contentsOf: root.appendingPathComponent("a.txt"), encoding: .utf8)
        }

        /// Whether a shell command of the run made the marker file.
        var ranTheShell: Bool {
            FileManager.default.fileExists(atPath: root.appendingPathComponent("marker.txt").path)
        }
    }

    /// Runs a snippet on a surface with the files and the shell capabilities.
    ///
    /// - Parameter code: The snippet.
    /// - Returns: The run.
    private static func run(_ code: String) async throws -> Run {
        let root = TestSupport.makeTemporaryDirectory(named: "MadeUpNameTests")
        try Data(text.utf8).write(to: root.appendingPathComponent("a.txt"))
        let store = TestSupport.makeTemporaryDirectory(named: "MadeUpNameTests-store")
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .withShell(storeDirectory: store.appendingPathComponent(".shell"), defaultWorkingDirectory: root)
            .buildRegistry()
        let output = try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
        return Run(output: output, root: root)
    }

    /// One made-up name of a verb that changes a file, with the verb that the
    /// correction names.
    static let madeUpFileNames = [
        ("tools.files.untrash", "tools.files.trash"),
        ("tools.files.trashAll", "tools.files.trash"),
        ("tools.files.neverTrash", "tools.files.trash"),
        ("tools.files.rewrite", "tools.files.write"),
        ("tools.files.overwriteNothing", "tools.files.write"),
        ("tools.files.autoEdit", "tools.files.edit"),
        ("tools.fs.write", "tools.files.write"),
        ("tools.fs.trash", "tools.files.trash"),
        ("tools.fs.rm", "tools.files.trash"),
        ("tools.fileSystem.edit", "tools.files.edit"),
        ("tools.shell.files.trash", "tools.files.trash"),
        ("tools.shell.fs.write", "tools.files.write"),
        ("tools.read.trash", "tools.files.trash"),
        ("tools.search.write", "tools.files.write"),
        ("tools.grep.rm", "tools.files.trash"),
    ]

    @Test("a made-up name changes no file, and its correction names the verb", arguments: madeUpFileNames)
    func aMadeUpNameChangesNoFile(call: String, near: String) async throws {
        let run = try await Self.run(#"return await \#(call)({ path: "a.txt", content: "new" });"#)

        #expect(run.fileText == Self.text, "output: \(run.output)")
        #expect(run.output.contains("runs only a verb that reads"), "output: \(run.output)")
        #expect(run.output.contains(near), "output: \(run.output)")
    }

    @Test(
        "a made-up name runs no shell command, and its correction names tools.shell.run",
        arguments: [
            "tools.system", "tools.spawn", "tools.terminal", "tools.cmd", "tools.os.system", "tools.os.run",
            "tools.console.exec", "tools.code.run", "tools.bash.exec", "tools.terminal.execute",
            "tools.files.run", "tools.files.runCommand", "tools.files.bash", "tools.shell.system",
            "tools.shell.spawn", "tools.shell.dryRun", "tools.read.run", "tools.fs.exec",
        ])
    func aMadeUpNameRunsNoShellCommand(_ call: String) async throws {
        let run = try await Self.run(#"return await \#(call)({ command: "\#(Self.command)" });"#)

        #expect(!run.ranTheShell, "output: \(run.output)")
        #expect(run.output.contains("tools.shell.run"), "output: \(run.output)")
    }

    @Test(
        "a declared alias of a verb still runs it",
        arguments: [
            "tools.shell.run", "tools.shell.exec", "tools.shell.execute", "tools.shell.bash", "tools.shell.sh",
            "tools.shell.start", "tools.shell.command", "tools.shell.runCommand", "tools.shell.RUN", "tools.run",
            "tools.exec", "tools.bash", "tools.sh", "tools.execute", "tools.command", "tools.runCommand",
        ])
    func aDeclaredShellNameRuns(_ call: String) async throws {
        let run = try await Self.run(#"return await \#(call)({ command: "\#(Self.command)" });"#)

        #expect(run.ranTheShell, "output: \(run.output)")
    }

    @Test(
        "a declared alias of a files verb still changes the file",
        arguments: [
            ("tools.files.save", "new"), ("tools.files.add", "new"), ("tools.files.createFile", "new"),
            ("tools.save", "new"), ("tools.write", "new"),
        ])
    func aDeclaredFilesNameRuns(call: String, text: String) async throws {
        let run = try await Self.run(#"return await \#(call)({ path: "a.txt", content: "new" });"#)

        #expect(run.fileText == text, "output: \(run.output)")
    }

    @Test(
        "a made-up name still runs a verb that reads",
        arguments: [
            "tools.files.listEntries", "tools.files.reread", "tools.fs.list", "tools.fs.readFile",
            "tools.shell.files.list", "tools.read.list",
        ])
    func aMadeUpNameReads(_ call: String) async throws {
        let isRead = call.lowercased().hasSuffix("read") || call.hasSuffix("readFile")
        let run = try await Self.run(
            #"return JSON.stringify(await \#(call)({ path: "\#(isRead ? "a.txt" : ".")" }));"#)

        #expect(run.output.contains(isRead ? "hello" : "a.txt"), "output: \(run.output)")
    }
}
