// `FirstResult` — the first of two results of one wait, also when it comes
// before the wait starts.
//
// `MCPServer.answerElicitation(parameters:generation:)` races the answer of a
// question against the cancel of the handler that asks for it. The cancel can
// come before the wait starts, so a result that comes first is kept until then.

import Synchronization

/// Keeps the first of two racing results of one wait, and gives it to the
/// waiter.
///
/// Two tasks offer a result: the end of the work, and the cancel of the
/// waiter. The first offer is the result, and a later offer has no effect.
/// `withTaskCancellationHandler` runs its cancel handler before the operation
/// when the task is cancelled already. Thus an offer can come before the
/// waiter starts its wait, and this type keeps that offer until the wait
/// starts. A `Mutex` guards the state, so no data race decides the order.
final class FirstResult<Value: Sendable>: Sendable {
    /// The state that ``offer(_:)`` and ``wait(with:)`` change.
    private struct State {
        /// The first offer, or `nil` before any offer.
        var result: Value?

        /// The continuation of the waiter, until it gets the result.
        var waiter: CheckedContinuation<Value, Never>?
    }

    /// The state of the wait.
    private let state = Mutex(State())

    /// Makes a wait with no result.
    init() {}

    /// Offers `value` as the result. Only the first offer counts. When the
    /// waiter waits already, it gets `value` now.
    ///
    /// - Parameter value: The result to offer.
    func offer(_ value: Value) {
        let waiter = state.withLock { state -> CheckedContinuation<Value, Never>? in
            guard state.result == nil else { return nil }
            state.result = value
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(returning: value)
    }

    /// Starts the wait of `continuation`. When an offer came before, the
    /// continuation gets that result at once.
    ///
    /// - Parameter continuation: The continuation of the waiter. Give one
    ///   continuation only, one time.
    func wait(with continuation: CheckedContinuation<Value, Never>) {
        let early = state.withLock { state -> Value? in
            guard let result = state.result else {
                state.waiter = continuation
                return nil
            }
            return result
        }
        if let early {
            continuation.resume(returning: early)
        }
    }
}
