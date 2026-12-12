import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The tests of a read of the output that fails.
///
/// A reader of the output has two outcomes: the output, or a thrown error. No
/// result is empty because a read failed. Only `execute` gives a result when the
/// read after its command fails, because the command ran, and the output fields
/// are then `null`.
///
/// Each snippet gives only a part of a result to the model, thus the answer of
/// `runCode` must tell the failure itself.
@Suite("An output of a command that cannot be read", .ownsTemporaryDirectories)
struct ShellOutputReadFailureTests {

    /// How the output of a command does not read.
    enum Damage: CaseIterable, Sendable {
        /// The files do not exist.
        case gone
        /// The files have no read permission.
        case unreadable

        /// The text about the failure in an answer.
        var reason: String {
            switch self {
            case .gone: "its files were removed"
            case .unreadable: "Permission denied"
            }
        }

        /// Makes a file unreadable.
        func apply(to file: URL) throws {
            switch self {
            case .gone: try FileManager.default.removeItem(at: file)
            case .unreadable:
                try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
            }
        }
    }

    /// A `runCode` tool with the shell capability, and its store.
    private struct Setup {
        /// The `runCode` tool.
        let tool: MultiTool
        /// The verb that runs a command.
        let execute: Execute
        /// The temporary folder of the setup: the default folder of the shell, thus the folder of the session. Its
        /// `.shell` folder holds the store.
        let root: URL

        /// The store of the commands.
        var state: ShellState { execute.runner.state }

        /// Makes a setup with a new store.
        ///
        init() throws {
            root = TestSupport.makeTemporaryDirectory(named: "ShellOutputReadFailureTests")
            let state = try ShellState(preferredDirectory: root.appendingPathComponent(".shell"))
            var runner = ShellExecuteVerb.makeVerb(over: state).runner
            runner.defaultWorkingDirectory = root.path
            execute = Execute(runner: runner)
            let registry = try MultiTool.Builder(mode: .open)
                .withCapability(try ShellCapability(runner: runner)).addTool(Grow(state: state)).buildRegistry()
            // A settle period of 0 sends a mounted run to the background at once.
            tool = MultiTool(registry: registry, configuration: MultiToolConfiguration(inlineSettleGrace: 0))
        }

        /// Runs a snippet.
        ///
        /// - Parameters:
        ///   - code: The snippet.
        ///   - id: The value of the constant `ID` of the snippet, or `nil` for no
        ///     constant.
        /// - Returns: The answer of `runCode`.
        func run(_ code: String, id: String? = nil) async throws -> String {
            let constant = id.map { "const ID = '\($0)'; " } ?? ""
            return try await tool.call(arguments: RunCodeArguments(code: constant + code))
        }

        /// Runs `echo needle`.
        ///
        /// - Parameter damage: How its output does not read after the end, or
        ///   `nil` when it reads. The damage is for each command up to now.
        /// - Returns: The completion token of the command.
        func echo(damage: Damage? = nil) async throws -> String {
            _ = try await execute.call(arguments: ExecuteArguments(command: "echo needle"))
            let record = try #require(await state.listCommands().last)
            if let damage {
                for file in try FileManager.default.contentsOfDirectory(
                    at: record.output.folder, includingPropertiesForKeys: nil)
                {
                    try damage.apply(to: file)
                }
            }
            return record.id
        }
    }

    /// A shell command that prints a line, removes its own stored output, and
    /// ends with exit code 3. The folder of the store is in the work folder.
    private static let selfDamage = "echo needle; rm -rf .shell/output; exit 3"

    /// The text that each answer about an unread output of `execute` has.
    private static let doNotRepeat = "Do not run the command again"

    /// The text that each note about binary content has one time. A null byte
    /// is the loss of these tests: the store has no size limit.
    private static let lossText = "has binary content"

    /// A command that writes `count` null bytes.
    ///
    /// - Parameter count: How many bytes.
    /// - Returns: The command line.
    private static func nullBytes(_ count: Int) -> String { "head -c \(count) /dev/zero" }

    // MARK: - A read that failed is a correction

