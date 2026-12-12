import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Tracing

/// The arguments a `searchTools` call carries.
@Generable
public struct SearchToolsArguments: Sendable {
    /// The plain-language goal to search the catalog for.
    @Guide(
        description: "Describe the task in plain language. Returns the tool-functions for that task, "
            + "each with its typed signature and a runnable example."
    )
    public var task: String

    /// The most functions of the page, or `nil` for `ListPaging.defaultSize`.
    @Guide(
        description: ListPaging.limitText
            + " The search itself has a cap that the host sets: a limit above it gives only the functions that "
            + "the search returns, with no next page after them.")
    public var limit: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    @Guide(description: ListPaging.cursorText)
    public var cursor: String?

    /// Creates `searchTools`'s arguments with the given task description.
    ///
    /// Explicit because a `public` struct's synthesized memberwise initializer
    /// is `internal` only.
    ///
    /// - Parameters:
    ///   - task: the plain-language goal to search for.
    ///   - limit: the most functions of the page, or `nil` for
    ///     `ListPaging.defaultSize`. There is no largest size.
    ///   - cursor: the cursor that the page before gave, or `nil` for the
    ///     first page.
    public init(task: String, limit: Int? = nil, cursor: String? = nil) {
        self.task = task
        self.limit = limit
        self.cursor = cursor
    }
}

/// The discovery tool a session searches for its mounted functions.
///
/// A host mounts this tool with
/// `MultiTool.Registry.makeSessionTools(selection:embedder:sample:)`,
/// which presents it before `runCode`.
///
/// The selection tier, when one is configured, answers only *what* is
/// relevant — ids, which the tier holds to the current candidate set.
/// `SearchToolsTool` owns how that answer reaches the caller: each selected
/// entry's `block` spliced **verbatim**, never re-derived or
/// re-rendered, plus its runnable, namespace-qualified example.
public struct SearchToolsTool: Tool {
    /// This tool's `Tool`-protocol name, always `"searchTools"`.
    public let name = "searchTools"

    /// This tool's usage instructions, as the model reads them.
    ///
    /// Together with `MultiTool.description` this carries the **whole**
    /// behavioral contract a session needs. Mounting the two tools is the
    /// entire integration: a `Tool` conformance's description goes into the
    /// prompt of each submission, but a session instruction is optional and a host
    /// can supply none. So nothing load-bearing can live outside these two
    /// strings. `searchTools` owns the discovery mandate.
    ///
    /// Persona-free by design: no "you are a helpful assistant" framing, only
    /// how to call the tools.
    public let description = """
        This session's functions are mounted dynamically, and searchTools is the only
        way to see them. Call searchTools before you answer any request, passing the
        user's own request as the query; describe the task in plain language and you
        get back the relevant tool-functions, each with its typed signature, purpose,
        and a runnable example. The task is plain words about the work, not a query
        with operators. Search again for every further capability the request
        needs, and say so and name the capability when nothing relevant comes back.
        Never name a function yourself, and never ask the user for data a function can
        fetch.
        """

    /// Where this tool reads the catalog it searches.
    private enum Catalog: Sendable {
        /// One searcher, built before this tool, that never changes.
        case fixed(searcher: MetadataSearcher<APISurface.Entry>, limit: Int)

        /// The holder this tool shares with the `runCode` mounted beside it.
        /// Each call reads the holder's current bundle, so a swap at the
        /// submission boundary reaches discovery and execution at the same
        /// tick. `limit` is `nil` for "every entry of the current registry".
        case shared(holder: MultiTool.RegistryHolder, limit: Int?)
    }

    /// The error a call throws when the shared holder's bundle was built
    /// with no discovery searcher.
    ///
    /// A bundle built with `DiscoverySearch.none` has none; only
    /// `makeSessionToolsAndStaging` builds the bundle a `searchTools` shares,
    /// and it always configures one. So this is a programming error, and it
    /// is thrown, not hidden by a searcher built on the fly.
    struct DiscoverySearcherMissing: Error {}

    /// The catalog this tool searches.
    private let catalog: Catalog

    /// How to generate and validate this tool's runnable sample, or `nil` for
    /// the signatures-only result.
    private let sample: SampleSnippetConfig?

