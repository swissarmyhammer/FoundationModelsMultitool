import Foundation
import FoundationModelsExtras
import FoundationModelsRouter
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the two content-plane verbs of the shell capability,
/// `tools.shell.getLines` and `tools.shell.grepHistory`.
///
/// Ported from
/// `../FoundationModelsShelltool/Tests/ShellToolTests/HistoryOpsTests.swift`.
/// The sibling drives its verbs through `OperationTool.call` with a
/// `GeneratedContent` bag; here each verb is a plain `FoundationModels.Tool`,
/// thus a test calls `call(arguments:)` with a typed value and reads a typed
/// result.
///
/// Each test makes a store in a temporary directory of its own. Thus the tests
/// are independent, and they run in parallel safely.
///
/// Each run stands under a completion token that
/// `ToolContext.makeCompletionToken()` mints. eventplan.md § "Consolidation
/// of the siblings" makes the `commandID` of a shell run its `correlationID`
/// and its `completionToken` — one string on two planes — thus a test mints a
/// token exactly as the background engine does.
@Suite("ShellHistoryOpsTests")
struct ShellHistoryOpsTests {

    /// Owns the temporary directories this test makes. Thus they go away when
    /// the test ends, and they do not collect in `$TMPDIR` run after run.
    private let scratch = TestScratch()

    /// The name prefix of the temporary directory of one test. Thus a leaked
    /// directory is traceable to this suite.
    private static let testDirectoryNamePrefix = "shellhistoryops-tests"

    /// The name of the store folder inside the directory of one test.
    private static let shellStoreDirectoryName = ".shell"

    /// The noun the two verbs render under, which is the noun
    /// `ShellCapability` gives them.
    private static let shellNoun = "shell"

    /// The rendered call path of the `getLines` verb.
    private static let getLinesPath = "shell.getLines"

    /// The rendered call path of the `grepHistory` verb.
    private static let grepHistoryPath = "shell.grepHistory"

    /// The text the still-running command writes before it waits on its gate.
    private static let liveMarker = "partial"

    /// The text each line of the limit test carries, thus one pattern matches
    /// every one of them.
    private static let repeatedMatch = "MARK"

    /// The number of matching lines the limit test writes.
    private static let repeatedMatchCount = 5

    /// The cap the limit test gives, which is under `repeatedMatchCount`.
    private static let grepResultCap = 2

    /// The lines the range tests store, in order.
    private static let storedLines = ["alpha", "beta", "gamma"]

    /// The first line number the bounded-range test asks for.
    private static let boundedRangeStart = 2

    /// The last line number the bounded-range test asks for.
    private static let boundedRangeEnd = 3

    /// A start line number no stored line can carry, because the store counts
    /// the lines of one command from 1.
    private static let unreadableStart = 0

    /// A pattern that does not compile as a regular expression, because its
    /// character class never closes.
    private static let uncompilablePattern = "[invalid"

    /// Output that carries the metacharacters of a character class, thus a
    /// literal search and a regular-expression search answer differently.
    private static let metacharacterLine = "error[E0001] failed"

    /// The part of `metacharacterLine` a literal search asks for.
    private static let metacharacterPattern = "error[E0001]"

    // MARK: - The store of one test

    /// Makes a store in a temporary directory this test owns.
    ///
    /// - Returns: A store that no other test shares.
    /// - Throws: When the directory or the store does not prepare.
    private func makeState() throws -> ShellState {
        let directory = try scratch.makeDirectory(prefix: Self.testDirectoryNamePrefix)
        return try ShellState(
            preferredDirectory: directory.appendingPathComponent(Self.shellStoreDirectoryName))
    }

    /// Records one command that already ended, with the lines it wrote.
    ///
    /// - Parameters:
    ///   - state: The store to write into.
    ///   - lines: The standard-output lines of the command.
    /// - Returns: The completion token of the recorded run.
    /// - Throws: What `ShellState.appendLines` throws.
    private func recordCompletedCommand(
        in state: ShellState, lines: [String]
    ) async throws -> String {
        let token = ToolContext.makeCompletionToken()
        try await state.startCommand(Self.storedLines.joined(separator: " "), commandID: token)
        try await state.appendLines(commandID: token, stdout: lines)
        await state.completeCommand(commandID: token)
        return token
    }

