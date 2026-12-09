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
// page. This file holds the shape of the answer and nothing else, thus the two
// readers of the log cannot drift apart.
//
// The matches come in pages of `ListPaging.defaultSize` with a cursor: the
// decision of the user of 2026-12-07 (card `01M988B2M8R3ZCWRV2Z9W21DQJ`).
// `limit` and `cursor` are the names of a page of each tool verb
// (`ListPaging.limitText`, `ListPaging.cursorText`); `limit` has no maximum.
// The cursor is a keyset on the place of the last match of the page (the
// command, then the line), thus new output between two calls does not move a
// page. `total` reports each match of the scan. A call that a host mounts
// directly has a text budget; a page that does not fit in it gives the matches
// that fit, and `nextCursor` names the first match that was cut
// (`ModelTextRoom+Pages.swift`).
//
// A search has two outcomes: the matches, or a thrown error. A `limit` below 1, a
// cursor of another search, a pattern that does not compile, a token no command
// ran under, and a search where not one output reads each throw, with a text that tells the repair. Thus a `total` of 0 always
// means that the search found no match.
//
// A search over more commands continues after an output that does not read.
// `unreadCommands` names each such command for a direct caller, and the answer of
// `runCode` names it for the model (`OutputLossRecord`).

import FoundationModels
import FoundationModelsExtras

/// The arguments of `tools.shell.grepHistory`: what to search for, and how far.
@Generable
struct GrepHistoryArguments {

    /// The regular expression, or the exact text when `literal` is `true`.
    @Guide(description: ShellParameterText.pattern)
    var pattern: String

    /// `true` to match `pattern` as exact text, or `nil` for a regular
    /// expression.
    @Guide(description: ShellParameterText.literal)
    var literal: Bool?

    /// The completion token to search inside, or `nil` for each command of
    /// this session.
    @Guide(description: ShellParameterText.searchCommandID)
    var commandID: String?

    /// The most matches of the page, or `nil` for `ListPaging.defaultSize`.
    @Guide(description: ListPaging.limitText)
    var limit: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    @Guide(description: ListPaging.cursorText)
    var cursor: String?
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

    /// One page of the matching lines.
    var matches: [GrepHistoryMatch]

    /// How many matches `matches` carries.
    var shown: Int

    /// How many matches the scan found, which the size and the cursor of the
    /// page do not change.
    var total: Int

    /// The cursor of the next page, or `nil` when no match follows.
    var nextCursor: String?
}

extension GrepHistory {

    /// Searches the captured output of this session.
    ///
    /// - Parameter arguments: What to search for, and the page.
    /// - Returns: One page of the matches the search found.
    /// - Throws: `ShellStateError` for a page size below 1, for a cursor of
    ///   another search, for a token no command ran under, for a pattern that
    ///   does not compile, and when not one of the searched outputs reads;
    ///   `CancellationError` when the task of the call is cancelled.
    func call(arguments: GrepHistoryArguments) async throws -> GrepHistoryResult {
        let found = try await state.grep(
            pattern: arguments.pattern,
            literal: arguments.literal ?? false,
            commandID: arguments.commandID,
            limit: arguments.limit,
            cursor: arguments.cursor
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
        let whole = GrepHistoryResult(
            incompleteOutput: Self.lossNote(of: found.commands), unreadCommands: unread.isEmpty ? nil : unread,
            matches: matches, shown: matches.count, total: found.total, nextCursor: found.page.nextCursor)
        return try await ModelTextRoom.fitPage(
            whole, count: matches.count, in: ToolContext.current?.modelTextBudget,
            text: { $0.generatedContent.jsonString }, cut: Self.lineCut
        ) { count in
            var shown = whole
            shown.matches = Array(matches.prefix(count))
            shown.shown = shown.matches.count
            shown.nextCursor = found.page.cursor(afterShowing: count)
            return shown
        }
    }

    /// The cut of a page whose first match alone does not fit: the text of
    /// that line, with a mark that names the verb with the whole line.
    private static let lineCut = ModelTextRoom.PageCut<GrepHistoryResult>(
        parts: { page in
            page.matches.prefix(1).map { match in
                ModelTextRoom.Part(text: match.text) { _ in
                    "The whole line is line \(match.lineNumber) of tools.shell.getLines with commandID "
                        + "\(match.commandID)."
                }
            }
        },
        showing: { page, texts in
            var shown = page
            if let text = texts.first?.text, !shown.matches.isEmpty { shown.matches[0].text = text }
            return shown
        })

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
/// //   const more = await tools.shell.grepHistory({ pattern: "error", limit: 20, cursor: hits.nextCursor });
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
        inside one command, and omit it to search every command. The matches come in pages: \
        limit is the most matches of the page (the default is \(ListPaging.defaultSize)), and the \
        nextCursor of a page, sent as cursor with the same pattern, literal and commandID, gives \
        the next page. New output between two calls does not move the pages. shown is how many \
        matches the page has and total is how many matches the whole output has. When incompleteOutput is there, a part of the output of a searched command was not \
        searched, because it is not stored as lines, and a match can be in that part. \
        unreadCommands names each command whose output could not be read, with the reason. A limit \
        below 1, a cursor of another search, a pattern that does not compile, a token no command \
        of this session ran under, and a search where \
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
