import Foundation
import Synchronization

/// A tool that gives the output of shell commands, and that can tell in its
/// result that a part of the output is missing.
///
/// Each verb of the shell capability is one, and a test compares the two lists.
protocol OutputLossTelling: Sendable {
    /// The notes about missing output in one result of this tool.
    ///
    /// - Parameter fields: The fields of the value that a snippet gets.
    /// - Returns: Each note, with the name of its command, or an empty list.
    func lossNotes(in fields: [String: InterpreterValue]) -> [String]
}

/// The missing output that the `tools.*` calls of one `runCode` invocation told,
/// and the notice that gives it to the model.
///
/// **The gap this closes.** A shell verb tells a loss in a field of its result.
/// But a snippet most often returns only a text of the result (`r.stdout`, a
/// count, a filtered list, the value of a Python program), and the field stays
/// behind. The model then reads a partial output as the whole output. Thus the
/// answer of `runCode` itself tells each loss, whatever the snippet returned, and
/// no snippet text and no alias must do it.
///
/// A nested `tools.runCode` run uses the record of the outer run, because only
/// the outer result reaches the model (see `MultiTool.EnclosingRun`).
///
/// A reference type guarded by a `Mutex`, for the reason of
/// ``PendingInnerCalls``.
final class OutputLossRecord: Sendable {
    /// The first sentence of the notice.
    static let noticeLead = "A command of this snippet has output that the result does not hold."

    /// Each note, in the order of the calls, with no note two times.
    private let notes = Mutex<[String]>([])

    /// The note of one command, with the name of the command.
    ///
    /// - Parameters:
    ///   - note: The note.
    ///   - commandID: The completion token of the command.
    /// - Returns: The text.
    static func note(_ note: String, ofCommand commandID: String) -> String {
        "Command \(commandID): \(note)"
    }

    /// Records the missing output that one result tells.
    ///
    /// - Parameters:
    ///   - value: The value that the call gave.
    ///   - telling: The tool that gave it.
    func record(_ value: InterpreterValue, of telling: any OutputLossTelling) {
        guard case .object(let fields) = value else { return }
        add(telling.lossNotes(in: fields))
    }

    /// Records the missing output that the report of an ended run tells.
    ///
    /// `status(token)` and `cancel(token)` give the report of a command as a
    /// JSON text in `detail`. A text that the budget cut is not JSON, thus a
    /// snippet can give it only as it is, with the loss in it.
    ///
    /// - Parameter value: The value for the snippet.
    /// - Returns: `value`.
    func recordingReport(in value: InterpreterValue) -> InterpreterValue {
        if case .object(let run) = value, case .string(let detail)? = run["detail"],
            let report = try? JSONDecoder().decode([String: InterpreterValue].self, from: Data(detail.utf8)),
            report[Execute.commandIDField] != nil, report[Execute.commandIDField] == run["completionToken"]
        {
            add(Execute.lossNotes(inReport: report))
        }
        return value
    }

    /// The notice, or `nil` when no call told a loss.
    var notice: String? {
        let notes = notes.withLock { $0 }
        return notes.isEmpty ? nil : ([Self.noticeLead] + notes).joined(separator: "\n")
    }

    /// Adds the notes that are not there.
    private func add(_ new: [String]) {
        notes.withLock { notes in
            for note in new where !notes.contains(note) { notes.append(note) }
        }
    }
}