    /// The key of the in-band answer of a read or a search that failed: the
    /// `shell` noun tool answers the error of the store as a correction.
    private static let correctionKey = "\"correction\""

    @Test(
        "a read that failed answers a correction, and no result is empty", arguments: Damage.allCases,
        [
            "return await tools.shell.read({ commandID: ID });",
            "return await tools.shell.search({ pattern: 'needle', commandID: ID });",
            "return await tools.shell.search({ pattern: 'needle' });",
        ])
    func aFailedReadIsACorrection(damage: Damage, code: String) async throws {
        let setup = try Setup()
        let id = try await setup.echo(damage: damage)

        let answer = try await setup.run(code, id: id)

        #expect(answer.contains(Self.correctionKey), "the answer was: \(answer)")
        #expect(answer.contains(damage.reason), "the answer was: \(answer)")
        #expect(!answer.contains("\"total\""), "the answer was: \(answer)")
        #expect(!answer.contains("\"lines\""), "the answer was: \(answer)")
    }

    @Test("a search answers a correction when not one of more outputs reads")
    func aSearchWithNoReadableOutputIsACorrection() async throws {
        let setup = try Setup()
        _ = try await setup.echo()
        let id = try await setup.echo(damage: .gone)

        let answer = try await setup.run("return await tools.shell.search({ pattern: 'needle' });")

        #expect(answer.contains(Self.correctionKey), "the answer was: \(answer)")
        #expect(answer.contains(id), "the answer was: \(answer)")
        #expect(!answer.contains("\"total\""), "the answer was: \(answer)")
    }

    @Test(
        "arguments that name no output answer a correction, and no result is empty",
        arguments: [
            ("return await tools.shell.read({ commandID: 'nope' });", "nope"),
            ("return await tools.shell.read({ commandID: ID, start: 0 });", "start of 0"),
            ("return await tools.shell.read({ commandID: ID, start: 3, end: 2 });", "The end 2"),
            ("return await tools.shell.search({ pattern: 'x', commandID: 'nope' });", "nope"),
            ("return await tools.shell.search({ pattern: '[unclosed' });", "[unclosed"),
        ])
    func wrongArgumentsAreACorrection(code: String, cause: String) async throws {
        let setup = try Setup()
        let id = try await setup.echo()

        let answer = try await setup.run(code, id: id)

        #expect(answer.contains(Self.correctionKey), "the answer was: \(answer)")
        #expect(answer.contains(cause), "the answer was: \(answer)")
    }

    /// The snippet hides the error, and the answer tells it.
    @Test("a failed read that a snippet catches is in the answer")
    func aCaughtErrorIsTold() async throws {
        let setup = try Setup()
        let id = try await setup.echo(damage: .gone)

        let answer = try await setup.run(
            "try { return (await tools.shell.read({ commandID: ID })).lines.length; } catch { return -7; }", id: id)

        #expect(answer.hasPrefix("-7\n"), "the answer was: \(answer)")
        #expect(answer.contains(id) && answer.contains(Damage.gone.reason), "the answer was: \(answer)")
    }

    // MARK: - A search over all the commands

