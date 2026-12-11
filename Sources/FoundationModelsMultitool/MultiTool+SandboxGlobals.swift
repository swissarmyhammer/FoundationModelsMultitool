import Foundation
import FoundationModelsExtras

// MARK: - The ambient sandbox globals (eventplan.md § "The sandbox globals")
//
// Five globals beyond `tools.*`/`help()`/`docs()`, installed into each
// `runCode` sandbox by the same `HostFunction`/`AsyncHostFunction` mechanism
// `help()`/`docs()` use, and built by the same
// `makeHelpDocsHostFunctions`-style factories:
//
// - `status()`, `cancel()` — the session's background runs.
//   Envelopes and outcomes only, read from the session's own `RunPlane`;
//   never a capability's bulk output.
// - `elicit()` — a question for the user in the middle of a snippet, suspending
//   the snippet through `ToolContext.elicit` exactly as a wrapped tool's own
//   elicitation is. Its helpers `elicit.confirm()`, `elicit.choose()`,
//   `elicit.chooseMany()`, `elicit.askText()` and `elicit.askNumber()` each
//   ask one typed question the same way (see
//   `MultiTool+ElicitationHelpers.swift`).
// - `notify()`, `progress()` — enqueue-and-continue notices (see
//   `SandboxNoticeOutbox`).
//
// **`elicit()` is installed only when a user can answer.** A session whose
// `ToolContext.userPresence` is `.headless` has no user to ask, thus its
// sandbox has no `elicit` global, and `docs("globals")` and `docs("elicit")`
// do not declare it (see ``MultiTool/asksUser(_:)``). A snippet in that
// session that calls `elicit()` gets a `ReferenceError` with the hint
// ``MultiTool/noUserPresentHint``. The other four globals are installed in
// each sandbox. A run with no session keeps `elicit()`: it rejects with
// ``SandboxGlobalError/noSession``, as the other promise globals do.
//
// Each of them passes the check of the host, as a `tools.*` call does (see
// `SandboxGlobalGate`).
//
// The one-rule contract (eventplan.md § "Async JavaScript") decides which
// mechanism each uses: "each call that goes into Swift effects returns a
// promise… these calls are synchronous: `help()` and `docs()`… and
// `notify()` / `progress()`." So the first three are `AsyncHostFunction`s and
// the last two are `HostFunction`s — and nothing else about them differs.
//
// **There is no `wait()` global.** A `wait()` in a snippet held the `runCode`
// body until a background run settled. While the body runs in-band, which
// includes the `inlineSettleGrace` window, that hold stops the model for every
// session on it (`../FoundationModelsRouter/generation-queue.md` §5.5). A
// settled run comes back to the session as mail. The name `wait` still has a
// function in the sandbox, but only to tell a snippet that calls it how to
// repair the snippet (``SandboxGlobalError/waitRemoved``). The docs page does
// not declare it.
//
// None of the five is a `searchTools` entry. A search result implies an item that
// can be found or be absent; the session alone decides if these are present,
// and no search changes it. `MultiTool
// .description` is therefore where the model learns they exist — but it
// carries only that pointer. The contract itself is read on demand, through
// `docs("globals")` or `docs(<one global's name>)`, which is `help()`/`docs()`
// — the discovery path a snippet already has for the wrapped tools — rather
// than a second mechanism built alongside it (see "MARK: - The docs() page").
//
// **No ambient context is a supported mode, not an error.** A `MultiTool`
// constructed and called directly — outside any session, which is how every
// unit suite in this package runs — has no session to read at all. The three
// promise-returning globals then reject with ``SandboxGlobalError/noSession``,
// a named, model-repairable rejection, and `notify()`/`progress()` are silent
// no-ops (consistent with a nil-context `ToolContext.post`). None of the five
// traps.

/// What one background run is doing — the `state` a run report stamps, and the
/// only question that field ever answers.
///
/// **One field, one question.** These three values describe the *work*. How a
/// `status` or a `cancel` call of your own went is a different question with a
/// different answer, and it is reported under `result` instead (see
/// ``CallResult``). No object carries both fields, so a snippet still branches
/// on a single field — it just can no longer mistake "the run failed" for "my
/// own call gave up".
///
/// File-private: only the sandbox globals of this file report a run.
private enum RunState {
    /// The run is registered with the run plane and has not finished.
    static let running = "running"

    /// The run finished and delivered its result; the object carries its
    /// terminal event.
    static let complete = "complete"

    /// The run finished without delivering a usable result; the object carries
    /// its terminal event, whose `outcome` says exactly why.
    ///
    /// A state of its own, which it was not before this vocabulary landed: a
    /// failed run used to report the same word a successful one did and hide
    /// the failure in `outcome`, so a snippet had to read two fields to learn
    /// its work had failed.
    static let error = "error"

