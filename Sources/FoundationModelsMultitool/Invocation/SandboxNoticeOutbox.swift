import Foundation
import FoundationModelsExtras
import os

/// One notice a snippet's `notify()` or `progress()` enqueued, together with
/// the `ToolContext` capability it is delivered through.
///
/// eventplan.md § "The capability contract" pairs the two snippet-level calls
/// with the two context-level ones: `notify()` with `ToolContext.post(_:)` and
/// `progress()` with `ToolContext.progress(_:)`. That pairing is the whole
/// difference between the cases — the payload is identical.
///
/// Both deliver a `.progress`-kind `OperationEvent`, because that is the only
/// non-terminal kind the `OperationEventKind` vocabulary of
/// FoundationModelsExtras has today (its three cases are `progress`,
/// `completed`, and `elicitation`). A distinct
/// notice kind, if one is ever wanted, lands there — not here.
enum SandboxNotice: Sendable {
    /// A `notify(detail)` call: delivered through ``ToolContext/post(_:)``.
    case notify(String)

    /// A `progress(detail)` call: delivered through
    /// ``ToolContext/progress(_:)``.
    case progress(String)

    /// The global that made this notice.
    var global: SandboxGlobal {
        switch self {
        case .notify: .notify
        case .progress: .progress
        }
    }

    /// The text of the notice.
    var detail: String {
        switch self {
        case .notify(let detail), .progress(let detail): detail
        }
    }

    /// Delivers this notice through `context`, which re-stamps it with the
    /// enclosing run's `tool`, `op`, and `completionToken` — so a snippet can
    /// never post under an identity that is not its own run's.
    ///
    /// - Parameter context: the ambient context captured for the enclosing
    ///   `runCode` invocation.
    func deliver(through context: ToolContext) async {
        switch self {
        case .notify(let detail):
            await context.post(
                OperationEvent(
                    tool: context.tool,
                    op: context.op,
                    correlationID: context.completionToken,
                    kind: .progress,
                    detail: detail
                )
            )
        case .progress(let detail):
            await context.progress(detail)
        }
    }
}

/// The per-invocation delivery chain behind a snippet's synchronous
/// `notify()`/`progress()` globals — eventplan.md § "Async JavaScript": these
/// calls "are synchronous… they enqueue and continue; the bridge flushes
/// them."
///
/// ## Why a chain rather than one `Task` each
///
/// `notify()`/`progress()` are `HostFunction`s, so their bodies are
/// synchronous and cannot await the `async` `ToolContext` capability they
/// deliver through. Starting an independent `Task` per call would deliver, but
/// out of order — a snippet loop's `progress("step 1")` could reach the sink
/// after `progress("step 2")`. Each enqueue therefore chains onto the previous
/// delivery's handle, exactly as the engine's own `RunEventFunnel` serializes its
/// upstream deliveries: the snippet keeps running (nothing blocks the JS
/// thread), while the session observes the notices in the order the snippet
/// made them.
///
/// ## Why a flush
///
/// The chain's tail is still in flight when the snippet's own `return`
/// settles, so `MultiTool.call(arguments:)` awaits ``flush()`` before it
/// renders. Without it a run could hand its result back before its last
/// notice reached the session — and the session would see the terminal event
/// first.
///
/// ## The check of the host
///
/// A notice reaches the person, so the check of the host sees it first
/// (``SandboxGlobalGate``). The check is `async`, thus it runs in the chain,
/// before the delivery. A denied notice is not delivered, and ``refusalNotice``
/// tells the model so in the result of the run. A cancel of the run cancels the
/// checks that did not end, and delivers none of their notices.
///
/// ## Why a lease
///
/// A notice waits in the chain for its delivery, and a host must not read
/// the session as idle while a notice is still on its way to it. Thus each
/// enqueue begins one `FoundationModelsExtras/WorkKind/noticeDelivery`
/// lease, under the completion token of the run, in the work registry of the
/// session of the captured context, and the delivery ends it. The begin is
/// synchronous, thus the lease is open when the snippet goes on. A notice of
/// a child session leases in the registry of the child, because the context
/// is the context of that session. When the registry closed, the lease is not
/// work.
///
/// `final class … Sendable` with an `OSAllocatedUnfairLock` (not an `actor`):
/// ``enqueue(_:)`` is called from the JS thread, which has no `await` to give.
final class SandboxNoticeOutbox: Sendable {
    /// The ambient context every notice is delivered through.
    private let context: ToolContext

    /// The check of the host before each delivery, or `nil` for no check.
    private let gate: SandboxGlobalGate?

    /// The deliveries of the chain, in enqueue order. The last one is the tail.
    private let deliveries = OSAllocatedUnfairLock<[Task<Void, Never>]>(initialState: [])

    /// The text of each refusal of the check, in the order of the notices.
    private let refusals = OSAllocatedUnfairLock<[String]>(initialState: [])

    /// Creates an outbox delivering through one invocation's captured context.
    ///
    /// - Parameters:
    ///   - context: the ambient context captured at the top of
    ///     `MultiTool.call(arguments:)`.
    ///   - gate: the check of the host before each delivery, or `nil` for no
    ///     check.
    init(context: ToolContext, gate: SandboxGlobalGate?) {
        self.context = context
        self.gate = gate
    }

    /// Tells the model which notices the check refused, or `nil` when it
    /// refused none. Read it after ``flush()``.
    var refusalNotice: String? {
        var seen: Set<String> = []
        let lines = refusals.withLock { $0 }.filter { seen.insert($0).inserted }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Enqueues `notice` behind every notice already enqueued, and returns
    /// immediately. The notice holds a `noticeDelivery` lease from this call
    /// until its delivery ended.
    ///
    /// - Parameter notice: the notice to deliver.
    func enqueue(_ notice: SandboxNotice) {
        let context = self.context
        let lease = context.beginBackgroundWork(.noticeDelivery, id: context.completionToken)
        deliveries.withLock { deliveries in
            let previous = deliveries.last
            deliveries.append(
                Task {
                    defer { lease.end() }
                    await previous?.value
                    guard await self.passes(notice) else { return }
                    await notice.deliver(through: context)
                })
        }
    }

    /// Asks the check of the host about one notice, and records a refusal.
    ///
    /// - Parameter notice: the notice.
    /// - Returns: `true` when the notice can be delivered: no check, or a check
    ///   that allows it. A check that cannot end, for example because the run
    ///   was cancelled, gives `false`.
    private func passes(_ notice: SandboxNotice) async -> Bool {
        guard let gate else { return true }
        do {
            try await gate.pass(notice.global, arguments: ["detail": .string(notice.detail)])
            return true
        } catch {
            refusals.withLock { $0.append("The user did not get a \(notice.global.rawValue)() notice: \(error)") }
            return false
        }
    }

    /// Awaits every enqueued notice's delivery — the bridge's flush, run once
    /// the snippet has finished.
    func flush() async {
        let pending = deliveries.withLock { $0 }
        guard gate != nil else {
            await pending.last?.value
            return
        }
        // A check can wait for the person, so a cancel of the run reaches it.
        await withTaskCancellationHandler {
            await pending.last?.value
        } onCancel: {
            pending.forEach { $0.cancel() }
        }
    }
}
