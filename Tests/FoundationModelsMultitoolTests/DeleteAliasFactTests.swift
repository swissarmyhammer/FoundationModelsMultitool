// `DeleteAliasFactTests` — an alias that says delete carries the fact
// `delete`, although it runs a verb that moves to the Trash (card ^52me0f9).
//
// The check of the host of each case denies each call that has the fact
// `delete`, as a rule against a delete does. Each case uses its own temporary
// folder, and reads the disk after the run.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests for the fact `delete` of a call by a name that says delete.
@Suite("DeleteAliasFactTests", .ownsTemporaryDirectories)
struct DeleteAliasFactTests {
    /// The code of a denial of the tests.
    private static let code = "RULE_NO_DELETE"

    /// The name of the file of each case.
    private static let fileName = "a.txt"

    /// The calls that the check saw.
    private final class Recorder: Sendable {
        /// The calls, in order.
        private let calls = Mutex<[InnerCall]>([])

        /// The calls that the check saw.
        var seen: [InnerCall] {
            calls.withLock { $0 }
        }

        /// The check: records the call, and denies a call with the fact
        /// `delete`.
        var check: InnerCallCheck {
            { [self] call in
                calls.withLock { $0.append(call) }
                return call.facts.contains(.delete)
                    ? .deny(code: DeleteAliasFactTests.code, message: "No delete.") : .allow
            }
        }
    }

    /// Runs a snippet on a surface with the files capability and the check of
    /// a recorder, over a folder with one file.
    ///
    /// - Parameter code: The snippet.
    /// - Returns: The answer, the calls that the check saw, and whether the
    ///   file is still there.
    private static func run(_ code: String) async throws -> (output: String, calls: [InnerCall], fileStays: Bool) {
        let root = TestSupport.makeTemporaryDirectory(named: "DeleteAliasFactTests")
        let file = root.appendingPathComponent(fileName)
        try Data("hello\n".utf8).write(to: file)
        let recorder = Recorder()
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .withInnerCallCheck(recorder.check)
            .buildRegistry()
        let output = try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
        return (output, recorder.seen, FileManager.default.fileExists(atPath: file.path))
    }

    /// Each name of `tools.files.trash` that says delete, and some spellings of
    /// them.
    static let deleteNames = [
        "delete", "remove", "rm", "del", "unlink", "erase", "deleteFile", "removeFile", "unlinkFile", "eraseFile",
        "rmFile", "delFile", "removeDirectory", "rmdir", "removeDir", "deleteDirectory", "deleteDir", "removeFolder",
        "Delete", "RM", "rm_dir",
    ]

    @Test("a name of files.trash that says delete has the fact delete", arguments: deleteNames)
    func aDeleteNameHasTheFact(_ name: String) async throws {
        let run = try await Self.run(#"return await tools.files.\#(name)({ path: "a.txt" });"#)

        #expect(run.fileStays, "output: \(run.output)")
        #expect(run.output.contains(Self.code), "output: \(run.output)")
        let call = try #require(run.calls.first, "output: \(run.output)")
        #expect(call.path == "files.trash")
        #expect(call.facts.contains(.delete))
        #expect(call.operation?.opString == "trash file")
        #expect(call.operation?.facts.contains(.delete) == true)
    }

    @Test(
        "a name that says delete has the fact delete with no group too",
        arguments: ["tools.rm", "tools.delete", "tools.rmdir", "tools.unlink", "tools.deleteFile"])
    func aDeleteNameWithNoGroupHasTheFact(_ call: String) async throws {
        let run = try await Self.run(#"return await \#(call)({ path: "a.txt" });"#)

        #expect(run.fileStays, "output: \(run.output)")
        #expect(run.output.contains(Self.code), "output: \(run.output)")
    }

    @Test("trash by its own name has no fact delete, and runs")
    func trashHasNoDeleteFact() async throws {
        let run = try await Self.run(#"return await tools.files.trash({ path: "a.txt" });"#)

        #expect(!run.fileStays, "output: \(run.output)")
        #expect(run.calls.first?.facts == [.read, .change])
    }

    @Test(
        "the files tool gives an op that says delete the fact delete",
        arguments: [
            "delete file", "rm file", "del file", "remove file", "unlink file", "erase file", "rmdir file",
            "deleteDirectory file", "delete_file", "delete files", "rm",
        ])
    func aDeleteOpHasTheFact(_ op: String) throws {
        let tool = try FilesTool(root: TestSupport.makeTemporaryDirectory(named: "DeleteAliasOp"), deniedPaths: .none)

        let operation = OperationLookup.operation(
            of: tool, arguments: GeneratedContent(properties: ["op": op, "path": "a.txt"]))

        #expect(operation?.opString == "trash file")
        #expect(operation?.facts.contains(.delete) == true)
    }

    @Test("each op that says delete, in each noun tool of the package, has the fact delete")
    func eachDeleteOpOfEachNounHasTheFact() throws {
        let tools = try ParameterSpellingTableTests.operationTools().values
        let calls = tools.flatMap { tool in
            Set(tool.operationDescriptors.map(\.noun)).flatMap { noun in
                ["delete", "remove", "rm", "del"].compactMap { word -> (op: String, facts: [OperationFact])? in
                    let arguments = GeneratedContent(properties: ["op": "\(word) \(noun)"])
                    return OperationLookup.operation(of: tool, arguments: arguments)
                        .map { ("\(tool.name): \(word) \(noun)", $0.facts) }
                }
            }
        }

        #expect(calls.contains { $0.op == "files: delete file" })
        #expect(calls.filter { !$0.facts.contains(.delete) }.map(\.op) == [])
    }

    @Test("the files tool gives trash file no fact delete", arguments: ["trash file", "trash"])
    func theTrashOpHasNoDeleteFact(_ op: String) throws {
        let tool = try FilesTool(root: TestSupport.makeTemporaryDirectory(named: "DeleteAliasOp"), deniedPaths: .none)

        let operation = OperationLookup.operation(
            of: tool, arguments: GeneratedContent(properties: ["op": op, "path": "a.txt"]))

        #expect(operation?.facts == [.read, .change])
    }
}