    /// The state a finished run reports, read off the outcome its own emitter
    /// reported.
    ///
    /// Derived here rather than passed in, so no call site can stamp a state
    /// the terminal event does not support. `OperationOutcome` draws
    /// distinctions this pair cannot carry — `failed`, `timedOut`, `stopped`,
    /// `cancelled`, `lost` — and every one of them still travels verbatim in
    /// the report's own `outcome` field. Only the coarse question, did this run
    /// deliver a result you can use, is answered here.
    ///
    /// An emitter that reported no outcome at all gets ``complete``: silence is
    /// not evidence of failure, and calling it an error would be a claim
    /// nothing made.
    ///
    /// - Parameter outcome: the terminal event's outcome, or `nil` when its
    ///   emitter reported none.
    /// - Returns: ``complete`` or ``error``.
    static func finished(reporting outcome: OperationOutcome?) -> String {
        guard let outcome, outcome != .succeeded else { return complete }
        return error
    }
}

/// How one call against a background run went — the `result` field, and the
/// only question *it* ever answers.
///
/// Every value here is about the caller's own call rather than about the work:
/// a handle naming nothing, or a cancellation the run's own canceler answered.
/// An object that has a run to describe carries ``RunState`` under `state`
/// instead, and never both.
///
/// File-private for the same reason ``RunState`` is.
private enum CallResult {
    /// This session has no run under that handle, going or finished. A safe,
    /// reportable no-op, never a throw.
    static let unknown = "unknown"

    /// A `cancel()` reached the run's canceler, which reported an outcome —
    /// verbatim, never a guess.
    static let cancelled = "cancelled"
}

/// The deadline a lifecycle lookup gives the run plane: none at all.
///
/// `RunPlane.wait(completionToken:seconds:)` resolves immediately for a
/// finished or unknown token and reports its deadline elapsed for a run that is
/// still going, so a zero-second wait is the lifecycle probe of the run plane — it
/// never suspends the calling snippet.
private let lifecycleProbeSeconds: Double = 0

/// One ambient global's `docs(name)` entry.
///
/// Rendered in the same shape ``APISurface/Entry/block`` gives a wrapped tool
/// — a banner naming the call, a JSDoc comment, and a `declare function`
/// signature — so a snippet that reads `docs("elicit")` and
/// `docs("getWeather")` reads one format for both. The entries of the
/// elicitation globals are made from their table (see
/// ``ElicitationGlobal/doc``).
struct SandboxGlobalDoc: Sendable {
    /// The name a snippet calls this global under, which is also the
    /// `docs(name)` key that resolves this entry.
    let name: String

    /// This global's rendered documentation block.
    let block: String
}

extension MultiTool {
    /// The two synchronous, void globals — `notify()` and `progress()`.
    ///
    /// Named here rather than inline because `makePreamble(for:)` re-binds
    /// each one to a JS wrapper that returns nothing, and the two sites must
    /// agree (see ``makeNoticeHostFunctions(outbox:)`` for why the wrapper
    /// exists).
    static let voidGlobalNames = ["notify", "progress"]

    /// The name of the global that gives the full text of a cut result.
    static let fullTextGlobalName = "fullText"

    /// The globals that a snippet does not await.
    static let synchronousGlobalNames = voidGlobalNames + [fullTextGlobalName]

    // MARK: - The docs() page: the contract, reached on demand

    /// The `docs(name)` topic the whole ambient-globals page is filed under.
    ///
    /// `MultiTool.description` names this topic instead of restating the
    /// contract. What a model needs upfront is that the globals exist and
    /// where to read them; the detail costs nothing until a snippet asks for
    /// it, which is the same lazy shape `searchTools`/`docs()` already give the
    /// wrapped tools. Naming the topic here keeps the pointer and the lookup
    /// on one constant.
    static let sandboxGlobalsDocsTopic = "globals"

    /// The name of the one ambient global that asks the user a question.
    ///
    /// Named here because three sites must agree on it: the factory that
    /// installs the global only when ``asksUser(_:)`` is true, the docs that
    /// declare it only then, and the hint that a headless `ReferenceError`
    /// on this name gets.
    static let elicitGlobalName = "elicit"

    /// The hint a snippet gets when it calls `elicit()` in a session that has
    /// no user to ask, and the sandbox thus has no `elicit` global.
    static let noUserPresentHint = "elicit is not available: no user is present in this session"

    /// Tells if the sandbox of one `runCode` invocation gets the `elicit`
    /// global.
    ///
    /// Only a headless session removes it. A run with no session keeps it,
    /// because there `elicit()` rejects with ``SandboxGlobalError/noSession``,
    /// as `status()` and `cancel()` do.
    ///
    /// - Parameter binding: the captured session binding of the invocation,
    ///   or `nil` when it has none.
    /// - Returns: `false` only when the session of `binding` is
    ///   `UserPresence.headless`.
    static func asksUser(_ binding: RunBinding?) -> Bool {
        binding?.context.userPresence != .headless
    }

