// `GetLines` — the `tools.shell.getLines` verb.
//
// A behavioral port of `../FoundationModelsShelltool/Sources/ShellTool/
// Operations/GetLines.swift`. The sibling is an `@Operation` that takes a
// `ShellContext`; this package has neither, thus the verb is a plain
// `FoundationModels.Tool` that holds the store it reads.
//
// eventplan.md § "Consolidation of the siblings": "Captured content lives in
// the store of the capability that owns it. Shell output stays in the
// per-session dotfolder. `tools.shell.getLines` and `tools.shell.grepHistory`
// read it as usual surface operations." They apply to a background run that is
// still going and to a completed run. Since 2026-12-06 the output is in the
// files of `ShellCommandOutput`.
//
// This verb is the CONTENT plane, and it is no run-plane surface. It reads what
// a run has written up to now, and it never waits for a run to write more. The
// sibling carries a `waitSeconds` long-poll for that; here the shared background
// engine owns the end of a run, and it delivers the terminal event of the run to
// the session as mail. Thus one design answers "when is this run done", and one
// answers "what did this run write".
//
// The identifier is the completion-token `String` of the run — the one string
// that is also the `commandID` of `ShellState` and the `correlationID` of the
// `RunPlane` of FoundationModelsExtras (see
// `ShellState.startCommand(_:commandID:)`). The verb mints nothing.
//
// `ShellRunner.consume` writes each chunk to the files of the command as it
// arrives. Thus a read of the files IS the read of the capture, and a run that
// is still going
// answers with the output it wrote before this read.
//
// A read has two outcomes: the lines, or a thrown error. An output that does not
// read, a token no command ran under, and a line range that reads nothing each
// throw, with a text that tells the repair. No result has an empty `lines` for
// such a read, because a snippet that returns only `lines.length` would tell the
// model that the command printed nothing.

import FoundationModels

/// The arguments of `tools.shell.getLines`: which run to read, and which lines
/// of it.
@Generable
struct GetLinesArguments {

    /// The completion token of the command whose output to read.
    @Guide(
        description:
            "The completion token of the command whose output to read — the identifier "
            + "shell.execute answered with.")
    var commandID: String

    /// The first line number to read, or `nil` for the first stored line.
    @Guide(description: "The first line number to read. Omit it to read from the first line.")
    var start: Int?

    /// The last line number to read, or `nil` for the last stored line.
    @Guide(description: "The last line number to read. Omit it to read to the last line.")
    var end: Int?
}

/// The result of `tools.shell.getLines`: the lines the read covered.
///
/// It has no state for a read that failed. Such a read throws.
@Generable(description: "the lines of one command.")
struct GetLinesResult {

    /// The completion token of the run these lines came from.
    var commandID: String

    /// The first line number the read covered, or `0` when it covered none.
    var first: Int

    /// The last line number the read covered, or `0` when it covered none.
    var last: Int

    /// The part of the output of the run that is not in the stored lines, or
    /// `nil` when each line is there. The text is `ShellOutputLoss.note`. It is before the
    /// lines, thus a cut of a long answer keeps it. See ``Execute/lossField``.
    var incompleteOutput: String?

    /// The lines the read covered, each one formatted `"{lineNumber}: {text}"`.
    var lines: [String]

    /// The status of the run now — `running`, `completed`, `killed`,
    /// `timed_out` or `output_failed`.
    ///
    /// This is how the model learns whether more output is still to come:
    /// `running` says to read again later, and any other value says the run
    /// wrote everything it is going to write.
    var status: String

    /// The session that ran the command, or `nil` when its capability named
    /// none. Sessions that share a working
    /// directory share one history, thus this says whose run it was.
    var sessionID: String?

    /// How the token was read, or `nil` when it named the command itself: a
    /// `runCode` token reads the last command its snippet started, and the
    /// note names each one.
    var note: String? = nil
}

extension GetLines {

    /// The number the store counts the lines of one command from.
    private static let firstLineNumber = 1

    /// The bound each end of an empty range carries, because no line number
    /// stands there.
    private static let emptyRangeBound = 0

