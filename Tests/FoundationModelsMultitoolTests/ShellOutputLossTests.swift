import Foundation
import FoundationModels
import FoundationModelsExtras
import TelemetryTestSupport
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The tests of a write of the output that fails, as on a full disk.
///
/// The end of a command and the loss of a part of its output are two facts.
/// Each reader of the output tells the loss, and no loss hides the end.
///
/// Each command stores one line and then waits on a gate. The test makes the
/// next write fail and opens the gate, thus the order is fixed and no test
/// waits for a time.
@Suite("A lost part of the output of a command", .ownsTemporaryDirectories)
struct ShellOutputLossTests {

    /// The field of each answer that tells the loss.
    private static let lossField = Execute.lossField

    /// The budget of the report that is cut, in UTF-16 units.
    private static let cutBudget = 1_000

    /// A command that prints one line that is longer than ``cutBudget``.
    private static let longLine = "head -c 5000 /dev/zero | tr '\\0' x; echo"

    /// What one run of the verb gave.
    private struct Run {
        /// The capability with its verbs.
        let capability: ShellCapability
        /// The verb that ran the command.
        let execute: Execute
        /// The live view of the host.
        let live: ShellOutputChunkStream
        /// The report.
        let report: String
        /// The record of the command.
        let record: CommandRecord

        /// The store of the run.
        var state: ShellState { execute.runner.state }

        /// The value that a snippet gets.
        func snippetFields() async -> [String: InterpreterValue] {
            guard case .object(let fields) = await execute.snippetValue(ofOutput: report) else { return [:] }
            return fields
        }
    }

