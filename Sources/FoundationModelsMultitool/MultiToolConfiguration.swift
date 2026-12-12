import Foundation
import FoundationModelsExtras

/// plan.md M10 — "Limits tuned + configurable": the knobs `MultiTool` uses to
/// bound one `runCode` call.
///
/// No knob limits the number of calls that run or wait at the same time. A
/// run that waits for a `tools.*` call holds no thread, only its JSC context
/// in memory (see `JSCInterpreter`), so the machine bounds that number, and
/// no constant in code does.
///
/// No knob limits the size of a result. The host owns that limit, because it
/// knows the context of the model (`ToolContext.modelTextBudget`).
///
/// This type carries no budget for the submissions of an answer. A host mounts
/// the vended tools on a session of its own (for example a Router session).
/// The tool-calling loop of that session owns that budget. The retired `MultiToolAgent` knobs
/// `maxAgentTurns` and `maxRepairTurns` went with it, and only the
/// `runCode`-sandbox limits stay.
public struct MultiToolConfiguration: Sendable, Equatable {
    /// The tool-level timeout, in seconds, of a single `runCode` call, or
    /// `nil` for no timeout. When set, it is the one clock of `runCode`: the
    /// call answers it to the engine as its work bound
    /// (`MultiTool.timeout(from:)`). The default is `nil`.
    ///
    /// A background tool has no clock unless the host asks for one, the same
    /// as the shell `execute` tool with no `timeout`. The caller can always
    /// cancel: a cancel of the session, or of the run, ends the snippet.
    ///
    /// A mounted `runCode` call that does not settle inside the settle period
    /// of its session (the host states it on its `MountSite`) answers its
    /// pending envelope, and the snippet goes on in the background, so the
    /// suspended JSC context lives past the call. A host value bounds that
    /// background snippet too. This type carries no settle period: a second
    /// number here would only repeat the one that the host already states for
    /// each background tool of the session.
    ///
    /// Each progress event of the snippet resets the clock. Thus a snippet
    /// that reports progress inside each window keeps running, and a snippet
    /// that stops its progress ends one window after its last event.
    ///
    /// The engine enforces the bound through the same cancellation path a
    /// cancelled `Task` uses: `MultiTool` awaits `Interpreter.run`, and the
    /// cancellation of that task cancels the run — a job that executes JS
    /// stops at its next watchdog poll, and a run that waits ends at once.
    /// The interpreter has no clock of its own, thus this cancellation is
    /// the only way a clock reaches a running snippet.
    public let executionTimeLimit: TimeInterval?

    /// The stock limits: no work clock (see ``executionTimeLimit``).
    public static let `default` = MultiToolConfiguration()

    /// Creates a hardening configuration. The limit is clamped up to at
    /// least `0`. A stray negative value in a host's configuration thus
    /// cannot disable the bound or crash a `runCode` call.
    ///
    /// - Parameters:
    ///   - executionTimeLimit: see ``executionTimeLimit``. `nil`, the
    ///     default, sets no work clock.
    public init(executionTimeLimit: TimeInterval? = nil) {
        self.executionTimeLimit = executionTimeLimit.map { max(0, $0) }
    }
}
