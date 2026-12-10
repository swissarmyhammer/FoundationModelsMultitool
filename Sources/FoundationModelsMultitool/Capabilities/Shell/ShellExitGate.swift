// `ShellExitGate` — the process-wide state that tells `ShellRunner` that the
// process exits, thus no new child may start.
//
// THE FAULT IT STOPS. swift-subprocess registers `atexit` handlers when it is
// first used: one for its worker thread, one for its kqueue monitor of I/O, and
// one for its monitor of the child processes. The handler of the worker thread
// joins the thread, destroys the lock and the condition of the work queue, and
// frees their memory. The queue has no guard after that: a spawn, or a
// resolution of an executable path, that starts later locks freed memory, and
// its work goes on a queue that no thread reads. The other handlers close the
// kqueue and stop the monitors. Of the calls of `ShellRunner`, only the spawn
// uses the work queue: `ShellRunner` resolves no executable path, because it
// spawns the shell by its full path.
//
// THE ORDER. The C library runs the `atexit` handlers in the reverse order of
// their registration (ISO C, `atexit`). Thus the handler of this gate must be
// registered AFTER the handlers of the library, and it then runs before them.
// The library registers each handler one time, at its first use:
//
//   - the monitor of the children, at the start of the first spawn;
//   - the worker thread, at the first call that runs on it: the first spawn,
//     or the first `Executable.resolveExecutablePath(in:)`;
//   - the monitor of I/O, at the first close of a descriptor, which a spawn
//     that starts a child does before it returns: it closes the ends of the
//     pipes that the child uses.
//
// Thus the first admission of the process spawns the shell one time itself,
// with no argument and no input: the shell reads the end of its input and
// ends with status 0. When that spawn returns, each handler of the library is
// registered, and the gate registers its own handler one time. Each run of
// the process, the first one too, spawns after that registration.
//
// THE HANDLER. It sets the state to "exiting", and then it waits until each
// spawn that the gate admitted before that moment ended. A run asks the gate
// directly before its spawn: after the state is "exiting", the gate refuses
// the run with `Refusal`. A run that the gate admitted holds an `Admission`
// until its child started and the record of the run holds the process, or
// until its spawn threw. The handler waits for each admission, thus no
// admitted spawn reaches the work queue after the worker thread stopped.
//
// THE CONDITION OF THE WAIT. The wait ends only when the task of each admitted
// run can go on, on a thread that is not the thread in `exit()`. The worker
// thread of the library is alive until the handler returns, and `ShellRunner`
// runs on the global executor, thus a spawn ends. The wait has no limit: code
// that blocks between the admission and the spawn (the test hook
// `runWillSpawn`) keeps the process in its exit, and code there that waits for
// the thread in `exit()` stops the exit for ever.
//
// WHAT IT CANNOT STOP. The first spawn of the shell of the gate itself runs
// before the handler of the gate is registered. When the exit starts during
// that one spawn, no handler of the gate waits for it.

import Foundation
import Subprocess
import Synchronization
import System

/// The process-wide state of the exit, which each run of `ShellRunner` reads
/// before it starts a child.
final class ShellExitGate: Sendable {

    /// The error of a run that the gate refused, because the process exits.
    struct Refusal: LocalizedError, CustomStringConvertible, Sendable {
        /// The text of the refusal.
        var description: String {
            "The command did not start, because this process is at its exit. Nothing was run."
        }

        /// The text of the refusal, for `localizedDescription`.
        var errorDescription: String? { description }
    }

    /// The right of one run to spawn its child. The run ends it when its child
    /// started and its record holds the process, or when its spawn threw.
    final class Admission: Sendable {
        /// The gate that admitted the run.
        private let gate: ShellExitGate

        /// `true` after the first call of ``end()``.
        private let isEnded = Mutex(false)

        /// Makes the admission of one run.
        ///
        /// - Parameter gate: The gate that admitted the run.
        fileprivate init(gate: ShellExitGate) {
            self.gate = gate
        }

        /// Tells the gate that the spawn of the run ended. The first call
        /// counts; a second call does nothing.
        func end() {
            let isFirst = isEnded.withLock { ended in
                defer { ended = true }
                return !ended
            }
            guard isFirst else { return }
            gate.spawnDidEnd()
        }
    }

    /// What the gate holds under its lock.
    private struct State {
        /// `true` after the `atexit` handler ran.
        var isExiting = false

        /// `true` after the gate registered its handler.
        var isRegistered = false

        /// The count of the admissions that did not end.
        var openAdmissions = 0
    }

    /// The gate of this process, which each production run reads.
    ///
    /// Its registration calls `atexit`. The handler is a C function pointer
    /// that cannot capture a value, thus it reaches the gate through this
    /// static member.
    static let process: ShellExitGate = ShellExitGate {
        atexit {
            ShellExitGate.process.markExiting()
        }
    }

    /// The state of the exit, of the registration and of the admissions.
    private let state = Mutex(State())

    /// The signal that the last open admission ended after the exit began.
    private let admissionsEnded = DispatchSemaphore(value: 0)

    /// What registers the handler that calls ``markExiting()``.
    private let registerExitHandler: @Sendable () -> Void

    /// Makes a gate.
    ///
    /// - Parameter registerExitHandler: What registers the handler that calls
    ///   ``markExiting()``, called one time. The gate of the process calls
    ///   `atexit`. A test that gives its own gate to a runner gives a recorder
    ///   here, thus that gate registers no handler in the test process.
    init(registerExitHandler: @escaping @Sendable () -> Void) {
        self.registerExitHandler = registerExitHandler
    }

    /// Sets the state to "exiting", and waits until each open admission
    /// ended. The `atexit` handler calls it. Each later run is refused.
    func markExiting() {
        let mustWait = state.withLock { state in
            state.isExiting = true
            return state.openAdmissions > 0
        }
        if mustWait {
            admissionsEnded.wait()
        }
    }

    /// Admits a run to its spawn, or refuses it when the process exits.
    ///
    /// Before its handler is registered, the gate spawns `shell` one time
    /// itself, and then it registers the handler. See the header of this file
    /// for the order. The admission is open during that spawn too, because
    /// it also uses the work queue of the library.
    ///
    /// - Parameter shell: The path of the shell that the run spawns.
    /// - Returns: The admission, which the run ends when its child started
    ///   or its spawn threw.
    /// - Throws: ``Refusal`` when the process exits, or what the spawn of the
    ///   gate throws.
    func admitSpawn(of shell: FilePath) async throws -> Admission {
        try state.withLock { state in
            guard !state.isExiting else { throw Refusal() }
            state.openAdmissions += 1
        }
        let admission = Admission(gate: self)
        guard !state.withLock({ $0.isRegistered }) else { return admission }
        do {
            _ = try await Subprocess.run(.path(shell), input: .none, output: .discarded, error: .discarded)
        } catch {
            admission.end()
            throw error
        }
        registerOnce()
        return admission
    }

    /// Ends one admission. The end of the last open admission after the exit
    /// began lets the handler go on.
    private func spawnDidEnd() {
        let isLastAtExit = state.withLock { state in
            state.openAdmissions -= 1
            return state.isExiting && state.openAdmissions == 0
        }
        if isLastAtExit {
            admissionsEnded.signal()
        }
    }

    /// Registers the handler, when the gate did not do so yet.
    ///
    /// The registration is in the lock, thus no other run sees the handler as
    /// registered before it is there. After the exit began, it registers
    /// nothing: the handler already ran.
    private func registerOnce() {
        state.withLock { state in
            guard !state.isExiting, !state.isRegistered else { return }
            state.isRegistered = true
            registerExitHandler()
        }
    }
}