    @Test(
        "a search continues after a failed read, and the answer names the command", arguments: Damage.allCases,
        [
            "return (await tools.shell.search({ pattern: 'needle' })).total;",
            "await tools.shell.search({ pattern: 'needle' });",
            "throw new Error('total ' + (await tools.shell.search({ pattern: 'needle' })).total);",
        ])
    func aSearchContinues(damage: Damage, code: String) async throws {
        let setup = try Setup()
        let id = try await setup.echo(damage: damage)
        _ = try await setup.echo()

        let answer = try await setup.run(code)

        if code.hasPrefix("return") { #expect(answer.hasPrefix("1\n"), "the answer was: \(answer)") }
        if code.hasPrefix("throw") { #expect(answer.contains("total 1"), "the answer was: \(answer)") }
        #expect(answer.contains(id) && answer.contains(damage.reason), "the answer was: \(answer)")
    }

    @Test("a search with no command in the history has a true empty result")
    func anEmptyHistoryIsEmpty() async throws {
        let answer = try await Setup().run("return (await tools.shell.search({ pattern: 'needle' })).total;")

        #expect(answer == "0")
    }

    // MARK: - A command whose output does not read after its end

    @Test(
        "execute gives null for an output that it could not read, and the answer tells it",
        arguments: [
            ("return r.stdout;", "null\n"), ("return r.text;", "null\n"), ("return r.stderr;", "null\n"),
            ("return [r.output, r.lines, r.lineCount];", "[null,null,null]\n"), ("return r.exitCode;", "3\n"),
            ("return r.stdout.length;", "The snippet failed"), ("return r.output.length;", "The snippet failed"),
        ])
    func anUnreadOutputIsNull(code: String, start: String) async throws {
        let setup = try Setup()

        let answer = try await setup.run("const r = await tools.shell.run({ command: '\(Self.selfDamage)' }); " + code)

        #expect(answer.hasPrefix(start), "the answer was: \(answer)")
        #expect(await setup.state.listCommands().count == 1)
        for text in ["exit code 3", Damage.gone.reason, Self.doNotRepeat] {
            #expect(answer.contains(text), "the answer was: \(answer)")
        }
    }

    @Test("a Python snippet whose output does not read gives no empty text")
    func aPythonSnippetGivesNoEmptyText() async throws {
        let answer = try await Setup().run("import shutil\nshutil.rmtree('.shell/output')\nreturn 'needle'")

        #expect(answer.contains("\"output\":null"), "the answer was: \(answer)")
        #expect(answer.contains(Self.doNotRepeat), "the answer was: \(answer)")
    }

    @Test("a command that did not run has no output, and not an empty one")
    func aRefusedCommandHasNoOutput() async throws {
        let answer = try await Setup().run("return (await tools.shell.run({ command: ' ' })).stdout;")

        #expect(answer.hasPrefix("null\n"), "the answer was: \(answer)")
        #expect(!answer.contains(Self.doNotRepeat), "the answer was: \(answer)")
    }

    // MARK: - One entry for each command

    /// Adds five bytes to the output of each command. A snippet calls it between
    /// two reads.
    private struct Grow: Tool {
        let name = "grow"
        let description = "Adds output to each command."
        /// The store with the commands.
        let state: ShellState

        func call(arguments: NoArguments) async throws -> String {
            for record in await state.listCommands() {
                try record.output.append(Array("text\n".utf8), from: .stdout)
            }
            return "done"
        }
    }

    /// The count of the missing bytes grows between the reads, and after the last
    /// one.
    @Test("a snippet that polls a command gets its loss one time, with the last state")
    func aPolledCommandIsToldOneTime() async throws {
        let setup = try Setup()
        let id = ToolContext.makeCompletionToken()
        let started = try await setup.state.startCommand("echo", commandID: id)
        try started.append([0], from: .stdout)

        let answer = try await setup.run(
            """
            for (let i = 0; i < 3; i++) { await tools.grow(); await tools.shell.read({ commandID: ID }); }
            await tools.grow();
            return 1;
            """, id: id)

        #expect(answer.ranges(of: Self.lossText).count == 1, "the answer was: \(answer)")
        #expect(answer.contains(" 21 bytes of the output"), "the answer was: \(answer)")
    }

    @Test("a loss that two verbs tell is in the answer one time")
    func twoVerbsTellALossOneTime() async throws {
        let setup = try Setup()

        let answer = try await setup.run(
            """
            await tools.shell.run({ command: '\(Self.nullBytes(10))' });
            await tools.shell.run({ command: '\(Self.nullBytes(15))' });
            return (await tools.shell.search({ pattern: 'needle' })).total;
            """)

        #expect(answer.ranges(of: Self.lossText).count == 2, "the answer was: \(answer)")
    }

    // MARK: - The report of a background run

    /// The two ways to read the report of an ended run. Each one takes only its
    /// first characters.
    static let reportReads = ["status", "cancel"].map { "return (await \($0)(ID)).detail.slice(0, 10);" }

    /// Sends a call of a session to the background at once, and waits for its end.
    ///
    /// - Parameters:
    ///   - tool: The tool.
    ///   - arguments: The arguments of the call.
    ///   - runPlane: The run plane of the session.
    ///   - workingDirectory: The working directory of the session: the root folder of its tools, or `nil` when the
    ///     tools have no folder.
    ///   - budget: The budget of the host, or `nil` for none.
    /// - Returns: The terminal event of the run.
    private static func settle<Arguments>(
        _ tool: some Tool<Arguments, String>, _ arguments: Arguments, on runPlane: RunPlane,
        workingDirectory: URL?, budget: ModelTextBudget? = nil
    ) async throws -> OperationEvent {
        let site = MountSite(
            sessionID: ULID(), runPlane: runPlane, sink: RecordingEventSink(), inlineSettleGrace: 0,
            correctiveRetryCap: nil, personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: workingDirectory,
            modelTextBudget: budget)
        let mounted = try #require(
            ToolMounting.makeWrapped(tool: tool, site: site, configuration: .synchronous)
                as? any Tool<Arguments, String>)
        let pending = try await mounted.call(arguments: arguments)
        let token = try JSONDecoder().decode(PendingRunEnvelope.self, from: Data(pending.utf8)).completionToken
        return try await TerminalDetail.settledEvent(of: token, on: runPlane)
    }

    /// With the budget, the report leaves out the lines that do not fit, thus it fits and has no mark.
    @Test("the report of a command in the background tells the loss", arguments: reportReads, [nil, 1_500])
    func theReportOfACommandTellsTheLoss(code: String, budget: Int?) async throws {
        let setup = try Setup()
        let runPlane = RunPlane(userPresence: .interactive)
        let command = Self.nullBytes(3_000)
        let end = try await Self.settle(
            setup.execute, ExecuteArguments(command: command), on: runPlane, workingDirectory: setup.root,
            budget: budget.map { .units($0) })
        try #require(shownPart(of: end.detail) == nil, "the report was: \(end.detail)")
        try #require(end.detail.utf16.count <= budget ?? .max, "the report was: \(end.detail)")

        let answer = try await withModelTextBudget(nil, workingDirectory: setup.root, on: runPlane) {
            try await setup.run(code, id: end.correlationID)
        }

        #expect(answer.contains(Self.lossText), "the answer was: \(answer)")
    }

    @Test("the report of a command whose output did not read tells it", arguments: reportReads)
    func theReportOfAnUnreadCommandTellsIt(code: String) async throws {
        let setup = try Setup()
        let runPlane = RunPlane(userPresence: .interactive)
        let end = try await Self.settle(
            setup.execute, ExecuteArguments(command: Self.selfDamage), on: runPlane, workingDirectory: setup.root)

        let answer = try await withModelTextBudget(nil, workingDirectory: setup.root, on: runPlane) {
            try await setup.run(code, id: end.correlationID)
        }

        #expect(answer.contains("exit code 3"), "the answer was: \(answer)")
        #expect(answer.contains(Self.doNotRepeat), "the answer was: \(answer)")
    }

    /// The snippet in the background starts one command and reads another one,
    /// and its notice is at the end of its answer.
    @Test("the report of a snippet in the background tells the losses of that snippet", arguments: reportReads)
    func theReportOfASnippetTellsTheLosses(code: String) async throws {
        let setup = try Setup()
        let runPlane = RunPlane(userPresence: .interactive)
        _ = try await setup.execute.call(arguments: ExecuteArguments(command: Self.nullBytes(10)))
        let read = try #require(await setup.state.listCommands().first).id
        let first = """
            const r = await tools.shell.read({ commandID: '\(read)' });
            return (await tools.shell.run({ command: '\(Self.nullBytes(15))' })).stdout + r.lines.join();
            """
        let token = try await Self.settle(
            setup.tool, RunCodeArguments(code: first), on: runPlane, workingDirectory: setup.root
        ).correlationID
        let commands = await setup.state.listCommands().map(\.id)
        try #require(commands.count == 2)

        let answer = try await withModelTextBudget(nil, workingDirectory: setup.root, on: runPlane) {
            try await setup.run(code, id: token)
        }

        #expect(commands.allSatisfy { answer.contains($0) }, "the answer was: \(answer)")
        #expect(answer.ranges(of: Self.lossText).count == 2, "the answer was: \(answer)")
    }
}