    /// Creates a `searchTools` tool over an already-built `searcher`, in
    /// whatever mode that searcher was assembled in.
    ///
    /// The searcher `makeSearcher(over:selection:embedder:)` builds for
    /// `init(registry:selection:embedder:limit:sample:)` comes
    /// through here as well, and a test's scripted or keyword-only searcher
    /// comes through here too.
    ///
    /// - Parameters:
    ///   - searcher: the searcher to forward every `searchTools(task)` call to.
    ///   - limit: the maximum number of matches to request per call.
    ///   - sample: how to generate and validate the runnable sample snippet
    ///     this tool leads its result with. Defaults to `nil` — no sample, and
    ///     the signatures-only result this tool has always returned.
    public init(
        searcher: MetadataSearcher<APISurface.Entry>,
        limit: Int,
        sample: SampleSnippetConfig? = nil
    ) {
        self.catalog = .fixed(searcher: searcher, limit: limit)
        self.sample = sample
    }

    /// Creates a `searchTools` tool that reads the catalog of `holder` at
    /// each call — the tool `makeSessionToolsAndStaging` mounts beside the
    /// `runCode` that shares the same holder.
    ///
    /// - Parameters:
    ///   - holder: the box whose current bundle every call searches. Its
    ///     bundle must carry a discovery searcher — see
    ///     `DiscoverySearch.configured`.
    ///   - limit: the maximum number of matches to request per call, or
    ///     `nil` for the entry count of the registry current at the call.
    ///   - sample: how to generate and validate the runnable sample snippet,
    ///     or `nil` for the signatures-only result.
    init(
        holder: MultiTool.RegistryHolder,
        limit: Int? = nil,
        sample: SampleSnippetConfig? = nil
    ) {
        self.catalog = .shared(holder: holder, limit: limit)
        self.sample = sample
    }

    /// The searcher over `entries` that a `searchTools` tool forwards to: the
    /// selection tier when `selection` is configured, retrieval alone
    /// otherwise.
    ///
    /// The one place a discovery searcher is built. `init(registry:...)`
    /// builds one here for a fixed catalog, and `MultiTool.RegistryBundle`
    /// builds one here for each bundle of a shared holder.
    ///
    /// **The mode is `.selection` or `.retrieval`, and not `.auto`.** With
    /// `.auto`, a selection session that fails gives the order of the
    /// retrieval tier, and the model reads a list that nothing selected as if
    /// it were selected. With `.selection`, the error goes to the caller.
    ///
    /// **No search waits for the embeddings.** The first search starts the
    /// embed of the catalog. Until it ends, the retrieval tier ranks with the
    /// keyword signals, and the registry reports `.embeddingUnavailable`. A
    /// failed embed is tried again by the next searcher.
    ///
    /// - Parameters:
    ///   - entries: the catalog to index.
    ///   - selection: the selection tier, or `nil` for retrieval alone.
    ///   - embedder: the embedder the searcher ranks with, or `nil` for
    ///     keyword-only ranking.
    /// - Returns: the searcher.
    static func makeSearcher(
        over entries: [APISurface.Entry], selection: SelectionConfig?, embedder: (any PooledEmbedding)?
    ) -> MetadataSearcher<APISurface.Entry> {
        MetadataSearcher(
            items: entries, mode: selection == nil ? .retrieval : .selection, embedder: embedder,
            selection: selection)
    }

    /// The searcher and the limit one call uses, read at the call.
    ///
    /// - Returns: the searcher to forward to, and the maximum number of
    ///   matches to request.
    /// - Throws: ``DiscoverySearcherMissing`` when a shared holder's bundle
    ///   carries no discovery searcher.
    private func resolveCatalog() throws -> (searcher: MetadataSearcher<APISurface.Entry>, limit: Int) {
        switch catalog {
        case .fixed(let searcher, let limit):
            return (searcher, limit)
        case .shared(let holder, let limit):
            let bundle = holder.current
            guard let searcher = bundle.discoverySearcher else { throw DiscoverySearcherMissing() }
            return (searcher, limit ?? bundle.registry.surface.entries.count)
        }
    }

