import FoundationModels
import FoundationModelsExtras

// MARK: - Fork composition (eventplan.md § "MultiTool is a host and an emitter")
//
// A host derives each child session's tool instance by conformance cast —
// `((tool as? any ForkableTool)?.forked() ?? tool)` — before wrapping the
// result in that session's own layers. Declaring the conformance here is how
// `runCode` answers that question deliberately rather than by omission.

/// A fork of `runCode` is a copy with its own store of the full texts.
///
/// The store is the one state that belongs to a session: see ``FullTextStore``
/// for its rule. The fork shares all the other state, for these reasons:
///
/// - **Nothing derived from the registry can drift.** The registry, and the
///   host functions, live tools and preamble precomputed from it, live as one
///   `RegistryBundle` in the `RegistryHolder` box. The registry now changes
///   only at a submission boundary, when `submissionWillBegin()` applies a staged one. A
///   run keeps the bundle it read at its start to its end. Forks share the
///   box: a copy of the struct copies the reference, so a fork and its parent
///   swap together at the same tick, and two sessions reading the same catalog
///   is the point of sharing a registry, not a leak.
/// - **Per-run state never lives on the tool.** Everything one invocation's
///   inner `tools.*` calls need is captured into a `RunBinding` at the top of
///   `call(arguments:)`, from the ambient `ToolContext` that invocation's own
///   host bound around it. So a single shared instance already serves any
///   number of sessions concurrently without cross-routing (see
///   `RunBinding`), which is exactly the property a fork would otherwise have
///   to buy by copying.
/// - **The interpreter keeps no per-run state.** A fork would keep the one
///   `interpreter`, and each `run` of it makes a sandbox and a job queue of
///   its own (see `JSCInterpreter`), so two sessions that share it never
///   share a run.
extension MultiTool: ForkableTool {
    /// Makes the tool of a fork of the session.
    ///
    /// - Returns: A copy of this tool, with its own store. The store starts with
    ///   the full texts of this moment.
    public func forked() -> any Tool {
        var fork = self
        fork.fullTexts = fullTexts.copy()
        return fork
    }
}
