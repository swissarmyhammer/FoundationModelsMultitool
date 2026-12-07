// `GrepHistory` — the `tools.shell.grepHistory` verb.
//
// A behavioral port of `../FoundationModelsShelltool/Sources/ShellTool/
// Operations/GrepHistory.swift`. The sibling is an `@Operation` that takes a
// `ShellContext`; this package has neither, thus the verb is a plain
// `FoundationModels.Tool` that holds the store it searches.
//
// eventplan.md § "Consolidation of the siblings" keeps this verb beside
// `tools.shell.getLines` on the CONTENT plane: it reads the captured output
// that stays in the per-session dotfolder, for a run that is still going and
// for a run that ended alike. It answers no question about the life of a run,
// which the shared background engine owns.
//
// The scan itself is `ShellState.grep`, which owns the compilation of the
// pattern, the optional escape for a literal match, the filter by run, and the
// cap. This file holds the shape of the answer and nothing else, thus the two
// readers of the log cannot drift apart.
//
// The `total`/`shown` split is the point of the verb: `limit` caps how many
// matches come back, and `total` always reports every match, thus the model
// knows to raise `limit` when it was cut short.
//
// A search has two outcomes: the matches, or a thrown error. A pattern that does
// not compile, a token no command ran under, and a search where not one output
// reads each throw, with a text that tells the repair. Thus a `total` of 0 always
// means that the search found no match.
//
// A search over more commands continues after an output that does not read.
// `unreadCommands` names each such command for a direct caller, and the answer of
// `runCode` names it for the model (`OutputLossRecord`).

import FoundationModels

/// The arguments of `tools.shell.grepHistory`: what to search for, and how far.
@Generable
struct GrepHistoryArguments {

    /// The regular expression, or the exact text when `literal` is `true`.
    @Guide(
        description:
            "The regular expression to match against the captured output. With literal true it is "
            + "matched as exact text instead, thus no escaping is needed.")
    var pattern: String

    /// `true` to match `pattern` as exact text, or `nil` for a regular
    /// expression.
    @Guide(
        description:
            "Match the pattern as exact text instead of as a regular expression. Omit it for a "
            + "regular expression.")
    var literal: Bool?

    /// The completion token to search inside, or `nil` for each command of
    /// this session.
    @Guide(
        description:
            "The completion token of one command to search inside. Omit it to search every "
            + "command of this session.")
    var commandID: String?

    /// The cap on the matches that come back, or `nil` for the cap of the
    /// store.
    @Guide(description: "The most matches to answer with. Omit it for the default cap.")
    var limit: Int?
}

/// One matching line of `tools.shell.grepHistory`.
@Generable(description: "one matching line of the captured output.")
struct GrepHistoryMatch {

    /// The completion token of the run this line belongs to.
    var commandID: String

    /// The line number inside that run, counted from 1.
    var lineNumber: Int

    /// The text of the matching line, with its trailing whitespace dropped.
    var text: String

    /// The session that ran the command, or `nil` when its capability named
    /// none. Sessions that share a working directory share one history, thus
    /// this says whose run the line came from.
    var sessionID: String?
}

/// One command whose output a search of `tools.shell.grepHistory` could not read.
@Generable(description: "one command whose output the search could not read.")
struct GrepHistoryUnreadCommand {

    /// The completion token of the command.
    var commandID: String

    /// Why its output did not read.
    var reason: String
}

/// The result of `tools.shell.grepHistory`: the matches the search found.
///
/// It has no state for a search that failed. Such a search throws. At least one
/// output was read, or the history has no command.
@Generable(description: "the matching lines of the captured output.")
struct GrepHistoryResult {

    /// Which of the searched commands have output that the search did not see,
    /// because it is not in the stored lines, or `nil` when there is none. A
    /// match can be in that part, thus the text is also there when the search
    /// found no match. See ``Execute/lossField``.
    var incompleteOutput: String?

    /// The commands that the search could not read, or `nil` when it read each
    /// one. A match can be in their output.
    var unreadCommands: [GrepHistoryUnreadCommand]?

    /// The matching lines, capped at the limit the caller gave.
    var matches: [GrepHistoryMatch]

    /// How many matches `matches` carries.
    var shown: Int