    /// Creates a `searchTools` tool over a registry, with the models the host
    /// picked.
    ///
    /// With no selection tier configured, the searcher answers by retrieval
    /// alone, with no session and no tokens. Discovery then degrades, instead
    /// of requiring a second model call by construction.
    ///
    /// The selection tier is made here, one time, for the ids of the whole
    /// catalog. Over budget, the tier prompts one slice of the catalog at a
    /// time, and each prompt names only the ids of its slice. The tier's own
    /// `.unknownSelectedId` filter drops an id that the catalog does not
    /// hold. Under `capacityCharacterLimit` the over-budget path never runs.
    ///
    /// - Parameters:
    ///   - registry: the catalog whose entries become the searcher's
    ///     catalog, and whose ids `selection` receives.
    ///   - selection: makes the selection tier for the catalog ids, or `nil`
    ///     to leave the selection tier unconfigured: the searcher then
    ///     answers via retrieval alone. See ``SelectionFactory``.
    ///   - embedder: the embedder the searcher ranks with, or `nil` (the
    ///     default) for keyword-only ranking, which the registry reports on
    ///     every search as `no embedder configured`. The first search starts
    ///     the embed of the catalog, never this call — see
    ///     ``makeSearcher(over:selection:embedder:)``. An embedder with no
    ///     `embeddingIdentity` gives one `catalog embedding not shared` log
    ///     record.
    ///   - limit: the maximum number of matches to request per call. Defaults
    ///     to `nil`, which resolves to `registry.surface.entries.count` — so
    ///     nothing the searcher legitimately matched is ever truncated.
    ///   - sample: how to generate and validate the sample snippet — the
    ///     model that writes it and the count of attempts that the host gives
    ///     — or `nil` (the default) to leave sample generation unconfigured:
    ///     this tool then answers with the signatures alone, exactly as it
    ///     always has. Use a model that is not the model of the session that
    ///     calls `searchTools` — see ``SampleSnippetConfig/model``.
    /// - Throws: what `selection` throws while it builds the selection tier.
    public init(
        registry: MultiTool.Registry,
        selection: SelectionFactory?,
        embedder: (any PooledEmbedding)? = nil,
        limit: Int? = nil,
        sample: SampleSnippetConfig? = nil
    ) throws {
        CatalogEmbedding.reportIfNotShared(embedder)
        self.init(
            searcher: Self.makeSearcher(
                over: registry.surface.entries,
                selection: try Self.makeSelection(selection, ids: registry.surface.entries.map(\.path)),
                embedder: embedder),
            limit: limit ?? registry.surface.entries.count,
            sample: sample
        )
    }

