import Foundation
import FoundationModels
import FoundationModelsExtras

// MARK: - The runCode mount and its work bound
//
// A Router session mounts `runCode` through `ToolMounting.makeWrapped` of
// FoundationModelsExtras like any other tool, and the tool states its own
// mount and its own per-call work bound through `BackgroundTool`. This file
// is that declaration and the collect sentence the pending envelope carries.
// No number limits how many runs are alive at once: a run that waits holds
// no thread, only its JSC context in memory (see `JSCInterpreter`).
//
// Each background call waits for its settle period, and goes to the background
// only when it takes longer (the rule of the user: "background should mean 'if
// it takes longer than grace, background'"). The outer `runCode` call waits for
// `configuration.inlineSettleGrace`. Inner `tools.*` calls run on the same
// engine under `RunBinding.innerCallMount`, which runs to completion, also for
// a tool that declares the background, for example `tools.shell.execute` (see
// `RunToCompletionInnerTool`). So an inner call always gives the snippet its
// real result, and a snippet that runs longer than the settle period goes to
// the background as one run (task `^6nnykct`).

/// The short description of one background call that a pending envelope and
/// a standby answer name it by: the verb, and the first line of its main
/// argument, cut to ``maximumTextLength`` characters.
enum CallDescription {

    /// The most characters of the main argument a description keeps.
    static let maximumTextLength = 60

    /// `verb` and the first non-blank line of `text`, cut with `…`.
    ///
    /// - Parameters:
    ///   - verb: The name of the verb, such as `execute`.
    ///   - text: The main argument of the call, such as its command.
    /// - Returns: The description, or `verb` alone when `text` is blank.
    static func of(verb: String, text: String) -> String {
        let line =
            text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        guard !line.isEmpty else { return verb }
        let cut = line.count > maximumTextLength ? line.prefix(maximumTextLength) + "…" : Substring(line)
        return "\(verb) \(cut)"
    }

    /// The string `field` of `arguments`, or `nil`.
    ///
    /// - Parameters:
    ///   - field: The name of the argument.
    ///   - arguments: The arguments of the call.
    /// - Returns: The value, when it is a string.
    static func string(_ field: String, of arguments: GeneratedContent) -> String? {
        guard case .structure(let properties, _) = arguments.kind,
            case .string(let value)? = properties[field]?.kind
        else { return nil }
        return value
    }
}

extension MultiTool: BackgroundTool {
    /// The description a pending envelope names a background `runCode` call
    /// by: `runCode` and the first line of its snippet. The `next` sentence
    /// is the default of FoundationModelsExtras
    /// (``PendingRunEnvelope/defaultCollectInstruction(forCompletionToken:describing:)``),
    /// which names this description and the completion token, and asks for a
    /// plain-text status when no other work is left.
    ///
    /// **The session delivers a settled run as mail.** Router puts the
    /// terminal event of a background run into the session outbox, and that
    /// mail starts the next submission of the session
    /// (`generation-queue.md` §5.5 rule 1). Thus the model does not collect
    /// the run. The next message it gets carries the result. A wait inside
    /// the submission holds the model for every session on it, and a run on
    /// the same model can never settle inside that wait (§5.5). That is why
    /// this package mounts no `wait` tool.
    ///
    /// It never prescribes a snippet. Every mounted `runCode` call goes to the
    /// background (``mount``), so a snippet that waits on a pending token is
    /// itself a background run and hands back a fresh token. A sentence that
    /// told the model to run another snippet made it chase tokens one
    /// generation a round (task `^4qcf1v9`: 21 rounds and about 1700 seconds
    /// for an eight-second run). A model also called `runCode` to wait: in one
    /// SWE-bench run, 133 of 348 calls were `return "waiting1"` to
    /// `return "waiting130"` (task `^cf57dtd`). Thus the shared text forbids a
    /// call that waits or checks, and tells the model to do nothing when no
    /// other work can be done (task `^1dzf1za`).
    ///
    /// The sentence names the token, because the mail that comes back names
    /// the run by the same token.
    ///
    /// - Parameter arguments: The arguments of the call.
    /// - Returns: The description, or `nil` when the call holds no snippet.
    public func callDescription(for arguments: GeneratedContent) -> String? {
        CallDescription.string("code", of: arguments).map { CallDescription.of(verb: name, text: $0) }
    }

    /// How long a `runCode` call waits for its own snippet before it answers
    /// with a completion token: `configuration.inlineSettleGrace`.
    ///
    /// **Most snippets are short, and a token for a short snippet is pure
    /// cost.** One file read, one small edit, one `tools.*` call: each is over
    /// in well under a second. Without this wait the model pays one more
    /// submission to read the result from the mail. With this
    /// wait the common snippet answers with its own result, and the mail is
    /// left for the snippet that really is long.
    ///
    /// A snippet that settles in the wait answers with its own result, the
    /// same as a synchronous call, and no mail comes for it: the engine of
    /// FoundationModelsExtras withdraws the staged mail of that run. A
    /// snippet still running when the wait elapses answers with the pending
    /// envelope. Nothing is
    /// cancelled and no work is lost. The cost is the delay itself, and it is
    /// an in-band wait: it holds the model for every session on it
    /// (`generation-queue.md` §5.5 rule 5).
    ///
    /// The host sets the value, or takes
    /// `MultiToolConfiguration.defaultInlineSettleGrace`.
    public var inlineSettleGrace: TimeInterval {
        configuration.inlineSettleGrace
    }

    /// The mount every `runCode` call carries. It is always background.
    ///
    /// **A snippet can run for hours, so the tool states this itself.** A
    /// declared mount wins over the mount the composition site applies, and
    /// this is the declaration that makes `runCode` the backgrounder: every
    /// mounted call runs its snippet in the background. The call waits for
    /// the snippet for ``inlineSettleGrace`` only, and then it hands back a
    /// completion token while the snippet goes on behind it. The model cannot
    /// change the mount or the wait, because `RunCodeArguments` carries no
    /// clock at all.
    ///
    /// The mount states no clock. The one clock a `runCode` call can have is
    /// the tool-level timeout of ``timeout(from:)``, set by the host, and the
    /// engine reads it ahead of the clock of the mount. With no host value
    /// the call has no clock at all, and the caller cancels.
    public var mount: ToolMount? {
        ToolMount(mode: .background, timeout: nil)
    }

    /// The tool-level timeout of a `runCode` call:
    /// `configuration.executionTimeLimit` for a top-level run, and `nil` for a
    /// nested `tools.runCode` run. Every call at one depth gets the same
    /// timeout, so `arguments` is unread.
    ///
    /// A top-level run answers the host's value, and `nil` when the host set
    /// none: then the call has no clock, the same as the shell `execute` tool
    /// with no `timeout`, and the caller cancels the run when it must end.
    /// When the host sets a value, it is the one clock of a `runCode` call,
    /// and the interpreter has no clock of its own (see
    /// `MultiToolConfiguration.executionTimeLimit`).
    ///
    /// A nested run (`depth > 0`) answers `nil`. It runs inside the outer
    /// `runCode` call, and whatever bounds that call bounds it. A clock here
    /// would be a second clock under the outer one.
    ///
    /// Each progress event of the snippet resets the clock. When the clock
    /// fires, the engine cancels the run, and the call ends as timed out.
    public func timeout(from arguments: GeneratedContent) -> TimeInterval? {
        guard depth == 0 else { return nil }
        return configuration.executionTimeLimit
    }
}
