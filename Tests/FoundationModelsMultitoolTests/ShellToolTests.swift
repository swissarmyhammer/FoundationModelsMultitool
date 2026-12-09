// `ShellToolTests` — the behavioral suite of the `shell` operation tool: its
// three operations (`run shell`, `read shell`, `search shell`), the verb
// family of `run` (`start`, `use`), the lane F names (`ShellNames`) that its
// resolver takes, and the mount and the facts of each operation.
//
// Each case makes a store in a temporary directory of its own and calls the
// tool directly with an `op` payload, as the model calls a direct noun tool.
// The call has no `ToolContext`, thus `run shell` runs its command to the end
// and answers with the report.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for ``ShellTool``.
@Suite("ShellToolTests")
struct ShellToolTests {

    // MARK: - Fixtures

    /// Owns the temporary directories of this test.
    private let scratch = TestScratch()

    /// The name prefix of the temporary directory of one test, thus a leaked
    /// directory is traceable to this suite.
    private static let testDirectoryNamePrefix = "shelltool-tests"

    /// The lines that the command of a case writes, in order.
    private static let writtenLines = ["alpha", "beta", "gamma"]

    /// The command that writes ``writtenLines``, one on each line.
    private static let writingCommand = "printf 'alpha\\nbeta\\ngamma\\n'"

    /// The line number of `beta` in ``writtenLines``.
    private static let betaLineNumber = 2

    /// The line number of `gamma` in ``writtenLines``.
    private static let gammaLineNumber = 3

    /// The exit code of a command that ended with success.
    private static let successExitCode = 0

    /// The text of a line with the metacharacters of a character class.
    private static let metacharacterLine = "error[E0001] failed"

    /// The part of ``metacharacterLine`` that a literal search asks for.
    private static let metacharacterPattern = "error[E0001]"

    /// A completion token that no command ran under.
    private static let unknownCommandID = "01M00000000000000000000000"

    /// A line number that no stored line carries, because the store counts
    /// the lines of one command from 1.
    private static let unreadableStart = 0

    /// A pattern that does not compile as a regular expression, because its
    /// character class never closes.
    private static let uncompilablePattern = "[invalid"

    /// Makes a runner over a store in a temporary directory of this test,
    /// with a process registry of its own.
    ///
    /// - Returns: The runner.
    /// - Throws: When the store does not prepare.
    private func makeRunner() throws -> ShellRunner {
        let directory = try scratch.makeShellStoreDirectory(prefix: Self.testDirectoryNamePrefix)
        var runner = ShellRunner(state: try ShellState(preferredDirectory: directory))
        runner.registry = ProcessRegistry()
        return runner
    }

    /// Makes the tool over a runner of ``makeRunner()``.
    ///
    /// - Returns: The tool.
    /// - Throws: When the store does not prepare, or the tool does not build.
    private func makeTool() throws -> ShellTool {
        try ShellTool(runner: makeRunner())
    }

    /// The fields of an object value of a snippet.
    ///
    /// - Parameter value: The value.
    /// - Returns: The fields, or `nil` when the value is not an object.
    private static func fields(of value: InterpreterValue) -> [String: InterpreterValue]? {
        if case .object(let fields) = value {
            return fields
        }
        return nil
    }

    /// The snippet values of ``writingCommand`` through `Execute` and through
    /// the `run shell` verb of a snippet, over one store.
    ///
    /// - Returns: The fields of the value of `Execute`, then of `run shell`.
    /// - Throws: What a call throws, and when a value is not an object.
    private func snippetValuesOfExecuteAndRunShell() async throws -> (
        execute: [String: InterpreterValue], runShell: [String: InterpreterValue]
    ) {
        let runner = try makeRunner()
        let execute = Execute(runner: runner)
        let executeOutput = try await execute.call(arguments: ExecuteArguments(command: Self.writingCommand))
        let tool = try ShellTool(runner: runner)
        let descriptor = try #require(tool.operationDescriptors.first { $0.opString == RunShell.opString })
        let verb = try OperationVerbTool(parent: tool, descriptor: descriptor)
        let verbOutput = try await verb.call(
            arguments: GeneratedContent(properties: ["command": Self.writingCommand]))
        return (
            try #require(Self.fields(of: try await SnippetOutput.value(of: executeOutput, from: execute))),
            try #require(Self.fields(of: try await SnippetOutput.value(of: verbOutput, from: verb)))
        )
    }