    /// Runs one `searchTools(task)` call.
    ///
    /// The matches come in pages of `ListPaging.defaultSize` functions, or of
    /// the `limit` of the call. The page ends with the cursor of the next page
    /// while more functions match, and a page that does not fit the room of
    /// the call gives the functions that fit, with the cursor of the first one
    /// it cuts.
    ///
    /// The page is cut from the matches of the search, and the search has the
    /// cap of the tool (`limit` of the initializer, the entry count of the
    /// registry by default): a `limit` of the call above that cap gives only
    /// the matches that the search returns, and a tool with a cap of one page
    /// or less never gives a next page.
    ///
    /// The cursor names the last function of the page, and each call runs the
    /// search again. A function that the search adds moves no function of the
    /// next page. When the search no longer returns the function of the cursor
    /// (it was removed, or the selection answers differently) the call gives
    /// `INVALID_CURSOR` and starts nothing: it never skips silently.
    ///
    /// - Parameter arguments: the plain-language goal to search for, and the
    ///   page: the `limit` and the `cursor`.
    /// - Returns: the text describing the matched tool-functions, led by a
    ///   validated runnable snippet when one was generated — see
    ///   `format(task:entries:sample:nextCursor:)`. The text of the shared
    ///   corrective, `INVALID_PAGE_SIZE` for a `limit` below 1 and
    ///   `INVALID_CURSOR` for a cursor that the search did not give.
    /// - Throws: whatever the search of the registry throws, and
    ///   ``DiscoverySearcherMissing`` from a shared holder with no discovery
    ///   searcher. An error of the selection session comes out of the search
    ///   unchanged, so the model reads it as the error of this call, and not
    ///   as an empty selection. Sample generation never throws out of here:
    ///   attempts that each fail the gate, and an error of the sample session,
    ///   each yield a note beside the signatures — see ``SampleOutcome``.
    ///
    /// Three spans, because this call has two independent model-backed steps
    /// and formatting is neither: the search (which drives the selection tier)
    /// and the sample generation (which drives a generation session) can each
    /// stall on their own, and one span over the whole call could not say
    /// which. A discovery call runs to completion with no timeout at all
    /// (`mount` below), which is right — slow is not broken — but it also
    /// means nothing above this tool will ever interrupt a search that has
    /// stopped making progress. The enter records of these spans are the only
    /// thing that tells a slow search from a stalled one (see
    /// ``MultitoolTelemetry/SpanName``). No span carries the task text.
    public func call(arguments: SearchToolsArguments) async throws -> String {
        try await MultitoolTelemetry.traced(.searchTools, attributes: [.toolName: name]) { _ in
            let request: PageRequest
            do throws(PageError) {
                request = try PageRequest(size: arguments.limit, cursor: arguments.cursor)
            } catch {
                return error.correctionText
            }
            // Read one time, at the top: the catalog of a shared holder can
            // swap at the next submission boundary, and this call searches the one
            // current when it started.
            let (searcher, limit) = try resolveCatalog()
            let found = try await MultitoolTelemetry.traced(
                .searchToolsSearch, attributes: [.searchLimit: limit]
            ) { span in
                let found = try await searcher.entries(forPlainText: arguments.task, limit: limit)
                span.attributes[MultitoolTelemetry.AttributeKey.matchCount.rawValue] = found.count
                return found
            }
            let page: Page<APISurface.Entry>
            do throws(PageError) {
                page = try ListPaging.page(
                    of: found, id: \.path, order: nil, request: request, list: Self.pageList(of: arguments.task))
            } catch {
                return error.correctionText
            }
            let budget = ToolContext.current?.modelTextBudget
            let fitted = try await page.fitted(in: budget) { shown in
                Self.format(
                    task: arguments.task, entries: shown, nextCursor: page.cursor(afterShowing: shown.count))
            } readingItem: { _ in
                Self.readingFunction
            }
            // The sample is written over the functions that the page shows, and over no function that it cut.
            let shown = Array(page.items.prefix(fitted.itemCount))
            let sample = try await MultitoolTelemetry.traced(
                .searchToolsSample, attributes: [.matchCount: shown.count]
            ) { _ in
                await generateSample(forTask: arguments.task, over: shown)
            }
            guard sample != .absent else {
                return fitted.text
            }
            return Self.format(task: arguments.task, entries: shown, sample: sample, nextCursor: fitted.nextCursor)
        }
    }

    /// The identity of the list of the functions of a search: the task, so a
    /// cursor of the search of another task gives `INVALID_CURSOR`.
    ///
    /// - Parameter task: the plain-language goal of the call.
    /// - Returns: the list.
    private static func pageList(of task: String) -> PageList {
        PageList("searchTools", parts: [task.trimmingCharacters(in: .whitespacesAndNewlines)])
    }

    /// The sentence that tells how to read the rest of a function that does
    /// not fit alone in the room of the call.
    private static let readingFunction = "The rest of this function does not fit in your context now."

    /// The sentence that names the call for the next page.
    ///
    /// - Parameter cursor: the cursor of the next page.
    /// - Returns: the sentence.
    static func nextPageSentence(cursor: String) -> String {
        "More functions match. To read them, call searchTools again with the same task and cursor \"\(cursor)\"."
    }

    /// What the sample step of one call gave.
    enum SampleOutcome: Sendable, Equatable {
        /// A validated runnable snippet, which the result leads with.
        case snippet(String)

        /// No snippet: no generator is configured, or nothing matched. The
        /// result is the signatures alone.
        case absent

        /// No snippet, and a note that says why: the generation session
        /// threw (the note has its error), or the gate rejected the candidate
        /// of each attempt (the note has the count of the attempts and the
        /// last failure). The result shows the note beside the signatures.
        case failed(note: String)
    }

    /// The words that start the note of a sample session that threw — see
    /// ``sampleFailureNote(describing:)``.
    static let sampleFailureLead = "searchTools did not write a sample snippet, because the sample session failed."

    /// The note a result shows when the sample session threw.
    ///
    /// The note gives the text of the error. It prefers the localized
    /// description, because a host error often puts the fix there.
    ///
    /// - Parameter error: the error of the sample session.
    /// - Returns: the note text.
    static func sampleFailureNote(describing error: any Error) -> String {
        let text = (error as? any LocalizedError)?.errorDescription ?? String(describing: error)
        return "\(sampleFailureLead) The error: \(text)"
    }

