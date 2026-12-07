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

        // The log is the one place that gets the path.
        let error = try await TelemetryCapture.run(forbidding: []) { context in
            let error = try #require(
                await #expect(throws: (any Error).self) {
                    _ = try await Execute(runner: ShellRunner(state: state)).call(
                        arguments: ExecuteArguments(command: "echo hi"))
                })
            let records = LogReadback.records(.shellOutputFileFailed, in: context)
            let path = records.first?.metadataText(MultitoolTelemetry.LogMetadataKey.shellOutputPath)
            #expect(path?.contains(directory.lastPathComponent) == true)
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