    /// The hint for a `ReferenceError` on `elicit` in a sandbox that has no
    /// `elicit` global, or `nil`.
    ///
    /// The static rows of ``UnavailableGlobalHint`` hold only names that are
    /// undefined in each sandbox. `elicit` is undefined only in a headless
    /// session, thus its hint is here and not in those rows.
    ///
    /// - Parameters:
    ///   - message: the message text of the thrown JS exception.
    ///   - asksUser: tells if the sandbox has the `elicit` global.
    /// - Returns: ``noUserPresentHint`` when `asksUser` is `false` and
    ///   `message` names `elicit` as a missing variable; else `nil`.
    static func headlessElicitHint(message: String, asksUser: Bool) -> String? {
        guard !asksUser else { return nil }
        let pattern = /Can't find variable: ([A-Za-z_$][A-Za-z0-9_$]*)/
        guard message.firstMatch(of: pattern)?.1 == Substring(elicitGlobalName) else { return nil }
        return noUserPresentHint
    }

    /// The whole ambient-globals page — what `docs("globals")` hands back.
    ///
    /// The preface followed by the section of each installed global, separated
    /// by a blank line, exactly as ``APISurface/source`` concatenates the
    /// wrapped tools' blocks. The sections of the elicitation globals come
    /// from their table (see ``elicitationPageSections``).
    ///
    /// - Parameter asksUser: tells if the sandbox has the `elicit` global
    ///   (see ``asksUser(_:)``).
    /// - Returns: the page, which declares only the installed globals.
    static func sandboxGlobalsPage(asksUser: Bool) -> String {
        let sections = runGlobalDocs.map(\.block)
            + (asksUser ? elicitationPageSections : [])
            + (noticeGlobalDocs + [fullTextGlobalDoc]).map(\.block)
        return ([sandboxGlobalsPreface(for: sandboxGlobalDocs(asksUser: asksUser))] + sections)
            .joined(separator: "\n\n")
    }

    /// The documentation `docs(name)` answers `name` with, when `name` is the
    /// globals topic or the name of one installed global.
    ///
    /// - Parameters:
    ///   - name: the name a `docs(name)` call asked for.
    ///   - asksUser: tells if the sandbox has the `elicit` global (see
    ///     ``asksUser(_:)``).
    /// - Returns: the whole page for the topic, one global's block for the
    ///   name of an installed global, or `nil` when `name` is neither.
    static func sandboxGlobalsDocumentation(for name: String, asksUser: Bool) -> String? {
        if name == sandboxGlobalsDocsTopic {
            return sandboxGlobalsPage(asksUser: asksUser)
        }
        return sandboxGlobalDocs(asksUser: asksUser).first { $0.name == name }?.block
    }

    /// The doc entries of the globals that one sandbox installs.
    ///
    /// - Parameter asksUser: tells if the sandbox has the `elicit` global.
    /// - Returns: the entries of the run globals, of the elicitation globals
    ///   when `asksUser` is `true`, of the notice globals, and of `fullText`,
    ///   in that order.
    private static func sandboxGlobalDocs(asksUser: Bool) -> [SandboxGlobalDoc] {
        runGlobalDocs + (asksUser ? elicitationGlobalDocs : []) + noticeGlobalDocs + [fullTextGlobalDoc]
    }

    /// The page's preface: what the ambient globals are, the one rule saying
    /// which of them a snippet awaits, the two discriminator fields, and the
    /// object shapes the installed globals hand back.
    ///
    /// The promise globals that the preface tells a snippet to await are the
    /// names of `docs` that are not in ``synchronousGlobalNames``, thus the text and
    /// the entries cannot drift apart. The `ElicitationAnswer` type is
    /// declared only when `docs` holds the `elicit` entry.
    ///
    /// Every `state` value is spliced from ``RunState`` and every `result`
    /// value from ``CallResult``, rather than retyped, so the documented
    /// discriminators and the ones the globals really stamp cannot drift
    /// apart.
    ///
    /// Kept short on purpose: the page uses tokens of the model. Facts a
    /// snippet already learns at the moment it needs them — chiefly the
    /// no-session rejection, which ``SandboxGlobalError/noSession``
    /// states in full — belong there rather than here.
    ///
    /// - Parameter docs: the doc entries of the installed globals.
    /// - Returns: the preface.
    private static func sandboxGlobalsPreface(for docs: [SandboxGlobalDoc]) -> String {
        let promiseNames = docs.map(\.name).filter { !synchronousGlobalNames.contains($0) }
        let awaited = promiseNames.map { "`\($0)()`" }.joined(separator: ", ")
        let elicitationAnswer = promiseNames.contains(elicitGlobalName) ? "\n" + elicitationAnswerDeclaration : ""
        return """
            // globals
            /**
             * The ambient globals every snippet already has, beyond `tools.*`.
             * They are installed in this runCode sandbox, so they never appear
             * in a searchTools result and nothing has to be discovered before
             * calling them. Await the ones that return a promise:
             * \(awaited). `notify()` and `progress()` return nothing, so never
             * await those. `\(fullTextGlobalName)()` returns its text at once.
             *
             * Two fields tell the shapes apart, and an object carries one or the
             * other, never both: `state` says what a run is doing — "error" means
             * it finished without a usable result and `outcome` says why — and
             * `result` says how your own call went.
             */
            declare type BackgroundRun = { state: "\(RunState.running)"; completionToken: string; tool: string; op: string; kind: string; latestProgress: string | null };
            declare type FinishedRun = { state: "\(RunState.complete)" | "\(RunState.error)"; completionToken: string; tool: string; op: string; detail: string; outcome: string | null };
            declare type NoResult = { result: "\(CallResult.unknown)"; completionToken: string };
            declare type Cancelled = { result: "\(CallResult.cancelled)"; completionToken: string; outcome: string };
            """ + elicitationAnswer
    }