    /// Generates and validates the runnable sample for one call, over the
    /// `entries` the snippet may call.
    ///
    /// - Parameters:
    ///   - task: the plain-language goal passed to `searchTools`.
    ///   - entries: the matched catalog entries the snippet may call.
    /// - Returns: the snippet; ``SampleOutcome/absent`` when this tool has no
    ///   generator or nothing matched; or ``SampleOutcome/failed(note:)`` when
    ///   the generation session threw or the gate rejected the candidate of
    ///   each attempt.
    private func generateSample(forTask task: String, over entries: [APISurface.Entry]) async -> SampleOutcome {
        guard let sample else { return .absent }
        do {
            return try await SampleSnippet.generate(forTask: task, over: entries, using: sample)
        } catch {
            return .failed(note: Self.sampleFailureNote(describing: error))
        }
    }

    /// The sentence that orders a model to write a snippet from scratch.
    ///
    /// The only place it is written. ``nextStepFooter`` opens with it, and
    /// `SearchToolsToolTests` reads it here in both directions — asserting it is
    /// present when no sample was generated, and absent when one was. The
    /// absent case carries that proof alone: "Call runCode now" appears in
    /// both ``nextStepFooter`` and ``runSampleFooter``, so only this sentence
    /// tells them apart. A copy of it in the test would keep holding after a
    /// reword, whichever footer shipped.
    static let writeSnippetInstruction = "Now write one runCode snippet"

    /// The imperative next-step footer a signatures-only result ends with.
    ///
    /// The result of a `searchTools` call is the moment of maximum model
    /// attention. Functions described without the next action prescribed leave
    /// the two dominant failure modes open: the model announces a plan instead
    /// of acting, and it answers from priors instead of from a snippet's real
    /// return value. This footer closes both. Its composition clause — put
    /// every call the task needs in that one snippet — is what multi-step
    /// tasks need spelled out, because the models that fail them stop after
    /// describing step one.
    private static let nextStepFooter = """
        \(writeSnippetInstruction) that calls these exact tools.* paths. Put every \
        call the task needs in that one snippet, passing values between them with \
        variables, and return the result. Call runCode now. Answer only from what it \
        returns.
        """

    /// The next-step footer a sample-carrying result ends with.
    ///
    /// "Now write one runCode snippet" is false once a snippet has been
    /// supplied — following it literally means discarding the sample and
    /// writing another, which throws away the whole point of generating one.
    /// So this footer points at *that* snippet, and demotes the signature
    /// blocks behind it to what they now are: the material for repairing a
    /// real error, not the material for composing a first attempt.
    ///
    /// The sample earned that framing by clearing the gate — real syntax, real
    /// paths, real arities, real field access. What can survive the gate is
    /// semantic wrongness, and `runCode`'s own repair path already handles
    /// that: the error comes back and the model fixes the snippet.
    private static let runSampleFooter = """
        Call runCode now with that snippet, and answer only from what it returns. The \
        signatures it was written against are below — read them only to fix an error \
        runCode hands back.
        """

    /// The heading the signature blocks sit under when a sample leads.
    ///
    /// Their demotion to supporting material is stated rather than merely
    /// implied by position.
    private static let signaturesHeading = "The functions that snippet calls:"

