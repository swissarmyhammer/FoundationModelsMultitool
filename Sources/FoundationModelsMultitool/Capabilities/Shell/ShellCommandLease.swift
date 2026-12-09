import FoundationModelsExtras

/// The lease of one shell command: the work it keeps in the session, and the
/// hold it keeps on the timeout of the run that awaits it.
///
/// **The work.** A command can live past the call that started it: a mounted
/// call goes to the background after its settle period, and the model reads
/// the output later with `tools.shell.getLines`. The lease begins one
/// ``FoundationModelsExtras/BackgroundWork`` of the kind
/// ``FoundationModelsExtras/WorkKind/shellCommand`` in the work registry of
/// the session of the context, under the completion token of the command. In
/// a child session, for example a subagent, that is the registry of the
/// child. The session has work until the process exited and the report
/// settled. The run-plane work of a background run ends at its settle, and a
/// cancel settles the run before the process is reaped. The work of this
/// lease stays until the reap.
///
/// **The hold.** A live command that writes nothing is not a stalled one.
/// dotask24 django__django-13964 seq 4000: `runtests.py 2>&1 | tail -6`
/// printed nothing until its end, and the `runCode` that awaited it ended as
/// "timed out after 120.0 seconds with no progress". The lease opens a
/// liveness hold of the context
/// (``FoundationModelsExtras/ToolContext/beginLivenessHold()``) before the
/// process starts. While the hold is open, the run that awaits the command
/// does not time out with no progress. The end of the hold counts as
/// progress, thus the run gets one more full window after the command ended.
///
/// **The end.** ``end()`` ends the work and the hold together. The caller
/// calls it when the call ends, on each path: after the terminal event of a
/// command that exited, that the time limit killed, or that a cancel stopped;
/// and when the call throws or answers with a correction, for example for a
/// command that cannot start or that the system refuses for its length.
///
/// A lease that is freed with no end ends its hold, thus no hold stays open
/// after the lease is gone. It does not end its work: the
/// ``FoundationModelsExtras/BackgroundWork`` ends when it is freed, and it
/// writes a warning that tells of the missing end. A second end does nothing.
final class ShellCommandLease: Sendable {
    /// The work of the command in the work registry of the session.
    private let work: BackgroundWork

    /// The hold of the command on the timeout of the run.
    private let hold: LivenessHold

    /// Begins the lease of the command of `completionToken` in `context`. The
    /// hold opens with no suspension, thus it is open before the process
    /// gives its first output.
    ///
    /// - Parameters:
    ///   - completionToken: The completion token of the command.
    ///   - context: The session context captured at the start of the call.
    init(of completionToken: String, in context: ToolContext) {
        hold = context.beginLivenessHold()
        work = context.beginBackgroundWork(.shellCommand, id: completionToken)
    }

    deinit {
        hold.end()
    }

    /// Ends the work and the hold of the command. A second call does nothing.
    func end() {
        hold.end()
        work.end()
    }
}