    /// The `docs(name)` entries of the two run verbs, which open the page.
    /// The entries of the elicitation globals come next, from their table
    /// (see ``elicitationGlobalDocs``), then the two notice calls (see
    /// ``noticeGlobalDocs``), and ``fullTextGlobalDoc`` closes the page.
    /// ``sandboxGlobalDocs(asksUser:)``
    /// selects the entries of the globals that one sandbox installs.
    ///
    /// No `@param` trailers, unlike ``APISurface/Entry/block``: a wrapped
    /// tool's `args` fields carry meaning only its author's `@Guide` prose
    /// states, whereas each global's own parameter is named and typed in the
    /// declaration right below. Repeating it would spend tokens on text the
    /// reader already has.
    private static let runGlobalDocs: [SandboxGlobalDoc] = [
        SandboxGlobalDoc(
            name: "status",
            block: """
                // status
                /**
                 * Reports what this session's long-running calls are doing. With no argument it
                 * lists every run still going; with a completion token — the token a
                 * long-running call handed back — it reports that one run.
                 * @returns Promise<BackgroundRun[] | BackgroundRun | FinishedRun | NoResult>
                 * @example const going = await status();
                 */
                declare function status(completionToken?: string): Promise<BackgroundRun[] | BackgroundRun | FinishedRun | NoResult>;
                """
        ),
        SandboxGlobalDoc(
            name: "cancel",
            block: """
                // cancel
                /**
                 * Asks one long-running call to stop, and reports the outcome its own canceler
                 * reported — verbatim, never a guess. A run that already finished reports its
                 * retained terminal event instead.
                 * @returns Promise<Cancelled | FinishedRun | NoResult>
                 * @example const stopped = await cancel(token);
                 */
                declare function cancel(completionToken: string): Promise<Cancelled | FinishedRun | NoResult>;
                """
        ),
    ]

    /// The `docs(name)` entries of the two notice calls. Written as
    /// ``runGlobalDocs`` is.
    private static let noticeGlobalDocs: [SandboxGlobalDoc] = [
        SandboxGlobalDoc(
            name: "notify",
            block: """
                // notify
                /**
                 * Tells the user what is happening. The notice is enqueued and the snippet keeps
                 * running; the run delivers the chain when it ends. A structured `detail` is
                 * reported as JSON.
                 * @returns void — nothing comes back, so never await it.
                 * @example notify("starting the sweep");
                 */
                declare function notify(detail: string | object): void;
                """
        ),
        SandboxGlobalDoc(
            name: "progress",
            block: """
                // progress
                /**
                 * Reports how far along the snippet is, on the run's own progress channel.
                 * Enqueued and delivered exactly as `notify()` is.
                 * @returns void — nothing comes back, so never await it.
                 * @example progress("3 of 8 cities done");
                 */
                declare function progress(detail: string | object): void;
                """
        ),
    ]

    // MARK: - fullText()

    /// The `docs(name)` entry of `fullText`, which is the last one of the page.
    private static let fullTextGlobalDoc = SandboxGlobalDoc(
        name: fullTextGlobalName,
        block: """
            // \(fullTextGlobalName)
            /**
             * Gives the full text of a runCode result that did not fit in your context. The
             * mark at the end of that result names the id and the offset of the rest. It
             * throws when this session does not have the text now. Run the snippet that made
             * the result again.
             * @returns string
             * @example return \(fullTextGlobalName)(id).slice(5120);
             */
            declare function \(fullTextGlobalName)(id: string): string;
            """
    )