    /// Formats a search result into the text the model reads.
    ///
    /// One block per matched function, each entry's
    /// verbatim `block` — the `// tools.<path>` banner naming its
    /// fully-qualified call path, followed by its unmodified `declare
    /// function`/JSDoc source (`ToolDescriptor` fields are always
    /// unqualified; `path`/`block` carry the namespace — see
    /// `APISurface.swift`'s `Entry` documentation) — followed by its runnable
    /// example, qualified the same way via `Entry.qualifiedExample` so this
    /// trailer never shows a different, bare call than the one `block`'s own
    /// embedded `@example` line just displayed.
    ///
    /// **The order of the blocks, and it is a rule.** The blocks stand in the
    /// order `entries` arrives in, and this function sorts nothing. The model
    /// reaches for the first tool it reads, so that order is the answer this
    /// package gives, and it is this:
    ///
    /// 1. Under the selection budget, the order the selection model answered
    ///    in, over the whole catalog.
    /// 2. Over the budget, where `SelectionTier` splits the catalog into
    ///    slices and prompts each one, slice by slice in catalog order, and
    ///    inside each slice the order that slice's model answered in. So a
    ///    match from an earlier slice stands above a match from a later one,
    ///    whatever either model thought of its own pick.
    /// 3. Either way, an id the model repeats is kept at its first place and
    ///    spliced one time, and the list is cut to the limit of the call
    ///    after every slice has answered.
    ///
    /// `OverBudgetSelectionOrderTests` holds the rule over a real above-budget
    /// surface.
    ///
    /// When `sample` is a snippet the runnable snippet **leads**, and the
    /// signature blocks follow it as supporting material: the deliverable is
    /// code to run, not documentation to read, so the code is what the model
    /// reads first. When it is absent the result is exactly what it has always
    /// been, down to the byte — a generator that was never configured must
    /// never cost discovery anything. When the sample session threw, or the
    /// gate rejected the candidate of each attempt, the result is the
    /// signatures-only result with the note before the footer: the model
    /// still gets the signatures, and the reason stays visible.
    ///
    /// - Parameters:
    ///   - task: the plain-language goal passed to `searchTools`, echoed in the
    ///     header line.
    ///   - entries: the matched entries, in the order of the search.
    ///   - sample: what the sample step gave. Defaults to
    ///     ``SampleOutcome/absent``, the signatures-only result.
    ///   - nextCursor: the cursor of the next page, or `nil` (the default)
    ///     when no function follows. The sentence that names it ends the
    ///     blocks, before the footer.
    /// - Returns: the formatted text.
    static func format(
        task: String, entries: [APISurface.Entry], sample: SampleOutcome = .absent, nextCursor: String? = nil
    ) -> String {
        guard !entries.isEmpty else {
            return "searchTools(\"\(task)\") found no matching functions."
        }
        let blocks = (entries
            .map { entry in "\(entry.block)\nExample: \(entry.qualifiedExample)" }
            + (nextCursor.map { [nextPageSentence(cursor: $0)] } ?? []))
            .joined(separator: "\n\n")
        let signaturesOnly = "searchTools(\"\(task)\") found:\n" + blocks + "\n\n"
        switch sample {
        case .snippet(let snippet):
            return "searchTools(\"\(task)\") wrote this snippet for that task:\n\n\(snippet)\n\n"
                + "\(runSampleFooter)\n\n\(signaturesHeading)\n" + blocks
        case .absent:
            return signaturesOnly + nextStepFooter
        case .failed(let note):
            return signaturesOnly + "\(note)\n\n\(nextStepFooter)"
        }
    }
}

// MARK: - Discovery is synchronous (task h773bed)

extension SearchToolsTool: BackgroundTool {
    /// The mount a discovery call carries: run to completion, under no clock.
    ///
    /// **Discovery is synchronous.** A model cannot write a snippet without
    /// knowing which `tools.*` paths exist, so nothing can be done while a
    /// discovery call is in flight — there is no concurrent work for a
    /// background one to overlap with. Backgrounding it turns a blocking
    /// dependency into one the model has to go and collect, which is strictly
    /// worse than waiting.
    ///
    /// **And a timeout is not backgrounding.** A mount answers two questions:
    /// its mode asks whether a call hands back a handle, and the answer here
    /// is never; its `timeout` asks how long the work may run before it is
    /// cancelled and reported as failed. For a prerequisite read the second
    /// answer is also "no limit", because *slow is not broken*. A timeout
    /// would report a failure for a search that is merely still working, and
    /// the model would act on a lie: it would be told discovery failed when
    /// discovery is running. Only a real error — the searcher throwing, the
    /// selection model failing — should reach the model, and those already
    /// do, as errors.
    ///
    /// Measured, both limits fired in turn. Under a mount that backgrounded
    /// slow calls, every discovery call was backgrounded, and the model never
    /// obtained the catalog: three real-model runs ended
    /// `invoked=[] returned=[]` answering "I don't have access to real-time
    /// weather data". Under the 120-second work clock that was then the
    /// stock one, that clock
    /// cancelled it instead —
    /// `ToolMountError.timedOut(tool: "searchTools", timeoutSeconds: 120.0)`,
    /// and the answer stopped in its first call.
    ///
    /// `runCode` declares the background mount for itself, and this tool
    /// declares run-to-completion. One session, two policies, each stated by
    /// the tool it belongs to.
    public var mount: ToolMount? { .synchronous }
}
