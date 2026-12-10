// The operations of the `shell` tool — `run shell`, `read shell` and
// `search shell` — and their shared context, the three verbs of one runner.
//
// Each operation is a verb of `tools.shell` and nothing else: `run shell`
// calls `Execute`, `read shell` calls `GetLines`, and `search shell` calls
// `GrepHistory`. Thus the rules of a run, of a read and of a search stay in one
// place, and the two surfaces cannot drift apart.
//
// Each answer is the JSON text of the answer of the verb. A refusal of
// `Execute` stays in band as a `correction` field. An error of `GetLines` and
// of `GrepHistory` stays in band in the same shape: a direct call must not end
// the turn of the model on an error that the model can correct. The verbs of
// `tools.shell` still throw it.

import FoundationModels
import FoundationModelsExtras
import Operations

/// The three verbs of the shell over one runner: the verbs of
/// `ShellCapability`, and the context of the operations of ``ShellTool``.
///
/// Each verb reads the store of the runner, thus `read shell` and
/// `search shell` read what `run shell` wrote.
struct ShellVerbs: Sendable {
    /// The verb that runs a command.
    let execute: Execute

    /// The verb that reads the stored output of a command by line number.
    let getLines: GetLines

    /// The verb that searches the stored output.
    let grepHistory: GrepHistory

    /// Makes the verbs over one runner.
    ///
    /// - Parameter runner: The runner each command spawns through. The two
    ///   content-plane verbs take its store.
    init(runner: ShellRunner) {
        execute = Execute(runner: runner)
        getLines = GetLines(state: runner.state)
        grepHistory = GrepHistory(state: runner.state)
    }

    /// The three verbs, in the order they render under `tools.shell`.
    var tools: [any Tool] {
        [execute, getLines, grepHistory]
    }

    /// The JSON text of the answer of a content-plane verb, or the correction
    /// of its error.
    ///
    /// The text of an answer is the text that a snippet reads as the same
    /// object. An error of the store (`ShellStateError`) is the `correction`
    /// of `Execute`, with the text of the error, which tells the repair.
    ///
    /// - Parameter call: The call of `GetLines` or `GrepHistory`.
    /// - Returns: The JSON text of the answer, or of the correction.
    /// - Throws: Each error of the call that is not a `ShellStateError`, for
    ///   example `CancellationError`, and what
    ///   `ArgumentMarshaler.renderOutput(_:)` throws.
    static func text<Answer: PromptRepresentable>(of call: () async throws -> Answer) async throws -> String {
        do {
            return ResultRenderer.serialize(try ArgumentMarshaler.renderOutput(try await call()))
        } catch let error as ShellStateError {
            return Execute.corrected(error.description)
        }
    }
}

/// Runs one shell command (`run shell`, also `start shell` and `use shell`).
@Generable
@Operation(
    verb: "run", noun: "shell",
    description: """
        Run one shell command with /bin/sh -c: the test suite, one failing test, the build, a script, git status, \
        git diff, or any other program. A command that ends within a few seconds answers with its report: its \
        commandID, its status, its exit code and the last lines of its output. A command that runs longer \
        continues in the background, and the answer is pending. \(PendingRunEnvelope.pendingWorkInstruction) \
        Give the commandID to read shell to read each line of the output, and to search shell to search it. When \
        incompleteOutput is there, a part of the output is missing from the stored lines, and the text tells why. \
        A command that is empty or too long for the system, an environment that is not a JSON object of strings, \
        and an environment value with a null byte, a carriage return or a line feed each come back as a \
        correction: read it, correct the call, and ask again.
        """,
    mount: Execute.backgroundMount, facts: InnerCallFacts.shellFacts, exposure: .tool)
struct RunShell {
    /// The command line that goes to `sh -c`.
    @Guide(description: ShellParameterText.command)
    var command: String

    /// The time limit in seconds, or `nil` for no limit.
    @Guide(description: ShellParameterText.timeout)
    var timeout: Int?

    /// The directory the command runs in, or `nil` for the default directory.
    @Guide(description: ShellParameterText.workingDirectory)
    var workingDirectory: String?

    /// The extra environment variables as JSON text, or `nil` for none.
    @Guide(description: ShellParameterText.environment)
    var environment: String?
}