    /// Builds the synchronous global that gives the full text of a cut result.
    ///
    /// A string is kept in the form that the model got: the string itself, or
    /// its JSON text when only that form fits (see ``SnippetAnswer``). Each other
    /// value is kept as its JSON text, thus a snippet can also use
    /// `JSON.parse(fullText(id))`.
    ///
    /// - Parameters:
    ///   - store: The store of the session (see ``FullTextStore``).
    ///   - verdicts: The answer of the check of the host for each id that the
    ///     code of the snippet states, or `nil` for no check (see
    ///     ``SandboxGlobalGate/fullTextVerdicts(of:)``).
    /// - Returns: one host function, named ``fullTextGlobalName``.
    static func makeFullTextHostFunctions(
        reading store: FullTextStore, allowedBy verdicts: [String: Result<Void, InnerCallDenied>]?
    ) -> [HostFunction] {
        [
            HostFunction(name: fullTextGlobalName) { arguments in
                guard case .string(let id)? = arguments.first else { throw SandboxGlobalError.malformedFullTextID }
                guard let text = store.text(withID: id) else { throw SandboxGlobalError.fullTextGone(id: id) }
                if let verdicts {
                    guard let verdict = verdicts[id] else { throw SandboxGlobalError.fullTextIDNotStated(id: id) }
                    try verdict.get()
                }
                return .string(text)
            },
        ]
    }

    // MARK: - The removed wait()

    /// The name a snippet called the removed `wait()` global under.
    ///
    /// A model that learned the old contract still writes `wait(token, 30)`.
    /// Without a function under this name, that call stops the snippet with a
    /// JavaScript `ReferenceError`, which tells the model nothing about what to
    /// do. Thus the name keeps a function, and the function gives
    /// ``SandboxGlobalError/waitRemoved``.
    static let removedWaitGlobalName = "wait"

    /// Builds the one synchronous global that holds the name of the removed
    /// `wait()` for one `runCode` invocation.
    ///
    /// The function is synchronous, and it throws at once. A synchronous throw
    /// stops the snippet at the call, whether the snippet awaits the call or
    /// not. A rejected promise that the snippet does not await would pass
    /// silently. The function reads no session and holds nothing, so the
    /// `runCode` body never waits for a background run (`generation-queue.md`
    /// §5.5).
    ///
    /// - Returns: one host function, named ``removedWaitGlobalName``.
    static func makeRemovedGlobalHostFunctions() -> [HostFunction] {
        [
            HostFunction(name: removedWaitGlobalName) { _ in
                throw SandboxGlobalError.waitRemoved
            },
        ]
    }

    // MARK: - The background runs: status(), cancel(), and elicit()

    /// Builds the promise-returning ambient globals for one `runCode`
    /// invocation.
    ///
    /// Per invocation rather than per registry, for exactly the reason
    /// `makeAsyncHostFunctions(binding:)` is: each closure captures `binding`,
    /// because the `Task` the promise pump starts for it lands outside every
    /// task tree and can inherit no ambient context (see `RunBinding`).
    ///
    /// - Parameters:
    ///   - binding: this `runCode` invocation's captured session binding, or
    ///     `nil` when it has none — in which case each of the globals rejects
    ///     with ``SandboxGlobalError/noSession``.
    ///   - asksUser: tells if a user can answer a question (see
    ///     ``asksUser(_:)``). When it is `false`, no elicitation global is
    ///     installed.
    ///   - outputLosses: the record of the missing output of this run. The
    ///     report of an ended run is a text, thus the record gets the commands of
    ///     that run by its token.
    ///   - shellStores: the stores of the shell verbs of this run.
    ///   - gate: the check of the host before each call, or `nil` for no check.
    /// - Returns: the async host functions named `"status"` and `"cancel"`,
    ///   and the host function of each elicitation global (see
    ///   ``elicitationGlobals``) when `asksUser` is `true`.
    static func makeBackgroundRunHostFunctions(
        binding: RunBinding?, asksUser: Bool, reportingTo outputLosses: OutputLossRecord, over shellStores: [ShellState],
        gate: SandboxGlobalGate?
    ) -> [AsyncHostFunction] {
        let recordReport: @Sendable (InterpreterValue?) async -> Void = { token in
            guard case .string(let token)? = token else { return }
            await outputLosses.addReport(ofRun: token, from: shellStores)
        }
        let pass: @Sendable (SandboxGlobal, InterpreterValue?) async throws -> Void = { global, token in
            let arguments = token.flatMap { $0 == .null ? nil : ["completionToken": $0] } ?? [:]
            try await gate?.pass(global, arguments: arguments)
        }
        let runFunctions = [
            AsyncHostFunction(name: SandboxGlobal.status.rawValue) { arguments in
                try await pass(.status, arguments.first)
                let status = try await reportStatus(of: arguments.first, binding: binding)
                await recordReport(arguments.first)
                return status
            },
            AsyncHostFunction(name: SandboxGlobal.cancel.rawValue) { arguments in
                try await pass(.cancel, arguments.first)
                let cancellation = try await requestCancellation(of: arguments.first, binding: binding)
                await recordReport(arguments.first)
                return cancellation
            },
        ]
        return runFunctions + (asksUser ? makeElicitationHostFunctions(binding: binding, gate: gate) : [])
    }

