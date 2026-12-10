// `ShellCapability` — the `shell` noun, and the `shell` noun tool that renders
// under it.
//
// eventplan.md § "Registration of capabilities: noun/verb": "Built-in
// capabilities and user capabilities are the same thing. `withShell()` is a
// short form of `withCapability(ShellCapability(...))`." So this type holds no
// logic of its own. It names the noun one time, and it gives the one
// `ShellTool`.
//
// **The capability is what makes the three operations one session.** One
// `ShellState` reaches `run shell` through its runner and reaches `read
// shell` and `search shell` directly, thus `tools.shell.read` reads what
// `tools.shell.run` just wrote.
//
// **The capability is off by default**, and nothing here makes it otherwise.
// eventplan.md § "The capability contract": "The modules are opt-in ... They
// are off by default. This keeps the permission posture at the registry
// boundary." A host that never calls `MultiTool.Builder.withShell(...)` renders
// no `tools.shell` namespace at all.
//
// **There is no permission layer, no policy parameter and no confinement.** The
// tool asks no permission question, it prompts nobody, and it keeps no
// remembered answer — see the header of `Execute.swift`. Each command runs as
// `/bin/sh -c` with the rights of the user of this process. A host that must
// not give a shell registers none: in the `sandboxed` tool mode the builder
// refuses this capability.
//
// **`listProcesses` and `killProcess` are deliberately absent.** eventplan.md §
// "Consolidation of the siblings" removes them: the shared background engine of
// FoundationModelsExtras owns the run plane now, so `status()` and `cancel(completionToken)`
// answer those two questions for every capability at once rather than for this
// one alone.

import Foundation
import FoundationModels

/// The shell capability: one noun, and the `shell` noun tool of the virtual
/// shell.
///
/// ```swift
/// let surface = try MultiTool.Builder(mode: .open)
///     .withShell()                        // tools.shell.run, .read, .search
///     .build()
/// ```
///
/// `MultiTool.Builder.withShell(storeDirectory:outputChunkStream:defaultWorkingDirectory:)`
/// is the short form of `withCapability(ShellCapability(...))`, and it takes the
/// same three arguments. Register this type directly where a host builds the
/// capability once and hands it on.
///
/// The one tool of the capability is ``ShellTool``. Its three operations
/// render as these verbs, in this order:
///
/// | Path | What it does |
/// |---|---|
/// | `tools.shell.run` | Runs one command, and answers with the tail of its output. |
/// | `tools.shell.read` | Reads the captured output of one run, by line number. |
/// | `tools.shell.search` | Searches the captured output of this session's runs. |
public struct ShellCapability: Capability {

    /// The one namespace each verb of this capability renders under — the first
    /// segment of `tools.shell.<verb>`.
    ///
    /// The capability OWNS this noun: `MultiTool.Builder.withCapability(_:)`
    /// claims the whole `tools.shell` namespace, so a second registration under
    /// it fails loudly at `buildRegistry()` rather than quietly at dispatch.
    public let noun = Self.nounName

    /// The noun of the capability, for a reader with no instance, for
    /// example the alias table of its verbs (``ShellNames``).
    static let nounName = "shell"

    /// The one tool of the capability: the `shell` noun tool
    /// (``ShellTool``). The registry renders one verb for each of its
    /// operations.
    public let tools: [any Tool]

    /// Makes the shell capability over one store, one live view of the output,
    /// and one default working directory.
    ///
    /// **This initializer throws, and `MultiTool.Builder.withShell(...)` throws
    /// with it.** That is resource acquisition rather than validation: the
    /// store prepares a directory on disk, and a store that cannot prepare has
    /// nowhere to record a run. It is never a `MultiToolBuilderError` — every
    /// rule that type reports is still examined one time, at `buildRegistry()`,
    /// exactly as the documentation of `MultiToolBuilderError` states. The
    /// schema of the operations of ``ShellTool`` can also fail to fuse.
    ///
    /// - Parameters:
    ///   - storeDirectory: The directory the captured output of each run is
    ///     written into. The default, `nil`, takes `.shell` in the temporary
    ///     folder of the user. A store that cannot prepare in the given
    ///     directory takes that default rather than throwing, so this
    ///     initializer throws only when neither prepares.
    ///     No code removes the output, in each directory: the user removes it by hand. See
    ///     `ShellStore.init(storeDirectory:)`.
    ///   - outputChunkStream: The live view of the output a subscribed host
    ///     reads. The default, `nil`, tees nothing.
    ///   - defaultWorkingDirectory: The directory a `tools.shell.run` call
    ///     runs in when it omits `workingDirectory`. The default, `nil`, keeps
    ///     the current directory of this process. A host with a session root
    ///     passes that root, thus a plain command runs where the session
    ///     stands and not where the host process happens to stand — see
    ///     `ShellRunner.defaultWorkingDirectory`.
    /// - Throws: What `ShellState` throws when neither the store directory nor
    ///   the default directory prepares, and the error of `OperationTool.init`
    ///   when the schema of the operations cannot be fused.
    public init(
        storeDirectory: URL? = nil,
        outputChunkStream: ShellOutputChunkStream? = nil,
        defaultWorkingDirectory: URL? = nil
    ) throws {
        try self.init(
            store: try ShellStore(storeDirectory: storeDirectory),
            outputChunkStream: outputChunkStream,
            defaultWorkingDirectory: defaultWorkingDirectory)
    }