    /// How many matches the scan found, which the limit does not change. A
    /// `total` over `shown` says the answer was cut short, thus a higher
    /// `limit` shows more.
    var total: Int
}

extension GrepHistory {

    /// Searches the captured output of this session.
    ///
    /// - Parameter arguments: What to search for, and how far.
    /// - Returns: The matches the search found.
    /// - Throws: `ShellStateError` for a token no command ran under, for a pattern
    ///   that does not compile, and when not one of the searched outputs reads.
    func call(arguments: GrepHistoryArguments) async throws -> GrepHistoryResult {
        let found = try await state.grep(
            pattern: arguments.pattern,
            literal: arguments.literal ?? false,
            commandID: arguments.commandID,
            limit: arguments.limit
        )
        for command in found.commands {
            OutputLossRecord.current?.add(
                command, in: state, readFailure: found.readErrors[command.id]?.readFailureReason)
        }
        if let error = Self.error(ofUnreadSearch: found) { throw error }

        let owners = Dictionary(found.commands.map { ($0.id, $0.owner) }, uniquingKeysWith: { first, _ in first })
        let matches = found.results.map {
            GrepHistoryMatch(
                commandID: $0.commandID, lineNumber: $0.lineNumber, text: $0.text,
                sessionID: owners[$0.commandID] ?? nil)
        }
        let unread = found.commands.compactMap { command in
            found.readErrors[command.id].map {
                GrepHistoryUnreadCommand(commandID: command.id, reason: $0.readFailureReason)
            }
        }
        return GrepHistoryResult(
            incompleteOutput: Self.lossNote(of: found.commands), unreadCommands: unread.isEmpty ? nil : unread,
            matches: matches, shown: matches.count, total: found.total)
    }

    /// The error of a search that read not one output.
    ///
    /// - Parameter found: What the store found.
    /// - Returns: The error, or `nil` when an output was read, and for a history
    ///   with no command.
    private static func error(ofUnreadSearch found: GrepResults) -> ShellStateError? {
        guard let first = found.commands.first, let error = found.readErrors[first.id],
            found.readErrors.count == found.commands.count
        else { return nil }
        return found.commands.count == 1
            ? error : .noOutputReadable(found.commands.map(\.id), firstReason: error.readFailureReason)
    }

    /// What the answer says about the searched commands that lost output.
    ///
    /// - Parameter commands: The searched commands.
    /// - Returns: The text, or `nil` when there is none.
    private static func lossNote(of commands: [CommandRecord]) -> String? {
        let notes = commands.compactMap { command in
            command.output.loss.map { OutputLossRecord.note($0.note, ofCommands: [command.id]) }
        }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }
}

/// Searches the captured output of this session's shell runs.
///
/// ```swift
/// // In a snippet the model writes:
/// //   const hits = await tools.shell.grepHistory({ pattern: "error", limit: 20 });
/// ```
///
/// The store it searches is the store the capability owns, thus each verb of
/// one capability answers for the same session.
struct GrepHistory: Tool {

    /// The verb this tool renders as, which the shell noun stands in front of:
    /// `tools.shell.grepHistory`.
    let name = "grepHistory"

    /// The usage instructions, as the model reads them.
    let description = """
        grepHistory finds a line in what the commands of this session printed — an error message, \
        the name of a failing test, a warning — over one command or over every command at once. \
        It searches the captured output of this session's shell commands, line by line, with a \
        regular expression — or with exact text when literal is true. Give commandID to search \
        inside one command, and omit it to search every command. shown is how many matches came \
        back and total is how many there are, thus a total over shown means a higher limit shows \
        more. When incompleteOutput is there, a part of the output of a searched command was not \
        searched, because it is not stored as lines, and a match can be in that part. \
        unreadCommands names each command whose output could not be read, with the reason. A pattern \
        that does not compile, a token no command of this session ran under, and a search where \
        not one output could be read each give an error — read it, correct the call, and \
        ask again.
        """

    /// The store this verb searches, which the shell capability owns.
    let state: ShellState

    /// Makes the verb over one store.
    ///
    /// - Parameter state: The history and output store of the shell capability.
    init(state: ShellState) {
        self.state = state
    }
}