    /// Calls one operation of `tool`.
    ///
    /// - Parameters:
    ///   - tool: The tool.
    ///   - op: The op string.
    ///   - fields: The fields of the call.
    /// - Returns: The answer.
    /// - Throws: What the tool throws.
    private static func call(
        _ tool: ShellTool, _ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)]
    ) async throws -> String {
        try await tool.call(arguments: SessionsToolFixtures.payload(op, fields))
    }

    /// Calls one operation of `tool` and reads its answer as a JSON object.
    ///
    /// - Parameters:
    ///   - tool: The tool.
    ///   - op: The op string.
    ///   - fields: The fields of the call.
    /// - Returns: The fields of the answer.
    /// - Throws: What the tool throws, and when the answer is not a JSON object.
    private static func answer(
        _ tool: ShellTool, _ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)]
    ) async throws -> [String: Any] {
        try ShellExecuteVerb.report(of: try await call(tool, op, fields))
    }

    /// Runs ``writingCommand`` with `run shell`.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The commandID of the run.
    /// - Throws: What the tool throws, and when the report has no commandID.
    private static func runWritingCommand(on tool: ShellTool) async throws -> String {
        let report = try await answer(tool, RunShell.opString, [("command", writingCommand)])
        return try #require(report[Execute.commandIDField] as? String)
    }

    /// The texts of the matches of a `search shell` answer.
    ///
    /// - Parameter answer: The fields of the answer.
    /// - Returns: The text of each match, in order.
    /// - Throws: When the answer has no matches.
    private static func matchTexts(of answer: [String: Any]) throws -> [String] {
        let matches = try #require(answer["matches"] as? [[String: Any]])
        return matches.compactMap { $0["text"] as? String }
    }

    // MARK: - The operations

    /// The tool has the three decided operations, in order.
    @Test func operationsAreRunReadAndSearch() throws {
        #expect(try makeTool().operationDescriptors.map(\.opString) == ["run shell", "read shell", "search shell"])
    }

    /// `run shell` runs the command and answers with the report of Execute.
    @Test func runShellRunsTheCommand() async throws {
        let report = try await Self.answer(try makeTool(), RunShell.opString, [("command", "true")])
        #expect(report["exitCode"] as? Int == Self.successExitCode)
    }

    /// `start shell` is `run shell`: the verb family of `run`.
    @Test func startShellRunsTheCommand() async throws {
        let report = try await Self.answer(try makeTool(), "start shell", [("command", "true")])
        #expect(report["exitCode"] as? Int == Self.successExitCode)
    }

    /// `use shell` is `run shell`: the verb family of `run`.
    @Test func useShellRunsTheCommand() async throws {
        let report = try await Self.answer(try makeTool(), "use shell", [("command", "true")])
        #expect(report["exitCode"] as? Int == Self.successExitCode)
    }

    /// `execute command` is `run shell`: the verb and the noun of
    /// `tools.shell.execute`.
    @Test func executeCommandRunsTheCommand() async throws {
        let report = try await Self.answer(try makeTool(), "execute command", [("command", "true")])
        #expect(report["exitCode"] as? Int == Self.successExitCode)
    }

    /// `bash shell` is `run shell`: a name of `execute` in the words of a
    /// shell.
    @Test func bashShellRunsTheCommand() async throws {
        let report = try await Self.answer(try makeTool(), "bash shell", [("command", "true")])
        #expect(report["exitCode"] as? Int == Self.successExitCode)
    }

    /// `getLines` is `read shell`: the verb of `tools.shell` that reads.
    @Test func getLinesReadsTheLines() async throws {
        let tool = try makeTool()
        let commandID = try await Self.runWritingCommand(on: tool)
        let read = try await Self.answer(tool, "getLines", [("commandID", commandID)])
        #expect(read["lines"] as? [String] == ["1: alpha", "2: beta", "3: gamma"])
    }

    /// `grepHistory` is `search shell`: the verb of `tools.shell` that
    /// searches.
    @Test func grepHistorySearchesTheOutput() async throws {
        let tool = try makeTool()
        _ = try await Self.runWritingCommand(on: tool)
        let found = try await Self.answer(tool, "grepHistory", [("pattern", "^alpha$")])
        #expect(try Self.matchTexts(of: found) == ["alpha"])
    }

    /// `run shell` takes the lane F name `cmd` for `command`.
    @Test func runShellTakesTheCommandAlias() async throws {
        let report = try await Self.answer(try makeTool(), RunShell.opString, [("cmd", "true")])
        #expect(report["exitCode"] as? Int == Self.successExitCode)
    }

    /// `run shell` keeps a refusal of Execute in band, as a correction.
    @Test func runShellGivesTheCorrectionOfABlankCommand() async throws {
        let report = try await Self.answer(try makeTool(), RunShell.opString, [("command", " ")])
        #expect(report["correction"] is String)
    }

    /// `read shell` with no range reads each stored line of the run.
    @Test func readShellReadsEachLine() async throws {
        let tool = try makeTool()
        let commandID = try await Self.runWritingCommand(on: tool)
        let read = try await Self.answer(tool, ReadShell.opString, [("commandID", commandID)])
        #expect(read["lines"] as? [String] == ["1: alpha", "2: beta", "3: gamma"])
    }

    /// `read shell` reads a range of lines by number.
    @Test func readShellReadsARange() async throws {
        let tool = try makeTool()
        let commandID = try await Self.runWritingCommand(on: tool)
        let read = try await Self.answer(
            tool, ReadShell.opString,
            [("commandID", commandID), ("start", Self.betaLineNumber), ("end", Self.gammaLineNumber)])
        #expect(read["lines"] as? [String] == ["2: beta", "3: gamma"])
    }

    /// `read shell` reads one line when the start and the end are the same.
    @Test func readShellReadsOneLine() async throws {
        let tool = try makeTool()
        let commandID = try await Self.runWritingCommand(on: tool)
        let read = try await Self.answer(
            tool, ReadShell.opString,
            [("commandID", commandID), ("start", Self.betaLineNumber), ("end", Self.betaLineNumber)])
        #expect(read["lines"] as? [String] == ["2: beta"])
    }

    /// `read shell` of a token that no command ran under gives the error of
    /// getLines in band, as a correction.
    @Test func readShellOfAnUnknownCommandGivesACorrection() async throws {
        let read = try await Self.answer(
            try makeTool(), ReadShell.opString, [("commandID", Self.unknownCommandID)])
        #expect(read["correction"] as? String == ShellStateError.unknownCommand(Self.unknownCommandID).description)
    }

    /// `read shell` of a range that reads nothing gives a correction.
    @Test func readShellOfAnUnreadableRangeGivesACorrection() async throws {
        let tool = try makeTool()
        let commandID = try await Self.runWritingCommand(on: tool)
        let read = try await Self.answer(
            tool, ReadShell.opString, [("commandID", commandID), ("start", Self.unreadableStart)])
        #expect(read["correction"] is String)
    }

    /// `search shell` of a pattern that does not compile gives a correction.
    @Test func searchShellOfAnUncompilablePatternGivesACorrection() async throws {
        let tool = try makeTool()
        _ = try await Self.runWritingCommand(on: tool)
        let found = try await Self.answer(tool, SearchShell.opString, [("pattern", Self.uncompilablePattern)])
        #expect(found["correction"] is String)
    }

    /// `search shell` finds a line by a regular expression.
    @Test func searchShellFindsARegularExpression() async throws {
        let tool = try makeTool()
        _ = try await Self.runWritingCommand(on: tool)
        let found = try await Self.answer(tool, SearchShell.opString, [("pattern", "^(be|ga)")])
        #expect(try Self.matchTexts(of: found) == ["beta", "gamma"])
    }

    /// `search shell` with `literal` finds the exact text, also with the
    /// metacharacters of a regular expression.
    @Test func searchShellFindsExactText() async throws {
        let tool = try makeTool()
        _ = try await Self.answer(
            tool, RunShell.opString, [("command", "echo '\(Self.metacharacterLine)'")])
        let found = try await Self.answer(
            tool, SearchShell.opString, [("pattern", Self.metacharacterPattern), ("literal", true)])
        #expect(try Self.matchTexts(of: found) == [Self.metacharacterLine])
    }

    /// `search shell` gives pages: the `cursor` of a page reads the next
    /// page.
    @Test func searchShellReadsTheNextPageWithTheCursor() async throws {
        let tool = try makeTool()
        _ = try await Self.runWritingCommand(on: tool)
        let first = try await Self.answer(tool, SearchShell.opString, [("pattern", "^(be|ga)"), ("limit", 1)])
        let cursor = try #require(first["nextCursor"] as? String)

        let next = try await Self.answer(
            tool, SearchShell.opString, [("pattern", "^(be|ga)"), ("limit", 1), ("cursor", cursor)])

        #expect(try Self.matchTexts(of: next) == ["gamma"])
    }

    /// `search shell` takes the lane F name `regex` for `pattern`.
    @Test func searchShellTakesThePatternAlias() async throws {
        let tool = try makeTool()
        _ = try await Self.runWritingCommand(on: tool)
        let found = try await Self.answer(tool, SearchShell.opString, [("regex", "^alpha$")])
        #expect(try Self.matchTexts(of: found) == ["alpha"])
    }

    /// `perform` gives the same answer as a call, for a host and a snippet.
    @Test func performRunsTheOperation() async throws {
        let answer = try await makeTool().perform(
            SessionsToolFixtures.payload(RunShell.opString, [("command", "true")]))
        #expect(try ShellExecuteVerb.report(of: answer)["exitCode"] as? Int == Self.successExitCode)
    }

    // MARK: - The value of a snippet

    /// `run shell` as a verb of a snippet gives the whole stored output, as
    /// `Execute` gives it.
    @Test func runShellGivesASnippetTheWholeOutputOfExecute() async throws {
        let values = try await snippetValuesOfExecuteAndRunShell()
        #expect(values.runShell[Execute.wholeOutputField] == values.execute[Execute.wholeOutputField])
    }

    /// `run shell` as a verb of a snippet gives the same fields as `Execute`.
    @Test func runShellGivesASnippetTheFieldsOfExecute() async throws {
        let values = try await snippetValuesOfExecuteAndRunShell()
        #expect(Set(values.runShell.keys) == Set(values.execute.keys))
    }

    // MARK: - The mount and the facts

    /// `run shell` has the background mount of Execute.
    @Test func runShellMountsInTheBackground() throws {
        let mount = try makeTool().mount(for: SessionsToolFixtures.payload(RunShell.opString, [("command", "true")]))
        #expect(mount?.mode == .background)
    }

    /// `read shell` is synchronous.
    @Test func readShellMountsSynchronously() throws {
        let mount = try makeTool().mount(
            for: SessionsToolFixtures.payload(ReadShell.opString, [("commandID", Self.unknownCommandID)]))
        #expect(mount == .synchronous)
    }

    /// A background run is an OS process group.
    @Test func runKindIsAProcess() throws {
        #expect(try makeTool().runKind == .process)
    }

    /// `run shell` has each fact of a shell command.
    @Test func runShellHasTheShellFacts() throws {
        let descriptor = try #require(try makeTool().operationDescriptors.first { $0.opString == RunShell.opString })
        #expect(descriptor.facts == InnerCallFacts.shellFacts)
    }

    /// `read shell` only reads.
    @Test func readShellOnlyReads() throws {
        let descriptor = try #require(try makeTool().operationDescriptors.first { $0.opString == ReadShell.opString })
        #expect(descriptor.facts == [.read])
    }

    /// `search shell` only reads.
    @Test func searchShellOnlyReads() throws {
        let descriptor = try #require(
            try makeTool().operationDescriptors.first { $0.opString == SearchShell.opString })
        #expect(descriptor.facts == [.read])
    }
}