    /// Makes the shell capability over a store that other capabilities may
    /// share, with its own live view and default working directory.
    ///
    /// A host that runs several sessions in one working directory makes one
    /// `ShellStore` and hands it to the capability of each session. Then each
    /// session's `tools.shell.read` and `tools.shell.search` see every
    /// command of the store, whichever session ran it. The store already
    /// prepared its directory, thus this initializer throws only when the
    /// schema of the operations cannot be fused.
    ///
    /// - Parameters:
    ///   - store: The history and output store this capability records into.
    ///   - sessionID: The session this capability runs commands for, read
    ///     each time a command runs, or `nil` — the default — for none. Each
    ///     command records the value at its run, and the `sessionID` field of
    ///     the `run`, `read` and `search` results gives it back,
    ///     thus each session on a shared store can tell whose command it
    ///     reads. A closure, because a host builds its tools before it knows
    ///     its session, and can replace the session under the same tools.
    ///   - outputChunkStream: The live view of the output a subscribed host
    ///     reads. The default, `nil`, tees nothing.
    ///   - defaultWorkingDirectory: The directory a `tools.shell.run` call
    ///     runs in when it omits `workingDirectory`. The default, `nil`, keeps
    ///     the current directory of this process.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    public init(
        store: ShellStore,
        sessionID: @escaping @Sendable () -> String? = { nil },
        outputChunkStream: ShellOutputChunkStream? = nil,
        defaultWorkingDirectory: URL? = nil
    ) throws {
        try self.init(
            store: store, sessionID: sessionID, outputChunkStream: outputChunkStream,
            defaultWorkingDirectory: defaultWorkingDirectory, runWillSpawn: { _ in })
    }

    /// Makes the shell capability over a store, with a closure that each run
    /// calls before it spawns its child.
    ///
    /// This is an internal hook for the tests. The rules of
    /// ``init(store:sessionID:outputChunkStream:defaultWorkingDirectory:)``
    /// apply.
    ///
    /// - Parameters:
    ///   - store: The history and output store this capability records into.
    ///   - sessionID: The session this capability runs commands for.
    ///   - outputChunkStream: The live view of the output a subscribed host
    ///     reads.
    ///   - defaultWorkingDirectory: The directory a `tools.shell.run` call
    ///     runs in when it omits `workingDirectory`.
    ///   - runWillSpawn: The closure that each run calls before it spawns its
    ///     child — see `ShellRunner.runWillSpawn`.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    init(
        store: ShellStore,
        sessionID: @escaping @Sendable () -> String?,
        outputChunkStream: ShellOutputChunkStream?,
        defaultWorkingDirectory: URL?,
        runWillSpawn: @escaping @Sendable (ShellRunner.Request) -> Void
    ) throws {
        try self.init(
            runner: ShellRunner(
                store: store, sessionID: sessionID, outputChunkStream: outputChunkStream,
                defaultWorkingDirectory: defaultWorkingDirectory, runWillSpawn: runWillSpawn))
    }

    /// Makes the shell capability over one configured runner.
    ///
    /// The `shell` tool takes the runner, and its read and its search take
    /// the store of the runner, thus each operation of one capability reads
    /// the same store. A test gives a runner with a hook of its own here, and
    /// the capability stays the type a host registers.
    ///
    /// - Parameter runner: The runner each command of `tools.shell.run`
    ///   spawns through.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    init(runner: ShellRunner) throws {
        self.tools = [try ShellTool(runner: runner)]
    }
}
