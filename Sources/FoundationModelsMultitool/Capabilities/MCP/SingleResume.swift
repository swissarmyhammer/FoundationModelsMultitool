// `SingleResume` — one continuation, two racing tasks, one resumption.
//
// A behavioral port of the private `SingleResume` class of
// `../FoundationModelsMCP/Sources/FoundationModelsMCP/MCPServer.swift`. The
// wait of `MCPServer` for the end of a client races through it.

import Synchronization

/// Serializes the single resumption of a shared `CheckedContinuation` between
/// two racing tasks.
///
/// `MCPServer` races the teardown of a client against the close of its
/// transport: two independent events, where the first one ends the wait and the
/// later one has no effect. `CheckedContinuation.resume(with:)` traps
/// when it is called more than one time; this guards that with a `Mutex`, so
/// the task that finishes first wins and the later resume attempt is dropped,
/// with no data race over which one gets there first.
final class SingleResume<Value: Sendable, Failure: Error>: Sendable {
    /// The continuation, or `nil` once it was resumed.
    private let continuation: Mutex<CheckedContinuation<Value, Failure>?>

    /// Wraps `continuation` for exactly one resumption.
    ///
    /// - Parameter continuation: The continuation to resume at most one time.
    init(_ continuation: CheckedContinuation<Value, Failure>) {
        self.continuation = Mutex(continuation)
    }

    /// Resumes the wrapped continuation with `result`, or ignores a second
    /// resumption.
    ///
    /// - Parameter result: The result, or the error, to resume with.
    func resume(with result: Result<Value, Failure>) {
        let winner = continuation.withLock { stored -> CheckedContinuation<Value, Failure>? in
            defer { stored = nil }
            return stored
        }
        winner?.resume(with: result)
    }
}