    /// Starts a command that writes one line and then waits on a
    /// `ShellCommandGate` that the test never opens.
    ///
    /// Thus a read that lands after the line arrived certainly lands while the
    /// run is still going, and the test never races the end of the run. The
    /// test keeps the gate until it stopped the run.
    ///
    /// - Parameter state: The store the run records into.
    /// - Returns: The completion token of the run, the task that runs it, and
    ///   the gate that holds it.
    /// - Throws: What `ShellCommandGate.init` throws.
    private func startLiveRun(
        in state: ShellState
    ) throws -> (token: String, run: Task<ShellRunner.Outcome, Error>, gate: ShellCommandGate) {
        let runner = ShellRunner(state: state, registry: ProcessRegistry())
        let token = ToolContext.makeCompletionToken()
        let gate = try ShellCommandGate()
        let run = Task {
            try await runner.run(
                .init(
                    command: "echo \(Self.liveMarker); \(gate.waitCommand)",
                    completionToken: token))
        }
        return (token, run, gate)
    }

    /// Waits until the store holds the one line of the live run, and then
    /// reads one answer.
    ///
    /// The read goes through the verb under test, because what a live test
    /// proves is that the VERB answers for a run that still goes. The wait is
    /// for an event: `ShellState.waitForStoredLines` ends when the store wrote
    /// the line. The command waits on its gate after the line, thus the run
    /// still goes when the read lands.
    ///
    /// - Parameters:
    ///   - token: The completion token of the live run.
    ///   - state: The store the run records into.
    ///   - read: How to read one answer.
    /// - Returns: The answer.
    /// - Throws: What `read` throws.
    private func readAfterTheLine<Answer>(
        of token: String, in state: ShellState, read: () async throws -> Answer
    ) async throws -> Answer {
        await state.waitForStoredLines(commandID: token, atLeast: 1)
        return try await read()
    }

    // MARK: - The rendered surface

