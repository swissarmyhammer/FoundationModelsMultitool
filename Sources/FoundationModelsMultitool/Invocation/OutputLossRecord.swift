import FoundationModelsExtras
import Synchronization

/// The commands whose output one `runCode` invocation read, and the notice that
/// tells the model which part of that output it did not get.
///
/// **The gap this closes.** A shell verb tells a loss in a field of its result,
/// and a read that fails is an error. But a snippet most often returns only a
/// text of the result (`r.stdout`, a count, a filtered list, the value of a
/// Python program), or it catches the error, and the fact stays behind. The model
/// then reads a partial output as the whole output. Thus the answer of `runCode`
/// itself tells each loss, whatever the snippet returned.
///
/// **The facts are values, and no text.** Each shell verb gives its command to
/// ``current``. The record keeps the command and its store, and it reads the state
/// at the end of the run. Thus each command has one entry with its last state,
/// also when a snippet reads it many times. No part of the record comes from the
/// text or the JSON of a result, thus a cut of that text changes nothing.
///
/// A nested `tools.runCode` run uses the record of the outer run, because only
/// the outer result reaches the model (see `MultiTool.EnclosingRun`).
///
/// A reference type guarded by a `Mutex`, for the reason of
/// ``PendingInnerCalls``.
final class OutputLossRecord: Sendable {
    /// The record of the snippet whose `tools.*` call runs now, or `nil` when no
    /// snippet made the call.
    @TaskLocal static var current: OutputLossRecord?

    /// The first sentence of the notice.
    static let noticeLead = "A command of this snippet has output that the result does not hold."

    /// One command whose output the snippet read.
    fileprivate struct Entry {
        /// The store of the command.
        let store: ShellState

        /// The last record of the command that is known.
        var command: CommandRecord

        /// Why a read of the output failed, or `nil` when each read was good.
        var readFailure: String?
    }

    /// The entries by the completion token of the command, and the order of the
    /// first reads.
    private struct Entries {
        var order: [String] = []
        var byID: [String: Entry] = [:]

        /// Adds a read. A failure that is there stays.
        mutating func add(_ entry: Entry) {
            let id = entry.command.id
            let known = byID[id]
            if known == nil { order.append(id) }
            byID[id] = entry
            byID[id]?.readFailure = entry.readFailure ?? known?.readFailure
        }

        /// The entries in their order.
        var inOrder: [Entry] { order.compactMap { byID[$0] } }
    }

    /// The commands.
    private let entries = Mutex(Entries())

    /// The records of the runs of the same tool that ended.
    private let endedRuns: EndedRuns

    /// Makes an empty record.
    ///
    /// - Parameter endedRuns: The records of the runs of the same tool that ended.
    init(endedRuns: EndedRuns = EndedRuns()) {
        self.endedRuns = endedRuns
    }

    // MARK: - The reads

    /// Records a read of the output of a command.
    ///
    /// - Parameters:
    ///   - command: The record of the command.
    ///   - store: The store of the command.
    ///   - readFailure: Why the read failed, or `nil` for a good read.
    func add(_ command: CommandRecord, in store: ShellState, readFailure: String? = nil) {
        entries.withLock { $0.add(Entry(store: store, command: command, readFailure: readFailure)) }
    }

    /// Records a read of the report of a run that can be in the background: the
    /// run of a command, or the run of a snippet with its own record.
    ///
    /// - Parameters:
    ///   - token: The completion token of the run.
    ///   - stores: The stores of the shell verbs of this run.
    func addReport(ofRun token: String, from stores: [ShellState]) async {
        for entry in endedRuns.entries(ofRun: token) { entries.withLock { $0.add(entry) } }
        for store in stores {
            guard let command = await store.record(commandID: token) else { continue }
            add(command, in: store, readFailure: command.reportReadFailure)
        }
    }

    /// Keeps this record under the completion token of its run, thus a later
    /// snippet that reads the report of the run gets the same commands.
    ///
    /// - Parameter token: The completion token of the run.
    func keep(asRun token: String) {
        endedRuns.keep(entries.withLock(\.inOrder), ofRun: token)
    }

    // MARK: - The notice

    /// Makes the notice, with the state that each command has now.
    ///
    /// - Returns: The notice, or `nil` when the snippet got each output.
    func notice() async -> String? {
        // One command has at most one line for each text. Commands with the same
        // text share the line.
        var texts: [String] = []
        var commands: [String: [String]] = [:]
        for entry in entries.withLock(\.inOrder) {
            // A store that does not have the command now leaves the last record.
            let command = await entry.store.record(commandID: entry.command.id) ?? entry.command
            let failure = entry.readFailure.map { Self.note(ofReadFailure: $0, of: command) }
            let notes = [failure, command.output.loss?.note].compactMap { $0 }
            guard !notes.isEmpty else { continue }
            let text = notes.joined(separator: " ")
            if commands[text] == nil { texts.append(text) }
            commands[text, default: []].append(command.id)
        }
        guard !texts.isEmpty else { return nil }
        let lines = texts.map { Self.note($0, ofCommands: commands[$0] ?? []) }
        return ([Self.noticeLead] + lines).joined(separator: "\n")
    }

    /// The note of one or more commands, with their names.
    ///
    /// - Parameters:
    ///   - note: The note.
    ///   - commandIDs: The completion tokens of the commands.
    /// - Returns: The text.
    static func note(_ note: String, ofCommands commandIDs: [String]) -> String {
        "Command \(commandIDs.joined(separator: ", ")): \(note)"
    }

    /// The note about a read that failed. It tells how the command ended, thus the
    /// model does not run it again to learn this.
    ///
    /// - Parameters:
    ///   - reason: Why the read failed.
    ///   - command: The record of the command.
    /// - Returns: The text.
    static func note(ofReadFailure reason: String, of command: CommandRecord) -> String {
        let exitCode = command.exitCode.map { ", exit code \($0)" } ?? ""
        return "The status of the command is \(command.status.rawValue)\(exitCode), but its stored output could not "
            + "be read: \(reason). Do not run the command again only for this."
    }
}

extension OutputLossRecord {
    /// The commands whose output the ended runs of one `runCode` tool read, by the
    /// completion token of the run.
    ///
    /// `status(token)` gives the answer of a snippet in the background as a text,
    /// and the snippet that reads it can drop the notice at its end. This type
    /// gives the facts of that notice to the reading run. It keeps a run only when
    /// it read a command, and it keeps no output.
    final class EndedRuns: Sendable {
        /// The entries of each run.
        private let runs = Mutex<[String: [Entry]]>([:])

        /// Keeps the entries of a run.
        fileprivate func keep(_ entries: [Entry], ofRun token: String) {
            guard !entries.isEmpty else { return }
            runs.withLock { $0[token] = entries }
        }

        /// The entries of a run, or an empty list for a run that is not here.
        fileprivate func entries(ofRun token: String) -> [Entry] {
            runs.withLock { $0[token] ?? [] }
        }
    }
}