    /// Reads the requested lines of one run out of the store.
    ///
    /// The range is examined first, because a range that reads nothing is wrong
    /// for a known token and for an unknown one alike.
    ///
    /// - Parameter arguments: The run to read, and the lines of it.
    /// - Returns: The lines the read covered.
    /// - Throws: `ShellStateError` for a range that reads nothing, for a token no
    ///   command ran under, and for an output that does not read.
    func call(arguments: GetLinesArguments) async throws -> GetLinesResult {
        let start = arguments.start ?? Self.firstLineNumber
        if let repair = Self.rangeRepair(start: start, end: arguments.end) {
            throw ShellStateError.invalidRange(repair)
        }

        var note: String?
        var record = await state.record(commandID: arguments.commandID)
        if record == nil {
            // A snippet token: read the last command the snippet started
            // (dotask24 django__django-13447 seq 661).
            let held = await state.records(heldBy: arguments.commandID)
            record = held.last
            if !held.isEmpty { note = Self.snippetTokenNote(arguments.commandID, held: held) }
        }
        guard let record else { throw ShellStateError.unknownCommand(arguments.commandID) }

        let lines: [LogLine]
        do {
            lines = try await state.getLines(commandID: record.id, start: start, end: arguments.end)
        } catch let error as ShellStateError {
            // A snippet can catch the error, and its answer tells it.
            OutputLossRecord.current?.add(record, in: state, readFailure: error.readFailureReason)
            throw error
        }
        OutputLossRecord.current?.add(record, in: state)
        return GetLinesResult(
            commandID: record.id,
            first: lines.first?.lineNumber ?? Self.emptyRangeBound,
            last: lines.last?.lineNumber ?? Self.emptyRangeBound,
            incompleteOutput: record.output.loss?.note,
            lines: lines.map { "\($0.lineNumber): \($0.text)" },
            status: record.status.rawValue,
            sessionID: record.owner,
            note: note
        )
    }

    /// What a read of a snippet token says about the commands it started.
    ///
    /// - Parameters:
    ///   - token: The token of the `runCode` run the read named.
    ///   - held: The commands of that run, oldest first; not empty.
    /// - Returns: The note.
    private static func snippetTokenNote(_ token: String, held: [CommandRecord]) -> String {
        guard held.count > 1, let last = held.last else {
            return "\(token) is the token of a runCode snippet; these are the lines of the command it ran."
        }
        let list = held.map { "\($0.id) (\($0.command))" }.joined(separator: ", ")
        return "\(token) is the token of a runCode snippet that ran \(held.count) commands: \(list). "
            + "These are the lines of the last one, \(last.id); read another by its commandID."
    }

    /// Why a `start...end` range reads nothing, or `nil` when the range is
    /// readable.
    ///
    /// - Parameters:
    ///   - start: The first line number the read asks for.
    ///   - end: The last line number the read asks for, or `nil` for no upper
    ///     bound.
    /// - Returns: The repair, or `nil`.
    private static func rangeRepair(start: Int, end: Int?) -> String? {
        if start < firstLineNumber {
            return "The store counts the lines of one command from \(firstLineNumber), thus a "
                + "start of \(start) reads nothing. Ask for a start of \(firstLineNumber) or more."
        }
        if let end, end < start {
            return "The end \(end) stands before the start \(start), thus the range reads nothing. "
                + "Ask for an end of \(start) or more."
        }
        return nil
    }
}

/// Reads the captured output of one shell run by line number.
///
/// ```swift
/// // In a snippet the model writes:
/// //   const tail = await tools.shell.getLines({ commandID: token, start: 40 });
/// ```
///
/// The store it reads is the store the capability owns, thus each verb of one
/// capability answers for the same session.
struct GetLines: Tool {

    /// The verb this tool renders as, which the shell noun stands in front of:
    /// `tools.shell.getLines`.
    let name = "getLines"

    /// The usage instructions, as the model reads them.
    let description = """
        getLines shows what a command printed: its output, the log it wrote, the report a \
        failing test left behind. That output is not a file on disk, thus this verb reads it \
        and the file verbs cannot. It reads the captured output of one shell command, by line \
        number. commandID is the completion token of that command. It reads a command that is \
        still going and a command that ended alike: the status field says which, and `running` \
        means more output is still to come. When incompleteOutput is there, a part of the output \
        is missing from the stored lines, and the text tells why. Omit start and end to read \
        the whole output. A token \
        no command of this session ran under, a range that reads nothing, and an output that \
        cannot be read each give an error — read it, correct the call, and ask again.
        """

    /// The store this verb reads, which the shell capability owns.
    let state: ShellState

    /// Makes the verb over one store.
    ///
    /// - Parameter state: The history and output store of the shell capability.
    init(state: ShellState) {
        self.state = state
    }
}