    /// Runs a command through the verb, and makes its output fail at a gate.
    ///
    /// - Parameters:
    ///   - command: What the command does after the gate.
    ///   - first: What the command does before the gate. It must print a line.
    ///   - isIndex: `true` when the write of the index must fail, and `false`
    ///     for the write of the standard output.
    ///   - budget: The budget of the call, or `nil` for none.
    ///   - clock: The clock of the time limit.
    ///   - timeout: The time limit in seconds, or `nil` for none.
    ///   - stop: Stops the command after the gate. It gets the live view, the
    ///     runner and the completion token. The default does nothing.
    /// - Returns: What the run gave.
    private static func run(
        _ command: String, first: String = "echo first", ofIndex isIndex: Bool, budget: ModelTextBudget? = nil,
        clock: GatedClock = GatedClock(), timeout: Int? = nil,
        stop: @escaping @Sendable (ShellOutputChunkStream, ShellRunner, String) async throws -> Void = { _, _, _ in }
    ) async throws -> Run {
        let directory = TestSupport.makeTemporaryDirectory(named: "ShellOutputLossTests")
        let state = try ShellState(preferredDirectory: directory.appendingPathComponent(".shell"))
        let live = ShellOutputChunkStream()
        var runner = ShellRunner(state: state, registry: ProcessRegistry(), clock: clock)
        runner.outputChunkStream = live
        let verb = Execute(runner: runner)
        let gate = try ShellCommandGate()
        let line = "\(first); \(gate.waitCommand); \(command)"

        async let report = withModelTextBudget(budget) {
            try await verb.call(arguments: ExecuteArguments(command: line, timeout: timeout))
        }
        let token = try #require(await state.waitForCommand(holding: gate.waitCommand))
        await state.waitForStoredLines(commandID: token, atLeast: 1)
        let pid = try #require(await state.runningProcess(commandID: token))
        try #require(await state.record(commandID: token)).output.failWrites(ofIndex: isIndex)
        try #require(try await gate.release(whileAlive: pid) == .reached)
        try await stop(live, runner, token)
        return try await Run(
            capability: ShellCapability(runner: runner), execute: verb, live: live, report: report,
            record: #require(await state.record(commandID: token)))
    }

    /// Waits until the live view has `text`. The runner gives a chunk to the
    /// live view after the write to the files.
    private static func wait(for text: String, on live: ShellOutputChunkStream) async throws {
        var arrived = ""
        for await event in live {
            if case .output(_, let bytes) = event.kind { arrived += String(decoding: bytes, as: UTF8.self) }
            if arrived.contains(text) { return }
        }
        Issue.record("the output ended before \(text) came")
    }

    // MARK: - Each reader tells the loss

    /// The table of the readers. Each verb of the capability must have an
    /// entry, thus a new verb that does not tell the loss fails this test.
    ///
    /// `isIndex` selects what fails. A failed write of the standard output loses
    /// bytes. A failed write of the index loses only the place of a line, thus
    /// the raw bytes of the host are complete.
    @Test("each reader of the output tells that a part is lost", arguments: [false, true])
    func eachReaderTellsTheLoss(ofIndex isIndex: Bool) async throws {
        let run = try await Self.run("printf lost", ofIndex: isIndex)
        let id = run.record.id
        let readers: [String: () async throws -> String] = [
            "execute": { run.report },
            "getLines": {
                try await GetLines(state: run.state).call(arguments: GetLinesArguments(commandID: id))
                    .generatedContent.jsonString
            },
            "grepHistory": {
                try await GrepHistory(state: run.state).call(arguments: GrepHistoryArguments(pattern: "lost"))
                    .generatedContent.jsonString
            },
        ]

        #expect(Set(readers.keys) == Set(run.capability.tools.map(\.name)), "a verb has no entry in the table")
        // The answer of `runCode` reads the loss through this protocol.
        #expect(run.capability.tools.allSatisfy { $0 is any OutputLossTelling })
        for (name, read) in readers {
            let text = try await read()
            #expect(text.contains("\"\(Self.lossField)\""), "\(name) gave: \(text)")
            #expect(text.contains("could not be written"), "\(name) gave: \(text)")
        }

        guard case .string(let note)? = await run.snippetFields()[Self.lossField] else {
            Issue.record("a snippet does not see the loss")
            return
        }
        #expect(note.contains("could not be written"))

        let snapshot = try #require(run.live.snapshot(for: id))
        let info = try #require(run.live.outputInfo(for: id))
        #expect(snapshot.stdout.truncated == !isIndex)
        #expect(info.truncated == !isIndex)
        let loss = try #require(run.record.output.loss)
        #expect(snapshot.outputLoss == loss && info.outputLoss == loss)
        #expect(note == loss.note)
        #expect(String(decoding: snapshot.stdout.bytes, as: UTF8.self) == (isIndex ? "first\nlost" : "first\n"))
    }

    /// A command with no loss has no field, thus a script can test the field.
    @Test("a command with no loss has no field for it")
    func noLossHasNoField() async throws {
        let directory = TestSupport.makeTemporaryDirectory(named: "ShellOutputLossTests")
        let state = try ShellState(preferredDirectory: directory.appendingPathComponent(".shell"))
        let report = try await Execute(runner: ShellRunner(state: state)).call(
            arguments: ExecuteArguments(command: "echo whole"))

        #expect(!report.contains(Self.lossField))
        let found = try await GrepHistory(state: state).call(arguments: GrepHistoryArguments(pattern: "absent"))
        #expect(!found.generatedContent.jsonString.contains(Self.lossField))
    }

    /// The cut takes the end of the JSON text, where `outputNote` and `status`
    /// are.
    @Test("a report that the budget cuts keeps the loss")
    func aCutReportKeepsTheLoss() async throws {
        let run = try await Self.run(
            "printf lost", first: Self.longLine, ofIndex: true, budget: .units(Self.cutBudget))

        let shown = try #require(shownPart(of: run.report), "the report was: \(run.report)")
        #expect(shown.contains("could not be written"), "the report was: \(run.report)")
        #expect(!shown.contains("\"status\""), "the cut must lose the end of the report")
    }

    // MARK: - A part that the store does not keep as lines

    /// The cap of the stored output of ``cutCapability(size:)``, in bytes.
    private static let smallCap = 14

    /// Makes a capability whose store keeps only `size` bytes of a command.
    private static func cutCapability(size: Int = smallCap) throws -> (ShellCapability, ShellRunner) {
        let directory = TestSupport.makeTemporaryDirectory(named: "ShellOutputLossTests")
        let state = try ShellState(preferredDirectory: directory.appendingPathComponent(".shell"))
        var runner = ShellRunner(state: state, registry: ProcessRegistry())
        runner.maxOutputSize = size
        runner.defaultWorkingDirectory = directory.path
        return (ShellCapability(runner: runner), runner)
    }

    /// The search gives no match, and the line that it looks for was printed.
    @Test(
        "a verb tells the part that is not in the lines, and the status stays completed",
        arguments: [
            ("printf 'line1\\nline2\\nline3\\n'", "limit of 14 bytes"),
            ("printf 'a\\n\\000\\nline3\\n'", "binary content"),
        ])
    func eachVerbTellsAPartWithNoLines(command: String, cause: String) async throws {
        let (_, runner) = try Self.cutCapability()
        let report = try await Execute(runner: runner).call(arguments: ExecuteArguments(command: command))
        let record = try #require(await runner.state.listCommands().first)
        let lines = try await GetLines(state: runner.state).call(arguments: GetLinesArguments(commandID: record.id))
        let found = try await GrepHistory(state: runner.state).call(arguments: GrepHistoryArguments(pattern: "line3"))

        #expect(record.status == .completed && record.exitCode == 0)
        #expect(found.total == 0)
        #expect(report.contains("\"\(Self.lossField)\"") && report.contains(cause), "the report was: \(report)")
        for note in [lines.incompleteOutput, found.incompleteOutput] {
            #expect(note?.contains(cause) == true, "the note was: \(note ?? "none")")
        }
    }

    // MARK: - A snippet that returns only a text

    /// Each way a snippet gives the output of a command and leaves the field of
    /// the loss out. The command `C` prints more than ``smallCap`` bytes.
    private static let snippets: [String] = [
        "const r = await tools.shell.execute({ command: C }); return r.stdout;",
        "const r = await tools.shell.execute({ command: C }); return r.text;",
        "const r = await tools.shell.execute({ command: C }); return r.output.filter((l) => /line3/.test(l)).length;",
        "const r = await tools.shell.execute({ command: C }); console.log(r.stdout);",
        "const r = await tools.shell.execute({ command: C }); throw new Error(r.stdout);",
        "const r = await tools.shell.run({ command: C }); return r.stdout;",
        "const r = await tools.bash({ command: C }); return r.stdout;",
        "const r = await tools.console.exec({ command: C }); return r.stdout;",
        "tools.shell.execute({ command: C }); return 1;",
        "return await tools.runCode('const r = await tools.shell.execute({ command: ' + JSON.stringify(C) + ' }); return r.text;');",
        "const r = await tools.shell.execute({ command: C }); "
            + "return (await tools.shell.getLines({ commandID: r.commandID })).lines.join();",
        "await tools.shell.execute({ command: C }); return (await tools.shell.grepHistory({ pattern: 'line3' })).total;",
        // Python: a value before the cut, a value line that the cut divides, no
        // value line, and a failure.
        "import atexit\natexit.register(lambda: print('x' * 500))\nreturn 1",
        "import os\nreturn 'x' * 500",
        "import os\nprint('x' * 500)\nreturn 1",
        "import os\nprint('x' * 500)\nraise ValueError('boom')",
    ]

    @Test("the answer of runCode tells the loss, also when the snippet returns only a text", arguments: snippets)
    func theAnswerOfASnippetTellsTheLoss(snippet: String) async throws {
        let isPython = snippet.hasPrefix("import")
        // The line with the value of the Python program is shorter than 60 bytes.
        let (capability, _) = try Self.cutCapability(size: isPython ? 60 : Self.smallCap)
        let tool = MultiTool(registry: try MultiTool.Builder(mode: .open).withCapability(capability).buildRegistry())
        let code = isPython ? snippet : "const C = \"printf 'line1\\\\nline2\\\\nline3\\\\n'\"; " + snippet

        let answer = try await tool.call(arguments: RunCodeArguments(code: code))

        #expect(answer.contains("is longer than the limit of"), "the answer was: \(answer)")
        #expect(answer.contains(PythonSnippet.note) == isPython, "the answer was: \(answer)")
        // Only the snippet that throws has a JavaScript error.
        #expect(answer.contains("The snippet failed") == snippet.contains("throw new"), "the answer was: \(answer)")
    }

    @Test("a Python snippet whose first write fails tells the loss, with no stored line")
    func aPythonSnippetWithNoStoredLineTellsTheLoss() async throws {
        let (capability, runner) = try Self.cutCapability(size: ShellRunner.defaultMaxOutputSize)
        let tool = MultiTool(registry: try MultiTool.Builder(mode: .open).withCapability(capability).buildRegistry())
        let gate = try ShellCommandGate()
        // The encoded command has no word that looks like JavaScript.
        let wait = Data(gate.waitCommand.utf8).base64EncodedString()
        let code = """
            import base64, subprocess
            subprocess.run(base64.b64decode('\(wait)'), shell=True)
            return 'lost'
            """

        async let answer = tool.call(arguments: RunCodeArguments(code: code))
        let token = try #require(await runner.state.waitForCommand(holding: "base64 --decode"))
        let pid = try #require(await runner.state.groupToCancel(commandID: token)).pid
        try #require(await runner.state.record(commandID: token)).output.failWrites()
        try #require(try await gate.release(whileAlive: pid) == .reached)

        let text = try await answer
        #expect(text.contains("could not be written"), "the answer was: \(text)")
        #expect(text.hasSuffix(PythonSnippet.note), "the answer was: \(text)")
        #expect(try await runner.state.getLines(commandID: token).isEmpty)
    }

    @Test("a snippet with no loss has no note about one")
    func aSnippetWithNoLossHasNoNote() async throws {
        let (capability, _) = try Self.cutCapability()
        let tool = MultiTool(registry: try MultiTool.Builder(mode: .open).withCapability(capability).buildRegistry())
        let answer = try await tool.call(
            arguments: RunCodeArguments(code: "return (await tools.shell.execute({ command: 'echo whole' })).stdout;"))

        #expect(answer == "\"whole\"")
    }

    /// `status(token)` and `cancel(token)` give the report of a command as a
    /// text, and a snippet can take only the lines of it.
    @Test("the report in the status of an ended run tells the loss")
    func theStatusOfARunTellsTheLoss() throws {
        func notice(token: String) -> String? {
            let record = OutputLossRecord()
            let report = #"{"commandID":"run","incompleteOutput":"cut","output":[]}"#
            let status = InterpreterValue.object(["completionToken": .string(token), "detail": .string(report)])
            #expect(record.recordingReport(in: status) == status)
            return record.notice
        }

        #expect(notice(token: "run")?.contains("Command run: cut") == true)
        #expect(notice(token: "other") == nil, "the detail is not the report of this run")
    }

    /// The files of the first command are removed, thus its whole output does
    /// not read, and the snippet returns only a text.
    @Test("the answer of runCode tells the commands that a search left out")
    func theAnswerTellsTheCommandsThatASearchLeftOut() async throws {
        let (capability, runner) = try Self.cutCapability()
        let tool = MultiTool(registry: try MultiTool.Builder(mode: .open).withCapability(capability).buildRegistry())
        _ = try await Execute(runner: runner).call(arguments: ExecuteArguments(command: "echo hi"))
        let record = try #require(await runner.state.listCommands().first)
        try FileManager.default.removeItem(at: record.output.folder)

        let answer = try await tool.call(
            arguments: RunCodeArguments(code: "return (await tools.shell.grepHistory({ pattern: 'hi' })).total;"))

        #expect(answer.contains("left them out: \(record.id)"), "the answer was: \(answer)")
    }

    // MARK: - No loss hides the end

    /// The text of the loss in the report of a run.
    private static func loss(of run: Run) async -> String {
        guard case .string(let note)? = await Execute.reportFields(of: run.record.id, in: run.state)[lossField] else {
            return ""
        }
        return note
    }

    /// Waits until the last text arrived, opens the clock of the limit, and the
    /// index write at the end fails.
    @Test("a time limit stays a time limit, and the loss comes in addition")
    func aTimeLimitStays() async throws {
        let clock = GatedClock()
        let closed = try ShellCommandGate()
        let run = try await Self.run(
            "printf part; \(closed.waitCommand)", ofIndex: true, clock: clock, timeout: 60
        ) { live, _, _ in
            try await Self.wait(for: "part", on: live)
            clock.open()
        }

        #expect(run.record.status == .timedOut)
        #expect(await Execute.outcome(of: run.record.id, in: run.state) == .timedOut)
        let loss = await Self.loss(of: run)
        #expect(loss.contains("is lost") && !loss.contains("was stopped"), "the loss was: \(loss)")
    }

    @Test("a cancel stays a cancel, and the loss comes in addition")
    func aCancelStays() async throws {
        let closed = try ShellCommandGate()
        let run = try await Self.run("printf part; \(closed.waitCommand)", ofIndex: true) { live, runner, token in
            try await Self.wait(for: "part", on: live)
            _ = await runner.canceler(completionToken: token)()
        }

        #expect(run.record.status == .killed)
        #expect(await Execute.outcome(of: run.record.id, in: run.state) == .stopped)
        let loss = await Self.loss(of: run)
        #expect(loss.contains("is lost") && !loss.contains("was stopped"), "the loss was: \(loss)")
    }

    /// `KILL` is also the signal of the runner, thus the signal alone does not
    /// tell the cause.
    @Test("a signal of the command itself is not a stop because of the loss", arguments: ["TERM", "KILL"])
    func aSignalStays(signal: String) async throws {
        let run = try await Self.run("printf part; kill -\(signal) $$", ofIndex: true)

        #expect(run.record.status == .completed)
        #expect(run.record.exitCode == ShellRunner.absentExitCode)
        #expect(await Execute.outcome(of: run.record.id, in: run.state) == .failed)
        let loss = await Self.loss(of: run)
        #expect(loss.contains("is lost") && !loss.contains("was stopped"), "the loss was: \(loss)")
    }

    // MARK: - No path in an answer

    /// The texts that a client can make of an error.
    private static func texts(of error: any Error) -> String {
        "\(error) \(String(reflecting: error)) \(error.localizedDescription)"
    }

    @Test("a command whose output has no place says so, with no path")
    func anOutputWithNoPlaceHasNoPathInItsError() async throws {
        let directory = TestSupport.makeTemporaryDirectory(named: "ShellOutputLossTests")
        let state = try ShellState(preferredDirectory: directory.appendingPathComponent(".shell"))
        // A file where the folder must be.
        try Data().write(to: state.directory.appendingPathComponent("output"))

        let error = try await TelemetryCapture.run(forbidding: [directory.lastPathComponent]) { context in
            let error = try #require(
                await #expect(throws: (any Error).self) {
                    _ = try await Execute(runner: ShellRunner(state: state)).call(
                        arguments: ExecuteArguments(command: "echo hi"))
                })
            let record = try #require(LogReadback.records(.shellOutputFileFailed, in: context).first)
            #expect(record.metadataText(MultitoolTelemetry.AttributeKey.completionToken)?.isEmpty == false)
            #expect(record.metadataText(MultitoolTelemetry.LogMetadataKey.shellOutputFile) == "stdout")
            #expect(record.metadataText(MultitoolTelemetry.LogMetadataKey.shellOutputAction) == "make")
            #expect(record.metadataText(MultitoolTelemetry.LogMetadataKey.posixCode) == "\(ENOTDIR)")
            return error
        }