    /// The captured session context the run globals and the elicitation
    /// globals read, or a repairable rejection when this invocation has none.
    ///
    /// - Parameter binding: the invocation's captured binding.
    /// - Returns: the session context.
    /// - Throws: ``SandboxGlobalError/noSession`` when `binding` is `nil`.
    static func sessionContext(from binding: RunBinding?) throws -> ToolContext {
        guard let binding else { throw SandboxGlobalError.noSession }
        return binding.context
    }

    /// `status()`'s implementation: with no argument, every run the session's
    /// run plane still has going; with a completion token, that one run's report.
    ///
    /// - Parameters:
    ///   - argument: the call's first argument — a completion-token string,
    ///     or absent/`null` to list every run still going.
    ///   - binding: the invocation's captured session binding.
    /// - Returns: an array of background-run rows, or one run's report.
    /// - Throws: ``SandboxGlobalError/noSession`` when the run has no session
    ///   context; ``SandboxGlobalError/malformedCompletionToken(usage:)`` when
    ///   the argument is present but is not a string.
    private static func reportStatus(
        of argument: InterpreterValue?,
        binding: RunBinding?
    ) async throws -> InterpreterValue {
        let context = try sessionContext(from: binding)
        guard let token = try optionalCompletionToken(argument, usage: "status(completionToken)") else {
            return .array(await context.backgroundRuns().map { .object(backgroundRunFields(of: $0)) })
        }
        return await report(of: token, in: context)
    }

    /// One run's report: going, finished, or no run under that handle.
    ///
    /// - Parameters:
    ///   - token: the run's completion token.
    ///   - context: the session context the run is read through.
    /// - Returns: the run's report, or the call outcome when there is no run.
    private static func report(of token: String, in context: ToolContext) async -> InterpreterValue {
        if let going = await context.backgroundRuns().first(where: { $0.completionToken == token }) {
            return .object(backgroundRunFields(of: going))
        }
        // Absent from the snapshot above, so the run either already finished
        // — the run plane keeps its terminal event — or the token names
        // nothing at all. A zero-second wait separates exactly those two
        // without suspending.
        switch await context.wait(completionToken: token, seconds: lifecycleProbeSeconds) {
        case .settled(let terminal):
            return .object(terminalEventFields(of: terminal))
        case .unknownToken:
            return .object(tokenOnlyFields(result: CallResult.unknown, token: token))
        case .deadlineElapsed, .cancelled:
            // The run registered between the snapshot and the probe, or the
            // probe itself was cancelled; either way the run is still going. Re-read
            // it, so the reported row carries the same fields a running run
            // always does rather than a partial one.
            let going = await context.backgroundRuns().first { $0.completionToken == token }
            guard let going else {
                return .object(tokenOnlyFields(result: CallResult.unknown, token: token))
            }
            return .object(backgroundRunFields(of: going))
        }
    }

    /// `cancel()`'s implementation: invokes the run's own canceler and reports
    /// the outcome it reported — verbatim, never a guess.
    ///
    /// - Parameters:
    ///   - argument: the call's first argument: a completion-token string.
    ///   - binding: the invocation's captured session binding.
    /// - Returns: the cancellation's own outcome, the retained report of a run
    ///   that had already finished, or the unknown-handle outcome.
    /// - Throws: ``SandboxGlobalError/noSession`` when the run has no session
    ///   context; ``SandboxGlobalError/malformedCompletionToken(usage:)`` when
    ///   the argument is not a string.
    private static func requestCancellation(
        of argument: InterpreterValue?,
        binding: RunBinding?
    ) async throws -> InterpreterValue {
        let context = try sessionContext(from: binding)
        let token = try completionToken(argument, usage: "cancel(completionToken)")
        switch await context.cancel(completionToken: token) {
        case .reported(let outcome):
            return .object([
                "result": .string(CallResult.cancelled),
                "completionToken": .string(token),
                "outcome": .string(outcome.rawValue),
            ])
        case .alreadySettled(let terminal):
            return .object(terminalEventFields(of: terminal))
        case .unknownToken:
            return .object(tokenOnlyFields(result: CallResult.unknown, token: token))
        }
    }

    // MARK: - Rendering one run report

