// `ShellState` — the history actor of one shell store.
//
// The state is small and the execution is long. A caller touches `ShellState`
// only to record bookkeeping (start a command, register its process group, mark
// it done) and to ask for the output of a command. It never runs a child
// process, never waits for one, and never reads or writes the output on the
// actor. Thus a command that runs for a long time, or a long search, can never
// hold the actor.
//
// The output of each command is in files. `ShellCommandOutput` says what makes
// them and where they are. No code removes them: the user removes them by hand.
//
// eventplan.md § "Consolidation of the siblings" states the identity rule of a
// run: the `commandID` of a shell run is its `correlationID` is its
// `completionToken` — one string on two planes. Thus a command id here is the
// ULID string that `RunPlane.makeCompletionToken()` mints, and the
// caller gives it. This store mints no identifier of its own, and it holds no
// identifier of a kind of its own: the one string joins the run plane, which
// `RunPlane` of FoundationModelsExtras owns, to the content plane, which this store owns.
//
// The history belongs to one `ShellStore`, which every capability handed that
// store shares. Another store on the same directory has its own records and its
// own output folder, thus no store sees or writes the output of another.

import Foundation
import FoundationModelsExtras

/// The execution status of a command the store tracks.
///
/// The raw values are the strings the response of a history operation carries,
/// thus a consumer of the wire format reads the same words as before.
enum CommandStatus: String, Sendable {
    /// The command runs now.
    case running
    /// The command ended by itself.
    case completed
    /// A cancel stopped the command. `cancel(completionToken)` is the one path
    /// that reaches this status, and for a shell run it sends `SIGKILL` to the
    /// process group.
    case killed
    /// The command went past its time limit (on the wire: "timed_out").
    case timedOut = "timed_out"
    /// A part of the output could not be written, for example on a full disk,
    /// and the command ended with an exit code or the runner stopped it for this
    /// (on the wire: "output_failed"). The lines before the failure stay
    /// readable. The record has the exit code when the command ended by itself.
    ///
    /// Each other end keeps its own status, also when output is lost: a time
    /// limit is ``timedOut``, a cancel is ``killed``, and a signal is
    /// ``completed`` with no exit code. `ShellOutputLoss` is there in addition.
    case outputFailed = "output_failed"
}

/// The record of one command execution.
struct CommandRecord: Sendable {
    /// The completion token this command runs under.
    ///
    /// It is the `correlationID` of each event the run posts, and it is the
    /// token that `cancel` and `status` take. The caller mints it with
    /// `RunPlane.makeCompletionToken()` and gives it to `startCommand`.
    let id: String
    /// The command line as the caller gave it.
    let command: String
    /// The session that ran the command, or `nil` when its capability names
    /// none. On a store that several sessions share, this tells their commands
    /// apart.
    let owner: String?
    /// The status now.
    var status: CommandStatus
    /// The exit code, when it is known (`nil` while the command runs, `-1`
    /// after a time limit).
    var exitCode: Int?
    /// The files with the output of the command. The record keeps them, thus
    /// the output stays in the folder that the start of the command used.
    let output: ShellCommandOutput
    /// The start instant on the monotonic clock, thus a duration pays no
    /// attention to a change of the wall clock.
    let startedAt: ContinuousClock.Instant
    /// The start time on the wall clock, for display.
    let startedAtWall: Date
    /// The end instant on the monotonic clock, set when the command ends.
    var completedAt: ContinuousClock.Instant?
    /// The end time on the wall clock, set when the command ends.
    var completedAtWall: Date?
    /// The completion token of the run that holds this command — the
    /// `runCode` run of the snippet that called it — or `nil` when no
    /// `ToolContext` names one. `getLines` reads a snippet token through it
    /// (dotask24 django__django-13447 seq 661).
    var holdingRunToken: String? = nil
    /// Why the report of the command has no output: the read of the store after
    /// the end failed. `nil` when the report has it.
    var reportReadFailure: String? = nil

    /// The number of lines this command has now (stdout and stderr).
    var lineCount: Int { output.lineCount }

    /// Milliseconds in one second — the multiplier `durationMs` puts on the
    /// seconds component of `duration`.
    private static let millisecondsPerSecond = 1000

    /// Attoseconds in one millisecond (`1e15`) — the divisor `durationMs` puts
    /// on the attoseconds component of `duration`. `Duration.components` gives
    /// seconds plus attoseconds.
    private static let attosecondsPerMillisecond = 1_000_000_000_000_000

    /// The time from the start to the end, or from the start to now while the
    /// command still runs.
    var duration: Duration {
        startedAt.duration(to: completedAt ?? ContinuousClock().now)
    }

    /// `duration`, cut to whole milliseconds.
    ///
    /// This is the one source of truth for the elapsed time of a run: the
    /// response of the execute operation and the `.completed` event of the
    /// runner each read it, thus the two never disagree about a rounding.
    var durationMs: Int {
        let (seconds, attoseconds) = duration.components
        return Int(seconds) * Self.millisecondsPerSecond
            + Int(attoseconds / Int64(Self.attosecondsPerMillisecond))
    }
}

/// One line of the output of a command.
struct LogLine: Equatable, Sendable {
    /// The line number inside the command, counted from 1.
    let lineNumber: Int
    /// The text of the line, with no line separator.
    let text: String
}