        let text = Self.texts(of: error)
        #expect(text.contains("did not start"), "the text was: \(text)")
        #expect(text.contains("Not a directory"), "the text was: \(text)")
        #expect(!text.contains(directory.lastPathComponent) && !text.contains(".shell"), "the text was: \(text)")
    }

    @Test("an output that does not read is a correction with no path")
    func anUnreadableOutputHasNoPathInItsAnswer() async throws {
        let directory = TestSupport.makeTemporaryDirectory(named: "ShellOutputLossTests")
        let state = try ShellState(preferredDirectory: directory.appendingPathComponent(".shell"))
        let token = ToolContext.makeCompletionToken()
        let output = try await state.startCommand("echo", commandID: token)
        try await state.appendLines(commandID: token, stdout: ["hi"])
        let files = try FileManager.default.contentsOfDirectory(at: output.folder, includingPropertiesForKeys: nil)
        for file in files {
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        }

        let lines = try await GetLines(state: state).call(arguments: GetLinesArguments(commandID: token))
        let found = try await GrepHistory(state: state).call(arguments: GrepHistoryArguments(pattern: "hi"))

        for text in [lines.correction ?? "", found.correction ?? ""] {
            #expect(text.contains("cannot be read") && text.contains("Permission denied"), "the text was: \(text)")
            #expect(!text.contains(directory.lastPathComponent) && !text.contains(".shell"), "the text was: \(text)")
        }
    }
}