    /// The JS-visible fields of one run that is still going — the row
    /// `status()` lists, and the object `status(completionToken)` reports for a
    /// run still in flight.
    ///
    /// The `BackgroundRun` in the signature is the type that
    /// FoundationModelsExtras gives the row, and it is what this package
    /// calls the row too.
    ///
    /// - Parameter run: the snapshot row of the run plane.
    /// - Returns: the object's fields.
    private static func backgroundRunFields(of run: BackgroundRun) -> [String: InterpreterValue] {
        [
            "state": .string(RunState.running),
            "completionToken": .string(run.completionToken),
            "tool": .string(run.tool),
            "op": .string(run.op),
            "kind": .string(run.kind.rawValue),
            "latestProgress": run.latestProgressDetail.map { .string($0) } ?? .null,
        ]
    }

    /// The JS-visible fields of a run's terminal event — its identifier, the
    /// report the tool returned, its ``RunState``, and its honest outcome.
    ///
    /// The state is derived from the event rather than passed in, so no call
    /// site can label a run that failed complete, and a finished run reads
    /// identically however it was collected — through `status()`, or as the
    /// retained event a late `cancel()` reports.
    ///
    /// - Parameter terminal: the terminal event.
    /// - Returns: the object's fields.
    private static func terminalEventFields(of terminal: OperationEvent) -> [String: InterpreterValue] {
        [
            "state": .string(RunState.finished(reporting: terminal.outcome)),
            "completionToken": .string(terminal.correlationID),
            "tool": .string(terminal.tool),
            "op": .string(terminal.op),
            "detail": .string(terminal.detail),
            "outcome": terminal.outcome.map { .string($0.rawValue) } ?? .null,
        ]
    }

    /// The JS-visible fields of a call outcome that carries nothing but the
    /// token it was asked about — a handle naming no run.
    ///
    /// Stamped under `result` rather than `state`: there is no run to describe,
    /// so the object says how the call itself went.
    ///
    /// - Parameters:
    ///   - result: the ``CallResult`` being reported.
    ///   - token: the completion token the call named.
    /// - Returns: the object's fields.
    private static func tokenOnlyFields(result: String, token: String) -> [String: InterpreterValue] {
        ["result": .string(result), "completionToken": .string(token)]
    }

    /// Reads a required completion-token argument.
    ///
    /// - Parameters:
    ///   - argument: the call's argument.
    ///   - usage: the call shape named in the repair message.
    /// - Returns: the token.
    /// - Throws: ``SandboxGlobalError/malformedCompletionToken(usage:)`` when
    ///   `argument` is missing, is not a string, or is not ASCII. A token is
    ///   ASCII, and the run plane compares tokens as Swift does, so the
    ///   Kelvin sign would name the run of a `K` that the check of the host
    ///   did not see.
    private static func completionToken(_ argument: InterpreterValue?, usage: String) throws -> String {
        guard case .string(let token)? = argument, token.isASCIIText else {
            throw SandboxGlobalError.malformedCompletionToken(usage: usage)
        }
        return token
    }

    /// Reads an optional completion-token argument, treating an absent or
    /// `null` argument as "no token given".
    ///
    /// - Parameters:
    ///   - argument: the call's argument.
    ///   - usage: the call shape named in the repair message.
    /// - Returns: the token, or `nil` when none was given.
    /// - Throws: ``SandboxGlobalError/malformedCompletionToken(usage:)`` when
    ///   `argument` is present but is not a string.
    private static func optionalCompletionToken(_ argument: InterpreterValue?, usage: String) throws -> String? {
        guard let argument, argument != .null else { return nil }
        return try completionToken(argument, usage: usage)
    }

    // MARK: - notify() / progress()

    /// Builds the two synchronous, void ambient globals for one `runCode`
    /// invocation.
    ///
    /// Both enqueue onto `outbox` and return at once — the snippet keeps
    /// running, and `MultiTool.call(arguments:)` flushes the chain once the
    /// run ends (see `SandboxNoticeOutbox`). A `nil` outbox is the
    /// no-ambient-context mode: both are silent no-ops, the same thing a
    /// `nil`-context `ToolContext.post` already is.
    ///
    /// The snippet-visible call expression evaluates to `undefined`, not to
    /// these functions' returned value: `makePreamble(for:)` re-binds each
    /// name to a JS wrapper that discards it. `InterpreterValue` — the seam
    /// every `HostFunction` result crosses — is JSON-shaped and has no
    /// `undefined` case, so `.null` here would cross back as JS `null`, an
    /// observably different value from the `undefined` a void call must
    /// produce. Building that shape in JS is the same move `tools.*` itself
    /// makes for the same reason (see "tools.* glue").
    ///
    /// - Parameter outbox: the invocation's notice outbox, or `nil` when it
    ///   has no session context.
    /// - Returns: two host functions, named `"notify"` and `"progress"`.
    static func makeNoticeHostFunctions(outbox: SandboxNoticeOutbox?) -> [HostFunction] {
        [
            HostFunction(name: "notify") { arguments in
                enqueue(.notify(noticeDetail(of: arguments.first)), on: outbox)
            },
            HostFunction(name: "progress") { arguments in
                enqueue(.progress(noticeDetail(of: arguments.first)), on: outbox)
            },
        ]
    }