/// One matching line that `grep` gives back.
///
/// Named with the capability prefix because the files capability's
/// `tools.files.search` verb owns the bare `GrepResult` name for its own flat
/// result, the way each verb names its result `<Verb>Result`.
struct ShellGrepMatch: Equatable, Sendable {
    /// The completion token of the command the line belongs to.
    let commandID: String
    /// The line number inside the command, counted from 1.
    let lineNumber: Int
    /// The text of the matching line.
    let text: String
}

/// The result of a `grep`: one page of the matches, with the full count of the
/// matches.
struct GrepResults: Sendable {
    /// The matches after the cursor, at most the size of the page, with the
    /// cursor after each match, the cursor of the next page, and the number of
    /// matches the scan found (`Page.total`), which the size and the cursor of
    /// the page do not change.
    let page: Page<ShellGrepMatch>
    /// The commands that the scan went through, in the order they started.
    let commands: [CommandRecord]
    /// Why the output of a command did not read, by its completion token. The
    /// scan continued with the other commands.
    let readErrors: [String: ShellStateError]

    /// The matches of the page.
    var results: [ShellGrepMatch] {
        page.items
    }

    /// The number of matches the scan found. The scan reads each line, thus
    /// the page always has its total.
    var total: Int {
        page.total ?? page.items.count
    }
}

/// The place of a line in the order of the scan of `grep`: the place of its
/// command in the order the commands started, then its line number.
///
/// A store only adds output: a command adds lines after its last line, and a
/// new command comes after the last command, thus the order of the lines
/// never changes. The cursor holds the completion token of the command and
/// the line number, not the place of the command: each call finds that place
/// again, because a command that did not start can go from the list. Thus the
/// cursor is a keyset.
private struct GrepPlace: Comparable {
    /// The place of the command in the order the commands started, from 0.
    let commandIndex: Int
    /// The line number inside the command, counted from 1.
    let lineNumber: Int

    /// Compares two places in the order of the scan.
    ///
    /// - Parameters:
    ///   - lhs: The first place.
    ///   - rhs: The second place.
    /// - Returns: `true` when `lhs` comes before `rhs`.
    static func < (lhs: GrepPlace, rhs: GrepPlace) -> Bool {
        (lhs.commandIndex, lhs.lineNumber) < (rhs.commandIndex, rhs.lineNumber)
    }
}

/// What the scan of `grep` found: the matches of one page and the counts.
private struct GrepScan {
    /// The matches after the cursor, at most the size of the page.
    var matches: [ShellGrepMatch] = []
    /// The number of matches of the whole scan.
    var total = 0
    /// The number of matches after the cursor.
    var countAfterCursor = 0
    /// Why the output of a command did not read, by its completion token.
    var readErrors: [String: ShellStateError] = [:]
}

/// The errors `ShellState` gives back, each one recoverable.
///
/// `Sendable`, because `ShellState` is an actor: an error it throws crosses
/// the actor boundary. Each associated value is a value type, thus the
/// `invalidRegex` case holds the failure as a message `String` that it takes at
/// the moment of the throw, and it holds no non-`Sendable` `any Error`.
enum ShellStateError: LocalizedError, CustomStringConvertible, Sendable {
    /// A read named a completion token that no command ever started under.
    case unknownCommand(String)
    /// `getLines` took a range that can have no line. It carries the repair.
    case invalidRange(String)
    /// `grep` took a pattern that does not compile as a regular expression. It
    /// carries the message of the failure, taken at the moment of the throw.
    case invalidRegex(pattern: String, underlyingMessage: String)
    /// The files with the output of the command with this completion token do
    /// not exist now. The host that owns their folder can remove it.
    case outputGone(String)
    /// The files for the output of a command cannot be made, thus the command
    /// did not start. It carries the reason of the system, and no path.
    case outputNotMade(reason: String)
    /// The files with the output of the command with this completion token are
    /// there, but they do not read. It carries the reason of the system, and no
    /// path.
    case outputUnreadable(String, reason: String)
    /// Not one of the outputs of these commands reads, thus a search has no
    /// result. It carries the reason of the first one.
    case noOutputReadable([String], firstReason: String)
    /// A search took a page size below 1, or a cursor that is not a cursor of
    /// this search. It carries the shared error of the pages.
    case invalidPage(PageError)

    /// Why an output does not read, with no name of the command and with no path.
    var readFailureReason: String {
        switch self {
        case .outputGone: "its files were removed"
        case .outputUnreadable(_, let reason), .noOutputReadable(_, let reason): reason
        case .unknownCommand, .invalidRange, .invalidRegex, .outputNotMade, .invalidPage: description
        }
    }

    var description: String {
        switch self {
        case .unknownCommand(let id):
            return "No command of this session ran under the completion token \(id). Read the token from the run "
                + "that started the command. Omit commandID in search shell to search each command."
        case .invalidRange(let repair):
            return repair
        case .invalidRegex(let pattern, let underlyingMessage):
            return "Invalid regex pattern \"\(pattern)\": \(underlyingMessage)"
        case .outputGone(let id):
            return Self.unreadOutput(
                id, reason: readFailureReason, next: "Do not run the command again only for this.")
        case .outputNotMade(let reason):
            return "The command did not start, because the files for its output cannot be made: \(reason). "
                + "Nothing was run. Correct this cause on the computer, and run the command again."
        case .outputUnreadable(let id, let reason):
            return Self.unreadOutput(
                id, reason: reason, next: "Read it again. Do not run the command again only for this.")
        case .noOutputReadable(let ids, let firstReason):
            return "Not one of the \(ids.count) searched outputs could be read, thus the search has no result. "
                + "The first reason is: \(firstReason). The commands are: \(ids.joined(separator: ", "))."
        case .invalidPage(let error):
            return error.correctionText
        }
    }