extension RunShell {
    /// Runs the command through `Execute`.
    ///
    /// - Parameter verbs: The verbs of the tool.
    /// - Returns: The report of the run, or the correction of a request that
    ///   `Execute` refuses.
    /// - Throws: What `Execute.call(arguments:)` throws.
    func execute(in verbs: ShellVerbs) async throws -> String {
        try await verbs.execute.call(
            arguments: ExecuteArguments(
                command: command, timeout: timeout, workingDirectory: workingDirectory, environment: environment))
    }
}

/// Reads the stored output of one command by line number (`read shell`).
@Generable
@Operation(
    verb: "read", noun: "shell",
    description: """
        Read the stored output of one shell command by line number: what the command printed, the log it wrote, \
        the report a failing test left. Give start and end for a range, the same start and end for one line, or \
        neither for each line. Each line is "N: text". The status tells whether the command still runs: running \
        means more output is still to come. When incompleteOutput is there, a part of the output is missing from \
        the stored lines, and the text tells why. A commandID that no command ran under, a range that reads \
        nothing, and an output that cannot be read each come back as a correction: read it, correct the call, and \
        ask again.
        """,
    isReadOnly: true, exposure: .tool)
struct ReadShell {
    /// The completion token of the command whose output to read.
    @Guide(description: ShellParameterText.readCommandID)
    var commandID: String

    /// The first line number to read, or `nil` for the first stored line.
    @Guide(description: LineRange.startText)
    var start: Int?

    /// The last line number to read, or `nil` for the last stored line.
    @Guide(description: LineRange.endText)
    var end: Int?
}

extension ReadShell {
    /// Reads the lines through `GetLines`.
    ///
    /// - Parameter verbs: The verbs of the tool.
    /// - Returns: The JSON text of the lines, or the correction of an error
    ///   of `GetLines`.
    /// - Throws: What ``ShellVerbs/text(of:)`` throws.
    func execute(in verbs: ShellVerbs) async throws -> String {
        try await ShellVerbs.text {
            try await verbs.getLines.call(arguments: GetLinesArguments(commandID: commandID, start: start, end: end))
        }
    }
}

/// Searches the stored output of the commands of this session
/// (`search shell`).
@Generable
@Operation(
    verb: "search", noun: "shell",
    description: """
        Search the stored output of the shell commands of this session line by line, for an error message, the \
        name of a failing test or a warning: with a regular expression, or with exact text when literal is true. \
        Give commandID to search one command, and omit it to search each command. The matches come in pages: limit \
        is the most matches of the page, and the nextCursor of a page, sent as cursor with the same pattern, literal \
        and commandID, gives the next page. shown is how many matches the page has and total is how many matches \
        the whole output has. When \
        incompleteOutput is there, a part of the output of a searched command is not stored as lines, and a match \
        can be in that part. unreadCommands names each command whose output could not be read, with the reason. \
        A limit below 1, a cursor of another search, a pattern that does not compile, a commandID that no command \
        ran under, and a search where no output \
        could be read each come back as a correction: read it, correct the call, and ask again.
        """,
    isReadOnly: true, exposure: .tool)
struct SearchShell {
    /// The regular expression, or the exact text when `literal` is `true`.
    @Guide(description: ShellParameterText.pattern)
    var pattern: String

    /// `true` to match `pattern` as exact text, or `nil` for a regular
    /// expression.
    @Guide(description: ShellParameterText.literal)
    var literal: Bool?

    /// The completion token to search inside, or `nil` for each command.
    @Guide(description: ShellParameterText.searchCommandID)
    var commandID: String?

    /// The most matches of the page, or `nil` for `ListPaging.defaultSize`.
    @Guide(description: ListPaging.limitText)
    var limit: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    @Guide(description: ListPaging.cursorText)
    var cursor: String?
}

extension SearchShell {
    /// Searches the output through `GrepHistory`.
    ///
    /// - Parameter verbs: The verbs of the tool.
    /// - Returns: The JSON text of the matches, or the correction of an error
    ///   of `GrepHistory`.
    /// - Throws: What ``ShellVerbs/text(of:)`` throws.
    func execute(in verbs: ShellVerbs) async throws -> String {
        try await ShellVerbs.text {
            try await verbs.grepHistory.call(
                arguments: GrepHistoryArguments(
                    pattern: pattern, literal: literal, commandID: commandID, limit: limit, cursor: cursor))
        }
    }
}