    /// eventplan.md § "Registration of capabilities: noun/verb" fixes the
    /// grammar of the surface, and `ToolAPIRenderer` synthesizes the runnable
    /// example from the arguments of each verb. Thus the two verbs render at
    /// `tools.shell.getLines` and `tools.shell.grepHistory`, each with an
    /// `@example` line that names its own qualified path.
    @Test("Each verb renders under the shell noun with a runnable example")
    func eachVerbRendersUnderTheShellNounWithARunnableExample() throws {
        let state = try makeState()
        let surface = try MultiTool.Builder(mode: .open)
            .addGroup(named: Self.shellNoun, [GetLines(state: state), GrepHistory(state: state)])
            .build()

        #expect(surface.entries.map(\.path) == [Self.getLinesPath, Self.grepHistoryPath])

        for path in [Self.getLinesPath, Self.grepHistoryPath] {
            let entry = try #require(surface.entries.first { $0.path == path })
            #expect(entry.qualifiedExample.hasPrefix("await tools.\(path)("))
            #expect(
                entry.block.contains("@example const r = await tools.\(path)("),
                "block was: \(entry.block)")
        }
    }

    // MARK: - getLines

    /// eventplan.md § "Consolidation of the siblings": the content plane
    /// answers "to a live background run (the files read while the child
    /// runs)". The runner writes each line the buffer completes into the store
    /// as the chunks arrive, thus the verb reads the output of a run that has
    /// not ended.
    @Test("getLines answers with the output a run wrote before it ended")
    func getLinesAnswersWithTheOutputARunWroteBeforeItEnded() async throws {
        let state = try makeState()
        let verb = GetLines(state: state)
        let live = try startLiveRun(in: state)

        try await endingShellRun(live.run) {
            let result = try await readAfterTheLine(of: live.token, in: state) {
                try await verb.call(arguments: GetLinesArguments(commandID: live.token))
            }

            #expect(result.lines == ["1: \(Self.liveMarker)"])
            #expect(result.status == CommandStatus.running.rawValue)
            #expect(result.correction == nil)
        }
    }

    @Test("getLines answers with the stored output of a run that ended")
    func getLinesAnswersWithTheStoredOutputOfARunThatEnded() async throws {
        let state = try makeState()
        let token = try await recordCompletedCommand(in: state, lines: Self.storedLines)

        let result = try await GetLines(state: state)
            .call(arguments: GetLinesArguments(commandID: token))

        #expect(result.commandID == token)
        #expect(result.lines == ["1: alpha", "2: beta", "3: gamma"])
        #expect(result.first == 1)
        #expect(result.last == Self.storedLines.count)
        #expect(result.status == CommandStatus.completed.rawValue)
        #expect(result.correction == nil)
    }

    @Test("getLines keeps the start and the end it is given")
    func getLinesKeepsTheStartAndTheEndItIsGiven() async throws {
        let state = try makeState()
        let token = try await recordCompletedCommand(in: state, lines: Self.storedLines)

        let result = try await GetLines(state: state).call(
            arguments: GetLinesArguments(
                commandID: token, start: Self.boundedRangeStart, end: Self.boundedRangeEnd))

        #expect(result.lines == ["2: beta", "3: gamma"])
        #expect(result.first == Self.boundedRangeStart)
        #expect(result.last == Self.boundedRangeEnd)
    }

    /// A token no command of this session ran under is a mistake the model can
    /// correct inside the answer. Thus the verb answers with a correction in
    /// band, and it never throws.
    @Test("getLines corrects a token no command of this session ran under")
    func getLinesCorrectsATokenNoCommandRanUnder() async throws {
        let state = try makeState()
        _ = try await recordCompletedCommand(in: state, lines: Self.storedLines)
        let unknown = ToolContext.makeCompletionToken()

        let result = try await GetLines(state: state)
            .call(arguments: GetLinesArguments(commandID: unknown))

        let correction = try #require(result.correction)
        #expect(correction.contains(unknown))
        #expect(result.lines.isEmpty)
        #expect(result.status == nil)
    }

    @Test("getLines corrects a line range it cannot read")
    func getLinesCorrectsALineRangeItCannotRead() async throws {
        let state = try makeState()
        let token = try await recordCompletedCommand(in: state, lines: Self.storedLines)

        let belowFirst = try await GetLines(state: state).call(
            arguments: GetLinesArguments(commandID: token, start: Self.unreadableStart))
        let endBeforeStart = try await GetLines(state: state).call(
            arguments: GetLinesArguments(
                commandID: token, start: Self.boundedRangeEnd, end: Self.boundedRangeStart))

        #expect(belowFirst.correction != nil)
        #expect(belowFirst.lines.isEmpty)
        #expect(endBeforeStart.correction != nil)
        #expect(endBeforeStart.lines.isEmpty)
    }

    // MARK: - grepHistory

    @Test("grepHistory finds a line in the history of the session")
    func grepHistoryFindsALineInTheHistoryOfTheSession() async throws {
        let state = try makeState()
        let token = try await recordCompletedCommand(in: state, lines: Self.storedLines)

        let result = try await GrepHistory(state: state)
            .call(arguments: GrepHistoryArguments(pattern: "beta"))

        #expect(result.total == 1)
        #expect(result.shown == 1)
        #expect(result.matches.map(\.text) == ["beta"])
        #expect(result.matches.map(\.commandID) == [token])
        #expect(result.matches.map(\.lineNumber) == [Self.boundedRangeStart])
        #expect(result.correction == nil)
    }

    /// The content plane answers for a run that is still going, and the two
    /// verbs read the same store, thus `grepHistory` finds a line before the
    /// run that wrote it ended.
    @Test("grepHistory finds the output a run wrote before it ended")
    func grepHistoryFindsTheOutputARunWroteBeforeItEnded() async throws {
        let state = try makeState()
        let verb = GrepHistory(state: state)
        let live = try startLiveRun(in: state)

        try await endingShellRun(live.run) {
            let result = try await readAfterTheLine(of: live.token, in: state) {
                try await verb.call(arguments: GrepHistoryArguments(pattern: Self.liveMarker))
            }

            #expect(result.total == 1)
            #expect(result.matches.map(\.text) == [Self.liveMarker])
            #expect(result.matches.map(\.commandID) == [live.token])
            #expect(result.correction == nil)
        }
    }

    /// The `limit`/`total` split is the point of the verb: `limit` caps how
    /// many matches come back, and `total` always reports every match, thus
    /// the model knows to raise `limit` when it was cut short.
    @Test("grepHistory keeps the limit and reports the total apart from it")
    func grepHistoryKeepsTheLimitAndReportsTheTotalApartFromIt() async throws {
        let state = try makeState()
        let lines = Array(repeating: Self.repeatedMatch, count: Self.repeatedMatchCount)
        _ = try await recordCompletedCommand(in: state, lines: lines)

        let result = try await GrepHistory(state: state).call(
            arguments: GrepHistoryArguments(
                pattern: Self.repeatedMatch, limit: Self.grepResultCap))

        #expect(result.shown == Self.grepResultCap)
        #expect(result.matches.count == Self.grepResultCap)
        #expect(result.total == Self.repeatedMatchCount)
    }

    @Test("grepHistory matches exact text when the caller asks for a literal")
    func grepHistoryMatchesExactTextWhenTheCallerAsksForALiteral() async throws {
        let state = try makeState()
        _ = try await recordCompletedCommand(in: state, lines: [Self.metacharacterLine])
        let verb = GrepHistory(state: state)

        let literal = try await verb.call(
            arguments: GrepHistoryArguments(pattern: Self.metacharacterPattern, literal: true))
        let asPattern = try await verb.call(
            arguments: GrepHistoryArguments(pattern: Self.metacharacterPattern))

        #expect(literal.total == 1)
        #expect(literal.matches.map(\.text) == [Self.metacharacterLine])
        // As a regular expression `[E0001]` is a character class, thus the
        // bracketed text itself is not there to be found.
        #expect(asPattern.total == 0)
    }

    @Test("grepHistory scopes to the token it is given")
    func grepHistoryScopesToTheTokenItIsGiven() async throws {
        let state = try makeState()
        let wanted = try await recordCompletedCommand(in: state, lines: [Self.repeatedMatch])
        _ = try await recordCompletedCommand(
            in: state, lines: [Self.repeatedMatch, Self.repeatedMatch])

        let result = try await GrepHistory(state: state).call(
            arguments: GrepHistoryArguments(pattern: Self.repeatedMatch, commandID: wanted))

        #expect(result.total == 1)
        #expect(result.matches.map(\.commandID) == [wanted])
    }

    /// A pattern that does not compile is an expected failure the model can
    /// recover from inside the answer, because it can rephrase the pattern.
    /// Thus the verb answers with a correction in band, and it never throws.
    @Test("grepHistory corrects a pattern that does not compile")
    func grepHistoryCorrectsAPatternThatDoesNotCompile() async throws {
        let state = try makeState()
        _ = try await recordCompletedCommand(in: state, lines: Self.storedLines)

        let result = try await GrepHistory(state: state)
            .call(arguments: GrepHistoryArguments(pattern: Self.uncompilablePattern))

        let correction = try #require(result.correction)
        #expect(correction.contains(Self.uncompilablePattern))
        #expect(result.matches.isEmpty)
        #expect(result.total == 0)
    }

    @Test("grepHistory corrects a token no command of this session ran under")
    func grepHistoryCorrectsATokenNoCommandRanUnder() async throws {
        let state = try makeState()
        _ = try await recordCompletedCommand(in: state, lines: Self.storedLines)
        let unknown = ToolContext.makeCompletionToken()

        let result = try await GrepHistory(state: state).call(
            arguments: GrepHistoryArguments(pattern: "beta", commandID: unknown))

        let correction = try #require(result.correction)
        #expect(correction.contains(unknown))
        #expect(result.matches.isEmpty)
        #expect(result.total == 0)
    }

    // MARK: - An output that is gone

    /// The host can remove its folder. Each verb then says that the output is
    /// gone, and it does not answer as for a command that printed nothing.
    @Test("an output that the host removed is a correction, and not an empty answer")
    func aRemovedOutputIsACorrection() async throws {
        let state = try makeState()
        let token = try await recordCompletedCommand(in: state, lines: ["word"])
        try FileManager.default.removeItem(at: try #require(await state.record(commandID: token)).output.folder)

        let read = try await GetLines(state: state).call(arguments: GetLinesArguments(commandID: token))
        #expect(read.correction?.contains("is gone") == true)
        let one = try await GrepHistory(state: state).call(
            arguments: GrepHistoryArguments(pattern: "word", commandID: token))
        #expect(one.correction?.contains("is gone") == true)
        let all = try await GrepHistory(state: state).call(arguments: GrepHistoryArguments(pattern: "word"))
        #expect(all.correction == nil)
        #expect(all.note?.contains(token) == true)
    }
}
