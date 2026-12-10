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
    /// A mounted `runCode` call that does not settle inside
    /// ``inlineSettleGrace`` answers its pending envelope, and the snippet
    /// goes on in the background, so the suspended JSC context lives
    /// past the call. A host value bounds that background snippet too.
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

    /// How long a `runCode` call waits for its own snippet before it answers
    /// with a completion token.
    ///
    /// **Why a `runCode` call waits at all.** Every mounted call goes to the
    /// background (`MultiTool.mount`), so the model gets a token, ends its
    /// answer, and pays one more submission to read the result from the mail.
    /// Most snippets are short — one file read, one small edit, one `tools.*`
    /// call — and for those the token costs more than the work. A wait here
    /// gives the model the result in the tool output it already has, and no
    /// mail comes for that run.
    ///
    /// A snippet still running when this elapses is not affected. The call
    /// answers with the pending envelope, the snippet goes on in the
    /// background, and its result comes back to the session as mail. So the
    /// cost of a long snippet is this delay, one time, and nothing else.
    ///
    /// The wait applies to the `runCode` call only. An inner `tools.*` call of
    /// a snippet, also of a background tool such as `tools.shell.execute`,
    /// runs to completion and gives the snippet its real result (task
    /// `^6nnykct`).
    ///
    /// The wait is not a second work clock. It never cancels a snippet and it
    /// never shortens ``executionTimeLimit``.
    public let inlineSettleGrace: TimeInterval

    /// The stock wait before a `runCode` call answers, in seconds: 6 — see
    /// ``inlineSettleGrace``.
    ///
    /// THE SOURCE of the number is the design of FoundationModelsExtras
    /// c18a9aa ("a background call goes to the background only when it takes
    /// longer than its settle period"), which stated it as
    /// `ToolMount.defaultInlineSettleGrace`. Extras removed that constant
    /// (numbers-required, b87da43): each host now states the settle period of
    /// its session on its `MountSite`. ACPAgent keeps the same 6 s with the
    /// same source (the coordinator's decision of 2026-12-09). A host that
    /// states another period on its `MountSite` gives the same value here, so
    /// `runCode` waits as long as each other background tool of the session.
    /// The rule is the decision of the user: a background call goes to the
    /// background only when it takes longer than this wait.
    ///
    /// The cost: while the wait runs, the call is in-band, so a snippet that
    /// does not settle holds the model for up to this time
    /// (Router's `generation-queue.md` §5.5 rule 5). A host that needs the
    /// model free sooner sets a smaller value.
    public static let defaultInlineSettleGrace: TimeInterval = 6

    /// The stock limits: no work clock (see ``executionTimeLimit``), and
    /// ``defaultInlineSettleGrace`` for the wait.
    public static let `default` = MultiToolConfiguration()

    /// Creates a hardening configuration. Each limit is clamped up to at
    /// least `0`. A stray negative value in a host's configuration thus
    /// cannot disable a bound or crash a `runCode` call.
    ///
    /// - Parameters:
    ///   - executionTimeLimit: see ``executionTimeLimit``. `nil`, the
    ///     default, sets no work clock.
    ///   - inlineSettleGrace: see ``inlineSettleGrace``.
    public init(
        executionTimeLimit: TimeInterval? = nil,
        inlineSettleGrace: TimeInterval = MultiToolConfiguration.defaultInlineSettleGrace
    ) {
        self.executionTimeLimit = executionTimeLimit.map { max(0, $0) }
        self.inlineSettleGrace = max(0, inlineSettleGrace)
    }
}
