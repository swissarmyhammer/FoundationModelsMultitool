import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

// MARK: - A runCode that a session mounts, with a small engine window
//
// The suite of the outer runCode timeout and the suite of the liveness hold
// of a shell command both mount `runCode` the way a Router session mounts
// every tool, with a small no-progress window on a `ManualRunClock`. The mount
// and its window stand here, and neither suite holds a copy of them.

/// A `runCode` that a session mounts, with the engine window of a test.
enum MountedRunCode {

    /// The engine window of a test with no progress, in seconds.
    ///
    /// A run with no progress ends after one window. The clock is a
    /// `ManualRunClock`, thus the value is a number in the timeout text and
    /// no real wait.
    static let stallWindowSeconds: TimeInterval = 0.3

    /// How many waits the run clock holds while a run is in flight: the
    /// timeout of the run. The settle period of each mount of ``mounted(registry:window:on:postingTo:)``
    /// is `0`, thus it adds no wait.
    static let timeoutSleepers = 1

    /// Mounts a `runCode` tool the way a Router session mounts every tool.
    ///
    /// The sandbox of its interpreter has no clock, thus only the engine clock
    /// can end a run. A settle period of `0` on the mount sends each run to the background
    /// at once, so that the terminal event of the run plane holds the outcome
    /// of the clock.
    ///
    /// - Parameters:
    ///   - registry: The registry that the snippets call into.
    ///   - window: The engine window: the configured `executionTimeLimit`.
    ///   - context: The session context that tracks the runs.
    ///   - sink: The sink that each run of the mount posts to, or `nil` for
    ///     the sinks of the session.
    /// - Returns: The composed, model-facing `runCode`.
    /// - Throws: When the mount does not give a `runCode` tool.
    static func mounted(
        registry: MultiTool.Registry, window: TimeInterval, on context: ToolContext,
        postingTo sink: (any OperationEventSink)? = nil
    ) throws -> any Tool<RunCodeArguments, String> {
        let runCode = MultiTool(
            registry: registry,
            configuration: MultiToolConfiguration(executionTimeLimit: window),
            interpreter: JSCInterpreter()
        )
        let immediate = context.settling(within: 0)
        guard let sink else {
            return try #require(immediate.mount(runCode, as: .synchronous) as? any Tool<RunCodeArguments, String>)
        }
        return try #require(
            immediate.mount(runCode, as: .synchronous, postingTo: sink) as? any Tool<RunCodeArguments, String>)
    }
}
