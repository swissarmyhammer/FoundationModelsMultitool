import FoundationModelsExtras

// MARK: - The runCode description, in each mode
//
// The description of `runCode` is the behavioral contract of a session that
// has no instructions. A registry in direct mode mounts no `searchTools`, so
// the text that tells the model to call the paths `searchTools` returned
// sends the model to a tool that does not exist. CI run 36951032341 recorded
// the result: the model guessed a call, the snippet failed, and the run lost
// one full submission of the model to learn the signature from the correction (task
// `^bwa2p6c`). Thus the text changes with the mode of the current registry.

extension MultiTool {
    /// This tool's `Tool`-protocol description, presented to the model as
    /// usage instructions for `runCode`.
    ///
    /// Together with `SearchToolsTool.description` this carries the **whole**
    /// behavioral contract a session needs. Mounting the two tools is the
    /// entire integration: the SDK makes the tool definitions of each request
    /// from the live tools, so a `Tool` conformance's description goes into
    /// the prompt of each submission, but a session instruction is optional
    /// and a host can supply none. So nothing load-bearing can live outside these two
    /// strings. `searchTools` owns the discovery mandate; this side owns the
    /// snippet, the provenance rule, and the error-recovery contract.
    ///
    /// The provenance rule — answer only from what the snippet returns — is
    /// in this text because runs reported a booking as confirmed with nothing
    /// invoked.
    ///
    /// The ambient globals' *contract* is the one part deliberately not
    /// carried here. This text is read in each submission, alongside every tool
    /// schema, so everything in it competes with the discovery mandate for
    /// the model's attention — and the globals are the part a snippet needs
    /// only once it is already writing a snippet. So this names them, closes
    /// the global world around them, and points at `docs("globals")`, which
    /// hands back the contract on demand (see
    /// `MultiTool+SandboxGlobals.swift`, "MARK: - The docs() page").
    ///
    /// **The text follows the mode of the current registry.** A registry in
    /// discovery mode gives ``discoveryDescription``, which sends the snippet
    /// to the paths `searchTools` returned. A registry in direct mode
    /// (`Registry.directMode()`) mounts no `searchTools`, so it gives
    /// ``directDescription(declaring:)``, which names no `searchTools` and
    /// declares the signature of each catalog entry. The model then reads
    /// each signature before its first snippet.
    ///
    /// **The text changes only at a registry swap.** The bundle of the holder
    /// makes the text one time, when it is built
    /// (``runCodeDescription(for:)``), and this property reads it. A registry
    /// swapped in at a submission boundary gives a new bundle, and thus a new
    /// text. The `graphql` map changes in the same way.
    ///
    /// - The changed text reaches the model at the next request, because the
    ///   SDK makes the tool definitions of each request from the live tool.
    ///   The host does no step for it. The recording of the session keeps the
    ///   old text until a `replaceTools(_:)` call of the Router's
    ///   `RoutedSession` records a new tool block.
    /// - The tool definitions are at the start of the prompt, so each changed
    ///   text costs one full prefill of the history. Thus the text is never
    ///   made at each turn.
    /// - A swap does not add, remove or reorder the mounted tools, and the
    ///   new bundle keeps the shape of the old bundle. So a staged registry
    ///   must be in the mode of the first registry: a swap from direct mode
    ///   to discovery mode gives a text that names a `searchTools` that is
    ///   not mounted. To add, remove or reorder tools, a host makes new tools
    ///   with `Registry.makeSessionToolsAndStaging(selection:embedder:sampleModel:)`
    ///   and calls `replaceTools(_:)` of the Router's `RoutedSession`.
    public var description: String {
        holder.current.runCodeDescription
    }

    /// The description of `runCode` over `registry`: ``directDescription(declaring:)``
    /// of its surface in direct mode, and ``discoveryDescription`` in each
    /// other mode.
    ///
    /// - Parameter registry: The registry that `runCode` reads.
    /// - Returns: The description of `runCode`.
    static func runCodeDescription(for registry: Registry) -> String {
        guard registry.isDirectMode else { return discoveryDescription }
        return directDescription(declaring: registry.surface)
    }

    /// The description of a `runCode` that a `searchTools` is mounted beside:
    /// the snippet calls the exact paths `searchTools` returned.
    static let discoveryDescription = contractText(
        pathSource: "searchTools returned",
        globalsNote: "Ambient globals never appear in searchTools — \(globalsPointer)")

    /// The description of a `runCode` in direct mode: the contract, with no
    /// `searchTools` in it, and then the signature of each entry of
    /// `surface`, under its full `tools.<path>`.
    ///
    /// The list holds each ``APISurface/Entry/declarationBlock``, and not
    /// the full block with its doc comment and its example, because this
    /// text goes into the prompt of each submission. A snippet reads the full
    /// block of one entry with `docs("<path>")`.
    ///
    /// - Parameter surface: The catalog whose entries the text declares.
    /// - Returns: The direct-mode description.
    static func directDescription(declaring surface: APISurface) -> String {
        let contract = contractText(
            pathSource: "declared below",
            globalsNote: "Ambient globals are not declared below — \(globalsPointer) "
                + "Run `docs(\"<path>\")` in a snippet to read the doc comment and an example of one function.")
        return "\(contract)\n\nThe functions under `tools.*`:\n\n\(surface.declarations)"
    }

    /// The clause that tells the model how to read the ambient globals.
    private static let globalsPointer = "run `docs(\"\(sandboxGlobalsDocsTopic)\")` in a snippet to read them."

    /// The contract text the two modes share, with the two clauses that
    /// change with the mode put in.
    ///
    /// - Parameters:
    ///   - pathSource: Where the exact `tools.*` paths come from, as the end
    ///     of the phrase "the exact `tools.*` paths …".
    ///   - globalsNote: The last sentence: where the ambient globals are not
    ///     listed, and how to read them.
    /// - Returns: The contract text.
    private static func contractText(pathSource: String, globalsNote: String) -> String {
        """
        runCode is an isolated JavaScript runtime that runs one snippet and returns what
        that snippet returns — use it for any computation (arithmetic, string work,
        dates, sorting, reshaping JSON) and for this session's functions, which it
        exposes under `tools.*`. The runtime is JavaScriptCore, core JavaScript only:
        `import` and `require` do not exist, there are no modules and no node, deno or
        bun APIs, and every function you can call is under `tools.*`. Write one snippet
        calling the exact `tools.*` paths \(pathSource), await every call, and
        `return` the final value; only that value comes back. Awaiting a call is the
        whole of how a snippet coordinates its work: do not wait() inside a snippet, and
        never time a call or poll for one. When runCode answers with `pending` false, the
        snippet is done and its result is the detail field: answer from that result. When
        runCode answers with `pending` true, the snippet is still going.
        \(PendingRunEnvelope.pendingWorkInstruction) Answer only from what the snippet returns: never
        state a fact about the user's data that did not come from a `tools.*` return
        value, and never claim success for a call the snippet did not actually return.
        When a snippet fails, fix it and call runCode again immediately. \(globalsNote)
        """
    }
}