    /// The text of an output that does not read: the command, the reason, and
    /// the next step.
    ///
    /// - Parameters:
    ///   - id: The command.
    ///   - reason: Why the output does not read.
    ///   - next: What the caller does next.
    /// - Returns: The text.
    private static func unreadOutput(_ id: String, reason: String, next: String) -> String {
        "The stored output of the command \(id) could not be read: \(reason). \(next)"
    }

    var errorDescription: String? { description }
}

/// The history and output store of the virtual shell — one instance for each
/// `ShellStore`, which any number of capabilities share.
actor ShellState {
    /// The session identifier of this process, which no other process shares.
    nonisolated let sessionID: String
    /// The directory of the store: the directory that the caller asked for, or
    /// the default directory.
    nonisolated let directory: URL
    /// The name of the folder of this state for the output of its commands. No
    /// other state has the same name. See `ShellOutputFolder`.
    nonisolated let outputFolderName: String
    /// The record files of the children that run now. A new store on the same
    /// directory kills the leftovers of a host that crashed — see
    /// `ProcessLedger`.
    nonisolated let processLedger: ProcessLedger

    private var commands: [CommandRecord] = []
    /// The commands that run now: the completion token of each one, and the
    /// right to kill its process group.
    ///
    /// The store keeps the right, and not the bare pid. The body of the run
    /// closes the right before `Subprocess.run` reaps the child, thus a
    /// canceler that reads the right late sends nothing to a pid that the
    /// kernel can already give to an unrelated process.
    private var processes: [String: ProcessGroupKill] = [:]

    /// Continuations of a `groupToCancel(commandID:)` call that arrived before
    /// this store had a process group to give it, keyed by completion token.
    ///
    /// A mounted call answers the envelope before its child is even spawned —
    /// the verb declares the background, see `Execute.mount` —
    /// so a cancel can reach `groupToCancel` before `registerProcess` ever
    /// runs. Rather than answer `nil` and leave the process to run
    /// unwatched, `groupToCancel` SUSPENDS, and this dictionary is where it
    /// holds the continuation that resumes it. `registerProcess(commandID:group:)`
    /// resumes it with the group the moment the child registers, and
    /// `completeCommand(commandID:status:exitCode:)` resumes it with `nil`
    /// on every exit path that ends the command without ever registering
    /// one — a spawn that throws before it, above all. `callEnded(commandID:)`
    /// resumes it with `nil` at the end of the call, and it is the only one
    /// that does so for a refused call, which starts no command. So a cancel
    /// this store can never satisfy is never left waiting forever. Each
    /// resumption is one hop of this actor, with no `await` between the
    /// check that finds no pid and the continuation that waits for one, so
    /// no third call can land in the gap and leave a continuation orphaned.
    ///
    /// A list, not a single continuation, because more than one caller can
    /// cancel the same token before it resolves; each one gets the same
    /// answer.
    private var pidWaiters: [String: [CheckedContinuation<ProcessGroupKill?, Never>]] = [:]

    /// The completion tokens that have no record and never get one: the child
    /// did not start, or the call ended before the runner. A cancel reads the
    /// token here, thus it does not wait for a process that never comes.
    private var unstartedCommandIDs: Set<String> = []

    /// What one wait of ``waitForStoredLines(commandID:atLeast:)`` waits for:
    /// the command, and the count of its stored lines that ends the wait.
    private struct StoredLinesTarget: Sendable {
        /// The completion token of the command whose lines the wait counts.
        let commandID: String

        /// The count of stored lines that ends the wait.
        let count: Int
    }

    /// Each wait of ``waitForStoredLines(commandID:atLeast:)`` that did not
    /// end, with the command and the count of lines that it waits for.
    ///
    /// `outputGrew(commandID:)` ends each wait whose count the stored lines
    /// reach, after the write of the lines. `completeCommand` ends
    /// each wait of the command, thus a command that ends with fewer lines
    /// never leaves a wait suspended. A cancel of the task of a wait ends
    /// that wait.
    private var lineCountWaiters = TestHookWaiters<Void, StoredLinesTarget>()

    /// Each wait of ``waitForCommand(holding:)`` that did not end, with the
    /// text that the command line must hold.
    ///
    /// `startCommand(_:commandID:)` ends each wait whose text the new command
    /// line holds, with the completion token of that command. A cancel of the
    /// task of a wait ends that wait with `nil`.
    private var commandStartWaiters = TestHookWaiters<String?, String>()

    /// Resumes every continuation `pidWaiters` holds for `commandID` with
    /// `result`, and forgets them.
    ///
    /// The one place each resumption path — `registerProcess` with a group,
    /// `completeCommand` and `callEnded` with `nil` — actually settles a waiter,
    /// so the three callers cannot drift into resuming a continuation twice or
    /// leaving one unresumed.
    ///
    /// - Parameters:
    ///   - commandID: The completion token whose waiters to resume.
    ///   - result: The process group to resume them with, or `nil` when none
    ///     will ever come.
    private func resolvePidWaiters(commandID: String, with result: ProcessGroupKill?) {
        guard let waiters = pidWaiters.removeValue(forKey: commandID) else { return }
        for continuation in waiters {
            continuation.resume(returning: result)
        }
    }

    // MARK: - Initialization

    /// The directory of a store whose caller gives none: `.shell` in the
    /// temporary folder of the user. All processes of the user share it, and
    /// each state has its own output folder in it.
    static var defaultDirectory: URL {
        UserFolder.inTemporaryFolder(named: ".shell")
    }

    /// Makes a `ShellState` in `preferredDirectory`, or in `defaultDirectory`
    /// when that value is `nil` or does not prepare (for example on a read-only
    /// volume).
    ///
    /// - Parameters:
    ///   - preferredDirectory: The store directory to try first, or `nil` for
    ///     the default directory.
    ///   - defaultDirectory: The directory of a store that has no other place.
    /// - Throws: When neither directory prepares.
    init(preferredDirectory: URL?, defaultDirectory: URL = ShellState.defaultDirectory) throws {
        let session = UUID().uuidString
        self.sessionID = session
        self.directory = try Self.resolveDirectory(
            preferred: preferredDirectory, default: defaultDirectory)
        self.outputFolderName = ShellOutputFolder.name(sessionID: session, owner: ProcessIdentity.own)
        self.processLedger = ProcessLedger(
            directory: directory.appendingPathComponent(Self.processRecordsDirectoryName, isDirectory: true))
    }

    /// The folder for the output of a command.
    ///
    /// - Parameter hostFolder: The folder that the host gave to the call, or
    ///   `nil` for none.
    /// - Returns: The folder of this state in the folder of the host, or in the
    ///   store directory.
    nonisolated func outputFolder(in hostFolder: URL?) -> URL {
        (hostFolder ?? allOutputDirectory).appendingPathComponent(outputFolderName, isDirectory: true)
    }

    /// The directory in the store that holds one output folder for each state:
    /// `<store>/output`. The output stays there until the user removes it, thus
    /// a host can show its size.
    nonisolated var allOutputDirectory: URL {
        directory.appendingPathComponent(Self.outputDirectoryName, isDirectory: true)
    }

    /// Kills the leftover children of hosts that crashed, and removes the
    /// process records of these children. A record is not output. Each output
    /// stays, in each directory.
    ///
    /// This reads directories, removes records and sends signals, thus it is slow
    /// work, and the initializer does not do it. The owner of the store calls
    /// this one time, after the initializer.
    ///
    /// - Returns: How many process groups it killed.
    @discardableResult
    nonisolated func reapLeftovers() -> Int {
        processLedger.reapLeftovers()
    }

    // MARK: - The life of a command

    /// Starts to track a command under the completion token of its run.
    ///
    /// The caller mints the token with `RunPlane.makeCompletionToken()`,
    /// and that same token is the `correlationID` of each event the run posts.
    /// Thus the model reads one identifier and reaches both planes with it: the
    /// run plane through `status`, `wait` and `cancel`, and the content plane
    /// through `getLines` and `grepHistory`.
    ///
    /// The call makes the files of the output first. Thus a command whose
    /// output has no place has no record.
    ///
    /// - Parameters:
    ///   - command: The command line, as the caller gave it.
    ///   - commandID: The completion token of the run.
    ///   - owner: The session that runs the command, or `nil` for none.
    ///   - holdingRunToken: The completion token of the run that holds the
    ///     command, or `nil` for none.
    ///   - hostFolder: The folder that the host gave to the call for large
    ///     output, or `nil` for the store directory. It belongs to one call, and
    ///     not to the store: several sessions can share the store, and each one
    ///     has its own folder.
    ///   - maxOutputSize: The cap on the stored output, in bytes.
    /// - Returns: The files that get the output of the command.
    /// - Throws: `ShellStateError.outputNotMade` when the files cannot be made.
    @discardableResult
    func startCommand(
        _ command: String, commandID: String, owner: String? = nil, holdingRunToken: String? = nil,
        hostFolder: URL? = nil, maxOutputSize: Int = ShellRunner.defaultMaxOutputSize
    ) throws -> ShellCommandOutput {
        let output = try ShellCommandOutput(
            commandID: commandID, in: outputFolder(in: hostFolder), maxSize: maxOutputSize)
        commands.append(
            CommandRecord(
                id: commandID,
                command: command,
                owner: owner,
                status: .running,
                exitCode: nil,
                output: output,
                startedAt: ContinuousClock().now,
                startedAtWall: Date(),
                completedAt: nil,
                completedAtWall: nil,
                holdingRunToken: holdingRunToken
            ))
        resolveCommandStartWaiters(command: command, commandID: commandID)
        return output
    }

    /// Waits until a command whose command line holds `text` started, and
    /// gives the completion token of that command.
    ///
    /// This is an internal hook for the tests. A test that runs a command
    /// through the `execute` verb or through the run plane does not get the
    /// completion token before the command starts. With this token, the test
    /// gets the process of the command from ``groupToCancel(commandID:)``. It
    /// returns at once when such a command already started. When more than
    /// one command holds `text`, it gives the token of the first one.
    ///
    /// A command that never starts does not end the wait. Thus the wait also
    /// ends when its task is cancelled, and then it gives `nil`. A test that
    /// also waits for a different event, for example the end of the call that
    /// must start the command, cancels this wait when that event comes first.
    /// Thus no wait stays behind.
    ///
    /// - Parameter text: The text that the command line holds, for example
    ///   the path of a FIFO that only that command reads.
    /// - Returns: The completion token of the command, or `nil` when the task
    ///   was cancelled before such a command started.
    func waitForCommand(holding text: String) async -> String? {
        if let found = commands.first(where: { $0.command.contains(text) }) {
            return found.id
        }
        // A command that started already gives its token above, also to a
        // cancelled task. Thus the wait below has nothing to resolve at once.
        return await TestHookWait.suspend(
            on: self,
            in: { state, access in access(&state.commandStartWaiters) },
            detail: text,
            cancelValue: nil,
            resolvedValue: { nil })
    }

    /// Ends each wait of ``waitForCommand(holding:)`` whose text `command`
    /// holds.
    ///
    /// - Parameters:
    ///   - command: The command line of the command that started.
    ///   - commandID: The completion token of that command.
    private func resolveCommandStartWaiters(command: String, commandID: String) {
        commandStartWaiters.resume(where: { command.contains($0) }, with: commandID)
    }

    /// Registers the right to kill the process group of a command that runs,
    /// and resumes any `groupToCancel(commandID:)` call already waiting on it.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the run.
    ///   - group: The right to kill the process group of the child.
    func registerProcess(commandID: String, group: ProcessGroupKill) {
        processes[commandID] = group
        processLedger.recordProcess(key: commandID, pid: group.pid)
        resolvePidWaiters(commandID: commandID, with: group)
    }

    /// The pid of the process-group leader of a command that runs, or `nil`
    /// when the store holds no process for that token.
    ///
    /// A plain, non-suspending read: it never waits, thus it is safe for a
    /// caller that only wants to observe now. The canceler of a run takes
    /// `groupToCancel(commandID:)` instead, because a cancel must also close
    /// the race against a spawn that has not registered a pid yet — see the
    /// doc comment of `pidWaiters`. A command that ended holds no entry, thus
    /// a read here after that never reports a pid the store no longer owns.
    ///
    /// - Parameter commandID: The completion token of the run.
    /// - Returns: The pid of the leader of the process group, or `nil`.
    func runningProcess(commandID: String) -> pid_t? {
        processes[exactly: commandID]?.pid
    }

    /// The process group a cancel kills, waiting for it when no process has
    /// registered yet.
    ///
    /// The answer is the right to kill, and not a bare pid: the body of the
    /// run closes that right before the reap of its child, thus a kill through
    /// it that comes too late sends nothing.
    ///
    /// This SUSPENDS rather than answering `nil` on a miss, because a `nil`
    /// here would leave the caller — the canceler — with nothing to kill, and
    /// the process group would run unwatched once it did spawn. The wait
    /// always ends: `registerProcess(commandID:group:)` resumes it with the group
    /// the moment the child registers, and `completeCommand(commandID:status:exitCode:)`
    /// resumes it with `nil` on every exit path that ends the command with no
    /// pid ever registered — a spawn that throws, above all. See the doc
    /// comment of `pidWaiters` for why the check and the wait are one
    /// uninterrupted hop of this actor.
    ///
    /// A command whose record is already final gets `nil` at once, and the
    /// call does not wait. The finalize of that record already ran, thus no
    /// later event can resume a wait. A final record also has no process to
    /// kill: the run already reaped its child, or a different cancel already
    /// holds the group. A token with no record yet still waits, because the
    /// run can start its record after this cancel arrived. When the child did
    /// not start (``removeUnstartedCommand(commandID:)``), or when the call ends
    /// with no record (``callEnded(commandID:)``), that wait ends, and a later
    /// cancel gets `nil` at once.
    ///
    /// - Parameter commandID: The completion token of the run to cancel.
    /// - Returns: The process group to kill, or `nil` when the record of the
    ///   command is final, or becomes final with no process to kill. `nil` also
    ///   for a token that is not ASCII: a token is ASCII, and the stores below
    ///   compare as Swift does, so a look-alike would reach the process of
    ///   another token.
    func groupToCancel(commandID: String) async -> ProcessGroupKill? {
        guard commandID.isASCIIText else { return nil }
        if unstartedCommandIDs.contains(commandID) { return nil }
        if let found = record(commandID: commandID), found.status != .running { return nil }
        if let group = processes[commandID] { return group }
        return await withCheckedContinuation { continuation in
            pidWaiters[commandID, default: []].append(continuation)
        }
    }

    /// The index of the command with `commandID`, or `nil` when no command
    /// started under that token.
    ///
    /// This is the one home of the match of a token against a record. Each
    /// other method reaches a record through it: the two methods that finalize
    /// a command read the `nil` as a no-operation, and `record` maps the index
    /// to the record. Thus one predicate answers each lookup. It compares the
    /// bytes: a rule of the host reads the bytes of the token.
    ///
    /// - Parameter commandID: The completion token of the run.
    /// - Returns: The index of the record inside `commands`, or `nil`.
    private func indexOfCommand(commandID: String) -> Int? {
        commands.firstIndex { $0.id.hasSameBytes(as: commandID) }
    }

    /// Tells the store that the runner wrote output of a command. It ends each
    /// wait of ``waitForStoredLines(commandID:atLeast:)`` that the stored lines
    /// satisfy.
    ///
    /// - Parameter commandID: The completion token of the run.
    func outputGrew(commandID: String) {
        resolveLineCountWaiters(commandID: commandID, commandEnded: false)
    }

    /// Waits until the store holds at least `count` lines of the command
    /// under `commandID`, or until that command ended.
    ///
    /// This is an internal hook for the tests. It returns at once when the store already holds
    /// the lines, or when the command already ended. A wait for a token that
    /// no command started under yet continues until such a command stores the
    /// lines or ends. A cancel of the task of the wait also ends it, also a
    /// cancel that came before the call. The caller reads the record of the
    /// command when it must know which event came.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the run.
    ///   - count: The count of stored lines that ends the wait.
    func waitForStoredLines(commandID: String, atLeast count: Int) async {
        await TestHookWait.suspend(
            on: self,
            in: { state, access in access(&state.lineCountWaiters) },
            detail: StoredLinesTarget(commandID: commandID, count: count),
            cancelValue: (),
            resolvedValue: {
                guard let found = record(commandID: commandID),
                    found.lineCount >= count || found.status != .running
                else { return nil }
                return ()
            })
    }

    /// Ends each wait of ``waitForStoredLines(commandID:atLeast:)`` for
    /// `commandID` that the stored lines satisfy, or each wait of that
    /// command when it ended.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the run.
    ///   - commandEnded: Whether the command ended. Then each wait ends.
    private func resolveLineCountWaiters(commandID: String, commandEnded: Bool) {
        guard !lineCountWaiters.isEmpty else { return }
        let stored = record(commandID: commandID)?.lineCount ?? 0
        lineCountWaiters.resume(
            where: { $0.commandID == commandID && (commandEnded || stored >= $0.count) },
            with: ())
    }

    /// Marks a command finished with the status and the exit code it gives, and
    /// drops the entry of its process group.
    ///
    /// A no-operation for a token no command started under.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the run.
    ///   - status: The status the command ends in.
    ///   - exitCode: The exit code, or `nil` when the command has none.
    func completeCommand(
        commandID: String, status: CommandStatus = .completed, exitCode: Int? = nil
    ) {
        processes[commandID] = nil
        processLedger.remove(key: commandID)
        // A `groupToCancel(commandID:)` call already suspended for this token —
        // a cancel that outraced this same spawn, most often — has nobody
        // left to answer it once this command ends, on this or any other
        // exit path, without ever registering a pid. Resume it with `nil`
        // here, on the same exit path that already drops the pid, so that
        // waiter is never left suspended forever.
        resolvePidWaiters(commandID: commandID, with: nil)
        guard let index = indexOfCommand(commandID: commandID) else { return }
        commands[index].status = status
        commands[index].exitCode = exitCode
        commands[index].completedAt = ContinuousClock().now
        commands[index].completedAtWall = Date()
        resolveLineCountWaiters(commandID: commandID, commandEnded: true)
    }

    /// Tells the store that the `execute` call of a token ended.
    ///
    /// Each call that can get a cancel must tell its end here, on each path:
    /// a refusal, a thrown error, and a command that ran. No process registers
    /// after the end of the call, thus each cancel that waits for one gets its
    /// answer, also when no command started under the token.
    ///
    /// - Parameter commandID: The completion token of the call.
    func callEnded(commandID: String) {
        if indexOfCommand(commandID: commandID) == nil {
            unstartedCommandIDs.insert(commandID)
        }
        resolvePidWaiters(commandID: commandID, with: nil)
    }

    /// Finalizes a command **only while it still runs**, in one hop of the
    /// actor.
    ///
    /// This is the atomic transition the runner uses to record a normal end or
    /// an end at the time limit. The check and the write happen with no
    /// suspension between them, thus a cancel that runs at the same time and
    /// already made the record `.killed` is never written over. A no-operation
    /// for an unknown token and for a command that already ended.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the run.
    ///   - status: The status the command ends in.
    ///   - exitCode: The exit code, or `nil` when the command has none.
    func completeIfRunning(commandID: String, status: CommandStatus, exitCode: Int?) {
        guard let index = indexOfCommand(commandID: commandID),
            commands[index].status == .running
        else { return }
        completeCommand(commandID: commandID, status: status, exitCode: exitCode)
    }

    /// Removes the record of a command whose child never started: the system
    /// refused its length, or its working directory does not exist. The command
    /// did not run, thus no reader of the history must count it as a run.
    ///
    /// The call ends each wait for the command first, as the end of a command
    /// does. It also removes a record that a cancel made `.killed` before the
    /// refusal came.
    ///
    /// - Parameter commandID: The completion token of the run.
    func removeUnstartedCommand(commandID: String) {
        unstartedCommandIDs.insert(commandID)
        completeCommand(commandID: commandID)
        commands.removeAll { $0.id == commandID }
    }

    /// Keeps whether the report of a command has its output. See
    /// `CommandRecord.reportReadFailure`.
    ///
    /// - Parameters:
    ///   - failure: Why the read for the report failed, or `nil` for a good read.
    ///   - commandID: The completion token of the run.
    func setReportReadFailure(_ failure: String?, commandID: String) {
        guard let index = indexOfCommand(commandID: commandID) else { return }
        commands[index].reportReadFailure = failure
    }

    /// Each command record, in the order the commands started.
    func listCommands() -> [CommandRecord] {
        commands
    }

    /// The record of one command, or `nil` when no command started under
    /// `commandID`.
    ///
    /// The one lookup by token that each caller with a need for one
    /// authoritative record shares — the response of the execute operation, and
    /// the background events the runner posts — instead of each one scanning
    /// `listCommands()` with a search of its own.
    ///
    /// - Parameter commandID: The completion token of the run.
    /// - Returns: The record, or `nil`.
    func record(commandID: String) -> CommandRecord? {
        indexOfCommand(commandID: commandID).map { commands[$0] }
    }

    /// The records of the commands that the run `token` holds, in the order
    /// they started: the commands a `runCode` snippet called. A command that
    /// runs under `token` itself is not among them.
    ///
    /// - Parameter token: The completion token of the holding run.
    /// - Returns: The records, oldest first.
    func records(heldBy token: String) -> [CommandRecord] {
        commands.filter { record in
            record.holdingRunToken.map { holder in holder.hasSameBytes(as: token) } == true
                && !record.id.hasSameBytes(as: token)
        }
    }

    // MARK: - History questions

    /// Reads the lines of a command, inside `start...end` when the caller
    /// bounds it (the defaults are `1` and no upper bound).
    ///
    /// It reads the lines of the range only, and it reads them outside the
    /// actor.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the run.
    ///   - start: The first line number to give back, or `nil` for 1.
    ///   - end: The last line number to give back, or `nil` for no bound.
    /// - Returns: The lines inside the range, in order.
    /// - Throws: `ShellStateError.unknownCommand` for a token no command
    ///   started under, `ShellStateError.outputGone` when the files of the
    ///   output do not exist now, or `ShellStateError.outputUnreadable` when
    ///   they do not read.
    nonisolated func getLines(commandID: String, start: Int? = nil, end: Int? = nil) async throws -> [LogLine] {
        guard let record = await record(commandID: commandID) else {
            throw ShellStateError.unknownCommand(commandID)
        }
        return try record.output.lines(from: start ?? 1, to: end)
    }

    /// The name of the list of `grep` in the identity of its cursors.
    private static let grepListName = "grepHistory"

    /// Searches the output of the commands of this store with a regular
    /// expression, inside one command when the caller names it, and gives one
    /// page of the matches.
    ///
    /// `literal: true` escapes the pattern first, thus the pattern matches word
    /// for word. The search reads one line at a time, outside the actor. It
    /// goes through the commands in the order they started. The page starts
    /// after the line of `cursor` and holds at most `limit` matches (the
    /// default is `ListPaging.defaultSize`, with no maximum). `total` counts
    /// each match the scan found, also before the cursor. An output that does
    /// not read does not stop the scan. `GrepResults.readErrors` tells it, and
    /// the caller must tell it too. The scan reads the cancel of its task at
    /// each line.
    ///
    /// - Parameters:
    ///   - pattern: The regular expression, or the literal text.
    ///   - literal: `true` to escape the pattern first.
    ///   - commandID: The completion token to search inside, or `nil` for each
    ///     command of this store.
    ///   - limit: The size of the page, or `nil` for the default.
    ///   - cursor: The `nextCursor` of the page before, or `nil` for the first
    ///     page.
    /// - Returns: The page of matches, the full count, and the commands with
    ///   the error of each output that did not read.
    /// - Throws: `ShellStateError.invalidPage` for a size below 1 and for a
    ///   cursor that is not a cursor of this search,
    ///   `ShellStateError.unknownCommand` for a token no command started
    ///   under, `ShellStateError.invalidRegex` for a pattern that does not
    ///   compile, and `CancellationError` when the task of the call is
    ///   cancelled.
    nonisolated func grep(
        pattern: String, literal: Bool = false, commandID: String? = nil, limit: Int? = nil, cursor: String? = nil
    ) async throws -> GrepResults {
        let list = PageList(
            Self.grepListName, parts: [pattern, "literal=\(literal)", "commandID=\(commandID ?? "")"])
        let request: PageRequest
        let after: PageCursor?
        do throws(PageError) {
            request = try PageRequest(size: limit, cursor: cursor)
            after = try request.after(in: list)
        } catch {
            throw ShellStateError.invalidPage(error)
        }
        let records = await listCommands().filter { record in
            commandID.map { record.id.hasSameBytes(as: $0) } ?? true
        }
        if let commandID, records.isEmpty { throw ShellStateError.unknownCommand(commandID) }
        let start = try Self.place(of: after, in: records)
        let regex = try Self.regex(of: pattern, literal: literal)
        let scan = try Self.scan(records, regex: regex, after: start, size: request.size)
        let cursors = scan.matches.map { match in
            PageCursor(id: match.commandID, orderValue: .integer(Int64(match.lineNumber)), list: list.key).text
        }
        let page = Page(
            items: scan.matches, nextCursor: scan.countAfterCursor > scan.matches.count ? cursors.last : nil,
            cursors: cursors, total: scan.total)
        return GrepResults(page: page, commands: records, readErrors: scan.readErrors)
    }

    /// Compiles the pattern of `grep`.
    ///
    /// - Parameters:
    ///   - pattern: The regular expression, or the literal text.
    ///   - literal: `true` to escape the pattern first.
    /// - Returns: The expression.
    /// - Throws: `ShellStateError.invalidRegex` for a pattern that does not
    ///   compile.
    private static func regex(of pattern: String, literal: Bool) throws -> Regex<AnyRegexOutput> {
        let source = literal ? NSRegularExpression.escapedPattern(for: pattern) : pattern
        do {
            return try Regex(source)
        } catch {
            // Take the message of the failure now, thus the error stays
            // `Sendable` and holds no `any Error` across the actor boundary.
            // `String(describing:)` gives the same text the description made
            // before.
            throw ShellStateError.invalidRegex(
                pattern: pattern, underlyingMessage: String(describing: error))
        }
    }

    /// The place of the line of a cursor in the order of the scan.
    ///
    /// - Parameters:
    ///   - cursor: The cursor of the page before, or `nil` for the first page.
    ///   - records: The searched commands, in the order they started.
    /// - Returns: The place, or `nil` for the first page.
    /// - Throws: `ShellStateError.invalidPage` for a cursor whose command is
    ///   not a searched command, or that holds no line number.
    private static func place(of cursor: PageCursor?, in records: [CommandRecord]) throws -> GrepPlace? {
        guard let cursor else { return nil }
        guard case .integer(let lineNumber) = cursor.orderValue,
            let commandIndex = records.firstIndex(where: { $0.id.hasSameBytes(as: cursor.id) })
        else { throw ShellStateError.invalidPage(.invalidCursor) }
        return GrepPlace(commandIndex: commandIndex, lineNumber: Int(lineNumber))
    }

    /// Scans the lines of the commands for the matches of one page.
    ///
    /// - Parameters:
    ///   - records: The searched commands, in the order they started.
    ///   - regex: The expression.
    ///   - start: The place after which the page starts, or `nil` for the
    ///     first page.
    ///   - size: The most matches of the page.
    /// - Returns: The matches of the page, the counts, and the read errors.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    private static func scan(
        _ records: [CommandRecord], regex: Regex<AnyRegexOutput>, after start: GrepPlace?, size: Int
    ) throws -> GrepScan {
        var scan = GrepScan()
        for (commandIndex, record) in records.enumerated() {
            do {
                try record.output.forEachLine { line in
                    try Task.checkCancellation()
                    // The same as Rust `grep`'s `str::trim_end()`: drop the
                    // trailing whitespace of the line. (`getLines` keeps it, on
                    // purpose.)
                    var text = Substring(line.text)
                    while let last = text.last, last.isWhitespace { text = text.dropLast() }
                    guard ((try? regex.firstMatch(in: text)) ?? nil) != nil else { return }
                    scan.total += 1
                    let place = GrepPlace(commandIndex: commandIndex, lineNumber: line.lineNumber)
                    guard start.map({ place > $0 }) ?? true else { return }
                    scan.countAfterCursor += 1
                    if scan.matches.count < size {
                        scan.matches.append(
                            ShellGrepMatch(commandID: record.id, lineNumber: line.lineNumber, text: String(text)))
                    }
                }
            } catch let error as ShellStateError {
                scan.readErrors[record.id] = error
            }
        }
        return scan
    }

    // MARK: - The store directory

    /// The name of the directory inside `.shell` that holds the record file
    /// of each child that runs.
    private static let processRecordsDirectoryName = "processes"

    /// The name of the directory inside `.shell` that holds the output folder
    /// of each state.
    private static let outputDirectoryName = "output"

    /// The name of the self-ignoring file the store seeds.
    private static let gitignoreFilename = ".gitignore"

    /// The body of `.shell/.gitignore`: ignore each file of the directory
    /// except the `.gitignore` itself, thus the `.shell` store of a project
    /// stays out of the repository.
    private static let gitignoreContent = """
        # Shell runtime data
        # This file is automatically created by FoundationModelsMultitool

        # Ignore everything except this gitignore
        *
        !.gitignore

        """

    /// Resolves and prepares the store directory: try `preferred`, and after
    /// any failure take the default directory.
    ///
    /// - Parameters:
    ///   - preferred: The directory to try first, or `nil` to go directly to
    ///     the default directory.
    ///   - defaultDirectory: The default directory.
    /// - Returns: The prepared store directory.
    /// - Throws: When the default directory does not prepare either.
    private static func resolveDirectory(
        preferred: URL?, default defaultDirectory: URL
    ) throws -> URL {
        if let preferred {
            do {
                try prepareDirectory(preferred)
                return preferred
            } catch {
                // The preferred location is not usable — a read-only working
                // directory, for example. Take the default.
            }
        }
        try prepareDirectory(defaultDirectory)
        return defaultDirectory
    }

    /// Makes `directory`, and seeds its `.gitignore` when that file is absent.
    ///
    /// The seed can throw, thus a directory that this call made is removed
    /// again before the failure goes up. A directory that was there stays,
    /// because it can hold a store of the caller.
    ///
    /// - Parameter directory: The store directory to prepare.
    /// - Throws: When the directory or its `.gitignore` does not create, which
    ///   is what makes `resolveDirectory` take the default directory.
    private static func prepareDirectory(_ directory: URL) throws {
        let fileManager = FileManager.default
        let existedBeforehand = fileManager.fileExists(atPath: directory.path)
        try UserFolder.makePrivate(directory)

        do {
            let gitignore = directory.appendingPathComponent(Self.gitignoreFilename)
            if !fileManager.fileExists(atPath: gitignore.path) {
                try gitignoreContent.write(to: gitignore, atomically: true, encoding: .utf8)
            }
        } catch {
            // This folder is not output: this call made it, it is empty but for a
            // failed seed, and the store takes another directory.
            if !existedBeforehand {
                try? fileManager.removeItem(at: directory)
            }
            throw error
        }
    }
}