    /// Enqueues one notice, if this invocation has an outbox to enqueue it on.
    ///
    /// - Parameters:
    ///   - notice: the notice to enqueue.
    ///   - outbox: the invocation's notice outbox, or `nil`.
    /// - Returns: `.null`, which the JS wrapper described in
    ///   ``makeNoticeHostFunctions(outbox:)`` discards.
    private static func enqueue(_ notice: SandboxNotice, on outbox: SandboxNoticeOutbox?) -> InterpreterValue {
        outbox?.enqueue(notice)
        return .null
    }

    /// Reads a notice's detail text from the call's argument.
    ///
    /// A string is used as-is; a structured value is rendered as JSON so
    /// `progress({ done: 3 })` reports something a user can read rather than
    /// being silently dropped; nothing at all reports an empty detail.
    ///
    /// - Parameter argument: the call's first argument.
    /// - Returns: the detail text.
    private static func noticeDetail(of argument: InterpreterValue?) -> String {
        guard let argument else { return "" }
        switch argument {
        case .null:
            return ""
        case .string(let detail):
            return detail
        case .bool, .number, .array, .object:
            let json = (try? JSONEncoder().encode(argument)) ?? Data()
            return String(decoding: json, as: UTF8.self)
        }
    }
}

/// A failure one of the ambient globals reports back to the snippet — as its
/// promise's rejection reason for the three promise-returning globals, and as
/// a thrown exception for the name of the removed `wait()`.
///
/// Every case's ``description`` is written for the model to repair from: it
/// says what was wrong and what shape to call instead. `JSCInterpreter` already
/// prefixes a failure with the global's own name (`"<name>: <reason>"`), so
/// no case repeats it.
enum SandboxGlobalError: Error, Equatable, CustomStringConvertible {
    /// The enclosing `runCode` invocation captured no ambient `ToolContext`,
    /// so there is no run plane of a session to read and no user to ask — a
    /// `MultiTool` constructed and called directly, outside any session.
    case noSession

    /// A completion-token argument was missing or was not a string.
    case malformedCompletionToken(usage: String)

    /// A snippet called `wait()`, which is removed. A snippet does not wait
    /// for a background run: the settled run comes back to the session as
    /// mail (`generation-queue.md` §5.5).
    case waitRemoved

    /// The arguments of an elicitation global do not have the shape of a call
    /// to it. `usage` is the usage text of that global (see
    /// ``ElicitationGlobal/usage``).
    case malformedElicitationRequest(usage: String)

    /// A value in the arguments of an elicitation global could not be read
    /// into the restricted MCP elicitation subset. `usage` is the usage text
    /// of that global.
    case undecodableElicitationRequest(reason: String, usage: String)

    /// The argument of `fullText()` was missing or was not a string.
    case malformedFullTextID

    /// The session does not have the full text of this id.
    case fullTextGone(id: String)

    /// The host checks each read of a full text before the snippet runs, and
    /// the code of the snippet does not state this id.
    case fullTextIDNotStated(id: String)

    /// A human-readable description of the failure, satisfying
    /// `CustomStringConvertible`.
    ///
    /// This is the text that reaches the snippet as its failure reason, so
    /// every case is phrased as repair instructions for the model rather than
    /// as a diagnosis for a human reader.
    var description: String {
        switch self {
        case .noSession:
            return "no session context. status(), cancel(), and elicit() reach the session "
                + "that issued this run, and this one has none. Drop them and return the value from "
                + "the tool calls you already made."
        case .malformedCompletionToken(let usage):
            return "\(usage) needs a completion-token string — the token a long-running call handed "
                + "back. Call status() with no argument to list the token of every run still going."
        case .waitRemoved:
            return "wait() does not exist. Do not wait for a run inside a snippet. "
                + "Return the completion token of the run. "
                + PendingRunEnvelope.pendingWorkInstruction
        case .malformedFullTextID:
            return "\(MultiTool.fullTextGlobalName)(id) needs the id string that the mark at the end of a cut result names."
        case .fullTextGone(let id):
            return "no full text has the id \"\(id)\" in this session now. "
                + "Run the snippet that made the result again."
        case .malformedElicitationRequest(let usage):
            return usage
        case .undecodableElicitationRequest(let reason, let usage):
            return "\(reason). \(usage)"
        case .fullTextIDNotStated(let id):
            return "the code of this snippet does not state the id \"\(id)\". "
                + "Write the id in the call as one string literal: \(MultiTool.fullTextGlobalName)(\"\(id)\")."
        }
    }
}
