import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Logging
import Tracing

extension MultiTool {
    /// The built, executable artifact `MultiTool.Builder.buildRegistry()`
    /// produces: the rendered `APISurface` paired with the wrapped `any Tool`
    /// instances a `runCode` snippet's `tools.*` calls dispatch to.
    ///
    /// `APISurface` alone cannot drive execution. It is pure data, and it
    /// carries only each tool's rendered *descriptor*, never the tool object
    /// itself. `Registry` is the pairing that closes that gap: every entry in
    /// `surface.entries` has a fully-qualified `path` (`"getWeather"`,
    /// `"github.createIssue"`, …), and `tools[path]` is that entry's live
    /// `any Tool` to invoke.
    public struct Registry: Sendable {
        /// The rendered, model-agnostic catalog — declarations, doc comments,
        /// and examples only. Backs the registry-backed selection tier's
        /// instruction prefix and `help()`/`docs()`.
        public let surface: APISurface

        /// Every wrapped tool, keyed by its fully-qualified snippet call path
        /// — `surface.entries`'s own `path`, e.g. `"getWeather"` or
        /// `"github.createIssue"`.
        public let tools: [String: any Tool]

        /// Whether this registry surfaces only `runCode`. `false`, the
        /// default, surfaces `searchTools` as well — see ``directMode()``.
        public let isDirectMode: Bool

        /// The GraphQL catalog groups of the capabilities of this registry,
        /// in capability order, with one group for each name.
        ///
        /// `buildRegistry()` reads them from the capabilities before it
        /// flattens each capability into verb tools. It refuses two groups of
        /// one name, except when the two give one endpoint instance: those are
        /// one group. A host composes
        /// the one GraphQL namespace from these groups.
        public let graphQLGroups: [GraphQLCatalogGroup]

        /// The check of the host before each call inside a snippet, or `nil`
        /// for no check — see `Builder.withInnerCallCheck(_:)`.
        public let innerCallCheck: InnerCallCheck?

        /// The direct tools of this registry: the tool of each noun that the host registered with
        /// `Builder.withOperationTool(noun:tool:)` (also `withSessions(_:)` and `withAsk(_:)`) and
        /// that has at least one operation with tool exposure (`hasModelOperations`), in the order of the
        /// registrations.
        ///
        /// Each one is the instance that the host gave, and it is the same instance that the verbs of its
        /// noun call, so `tools.<noun>.<verb>` and a direct call run one tool. A tool shows the model
        /// only its model view (the operations with tool exposure): that is the rule of its `call`.
        /// A noun whose operations all state `.graphQL` is not in this list, because a model reaches
        /// it with the tool `graphql`. A capability of this package, a group and a standalone tool are not
        /// in this list either: a model reaches them with `runCode`.
        /// `makeSessionTools(selection:embedder:sample:)` mounts them after the three doors.
        public let directTools: [any OperationDescribing]

        /// The tools that the host registered with `Builder.withDirectOnlyTool(_:)`, in the order of the
        /// registrations. `buildRegistry()` refuses a tool with no operation with tool exposure.
        ///
        /// A model calls them directly, and a snippet calls each operation of their model view as the verb
        /// `tools.<name>.<verb>` over the same instance (card ^xby99rh). `makeSessionTools(selection:embedder:sample:)` mounts them after
        /// the ``directTools``. A mounted one reads the tool of the current registry of its session, so a swap
        /// that stages a registry with another tool of the same name makes the next call reach that tool, and a
        /// swap that stages none makes the call fail with a corrective error.
        public let directOnlyTools: [any OperationDescribing]

        /// The close of each capability of this registry, in capability
        /// order (`Capability.close()`). The registry flattens a capability
        /// into verb tools and keeps no capability, so `buildRegistry()` reads
        /// the closes before the expansion, as it reads the ``graphQLGroups``.
        let capabilityCloses: [@Sendable () async -> Void]

        /// Creates a registry pairing a rendered surface with its live tool
        /// instances.
        ///
        /// Explicit because a `public` struct's synthesized initializer is
        /// `internal` only, and a caller must be able to construct a
        /// `Registry` directly.
        ///
        /// - Parameters:
        ///   - surface: the rendered, model-agnostic catalog.
        ///   - tools: every wrapped tool, keyed by `surface.entries`'s own
        ///     `path`. `MultiTool.Builder.buildRegistry()` always keeps the
        ///     two in agreement. A path present in `surface` with no matching
        ///     key here has no live dispatch target, and the generated
        ///     `tools.<path>` binding is then never set rather than crashing —
        ///     see `makePreamble(for:bindsSearchTools:)`.
        ///   - isDirectMode: whether this registry is in direct mode
        ///     (`runCode` only). Defaults to `false`.
        ///   - graphQLGroups: the GraphQL catalog groups of the capabilities
        ///     of this registry. Defaults to `[]`.
        ///   - innerCallCheck: the check of the host before each call inside a
        ///     snippet. Defaults to `nil`: each call runs with no check.
        ///   - directTools: the direct tools that `makeSessionTools(selection:embedder:sample:)`
        ///     mounts after the three doors — see ``directTools``. Defaults to `[]`.
        ///     `MultiTool.Builder.buildRegistry()` refuses a name that two of them, or one of
        ///     them and a door, would have. This initializer does not examine the names, so
        ///     the host that builds the list by hand keeps each name unique.
        ///   - directOnlyTools: the direct-only tools that `makeSessionTools(selection:embedder:sample:)`
        ///     mounts after the ``directTools`` — see ``directOnlyTools``. Defaults to `[]`. The names
        ///     are examined as those of ``directTools`` are.
        ///   - capabilityCloses: what ``close()`` runs, in order: the close of each capability
        ///     whose tools and groups this registry has. Defaults to `[]`: a registry that a host
        ///     builds by hand closes nothing.
        public init(
            surface: APISurface,
            tools: [String: any Tool],
            isDirectMode: Bool = false,
            graphQLGroups: [GraphQLCatalogGroup] = [],
            innerCallCheck: InnerCallCheck? = nil,
            directTools: [any OperationDescribing] = [],
            directOnlyTools: [any OperationDescribing] = [],
            capabilityCloses: [@Sendable () async -> Void] = []
        ) {
            self.surface = surface
            self.tools = tools
            self.isDirectMode = isDirectMode
            self.graphQLGroups = graphQLGroups
            self.innerCallCheck = innerCallCheck
            self.directTools = directTools
            self.directOnlyTools = directOnlyTools
            self.capabilityCloses = capabilityCloses
        }

        /// Closes the registry at the end of its session: each capability
        /// ends what it started for the session and that would go on with no
        /// end (`Capability.close()`). The files capability stops its watch
        /// of the session folder, and the git capability stops its watch of
        /// the repository, so the ONE folder watcher of the host watches no
        /// folder of a closed session.
        ///
        /// A host calls it one time when it closes the session, or tears the
        /// tool surface down. When the call returns, each watch is stopped: no
        /// event of the session folder reaches the session, and each running
        /// `changes` subscription of `files` and of `git` ended. A second call
        /// does nothing.
        ///
        /// The close does not wait for the release of the tools. A watch that
        /// a `cursor` call started is held by the endpoint of its group, and a
        /// host, a mounted tool, a staged registry and a composed endpoint can
        /// each hold a copy of that endpoint. With no close, the watch stops
        /// only when the last of them is released.
        ///
        /// The capabilities are shared: this registry, its ``directMode()``
        /// copy and each registry that `RegistrySource.rebuildRegistry()`
        /// renders from the same registrations have the same capabilities.
        /// So the close of one of them is the close of each.
        public func close() async {
            for close in capabilityCloses {
                await close()
            }
        }

        /// Returns a copy of this registry in **direct mode**: `runCode` is
        /// surfaced to the session and `searchTools` is not, and a snippet is
        /// then expected to introspect the surface itself with
        /// `help()`/`docs()` rather than a `searchTools` round trip.
        ///
        /// Direct mode takes discovery away and nothing else. Every mounted
        /// `runCode` call still goes to the background, and a settled run
        /// still comes back to the session as mail. The executable surface
        /// itself (`surface`/`tools`), the `graphQLGroups` and the ``directTools``
        /// are unchanged — only the affordance metadata
        /// (`isDirectMode`, `affordances`, `supportsSearchTools`) flips. The
        /// model tool `graphql` and the direct tools stay.
        public func directMode() -> Registry {
            Registry(
                surface: surface, tools: tools, isDirectMode: true, graphQLGroups: graphQLGroups,
                innerCallCheck: innerCallCheck, directTools: directTools,
                directOnlyTools: directOnlyTools, capabilityCloses: capabilityCloses)
        }

        /// The session-facing operations this registry surfaces —
        /// `["runCode", "graphql"]` in direct mode,
        /// `["runCode", "searchTools", "graphql"]` otherwise, and then the
        /// name of each of the ``directTools``. Plain, checkable
        /// metadata for a caller or a test to read without knowing
        /// `isDirectMode`'s exact semantics.
        ///
        /// It names every tool that
        /// `makeSessionTools(selection:embedder:sample:)` mounts, so
        /// the list agrees with the array a host actually receives, in every
        /// mode. No `wait` tool is in either list: a settled background run
        /// comes back to the session as mail.
        ///
        /// The order of the three doors is not the mount order, and this
        /// property is not the place to learn one — see
        /// `makeSessionTools(selection:embedder:sample:)`, which owns it.
        public var affordances: [String] {
            let doors =
                isDirectMode
                ? [MultiTool.runCodePath, MultiTool.graphQLPath]
                : [MultiTool.runCodePath, MultiTool.searchToolsPath, MultiTool.graphQLPath]
            return doors + (directTools + directOnlyTools).map(\.name)
        }

        /// Whether this registry surfaces `searchTools` discovery — `false` in
        /// direct mode, `true` otherwise.
        public var supportsSearchTools: Bool {
            !isDirectMode
        }

        /// Builds the tools a host mounts on its session, in the order the
        /// model reads them.
        ///
        /// `searchTools` comes first, `runCode` second and `graphql` third, and
        /// the direct tools of the host come after the three doors (see
        /// below). A session's tool
        /// list is read as a whole before the model picks its opening move, so
        /// the list is itself the first statement of what an answer looks like
        /// here: discover what exists, then execute against what came back.
        /// Presenting `runCode` first states the opposite — that execution is
        /// the primary affordance and discovery an aside — which is the
        /// reverse of what the tool descriptions ask for. `graphql` is the third
        /// door: one GraphQL document on the groups of the session, and its
        /// description is the map of those groups (``UnifiedGraphQLTool``).
        ///
        /// That order is vended rather than only documented because a host
        /// assembling the array by hand has to get it right every time and
        /// nothing tells it when it does not. Direct mode is folded in for
        /// the same reason: `runCode` comes back alone, so a caller never
        /// re-derives from `isDirectMode` what `supportsSearchTools` already
        /// knows.
        ///
        /// This is the whole host contract. A host builds a registry, mounts
        /// what this returns on a Router session, and drives that session by
        /// draining `streamEvents(to:)` — nothing else. In particular it
        /// passes **no session instructions**: the mounted tool descriptions
        /// carry the entire behavioral contract — see ``description``.
        ///
        /// The session type is part of the contract, not a detail. A Router
        /// session is what puts each tool through the `ToolMounting` path of
        /// FoundationModelsExtras, where the background mount `MultiTool` declares for
        /// itself takes effect. So every `runCode` call goes to the background
        /// and answers with a pending envelope. The settled run comes back to
        /// the session as mail, which starts the next submission (Router
        /// `generation-queue.md` §5.5 rule 1). Mounted
        /// on a bare `FoundationModels.LanguageModelSession` the same tools
        /// cannot go to the background at all: the snippet simply blocks, no
        /// envelope is ever written, and no mail comes. The integration suite
        /// drives exactly this contract —
        /// `IntegrationTests/Tests/FoundationModelsMultitoolIntegrationTests/
        /// Support/ScenarioRunner.swift` builds every scenario session as
        /// `profile.standard.makeSession(workingDirectory:tools:discoveryPriming:)` with no
        /// instructions, then drains `streamEvents`.
        ///
        /// **The direct tools.** After the three doors the result holds the direct
        /// tool of each noun that the host registered with
        /// `Builder.withOperationTool(noun:tool:)` (also `withSessions(_:)` and
        /// `withAsk(_:)`) and that has at least one operation with tool exposure
        /// (``directTools``), in the order of the registrations. A host that
        /// mounts this result has one mount: it adds no tool of these nouns of
        /// its own, and its list of always-on tools is the names of the doors
        /// and of ``directTools``. Each one is the instance that the host gave:
        /// it shows the model only the operations with tool exposure, and the
        /// verbs `tools.<noun>.<verb>` of a snippet call the same instance. A
        /// noun whose operations all state `.graphQL` adds no tool.
        ///
        /// A direct call is one event of the session, as a call of `graphql` and
        /// a call of `runCode` are: the host checks it at its tool-call event,
        /// with the name of the tool and its arguments. `OperationLookup` of
        /// FoundationModelsExtras gives the operation of that call from the
        /// mounted tools, and it is the operation that a call of the verb gives
        /// to `InnerCallCheck`. The direct tool does not ask `InnerCallCheck`:
        /// that check is for the calls inside a snippet, and a second ask would
        /// give the host two events for one call.
        ///
        /// The list is stable for a mount. A name cannot change in a live
        /// session, and a registry that a refresher stages (see
        /// ``makeSessionToolsAndStaging(selection:embedder:sample:)``) is
        /// rebuilt from the same registrations, so it has the same direct
        /// tools: the swap does not read ``directTools``. A host that registers
        /// another noun tool makes new tools and calls `replaceTools(_:)`.
        ///
        /// The order here is deliberately not `affordances`'s. That property
        /// is a capability list, not a mount order, and only this method's
        /// result reaches the model.
        ///
        /// - Parameters:
        ///   - selection: makes `searchTools`'s selection tier for the ids of
        ///     this registry, or `nil` to leave its searcher in cheap
        ///     retrieval. Its sessions must run on a model that is not the
        ///     model of the session that mounts these tools: `searchTools` is
        ///     synchronous, and a host that queues work per model refuses a
        ///     wait on the model of the open submission. See
        ///     ``SearchToolsTool/SelectionFactory``. Unused in direct mode,
        ///     which vends no `searchTools` to configure.
        ///   - embedder: the embedder both `searchTools`'s searcher and
        ///     `runCode`'s did-you-mean ranker rank with, or `nil` (the
        ///     default) for keyword-only ranking. Without it the registry
        ///     reports `no embedder configured` on every search. The first
        ///     search starts the embed of the catalog and does not wait for
        ///     it, so this call starts nothing and awaits nothing. Give an
        ///     embedder with an `embeddingIdentity`: the open sessions with an
        ///     equal catalog then share one embed. With no identity each
        ///     session embeds the catalog again (the two searchers of one
        ///     session share one embed), and this call writes one
        ///     `catalog embedding not shared` log record.
        ///   - sample: how `searchTools` writes its runnable sample snippet —
        ///     the model and the count of attempts that the host gives — or
        ///     `nil` (the default) to leave sample generation unconfigured, so
        ///     `searchTools` answers with signatures alone exactly as it
        ///     always has. Its model must also be a model that is not the
        ///     model of the session that mounts these tools — see
        ///     ``SampleSnippetConfig/model``. Unused in direct mode.
        /// - Returns: `searchTools`, `runCode` and `graphql` — or `runCode` and
        ///   `graphql` in direct mode, which takes discovery away but not the
        ///   background — and then the ``directTools``, in registration order.
        /// - Throws: whatever
        ///   `SearchToolsTool.init(registry:selection:embedder:limit:sample:)`
        ///   throws.
        public func makeSessionTools(
            selection: SearchToolsTool.SelectionFactory?,
            embedder: (any PooledEmbedding)? = nil,
            sample: SampleSnippetConfig? = nil
        ) throws -> [any Tool] {
            try makeSessionToolsAndStaging(selection: selection, embedder: embedder, sample: sample).tools
        }

        /// Builds the tools a host mounts on its session, exactly as
        /// ``makeSessionTools(selection:embedder:sample:)`` does, and
        /// vends beside them the `RegistryStaging` a refresher stages a rebuilt
        /// registry on.
        ///
        /// The mounted `runCode`, `searchTools` and `graphql` share one
        /// `RegistryHolder`. The direct tools hold no registry: they are the
        /// instances of the host, and a swap leaves them. A registry staged on the returned `staging` is
        /// applied when the session calls `runCode`'s `submissionWillBegin()`,
        /// and from that tick each tool reads the new surface: `tools.*`,
        /// `help()`, `docs()`, discovery, the description of `runCode`, and
        /// the groups and the map of `graphql` swap together.
        ///
        /// See ``MultiTool/description`` for when a changed description
        /// reaches the model, and for what a swap does not change.
        ///
        /// A method of its own name, and not an overload: two overloads that
        /// differ in the return type alone make
        /// `let mounted = try registry.makeSessionTools(selection: nil)`
        /// ambiguous, and every caller of the old method writes exactly that.
        ///
        /// - Parameters:
        ///   - selection: see ``makeSessionTools(selection:embedder:sample:)``.
        ///   - embedder: see ``makeSessionTools(selection:embedder:sample:)``.
        ///   - sample: see ``makeSessionTools(selection:embedder:sample:)``.
        /// - Returns: the tools in mount order, and the staging half of the
        ///   holder they share.
        /// - Throws: what ``makeSessionTools(selection:embedder:sample:)``
        ///   throws.
        public func makeSessionToolsAndStaging(
            selection: SearchToolsTool.SelectionFactory?,
            embedder: (any PooledEmbedding)? = nil,
            sample: SampleSnippetConfig? = nil
        ) throws -> (tools: [any Tool], staging: any RegistryStaging) {
            CatalogEmbedding.reportIfNotShared(embedder)
            let direct: [any Tool] = directTools
            // No `wait` tool in either mode. A wait inside a submission holds
            // the model for every session on it, and a settled background run
            // comes back to the session as mail (Router `generation-queue.md`
            // §5.5).
            guard supportsSearchTools else {
                let holder = RegistryHolder(
                    current: RegistryBundle(
                        registry: self,
                        shape: RegistryBundleShape(
                            bindsSearchTools: false, discovery: .none, embedder: embedder)))
                let doors: [any Tool] = [MultiTool(holder: holder), UnifiedGraphQLTool(holder: holder)]
                return (doors + direct + directOnlyMounts(sharing: holder), holder)
            }
            let holder = RegistryHolder(
                current: RegistryBundle(
                    registry: self,
                    shape: RegistryBundleShape(
                        bindsSearchTools: true,
                        discovery: .configured(
                            selection: try SearchToolsTool.makeSelection(
                                selection, ids: surface.entries.map(\.path))),
                        embedder: embedder)))
            let searchTools = SearchToolsTool(holder: holder, sample: sample)
            // The same instance both ways in: mounted for the model to call
            // directly, and bound as `tools.searchTools` for a snippet that
            // reaches for it mid-run. One instance means one selection tier and
            // one sample generator, so the two doors cannot answer differently.
            let runCode = MultiTool(holder: holder, searchTools: searchTools)
            let doors: [any Tool] = [searchTools, runCode, UnifiedGraphQLTool(holder: holder)]
            return (doors + direct + directOnlyMounts(sharing: holder), holder)
        }

        /// The mounted form of each of the ``directOnlyTools``, in order: each one reads the tool of the current
        /// registry of `holder`, so a staged registry with a replacement tool reaches the next call.
        ///
        /// - Parameter holder: The holder that the mounted doors share.
        /// - Returns: The tools to mount after the direct tools.
        private func directOnlyMounts(sharing holder: RegistryHolder) -> [any Tool] {
            directOnlyTools.map { Self.directOnlyMount(of: $0, sharing: holder) }
        }

        /// The mounted form of one direct-only tool. Generic, to keep the concrete type of `tool`: the mount
        /// conforms to the protocols that the type conforms to.
        private static func directOnlyMount<T: OperationDescribing>(
            of tool: T, sharing holder: RegistryHolder
        ) -> any Tool {
            DirectOnlyTool(tool, holder: holder)
        }

        /// The direct-only tool of the name, or `nil`.
        ///
        /// - Parameter name: The name of the tool.
        /// - Returns: The tool of ``directOnlyTools`` with that name.
        func directOnlyTool(named name: String) -> (any OperationDescribing)? {
            directOnlyTools.first { $0.name == name }
        }
    }
}

/// The arguments `MultiTool`'s `runCode` call accepts: the JavaScript snippet
/// to run against `tools.*`, and nothing else.
///
/// **A mounted `runCode` call goes to the background only when its snippet
/// takes longer than the wait.** The call first waits for its own snippet for
/// the settle period that the host states on the `MountSite` of its session,
/// the same period as each other background tool of the session:
///
/// - A snippet that settles inside that wait answers with its own result, the
///   same as a synchronous call. No envelope comes, and no mail comes for that
///   run.
/// - A snippet that is still running answers with a pending envelope and a
///   completion token. Its `next` sentence
///   (`MultiTool.collectInstruction(forCompletionToken:)`) carries the shared
///   `PendingRunEnvelope.pendingWorkInstruction`: the settled run comes back to the session
///   as mail, and until then the model does other work or does nothing. A
///   model that does not need the result lets the snippet run (task
///   `^cv98vff`).
///
/// The wait is set by the host, never by the model.
///
/// This schema carries no clock, and must not grow one back. A `waitSeconds`
/// would give the model the wait that the host sets, and a `timeout` would let
/// a model bound work it does not block on. The host's own
/// `MultiToolConfiguration.executionTimeLimit` is the ceiling when the host
/// sets one, and `MultiTool`'s `BackgroundTool` conformance answers it to the
/// engine as the work bound of every call (see `MultiTool+Background.swift`).
/// With no host value a call has no clock, and the caller cancels.
@Generable
public struct RunCodeArguments {
    /// The JavaScript snippet to run against `tools.*`.
    ///
    /// The guide names no `searchTools`. The macro makes this schema one time,
    /// for the two modes, and a registry in direct mode mounts no
    /// `searchTools` (task `^bwa2p6c`). The description of `runCode` tells the
    /// model where the paths come from in each mode.
    @Guide(
        description: "JavaScript snippet to run against the available tools, exposed as functions "
            + "under `tools.*`. Call only the exact `tools.*` paths this session gave you. "
            + "Compose calls with normal code — variables, loops, map/filter — and `return` the final value; only that value "
            + "(and any console output) comes back."
    )
    public var code: String

    /// Creates `runCode`'s arguments with the given snippet.
    ///
    /// Explicit because a `public` struct's synthesized memberwise
    /// initializer is `internal` only.
    ///
    /// - Parameter code: the JavaScript snippet to run.
    public init(code: String) {
        self.code = code
    }
}

/// The `runCode` `Tool`: the execution half of the MultiTool idea — a single
/// `Tool` that wraps other, in-process `Tool`s and exposes them to the model
/// as a callable code API.
///
/// Mount through `Registry.makeSessionTools(selection:embedder:sample:)`
/// rather than assembling the array by hand. That call puts `searchTools`
/// ahead of `runCode`, which is the order this package's whole
/// search-then-call premise depends on, and it drops `searchTools` under
/// `directMode()`.
///
/// Per call, `call(arguments:)`:
/// 1. builds `tools.*` glue that assigns every registry entry's real,
///    wrapped tool to its fully-qualified snippet path — flat `tools.<name>`
///    for a standalone tool, nested `tools.<group>.<name>` for a grouped
///    one — see "tools.* glue" below;
/// 2. runs the glue followed by the snippet in a fresh `Interpreter` sandbox
///    as jobs on an event loop, so a snippet that waits holds no thread
///    (see "Running the snippet"), with
///    `help()`/`docs()` and the four ambient globals — `status()`,
///    `cancel()`, `notify()`, `progress()`, see
///    `MultiTool+SandboxGlobals.swift` — also installed, together with the
///    `wait` name that only tells a snippet that `wait()` is removed. A
///    question for the user is a call of the `ask` tool (`tools.ask.<verb>`),
///    which a host mounts only when a person is present (see ``AskTool``);
/// 3. renders the result, or a thrown `InterpreterError`, through
///    `ResultRenderer`.
///
/// Each `tools.X(...)` call is an `AsyncHostFunction`, which the interpreter's
/// own promise pump installs as a JS function returning a `Promise` — see
/// `invokeAsync` for the full dispatch.
public struct MultiTool: Tool {
    /// This tool's `Tool`-protocol name, always `"runCode"`.
    public let name = "runCode"

    /// The registry that this `runCode` reads now: the registry from build
    /// time, or the newest staged registry that a submission boundary has
    /// applied.
    ///
    /// A host builds the tools of a sub-agent run, fresh or restored, with
    /// `currentRegistry.makeSessionTools(selection:embedder:sample:)`.
    /// Then the sub-agent sees the catalog that the root session has now. A
    /// registry that the host kept from build time does not have the MCP
    /// catalog changes. A staged registry that no boundary has applied is not
    /// part of this value.
    public var currentRegistry: Registry {
        holder.current.registry
    }

    /// The box that holds the catalog + live tool instances this `runCode`
    /// dispatches into, and everything precomputed from them, as one
    /// `RegistryBundle` — see `RegistryHolder`.
    ///
    /// A reference, shared by every copy of this struct and by the
    /// `searchTools` mounted beside it, so a swap at the submission boundary
    /// reaches all of them at one tick. Read one time at the top of
    /// `call(arguments:)`; the run keeps that bundle to its end. Internal,
    /// not `private`, because the submission-boundary extension applies the
    /// staged registry through it (see `MultiTool+SubmissionBoundary.swift`).
    let holder: RegistryHolder

    /// The M10 hardening knobs this tool enforces. Internal, not `private`,
    /// because the background extension reads the work clock's ceiling out of
    /// it (see `MultiTool+Background.swift`).
    let configuration: MultiToolConfiguration

    /// The sandbox this tool runs every snippet in. `any Interpreter` (not
    /// `JSCInterpreter` directly) so a test can substitute a fake — matching
    /// `Interpreter`'s own stated purpose ("the engine is swappable without
    /// touching callers").
    private let interpreter: any Interpreter

    /// Creates a `runCode` tool over `registry`, in a holder of its own.
    ///
    /// A tool made here swaps alone: `stage(_:)` and `submissionWillBegin()` reach
    /// its holder, and no `searchTools` shares it. A host that mounts both
    /// uses `Registry.makeSessionToolsAndStaging(selection:embedder:sample:)`,
    /// which gives the two one holder.
    ///
    /// - Parameters:
    ///   - registry: the catalog + live tool instances to expose as
    ///     `tools.*`.
    ///   - configuration: see ``init(holder:configuration:interpreter:searchTools:)``.
    ///   - interpreter: see ``init(holder:configuration:interpreter:searchTools:)``.
    ///     Each run must get a new sandbox. `JSCInterpreter` keeps no state
    ///     between runs, and it runs each run on its own job queue.
    ///   - searchTools: the mounted discovery tool a snippet reaches as
    ///     `tools.searchTools`. Defaults to `nil`, which binds no such path.
    public init(
        registry: Registry,
        configuration: MultiToolConfiguration = .default,
        interpreter: (any Interpreter)? = nil,
        searchTools: (any Tool)? = nil
    ) {
        self.init(
            holder: RegistryHolder(
                current: RegistryBundle(
                    registry: registry,
                    shape: RegistryBundleShape(
                        bindsSearchTools: searchTools != nil, discovery: .none, embedder: nil))),
            configuration: configuration,
            interpreter: interpreter,
            searchTools: searchTools
        )
    }

    /// Creates a `runCode` tool over `holder`, the box it reads its bundle
    /// from at the top of every call.
    ///
    /// - Parameters:
    ///   - holder: the box that holds the catalog + live tool instances to
    ///     expose as `tools.*`, and everything precomputed from them. Shared
    ///     with the `searchTools` mounted beside this tool, when there is one.
    ///   - configuration: the hardening knob — the work clock's ceiling —
    ///     this tool enforces. Defaults to `MultiToolConfiguration.default`.
    ///   - interpreter: the sandbox to run every snippet in. Defaults to a
    ///     fresh `JSCInterpreter`. This tool runs the sandbox as it is. An
    ///     interpreter has no clock: the one outer timeout of a call is the
    ///     tool-level timeout (``timeout(from:)``), and it cancels the run.
    ///   - searchTools: the mounted discovery tool a snippet reaches as
    ///     `tools.searchTools`. Defaults to `nil`, which binds no such path —
    ///     `Registry.makeSessionTools(selection:embedder:sample:)` passes the
    ///     instance it mounts so both doors share one configuration.
    init(
        holder: RegistryHolder,
        configuration: MultiToolConfiguration = .default,
        interpreter: (any Interpreter)? = nil,
        searchTools: (any Tool)? = nil
    ) {
        self.holder = holder
        self.fullTexts = FullTextStore()
        self.configuration = configuration
        self.interpreter = interpreter ?? JSCInterpreter()
        self.searchTools = searchTools
    }

    /// The full text of each result that the budget of the model cut. Each copy
    /// of this tool shares the store, and a fork gets a store of its own (see
    /// ``forked()``).
    var fullTexts: FullTextStore

    /// The commands whose output the ended runs of this tool read. Each copy and
    /// each fork shares them: a token names one run in each session, and the
    /// record has no output.
    private let endedRuns = OutputLossRecord.EndedRuns()

    /// The mounted discovery tool a snippet reaches as `tools.searchTools`, or
    /// `nil` when this registry mounts none.
    ///
    /// The same instance the session mounts as its own tool, so a snippet and
    /// the model's direct call share one selection tier and one sample generator.
    private let searchTools: (any Tool)?

    /// Runs `arguments.code` against `tools.*` and renders the outcome.
    ///
    /// Never throws for an ordinary snippet failure. A thrown
    /// `InterpreterError` — a JS exception or a syntax error — is caught
    /// here and rendered as `ResultRenderer`'s
    /// repairable-error text instead, because errors are returned to the
    /// model to fix and retry. A cancelled enclosing `Task`, however, is
    /// never rendered as text: cancelling the task running this call
    /// terminates the in-flight snippet, so `CancellationError` always
    /// propagates unchanged. Nor is a lost inner call: a `tools.*` call whose
    /// transport dropped under it throws a `LostRunError`, and once the
    /// snippet has finished this call throws that error, whatever the snippet
    /// went on to do, so the engine settles this run as `.lost` — see
    /// ``LostRunRecord``.
    ///
    /// No number limits how many calls run at the same time. A snippet that
    /// waits for a `tools.*` call holds no thread, only its context in memory
    /// (see the event-loop documentation of `JSCInterpreter`).
    ///
    /// - Parameter arguments: the snippet to run.
    /// - Returns: the rendered `runCode` result — the snippet's return
    ///   value (plus any captured console output) on success, or a
    ///   repairable error description on failure. The text fits in the budget
    ///   of the host (`ToolContext.modelTextBudget`), and it is the full text
    ///   when the host gives none.
    /// - Throws: `CancellationError` if the calling `Task` is cancelled
    ///   before or during the run; the `LostRunError` an inner `tools.*` call
    ///   threw, once the snippet has finished; otherwise only a failure this
    ///   tool cannot itself render as text — e.g. `interpreter.run` failing
    ///   for a reason other than `InterpreterError`/`CancellationError` (not
    ///   reachable through `JSCInterpreter`, kept as a defensive passthrough
    ///   for any other `Interpreter` conformer).
    public func call(arguments: RunCodeArguments) async throws -> String {
        // Read at the start: a background run can end after the ambient
        // context is gone. The value of the budget is live, thus the text
        // fits in the room that the context of the model has at the end.
        let context = ToolContext.current
        return try await run(arguments) { answer in
            let rendered = try await answer.text(
                in: context?.modelTextBudget, keepingFullTextsIn: fullTexts)
            // The model still gets the text as the output of the call. The
            // report only changes the outcome of the terminal event of the
            // run.
            if answer.isFailure { context?.reportFailure(value: .string(rendered)) }
            return rendered
        }
    }

    /// Runs `arguments.code` inside the span of one `runCode` call, and gives
    /// the answer to its reader.
    ///
    /// The reader decides the form of the answer: the model reads a text that
    /// fits in the budget of the host (``call(arguments:)``). The span has the
    /// size of the full text of the answer.
    ///
    /// - Parameters:
    ///   - arguments: the snippet to run.
    ///   - read: makes the form of the answer that the reader gets.
    /// - Returns: what `read` gives.
    /// - Throws: what ``call(arguments:)`` throws, and what `read` throws.
    private func run<Output>(
        _ arguments: RunCodeArguments, reading read: (SnippetAnswer) async throws -> Output
    ) async throws -> Output {
        // A `MultiTool` that is called directly, outside each session, has no
        // ambient `ToolContext`, thus no completion token.
        let completionToken = ToolContext.current?.completionToken
        return try await MultitoolTelemetry.traced(
            .runCode, attributes: [.toolName: name, .completionToken: completionToken]
        ) { span in
            // A snippet that binds its own `tools` hides the namespace; its
            // namespace calls run on `globalThis.tools` (see `ShadowedTools`).
            let paths = holder.current.registry.surface.entries.map(\.path)
            let rewritten = ShadowedTools.rewrite(arguments.code, paths: paths)
            var answer = try await runSnippet(arguments: rewritten.map { RunCodeArguments(code: $0) } ?? arguments)
            if rewritten != nil { answer = noting(ShadowedTools.note, in: answer) }
            span.attributes[MultitoolTelemetry.AttributeKey.outputCharacters.rawValue] = answer.wholeText.count
            return try await read(answer)
        }
    }

    /// Adds a note about the snippet text to the answer of a run.
    ///
    /// - Parameters:
    ///   - note: the note.
    ///   - answer: the answer of the run.
    /// - Returns: the answer, with the note.
    private func noting(_ note: String, in answer: SnippetAnswer) -> SnippetAnswer {
        answer.adding(note: note)
    }

    /// Runs one `runCode` call, inside the span that
    /// ``run(_:reading:)`` opened.
    ///
    /// Split out so the span wraps the *whole* call: a call cancelled before
    /// it ever reaches the sandbox has to be as visible as one that reaches
    /// the interpreter.
    ///
    /// Gives the answer before a reader gets it, and throws what
    /// ``call(arguments:)`` throws.
    private func runSnippet(arguments: RunCodeArguments) async throws -> SnippetAnswer {
        try Task.checkCancellation()
        // Read one time, here, and kept to the end of this run: a registry
        // staged on the holder is applied at the next submission boundary, and
        // "an in-flight run keeps the registry that it started with" — see
        // `RegistryHolder`.
        let bundle = holder.current
        // Captured here, and only here: this is the last point on the route
        // where the session's ambient `ToolContext` is still reachable. Every
        // `tools.*` call below runs in a `Task` the interpreter's promise pump
        // starts from a JSC callback, outside every task tree, where
        // `ToolContext.current` is `nil` — see `RunBinding`.
        let binding = RunBinding.ambient()
        // Read from the binding. It only picks the hint of a failed
        // `tools.ask` call (see `AskToolHint`).
        let asksUser = Self.asksUser(binding)
        // The check of the host for the sandbox globals (card ^cw9cwjp). The
        // logger is read here, in the task of the `runCode` call.
        let logger = MultitoolTelemetry.Scope.current.logger
        let globalGate = bundle.registry.innerCallCheck.map { SandboxGlobalGate(check: $0, logger: logger) }
        // A snippet that only stands by while other background work of the
        // session is still going is the model's way of waiting: answer it
        // with what still runs and a request for a status, not with a value
        // that invites the next call (SWE-bench run bench24-1023b — see
        // `standbyAnswer(for:)`).
        if let binding, Self.isStandbySnippet(arguments.code) {
            let open = await Self.otherBackgroundCalls(in: binding.context)
            // The answer lists the open runs, as `status()` does, thus it
            // passes the same check. A denied list runs the snippet.
            if !open.isEmpty, try await globalGate?.allows(.status) ?? true {
                return SnippetAnswer(.text(Self.standbyAnswer(for: open)))
            }
        }
        // One notice chain per invocation, for the same reason: `notify()`
        // and `progress()` post through the captured context, never an
        // inherited one. `nil` when this run has no session — both globals
        // are then silent no-ops.
        let notices = binding.map { SandboxNoticeOutbox(context: $0.context, gate: globalGate) }
        // One ledger per invocation, for the same reason as the notice chain
        // above: it records what *this* run's `tools.*` calls returned, and
        // `call(arguments:)` reads it back once the snippet has finished (see
        // ``ToolReturnLedger``).
        let ledger = ToolReturnLedger()
        // One record per invocation, for the same reason again: it notes the
        // `LostRunError` an inner call of *this* run threw, and the check
        // below reads it back once the snippet has finished (see
        // ``LostRunRecord``).
        let lostRuns = LostRunRecord()
        // One record per invocation, once more: it names the inner `tools.*`
        // calls of *this* run that ended after the snippet code ended, so the
        // result of this run tells the model not to run them again (see
        // ``PendingInnerCalls``).
        let pendingCalls = PendingInnerCalls()
        // One record per invocation, for the reason of `pendingCalls`: it keeps
        // the commands whose output *this* run read, thus the result tells the
        // missing output also when the snippet returned only a text (see
        // ``OutputLossRecord``).
        let outputLosses = OutputLossRecord(endedRuns: endedRuns)
        // One mark per invocation: it records when the code of *this* snippet
        // ended (see ``SnippetEndMark``).
        let snippetEnd = SnippetEndMark()
        // One record per invocation, once more: it holds the inner `tools.*`
        // calls of *this* run that are in flight, so the cancellation of this
        // run reaches each of them at once, and each call that outlives the
        // code of *this* snippet holds a lease in the registry of the session
        // of the binding (see ``InFlightInnerCalls``).
        let inFlight = InFlightInnerCalls(leasingIn: binding?.context, after: snippetEnd)
        // One record per invocation, once more: it keeps the errors the
        // `tools.*` calls of *this* run returned as values, so a failed
        // snippet can show them (see ``ToolErrorRecord``).
        let toolErrors = ToolErrorRecord()
        let records = InnerCallRecords(
            ledger: ledger, toolErrors: toolErrors, lostRuns: lostRuns, inFlight: inFlight, pendingCalls: pendingCalls,
            outputLosses: outputLosses, snippetEnd: snippetEnd)
        let outcome = await Self.runCapturingOutcome(
            code: Self.wrappingSnippet(arguments.code, after: bundle.preamble),
            installing: Self.makeHelpDocsHostFunctions(for: bundle.registry)
                + [Self.makeReadArgumentsHostFunction(for: bundle.registry)]
                + Self.makeNoticeHostFunctions(outbox: notices)
                + Self.makeRemovedGlobalHostFunctions() + [Self.makeSnippetEndHostFunction(marking: inFlight)],
            installingAsync: makeAsyncHostFunctions(over: bundle, binding: binding, reportingTo: records)
                + Self.makeFullTextHostFunctions(reading: fullTexts, gate: globalGate)
                + Self.makeBackgroundRunHostFunctions(
                    binding: binding, reportingTo: outputLosses, over: bundle.shellStores, gate: globalGate),
            using: interpreter,
            cancelling: inFlight
        )
        // "They enqueue and continue; the bridge flushes them" — the flush,
        // before this call hands anything back, so a run's last notice never
        // reaches the session after the run's own result does. On the failure
        // path too: a notice a snippet already made happened, whatever the
        // snippet went on to do.
        await notices?.flush()
        // A later snippet can read the answer of this run with `status(token)`.
        if let token = binding?.context.completionToken { outputLosses.keep(asRun: token) }
        // What the result tells besides its value: the missing output, and
        // each notice that the check of the host refused.
        let told = [await outputLosses.notice(), notices?.refusalNotice].compactMap { $0 }
        let closingNotice = told.isEmpty ? nil : told.joined(separator: "\n\n")
        // A lost inner call makes the outcome of this whole run unknowable,
        // whatever the snippet returned or threw, so it is thrown ahead of
        // the rendering — the engine settles this run as `.lost`.
        if let lost = lostRuns.lostError {
            throw lost
        }
        switch outcome {
        case .success(let result):
            return SnippetAnswer(
                .result(
                    result,
                    notice: runNotice(
                        from: ledger, telling: closingNotice, naming: pendingCalls, for: result.returnValue)))
        case .failure(let wrappedError as InterpreterError):
            // The line counts the lines of the model's own snippet.
            let interpreterError = InterpreterError(
                kind: wrappedError.kind, message: wrappedError.message,
                line: Self.snippetLine(ofWrappedLine: wrappedError.line, code: arguments.code, preamble: bundle.preamble))
            // A snippet that does not parse never ran, thus one small repair
            // that makes it parse can run with nothing counted twice (see
            // `SnippetRepair`). The repaired code parses, thus it is never
            // repaired again.
            if (try? interpreter.checkSyntax(of: arguments.code)) == nil,
                let repaired = SnippetRepair.repair(
                    arguments.code,
                    check: { code in
                        do {
                            try interpreter.checkSyntax(of: code)
                            return .parses
                        } catch {
                            return .fails(line: (error as? InterpreterError)?.line)
                        }
                    })
            {
                let answer = try await runSnippet(arguments: RunCodeArguments(code: repaired.code))
                return noting(SnippetRepair.note(for: repaired), in: answer)
            }
            // A snippet that does not parse and is plainly Python runs with
            // python3, through the shell verb of this surface (see
            // `PythonSnippet`).
            if bundle.registry.surface.entries.contains(where: { $0.path == "shell.run" }),
                PythonSnippet.looksLikePython(arguments.code),
                (try? interpreter.checkSyntax(of: arguments.code)) == nil
            {
                let answer = try await runSnippet(
                    arguments: RunCodeArguments(code: PythonSnippet.javaScript(running: arguments.code)))
                return noting(PythonSnippet.note, in: answer)
            }
            let resolution = await UnknownToolHint.hint(
                message: interpreterError.message,
                surface: bundle.registry.surface,
                searcher: bundle.hintSearcher,
                hasDiscovery: bundle.registry.supportsSearchTools
            )
            if let resolution {
                Self.logImaginedTool(resolution)
            }
            // A `tools.ask` call in a run with no user gets the no-user hint
            // first: a search can find no `ask` tool there. The `tools.*` hint
            // comes next. A message that names an unknown path is about that
            // path, and a message about a missing Node.js global (see
            // ``UnavailableGlobalHint``) names no path.
            // A snippet that does not parse names the construct that it leaves open (see `SnippetUnclosed`).
            let unclosedHint =
                (try? interpreter.checkSyntax(of: arguments.code)) == nil
                ? SnippetUnclosed.hint(for: arguments.code) : nil
            let hint = unclosedHint
                ?? AskToolHint.headless(message: interpreterError.message, asksUser: asksUser)
                ?? resolution?.text
                ?? UnavailableGlobalHint.hint(message: interpreterError.message)
                ?? EmptyListHint.hint(message: interpreterError.message, snippet: arguments.code)
            let repair = ResultRenderer.closing(hint: hint, directive: resolution?.directive ?? .repairSnippet)
            // A snippet that failed can still have started a call that it did
            // not await, and the run waited for that call to end. The notice
            // comes last, after the repair directive, so the model repairs the
            // snippet and does not run that call again.
            let closing = [repair, closingNotice, pendingCalls.notice]
                .compactMap { $0 }.joined(separator: "\n\n")
            // The errors the tool calls returned come before the hint: they
            // are most often the cause of the JS error (planner24
            // django__django-14411).
            return SnippetAnswer(.failure(interpreterError, toolErrors: toolErrors.sentenceText, closing: closing))
        case .failure(let error):
            throw error
        }
    }

    /// The in-band notice this run's rendered result closes with, or `nil`
    /// when it closes with the value alone.
    ///
    /// The notice of `pendingCalls` comes last: it tells the model what not to
    /// do next, and the model reads the last line just before it acts.
    ///
    /// - Parameters:
    ///   - ledger: the record of what the `tools.*` calls of this run returned.
    ///   - closingNotice: the notice about the missing output of the commands
    ///     and about each notice that the check of the host refused, or `nil`.
    ///   - pendingCalls: the record of the calls that ended after the snippet
    ///     code ended.
    ///   - returnValue: the value the snippet returned.
    /// - Returns: the notices that apply, one blank line between each two, or
    ///   `nil` when none applies.
    private func runNotice(
        from ledger: ToolReturnLedger, telling closingNotice: String?, naming pendingCalls: PendingInnerCalls,
        for returnValue: InterpreterValue
    ) -> String? {
        let notices = [ledger.notice(forReturnValue: returnValue), closingNotice, pendingCalls.notice].compactMap { $0 }
        return notices.isEmpty ? nil : notices.joined(separator: "\n\n")
    }

    // MARK: - Running the snippet

    /// Runs one snippet and captures its outcome instead of throwing it, so
    /// `call(arguments:)` can flush the invocation's notice chain on both the
    /// success and the failure path before deciding what to hand back.
    ///
    /// The call awaits the run directly. `Interpreter.run` is `async`, and a
    /// run that waits for a `tools.*` call holds no thread (see the
    /// event-loop documentation of `JSCInterpreter`), so no bridge to a
    /// dispatch queue stands between this call and the run.
    ///
    /// Cancelling the `Task` running `call(arguments:)` reaches the run
    /// through the cancellation of this task, and reaches every inner
    /// `tools.*` call of the run that is in flight at once, through
    /// `inFlight` (see ``InFlightInnerCalls`` for why).
    ///
    /// A cancelled call answers `CancellationError` whatever the snippet did
    /// once the cancellation reached it. The cancellation reaches the inner
    /// `tools.*` calls first, and a snippet that catches the rejection of
    /// one — or that fails on it — can finish with a value or a repairable
    /// error before the run reads the cancellation. Neither is the answer of
    /// a cancelled call: `call(arguments:)` promises that a cancellation
    /// "always propagates unchanged".
    ///
    /// - Parameters:
    ///   - code: the JavaScript source to run.
    ///   - installing: host functions to expose as globals for this run only.
    ///   - installingAsync: asynchronous host functions to expose as globals
    ///     for this run only.
    ///   - interpreter: the sandbox to run the snippet in.
    ///   - inFlight: the inner `tools.*` calls of this run, cancelled with it.
    /// - Returns: the outcome of the run, or `CancellationError` when the
    ///   calling `Task` was cancelled.
    private static func runCapturingOutcome(
        code: String,
        installing: [HostFunction],
        installingAsync: [AsyncHostFunction],
        using interpreter: any Interpreter,
        cancelling inFlight: InFlightInnerCalls
    ) async -> Result<InterpreterResult, Error> {
        let outcome: Result<InterpreterResult, Error>
        do {
            outcome = .success(
                try await withTaskCancellationHandler {
                    try await interpreter.run(code: code, installing: installing, installingAsync: installingAsync)
                } onCancel: {
                    inFlight.cancelAll()
                }
            )
        } catch {
            outcome = .failure(error)
        }
        guard !Task.isCancelled else { return .failure(CancellationError()) }
        return outcome
    }

    // MARK: - tools.* glue
    //
    // `HostFunction`s (M1) are always flat globals — `Interpreter.run`
    // installs each one under a single bare `name`, with no notion of a
    // nested object (and no way to install one: `InterpreterValue`, the type
    // every `HostFunction` argument/result crosses through, has no case for
    // a JS function value, so a "namespace object full of callables" can't
    // be built by handing the interpreter a pre-built value — it can only be
    // built the same way a snippet itself would build one: with JS). So
    // every wrapped tool installs as an anonymous, positionally-named flat
    // global (`__tool0`, `__tool1`, …, never seen by the model), and a small
    // JS preamble — prepended ahead of the user's own snippet inside the one
    // `code` string handed to `interpreter.run` — assigns each into its real
    // `tools.<name>` / `tools.<group>.<name>` position. Position (not a
    // name mangled from the path) is what keeps the two functions below in
    // lockstep and collision-free by construction, with no escaping
    // subtleties to get wrong.

    /// One registry entry that has a live tool to dispatch to, paired with
    /// the flat global its `tools.*` binding installs under.
    ///
    /// Internal, not `private`: `RegistryBundle` holds the list.
    struct LiveTool: Sendable {
        /// The entry's flat host-function name — see ``hostFunctionName(_:at:)``.
        let hostFunctionName: String

        /// The live tool a `tools.<path>(…)` call dispatches into.
        let tool: any Tool

        /// The `"verb noun"` string this entry's runs journal as their `op`, or
        /// `nil` for a standalone entry that was registered under no noun, and
        /// for the direct call of a root-level tool — see
        /// `APISurface.Entry.journalOp`, which derives it from the same pair the
        /// entry's `path` comes from.
        let journalOp: String?

        /// The entry's fully-qualified snippet call path, for example
        /// `"shell.run"` — the path a notice of ``PendingInnerCalls``
        /// names.
        let path: String

        /// The name of this binding, as a notice of ``PendingInnerCalls``
        /// states it. A tool registered under no noun journals its own name
        /// as its `op`. Only a run of a shell command (the verb `shell.run`)
        /// gives a field that identifies its run: the `commandID` under which
        /// the shell store keeps the output.
        var callName: InnerCallName {
            InnerCallName(
                path: path, tool: tool.name, op: journalOp ?? tool.name,
                identifierField: ShellTool.runsCommands(tool) ? Execute.commandIDField : nil)
        }
    }

    /// The prefix of the positional host-function name of each registry entry,
    /// `__tool<N>` (see ``hostFunctionName(_:at:)``).
    static let registryToolHostPrefix = "__tool"

    /// The positional host-function name that `prefix` and `index` give — the
    /// one naming scheme of every positional host function: `__tool<N>` for
    /// `registry.surface.entries[N]` (``registryToolHostPrefix``) and
    /// `__rootTool<N>` for the direct call of the `N`th root-level tool
    /// (``rootToolHostPrefix``).
    ///
    /// Shared by the code that names each host function and the preamble that
    /// assigns it into `tools.*`, so the two always agree on naming without
    /// either duplicating the scheme. The prefixes differ so that the two sets
    /// never collide.
    ///
    /// - Parameters:
    ///   - prefix: The `__`-prefixed name of the set of host functions.
    ///   - index: The position of the host function in its set.
    /// - Returns: The flat global name the host function installs under.
    static func hostFunctionName(_ prefix: String, at index: Int) -> String {
        "\(prefix)\(index)"
    }

    /// Pairs every registry entry that has a live tool with the flat
    /// host-function name it installs under.
    ///
    /// One pairing per entry with a matching `registry.tools[path]`, in the
    /// same order as `registry.surface.entries`.
    ///
    /// Internal, not `private`: `RegistryBundle.init` builds the list.
    static func makeLiveTools(for registry: Registry) -> [LiveTool] {
        var liveTools: [LiveTool] = []
        for (index, entry) in registry.surface.entries.enumerated() {
            guard let tool = registry.tools[entry.path] else { continue }
            let liveTool = LiveTool(
                hostFunctionName: hostFunctionName(registryToolHostPrefix, at: index),
                tool: tool,
                journalOp: entry.journalOp,
                path: entry.path
            )
            liveTools.append(liveTool)
        }
        return liveTools
    }

    /// Builds this invocation's `AsyncHostFunction`s — one per `liveTools`
    /// pairing, bridging its call into the tool's real `async`
    /// `call(arguments:)` via `invokeAsync` — no blocking bridge: the
    /// interpreter's own promise pump runs each closure in its own Swift
    /// `Task` (see `AsyncHostFunction`'s documentation).
    ///
    /// Per invocation rather than per registry, because each closure captures
    /// `binding`: that `Task` runs outside every task tree, so the session it
    /// belongs to has to be a captured value rather than an inherited one
    /// (see `RunBinding`).
    ///
    /// Every binding is wrapped so `ledger` sees what it returned, which is
    /// what lets `call(arguments:)` tell a snippet that reported a value from
    /// one that promised it (see ``ToolReturnLedger``), so `lostRuns`
    /// sees the `LostRunError` it threw, which is what lets `call(arguments:)`
    /// throw it once the snippet has finished (see ``LostRunRecord``), and so
    /// `inFlight` holds it while it runs, which is what lets the cancellation
    /// of this run reach it at once (see ``InFlightInnerCalls``), and so
    /// `pendingCalls` notes it when it ends after the snippet code ended,
    /// which is what lets the result of this run name that call (see
    /// ``PendingInnerCalls``). The wraps
    /// are applied to the whole list at once rather than at each construction
    /// site, so no binding added later can be left out of any record by
    /// omission.
    ///
    /// Each live tool's binding carries that tool's own `journalOp`, so a verb
    /// registered under a noun journals the `"verb noun"` pair. `searchTools`
    /// is a session-level operation that no noun was registered under, so it
    /// keeps the engine's own default of stamping `op` with the tool's name.
    /// So does the binding of the direct call of each root-level tool
    /// (``RootToolGroup/directCall``), as a direct call by the model does.
    /// `tools.runCode` is no inner call: its binding refuses each call, and
    /// goes into no record (see ``makeRunCodeRefusal()``).
    ///
    /// - Parameters:
    ///   - bundle: the bundle this run read at its start, whose `liveTools`
    ///     the bindings dispatch into.
    ///   - binding: the captured session binding of this run, or `nil`.
    ///   - records: the records of this run that each binding reports to.
    /// - Returns: one `AsyncHostFunction` per live tool, in `liveTools`'
    ///   order, then one per root-level tool, in `rootToolGroups`' order.
    private func makeAsyncHostFunctions(
        over bundle: RegistryBundle, binding: RunBinding?, reportingTo records: InnerCallRecords
    ) -> [AsyncHostFunction] {
        // Captured here, in the task of the `runCode` call and in its span,
        // and not in the host functions: the interpreter calls them from its
        // own thread, which has no task-local value of the call (see
        // `MultitoolTelemetry.Scope`).
        let scope = MultitoolTelemetry.Scope.current
        let logger = scope.logger
        // The check of the host (card ^drzap7y). A tool checks its final arguments in `ToolInvoker`, just before it
        // runs. `tools.runCode` runs nothing, so no check sees it. `InnerCallCheckTests` calls each path of the
        // registry.
        let check = bundle.registry.innerCallCheck
        let gate: @Sendable (InnerCallName) -> InnerCallGate? = { callName in
            check.map { InnerCallGate(check: $0, callName: callName, logger: logger) }
        }
        // Each root-level tool is also bound as a standalone tool is: `tools.<group>(payload)` is its direct call.
        var functions = (bundle.liveTools + bundle.rootToolGroups.map(\.directCall)).map { liveTool in
            (
                liveTool.callName,
                AsyncHostFunction(name: liveTool.hostFunctionName) { arguments in
                    try await Self.invokeAsync(
                        tool: liveTool.tool,
                        arguments: arguments,
                        binding: binding,
                        journalOp: liveTool.journalOp,
                        path: liveTool.callName.path,
                        gate: gate(liveTool.callName),
                        logger: logger
                    )
                }
            )
        }
        if let searchTools {
            let searchToolsCallName = InnerCallName(
                path: Self.searchToolsPath, tool: searchTools.name, op: searchTools.name, identifierField: nil)
            functions.append(
                (
                    searchToolsCallName,
                    AsyncHostFunction(name: Self.searchToolsHostName) { arguments in
                        try await Self.invokeAsync(
                            tool: searchTools,
                            arguments: Self.widenedToObject(arguments, field: Self.searchToolsTaskField),
                            binding: binding,
                            gate: gate(searchToolsCallName),
                            logger: logger
                        )
                    }
                )
            )
        }
        functions.append(
            Self.makeGraphQLHostFunction(over: bundle, binding: binding, gate: gate, logger: logger))
        return functions.map { callName, function in
            scope.bind(Self.recording(function, named: callName, into: records))
        } + [Self.makeRunCodeRefusal()]
    }

    /// The binding of `tools.graphql`: the model tool `graphql` over the
    /// bundle of this run, through the same path as each other `tools.*` call
    /// (``invokeAsync(tool:arguments:binding:journalOp:path:gate:logger:)``),
    /// so it runs with the session of the run and passes the check of the host
    /// with the path ``graphQLPath``.
    ///
    /// The binding takes `(query, variables, operationName)` or one object
    /// with those keys (``graphQLArgumentObject(_:)``), and gives the `data`
    /// of the response, or throws its errors (``graphQLData(of:)``).
    ///
    /// - Parameters:
    ///   - bundle: the bundle this run read at its start.
    ///   - binding: the captured session binding of this run, or `nil`.
    ///   - gate: gives the check of the host for one binding, or `nil`.
    ///   - logger: the logger of the run.
    /// - Returns: the name of the binding and its host function.
    private static func makeGraphQLHostFunction(
        over bundle: RegistryBundle, binding: RunBinding?, gate: @Sendable (InnerCallName) -> InnerCallGate?,
        logger: Logging.Logger
    ) -> (InnerCallName, AsyncHostFunction) {
        let callName = InnerCallName(path: graphQLPath, tool: graphQLPath, op: graphQLPath, identifierField: nil)
        let tool = UnifiedGraphQLTool(holder: RegistryHolder(current: bundle))
        let callGate = gate(callName)
        return (
            callName,
            AsyncHostFunction(name: graphQLHostName) { arguments in
                return try graphQLData(
                    of: try await invokeAsync(
                        tool: tool, arguments: graphQLArgumentObject(arguments), binding: binding, path: graphQLPath,
                        gate: callGate, logger: logger))
            }
        )
    }

    /// The per-run records that each `tools.*` binding of one `runCode`
    /// invocation reports to.
    private struct InnerCallRecords {
        /// The record of what each binding returned.
        let ledger: ToolReturnLedger

        /// The record of the errors each binding returned as values.
        let toolErrors: ToolErrorRecord

        /// The record of the `LostRunError` a binding threw.
        let lostRuns: LostRunRecord

        /// The record that holds each binding while it runs.
        let inFlight: InFlightInnerCalls

        /// The record of the bindings that ended after the snippet code
        /// ended.
        let pendingCalls: PendingInnerCalls

        /// The record that each shell verb gives its commands to.
        let outputLosses: OutputLossRecord

        /// The moment the code of the snippet of this run ended.
        let snippetEnd: SnippetEndMark

        /// Records the value that one binding gave.
        ///
        /// The mark is read one time, so the value goes into exactly one of
        /// the two records. A call that ended before the snippet code ended
        /// goes into the ledger, because the snippet could carry its value.
        /// A call that ended later goes into `pendingCalls`, and the ledger
        /// does not see it (see ``ToolReturnLedger/record(_:)``).
        ///
        /// - Parameters:
        ///   - value: the value that the binding gave.
        ///   - callName: the name of the binding.
        func account(for value: InterpreterValue, of callName: InnerCallName) {
            toolErrors.record(value, from: callName.path)
            guard snippetEnd.hasEnded else {
                ledger.record(value)
                return
            }
            pendingCalls.note(callName, gave: value)
        }
    }

    /// Wraps one `tools.*` binding so this run's in-flight record holds it
    /// while it runs, this run's record sees the `LostRunError` it threw, and
    /// this run's records account for the value it handed back (see
    /// `InnerCallRecords.account(for:of:)`). The wrapper keeps the same name.
    ///
    /// - Parameters:
    ///   - function: the binding to wrap.
    ///   - callName: the name of the binding, as a notice of
    ///     ``PendingInnerCalls`` states it.
    ///   - records: the records of this run.
    /// - Returns: the wrapped binding.
    private static func recording(
        _ function: AsyncHostFunction, named callName: InnerCallName, into records: InnerCallRecords
    ) -> AsyncHostFunction {
        AsyncHostFunction(name: function.name) { arguments in
            try await records.inFlight.running(callName) {
                try await records.lostRuns.noting {
                    let value = try await OutputLossRecord.$current.withValue(records.outputLosses) {
                        try await function.call(arguments)
                    }
                    records.account(for: value, of: callName)
                    return value
                }
            }
        }
    }

    // MARK: - The end of the snippet code

    /// The flat global that the wrapper of ``wrappingSnippet(_:after:)``
    /// calls when the snippet code ends.
    ///
    /// `__`-prefixed for the reason of ``searchToolsHostName``. The wrapper
    /// keeps the function in a local constant and deletes the global before
    /// the snippet code runs, so the global surface of the sandbox does not
    /// change (`HardeningTests` enumerates that set).
    static let snippetEndHostName = "__snippetEnded"

    /// The local constant that holds ``snippetEndHostName`` while the snippet
    /// code runs.
    private static let snippetEndLocalName = "__snippetEnd"

    /// The host function that records the end of the snippet code through
    /// `inFlight`: it sets the mark of this run, and each inner call still in
    /// flight begins its lease (see ``InFlightInnerCalls/markSnippetEnded()``).
    ///
    /// - Parameter inFlight: the inner calls of this run.
    /// - Returns: the host function, named ``snippetEndHostName``.
    private static func makeSnippetEndHostFunction(marking inFlight: InFlightInnerCalls) -> HostFunction {
        HostFunction(name: snippetEndHostName) { _ in
            inFlight.markSnippetEnded()
            return .null
        }
    }

    /// The source that the interpreter runs for `code`: the preamble, then
    /// `code` inside an async function whose end calls
    /// ``snippetEndHostName``.
    ///
    /// The end of that function is the end of the snippet code: it returned
    /// a value or threw. A `tools.*` call that ends after that moment is a
    /// call that the snippet did not await (see ``SnippetEndMark``). The
    /// value and the error of the function pass through unchanged, so the
    /// interpreter reads the same outcome as from `code` alone.
    ///
    /// The wrapper opens on the first line of `code` and closes on a line of
    /// its own after the last line, so each line of `code` keeps its number.
    ///
    /// - Parameters:
    ///   - code: the snippet source of the model.
    ///   - preamble: the preamble of the bundle of this run.
    /// - Returns: the source to run.
    static func wrappingSnippet(_ code: String, after preamble: String) -> String {
        let opening =
            "const \(snippetEndLocalName) = \(snippetEndHostName); delete globalThis.\(snippetEndHostName); "
            + pythonLiteralLocals + "return (async () => {"
        let closing = "})().finally(() => { \(snippetEndLocalName)(); });"
        return "\(preamble)\n\(opening)\(code)\n\(closing)"
    }

    /// `repr` and `str` of Python, for a snippet that builds a Python script (default24b django__django-14999:
    /// `"REPO = " + repr(repo)` gave "Can't find variable: repr"): `repr` gives a Python literal (a string as
    /// `JSON.stringify` writes it, `True`, `False`, `None`, a list, a dict), and `str` gives a string itself and the
    /// `repr` of any other value. They are locals of the wrapper, not globals of the sandbox, so a `repr` or `str`
    /// that the snippet declares wins, and the globals of the sandbox stay as its documents list them.
    static let pythonLiteralLocals =
        "let repr = (x) => x === null || x === undefined ? \"None\" : x === true ? \"True\" : x === false ? \"False\" "
        + ": typeof x === \"number\" ? (Number.isFinite(x) ? String(x) : Number.isNaN(x) ? \"float('nan')\" "
        + ": x > 0 ? \"float('inf')\" : \"-float('inf')\") : typeof x === \"string\" ? JSON.stringify(x) "
        + ": Array.isArray(x) ? \"[\" + x.map((v) => repr(v)).join(\", \") + \"]\" "
        + ": typeof x === \"object\" ? \"{\" + Object.entries(x).map(([k, v]) => JSON.stringify(k) + \": \" + repr(v))"
        + ".join(\", \") + \"}\" : String(x); "
        + "let str = (x) => typeof x === \"string\" ? x : repr(x); "

    /// The line of `code` that `line` of ``wrappingSnippet(_:after:)`` is, or
    /// `nil` when `line` is in the preamble or the closing line, which the
    /// model never wrote: a line left out is better than one that does not
    /// exist in its code (bench24-1023b: "(line 116)" for a 4-line snippet).
    ///
    /// - Parameters:
    ///   - line: the 1-based line of the wrapped source, or `nil`.
    ///   - code: the snippet source of the model.
    ///   - preamble: the preamble the snippet was wrapped after.
    /// - Returns: the 1-based line of `code`, or `nil`.
    static func snippetLine(ofWrappedLine line: Int?, code: String, preamble: String) -> Int? {
        guard let line else { return nil }
        let preambleLines = preamble.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        let codeLines = code.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        let mapped = line - preambleLines
        return (1...codeLines).contains(mapped) ? mapped : nil
    }

    /// The corrective that a snippet gets for a call of `tools.runCode`: the
    /// decision of the user (2026-12-07), "No nesting". A snippet does the
    /// whole work itself, thus no depth of a nesting needs a limit.
    static let nestedRunCodeRefusal =
        "A snippet cannot call tools.runCode. Write the whole work in this one snippet, "
        + "and call the tools.* functions directly."

    /// The error of a call of `tools.runCode` in a snippet.
    ///
    /// `JSCInterpreter.install` turns a thrown Swift error into a JS exception
    /// the renderer then hands back as a repairable error, so its text is
    /// written as the repair instruction the model reads.
    struct NestedRunCodeRefused: Error, CustomStringConvertible {
        /// The repair instruction handed back to the model.
        var description: String { MultiTool.nestedRunCodeRefusal }
    }

    /// The binding of `tools.runCode` in a snippet: it refuses each call, runs
    /// nothing, and goes into no record of the run.
    ///
    /// The path stays bound, thus the model gets the corrective, and not the
    /// hint of a path that does not exist.
    ///
    /// - Returns: The binding.
    private static func makeRunCodeRefusal() -> AsyncHostFunction {
        AsyncHostFunction(name: runCodeHostName) { _ in
            throw NestedRunCodeRefused()
        }
    }

    /// The field ``searchToolsPath`` reads its query from.
    static let searchToolsTaskField = "task"

    /// Wraps a bare scalar argument into the single-field object a `Tool`'s
    /// `@Generable` arguments decode from.
    ///
    /// The generated signatures take an object, so `tools.name({ … })` is the
    /// documented call. A model that reads `searchTools(task)` in prose writes
    /// `tools.searchTools("…")` instead, which is the same intent — task
    /// `bwk7knm` chose to accept it rather than correct it. An argument list
    /// that is already an object, or is empty, is handed through unchanged;
    /// `field` names the single field a bare scalar stands for.
    private static func widenedToObject(
        _ arguments: [InterpreterValue], field: String
    ) -> [InterpreterValue] {
        guard let first = arguments.first else { return arguments }
        switch first {
        case .object:
            return arguments
        default:
            return [.object([field: first])] + arguments.dropFirst()
        }
    }

    /// Builds the JS preamble that assigns every registry entry's
    /// positionally-named host function into its real `tools.<name>` /
    /// `tools.<group>.<name>` position, prepended ahead of the user's
    /// snippet.
    ///
    /// Splices `entry.path`/`entry.group`/`entry.descriptor.name` bare into
    /// generated JS — safe because every one of them is already validated
    /// as a legal TypeScript (and so legal JS) identifier before an `Entry`
    /// is ever constructed: a group name by `MultiTool.Builder.build()`
    /// (`isLegalTSIdentifier`), a tool's own `name` by `ToolAPIRenderer
    /// .render` (which throws otherwise) — the same invariant
    /// `APISurface.Entry.block`'s own documentation relies on for its `//
    /// tools.<path>` banner comment.
    ///
    /// An entry with no matching `registry.tools[path]` is skipped entirely,
    /// exactly like `makeLiveTools`'s own `guard`. The two must agree: a
    /// skipped entry here has no host function for `makeLiveTools` to name,
    /// so emitting `tools.<path> = __toolN;` regardless would reference an
    /// *undeclared* JS identifier — a `ReferenceError`, since that global was
    /// never installed. Skipping the assignment instead leaves `tools.<path>`
    /// never set, so reading it evaluates to `undefined` like any other
    /// absent property.
    ///
    /// - Parameters:
    ///   - registry: the catalog + live tool instances to build glue for.
    ///   - bindsSearchTools: whether to bind ``searchToolsPath``. `false` when
    ///     this registry mounts no discovery tool, so the path is absent
    ///     rather than bound to a host function that was never installed.
    /// - Returns: the JS preamble, one `tools.*` assignment per entry with a
    ///   live tool, preceded by `globalThis.tools = {};`, by the void
    ///   re-binding of every name in `voidGlobalNames`, and by the sibling
    ///   paths this tool binds itself.
    ///
    /// Internal, not `private`: `RegistryBundle.init` builds the preamble.
    static func makePreamble(for registry: Registry, bindsSearchTools: Bool) -> String {
        // `globalThis.tools = {}` (not `var tools = {}`) so `tools` is a
        // genuine `globalThis` property — like `console`/`help`/`docs`,
        // installed directly via `context.setObject` — rather than a
        // variable merely local to the wrapping IIFE `evaluate` runs every
        // snippet inside (see `JSCInterpreter.evaluate`'s `wrapped` string).
        // A plain `var tools` would still be lexically reachable from the
        // snippet itself (same function scope), but wouldn't actually be
        // one of the sandbox's *global* bindings the README's "Injected
        // globals" list and `HardeningTests`'s runtime enumeration
        // (`Object.getOwnPropertyNames(globalThis)`) document it as.
        // `notify()`/`progress()` are void (eventplan.md's one-rule
        // contract), so their call expression must evaluate to `undefined` —
        // and `InterpreterValue`, the seam their `HostFunction` results cross,
        // has no `undefined` case to return. Each installed native global is
        // therefore captured and replaced, in place, by a JS wrapper that
        // calls it and returns nothing: the same "the seam cannot carry this
        // shape, so build it in JS" move `tools.*` itself makes. Emitted on
        // one line so the preamble costs the snippet's reported line numbers
        // as little as possible.
        var lines = [
            "globalThis.tools = {};",
            voidGlobalNames
                .map { "globalThis.\($0) = (function (send) { return function (detail) { send(detail); }; })(globalThis.\($0));" }
                .joined(separator: " "),
        ]
        // Emitted before the registry's own entries, so a host that mounts a
        // tool of the same name binds over ours rather than being shadowed.
        if bindsSearchTools {
            lines += siblingBindingLines(path: searchToolsPath, hostName: searchToolsHostName)
        }
        lines += siblingBindingLines(path: runCodePath, hostName: runCodeHostName)
        lines += graphQLBindingLines()
        // Before the verbs, which keep the function of each root-level tool as their group.
        let rootToolGroups = rootToolGroupsLine(for: registry)
        if !rootToolGroups.isEmpty { lines.append(rootToolGroups) }
        for (index, entry) in registry.surface.entries.enumerated() {
            guard registry.tools[entry.path] != nil else { continue }
            let hostName = hostFunctionName(registryToolHostPrefix, at: index)
            if let group = entry.group {
                lines.append("tools.\(group) = tools.\(group) || {};")
                lines.append("tools.\(group).\(entry.descriptor.name) = \(hostName);")
            } else {
                lines.append("tools.\(entry.path) = \(hostName);")
            }
        }
        // Last, because it wraps the bindings above (see
        // `MultiTool+ForgivingBindings.swift`).
        lines.append(forgivingBindingsLine(for: registry))
        return lines.joined(separator: "\n")
    }

    /// The `tools.*` path — and the host-function name behind it — a snippet
    /// reaches the mounted discovery tool by.
    ///
    /// The model reached for this path unprompted and got an invented-path
    /// error, and the answer lost a whole submission (task `bwk7knm`). It is a real binding now.
    /// Named the same on both sides so the preamble reads as the identity it
    /// is. Nothing reserves the name: a registry that mounts its own tool
    /// called `searchTools` binds over this one, because the preamble emits
    /// the siblings before the registry's own entries and a host's tools
    /// should never be shadowed by ours.
    static let searchToolsPath = "searchTools"

    /// The flat global ``searchToolsPath``'s binding installs under.
    ///
    /// `__`-prefixed like every registry tool's `__tool<N>`, for the same
    /// reason: the preamble moves it into `tools.*` and the flat name is not
    /// part of the sandbox's documented global surface (`HardeningTests`
    /// enumerates that set and pins it against README).
    static let searchToolsHostName = "__searchTools"

    /// The `tools.*` path of `runCode` in a snippet. Its binding refuses each
    /// call (see ``makeRunCodeRefusal()``).
    static let runCodePath = "runCode"

    /// The flat global ``runCodePath``'s binding installs under.
    ///
    /// `__`-prefixed for the same reason as ``searchToolsHostName``.
    static let runCodeHostName = "__runCode"

    /// The preamble lines that move one sibling host function into its
    /// `tools.*` path.
    ///
    /// The flat `__`-prefixed name is how the interpreter installs a host
    /// function, not part of the sandbox's surface, so it is unbound once the
    /// path holds it: leaving it would add a global the README's "Injected
    /// globals" list does not name, which `HardeningTests` enumerates and pins.
    ///
    /// - Returns: the assignment and the delete, in that order.
    private static func siblingBindingLines(path: String, hostName: String) -> [String] {
        [
            "tools.\(path) = \(hostName);",
            "delete globalThis.\(hostName);",
        ]
    }

    /// The `tools.*` paths this tool binds itself, beyond the registry's own
    /// entries.
    ///
    /// `UnknownToolHint` unions these with the catalog before deciding a path
    /// is invented: they are real bindings, so a snippet that calls one must
    /// not be told it does not exist.
    static let siblingToolPaths: Set<String> = [searchToolsPath, runCodePath, graphQLPath]

    // MARK: - The async host-function bridge (eventplan.md "Async JavaScript")

    /// Bridges one `tools.<name>(...)` call into the wrapped tool's real
    /// `async` `call(arguments:)`.
    ///
    /// The call runs in a `tools.dispatch` span, with its enter record (see
    /// ``MultitoolTelemetry/SpanName/toolsDispatch``). This is the one path
    /// of each `tools.*` call of a snippet, for both mounts. The span is a
    /// child of the `runCode` span because `makeAsyncHostFunctions` binds the
    /// telemetry scope of the `runCode` call around this call.
    ///
    /// No blocking bridge, no semaphore: this is an `AsyncHostFunction`
    /// body, which `JSCInterpreter.install(asyncHostFunction:into:registry:)`
    /// already runs in its own Swift `Task` — installed as a JS function
    /// that returns a `Promise`, resolved or rejected once that `Task`
    /// completes (see `AsyncHostFunction`'s documentation for the full
    /// promise-pump mechanics). `Promise.all` over several `tools.*` calls
    /// therefore starts their backing `Task`s concurrently, and
    /// `Interpreter.run`'s settle-before-return guarantee still applies at
    /// the snippet boundary regardless of whether the snippet itself awaits
    /// this call.
    ///
    /// That `Task` lands outside every task tree, so the session behind the
    /// call arrives as `binding` — a value captured back in
    /// `call(arguments:)` — never as an inherited ambient context. `binding`
    /// also selects the mount: through the background engine in
    /// run-to-completion mode when a session bound one, natively when none did
    /// (see `ToolInvoker`'s "The two mounts").
    ///
    /// - Parameters:
    ///   - tool: the wrapped tool this call dispatches to.
    ///   - arguments: the JS call's arguments, already converted to
    ///     `InterpreterValue` by `JSCInterpreter`. A well-formed call always
    ///     supplies exactly one JS object — `tools.name({ … })`, object and
    ///     named parameters, always. A missing or non-object first argument
    ///     is treated as `{}` and surfaces as an ordinary
    ///     `ArgumentMarshalerError`/`ToolInvokerError` below, never a crash.
    ///   - binding: the enclosing `runCode` invocation's captured session
    ///     binding, or `nil` when it has none.
    ///   - journalOp: the `"verb noun"` string this call's run journals as its
    ///     `op`, or `nil` for a tool registered under no noun.
    ///   - path: the path of the call in the snippet, for the text of an error.
    ///   - gate: the check of the host before the tool runs, or `nil` for no
    ///     check (card ^drzap7y).
    ///   - logger: the logger of the run, made in the task of the `runCode`
    ///     call. This call runs in a task that the interpreter starts on its
    ///     own thread, which has no task-local value of that call.
    /// - Returns: the tool's rendered `Output`, JS-ready.
    /// - Throws: `ArgumentMarshalerError` if `arguments` can't be marshaled
    ///   into the tool's `Arguments` shape (or its `Output` can't be
    ///   rendered back out); `ToolInvokerError` if pre-call validation
    ///   fails; otherwise whatever `tool.call(arguments:)` itself throws,
    ///   unchanged. Every case becomes the returned promise's rejection
    ///   reason, carrying the message unchanged, by
    ///   `JSCInterpreter.install(asyncHostFunction:into:registry:)`, which
    ///   `ResultRenderer` in turn renders as a repairable error.
    private static func invokeAsync(
        tool: any Tool,
        arguments: [InterpreterValue],
        binding: RunBinding?,
        journalOp: String? = nil,
        path: String? = nil,
        gate: InnerCallGate?,
        logger: Logging.Logger
    ) async throws -> InterpreterValue {
        // The completion token is the one of the outer `runCode` run, when a
        // session bound one.
        let attributes = MultitoolTelemetry.journalAttributes(of: journalOp)
            .merging([.toolName: tool.name, .completionToken: binding?.context.completionToken]) { $1 }
        return try await MultitoolTelemetry.traced(.toolsDispatch, attributes: attributes) { _ in
            let start = ContinuousClock.now
            let toolName = MultitoolTelemetry.toolNameMetadata(tool.name)
            logger.log(.toolInvocationStarted, level: .debug, metadata: toolName)
            do {
                let value = try await performInvocation(
                    tool: tool, arguments: arguments, binding: binding, journalOp: journalOp, path: path, gate: gate)
                logger.log(
                    .toolInvocationFinished, level: .debug,
                    metadata: toolName.merging(MultitoolTelemetry.durationMetadata(since: start)) { $1 })
                return value
            } catch let denied as InnerCallDenied {
                // A denial is not a failure of the tool. The gate wrote the one record of its denial.
                throw denied
            } catch {
                logInvocationFailure(tool: tool, error: error, to: logger)
                throw error
            }
        }
    }

    /// Records one imagined `tools.*` path a snippet reached for, so a host
    /// can mine its own log for the names its model expects.
    ///
    /// **Why this is logged at all.** An imagined name is free evidence about
    /// the catalog: it is the model saying what it thought the tool should be
    /// called. Accumulated across real sessions, those guesses rank the
    /// synonyms a host's naming, or an alias table, should cover. Nothing
    /// else on this route records them — the hint is rendered into the
    /// model's error text and discarded.
    ///
    /// **Why `.notice`.** The corpus has to survive an ordinary host run to
    /// be worth mining. A host usually drops `.debug` and `.info` records.
    /// `.notice` is the lowest level that a host usually keeps. Not
    /// `.warning` or `.error`: the records at those levels in this file report
    /// a failure that a host must act on, and an imagined name is not one.
    ///
    /// **No content.** Each value is a name or a fixed word, and carries no
    /// user data: `imaginedPath` is a name the model made up,
    /// `suggestedPaths` are the host's own tool names, and the tier is one of
    /// four fixed words. The message is constant, and
    /// `UnknownToolHint.Resolution.logMetadata` holds exactly those three
    /// values. Nothing from the arguments of a snippet, the output of a tool,
    /// or the prompt of the user is in the record.
    private static func logImaginedTool(_ resolution: UnknownToolHint.Resolution) {
        MultitoolTelemetry.logger.log(.imaginedTool, level: .notice, metadata: resolution.logMetadata)
    }

    /// Logs one `tools.*` invocation's failure, distinguishing a pre-call
    /// **validation failure** — `ToolInvokerError`/`ArgumentMarshalerError`,
    /// logged at `.warning`, because the snippet's call was malformed and not
    /// the tool itself — from any other failure, which is the tool's own
    /// thrown error and is logged at `.error`.
    ///
    /// The record carries the name of the tool and the type and code of the
    /// error, and never the text of the error: a validation message can hold
    /// an argument value, and the error of a tool can hold its input or its
    /// output.
    ///
    /// - Parameters:
    ///   - tool: the tool whose call failed.
    ///   - error: what the call threw.
    ///   - logger: the logger of the run — see `invokeAsync`.
    private static func logInvocationFailure(tool: any Tool, error: Error, to logger: Logging.Logger) {
        let metadata = MultitoolTelemetry.toolNameMetadata(tool.name)
            .merging(MultitoolTelemetry.errorMetadata(of: error)) { $1 }
        switch error {
        case is ToolInvokerError:
            logger.log(.toolArgumentValidationFailed, level: .warning, metadata: metadata)
        case is ArgumentMarshalerError:
            logger.log(.toolArgumentMarshalingFailed, level: .warning, metadata: metadata)
        default:
            logger.log(.toolInvocationFailed, level: .error, metadata: metadata)
        }
    }

    /// The field of an object result that holds the notes of `ToolInvoker`:
    /// which argument values were read as another value.
    static let notesField = "notes"

    /// The actual marshal → validate → call → render pipeline `invokeAsync`
    /// wraps with start and end logging. `binding` selects `ToolInvoker`'s
    /// mount. See `invokeAsync` for every parameter, the return value, and
    /// the failures this can throw.
    private static func performInvocation(
        tool: any Tool,
        arguments: [InterpreterValue],
        binding: RunBinding?,
        journalOp: String? = nil,
        path: String? = nil,
        gate: InnerCallGate?
    ) async throws -> InterpreterValue {
        var argumentObject = arguments.first ?? .object([:])
        // `tools.files.read("tox.ini")`: a single string is the main argument
        // of the verb (SWE-bench run bench24-1023b, `tools.ls(".")`), and an
        // object after it holds the other arguments
        // (django__django-14534: `read("…", { offset: 670, limit: 70 })`).
        let mainField = ToolInvoker.mainArgumentName(of: tool)
        // `tools.files.write(path, content)` (noturn24 django__django-14730):
        // two or more values before any object fill the arguments in their
        // declared order, and an object after them holds the rest.
        let positional = Array(arguments.prefix { if case .object = $0 { false } else { true } })
        if positional.count > 1, let names = ToolInvoker.positionalArgumentNames(of: tool, for: positional) {
            var merged: [String: InterpreterValue] = [:]
            if arguments.count > positional.count, case .object(let options) = arguments[positional.count] {
                merged = options
            }
            for (name, value) in zip(names, positional) where merged[name] == nil { merged[name] = value }
            argumentObject = .object(merged)
        } else if case .string = argumentObject, let mainField {
            var merged: [String: InterpreterValue] = [:]
            if arguments.count > 1, case .object(let options) = arguments[1] { merged = options }
            if merged[mainField] == nil { merged[mainField] = argumentObject }
            argumentObject = .object(merged)
        }
        let content: GeneratedContent
        do {
            content = try ArgumentMarshaler.marshalArguments(argumentObject)
        } catch let error as ArgumentMarshalerError where error.kind == .argumentsNotAnObject {
            // The message names the real verb and its object form, never
            // `tools.name`, which the unknown-tool hint read as a path.
            throw ArgumentMarshalerError(
                kind: error.kind,
                message: error.message.replacingOccurrences(
                    of: ArgumentMarshaler.notAnObjectExample,
                    with: "`tools.\(path ?? tool.name)({ \(mainField ?? "…"): … })`"))
        }
        let beforeCall = { @Sendable (content: GeneratedContent) async throws -> Void in
            try await gate?.pass(tool, arguments: content, argumentsJSON: content.jsonString)
        }
        let invoke: @Sendable () async throws -> (value: InterpreterValue, notes: [String]) = {
            let (output, notes) = try await ToolInvoker.invokeNoting(
                tool, content: content, binding: binding, journalOp: journalOp, beforeCall: beforeCall)
            return (try await SnippetOutput.value(of: output, from: tool), notes)
        }
        let (value, notes) = try await invoke()
        // `kind: "class"` read as `"type"`: the result says so in `notes`.
        guard !notes.isEmpty, case .object(var fields) = value else { return value }
        var all: [InterpreterValue] = []
        if case .array(let existing)? = fields[Self.notesField] { all = existing }
        fields[Self.notesField] = .array(all + notes.map { .string($0) })
        return .object(fields)
    }

    // MARK: - help()/docs() globals (plan.md M7)
    //
    // Two more `HostFunction`s, installed as flat globals alongside
    // `tools.*` — the surface-reading half of the fixed, enumerable global
    // set a snippet can reach (plan.md: "These are the only extra globals;
    // the deny-by-default sandbox is otherwise unchanged."). The other half
    // is the six ambient globals of eventplan.md § "The sandbox globals" —
    // see `MultiTool+SandboxGlobals.swift`; `HardeningTests` pins the whole
    // set against the README's own list. Both read from the very same
    // `registry.surface`/`Entry` data the registry-backed selection tier's
    // instruction prefix and `searchTools` are built from (M2.5/M6) — plan.md's
    // "one generator, one source of truth, never drifting" — so
    // `help()`/`docs()` can never describe a tool differently than
    // discovery does.
    //
    // Neither return value is ever spliced into generated JS *source* the
    // way `makePreamble`'s `tools.<path> = __toolN;` assignments are — a
    // plain Swift `String`/`[String]` crosses back into the sandbox as an
    // ordinary `InterpreterValue`, which `JSCInterpreter` round-trips
    // through `JSON.parse`/`JSON.stringify` (see `Interpreter.swift`) as JS
    // *data*, not source text. So unlike `ToolAPIRenderer`'s splice sites
    // (which build literal `declare function …` source and must guard
    // schema-derived text against breaking out of a comment or string
    // literal), nothing here needs escaping: a schema-derived tool name
    // containing a quote or newline just becomes a JS string value like any
    // other, safe by construction.

    /// The name of the global that lists the paths of the catalog.
    ///
    /// Named here because the globals page does not declare `help`, and a
    /// test that compares the installed globals with the page drops it by
    /// this name.
    static let helpGlobalName = "help"

    /// The name of the global that gives the documentation of one name.
    ///
    /// Named for the same reason as ``helpGlobalName``.
    static let docsGlobalName = "docs"

    /// Builds the `help()` and `docs(name)` host functions — the two
    /// surface-reading globals `MultiTool` installs beyond `tools.*` itself.
    ///
    /// Synchronous, and installed *inside* the sandbox, so a snippet can
    /// confirm the surface and keep going in the same call. Every recorded
    /// plan-and-stop happens at the `searchTools` → `runCode` submission boundary,
    /// and this path removes the boundary.
    ///
    /// Built for each `runCode` invocation, over the registry that the
    /// invocation read.
    ///
    /// - Parameter registry: the catalog that `help()` lists and `docs()` reads.
    /// - Returns: the host functions named `"help"` and `"docs"`.
    static func makeHelpDocsHostFunctions(for registry: Registry) -> [HostFunction] {
        [
            HostFunction(name: helpGlobalName) { _ in
                .array(registry.surface.entries.map { .string($0.path) })
            },
            HostFunction(name: docsGlobalName) { arguments in
                .string(
                    renderDocs(
                        for: arguments.first, in: registry.surface, hasDiscovery: registry.supportsSearchTools))
            },
        ]
    }

    /// Renders `docs(name)`'s result: the exact `APISurface.Entry.block` for
    /// the entry whose `path` matches `name`, reused rather than re-rendered.
    ///
    /// When `name` matches no entry, a name with one part gets an error that
    /// names the closest known names. A dotted name whose first part is no
    /// group of the session gets the general answer of
    /// `UnknownToolHint.generalAnswer(hasDiscovery:)`. An argument that is not
    /// a string gets a usage error. No case is a crash.
    ///
    /// - Parameters:
    ///   - argument: the argument of the `docs()` call.
    ///   - surface: the catalog the entries are read from.
    ///   - hasDiscovery: tells if the session has `searchTools`, for the general answer of a name
    ///     that is no tool.
    /// - Returns: the documentation, or an error text.
    private static func renderDocs(
        for argument: InterpreterValue?, in surface: APISurface, hasDiscovery: Bool
    ) -> String {
        // `tools.docs()` (noturn24): no name is the globals page and every
        // path, the same lists `docs("globals")` and `help()` give.
        if argument == nil || argument == .null {
            let globals = sandboxGlobalsDocumentation(for: sandboxGlobalsDocsTopic) ?? ""
            let paths = surface.entries.map { "tools.\($0.path)" }.joined(separator: "\n")
            return globals + "\n\nEvery tool, by path (docs(\"<group>\") gives one group's functions):\n" + paths
        }
        guard case .string(let given) = argument else {
            return "docs(name) requires a string tool name, e.g. docs(\"getWeather\")."
        }
        let name = given.hasPrefix("tools.") ? String(given.dropFirst("tools.".count)) : given
        if let entry = surface.entries.first(where: { $0.path == name }) {
            return entry.block
        }
        if let entry = synonymEntry(of: name, in: surface) {
            return entry.block
        }
        // `tools.docs("files")` (noturn24 django__django-14730): a group
        // name gives the docs of each function of the group.
        let group = surface.entries.filter { $0.path.hasPrefix(name + ".") }
        if !group.isEmpty {
            return group.map(\.block).joined(separator: "\n\n")
        }
        // After the catalog, never before it: a wrapped tool actually named
        // `globals` keeps its own block, and the ambient page is what `name`
        // resolves to only when no entry claimed it.
        if let globals = sandboxGlobalsDocumentation(for: name) {
            return globals
        }

        let knownPaths = surface.entries.map(\.path)
        // A dotted name whose noun (its first part) is no group of the session is no tool, for
        // example an old noun: it gets the general answer, with no near names. A name with one
        // part can be a wrong spelling of a tool, so it keeps its near names.
        let parts = name.split(separator: ".", maxSplits: 1)
        let isUnknownNoun = parts.count > 1 && !UnknownToolHint.isGroup(String(parts[0]), in: surface)
        let suggestions = isUnknownNoun ? [] : nearestMatches(to: name, among: knownPaths)
        guard !suggestions.isEmpty else {
            return "Unknown tool \"\(name)\". \(UnknownToolHint.generalAnswer(hasDiscovery: hasDiscovery))"
        }
        let rest = UnknownToolHint.restLine(
            hiding: knownPaths.count - suggestions.count, inGroup: nil, hasDiscovery: hasDiscovery)
        return "Unknown tool \"\(name)\". Did you mean: \(suggestions.joined(separator: ", "))?"
            + (rest.map { " \($0)" } ?? "")
    }

    /// The entry that `name` calls through a bound row of ``VerbSynonyms``:
    /// `docs()` documents each name that a snippet can call in its group.
    ///
    /// - Parameters:
    ///   - name: the dotted path that `docs()` got.
    ///   - surface: the catalog to read.
    /// - Returns: the entry, or `nil` when `name` has no group, or no bound
    ///   row of its group holds its verb.
    private static func synonymEntry(of name: String, in surface: APISurface) -> APISurface.Entry? {
        guard let separator = name.lastIndex(of: ".") else {
            return nil
        }
        let paths = VerbSynonyms.rows(for: String(name[name.index(after: separator)...]))
            .filter { row in row.binds && row.path.hasPrefix(name[...separator]) }
            .map(\.path)
        return surface.entries.first { paths.contains($0.path) }
    }

    /// The closest known tool paths to `name`, ranked by Levenshtein edit
    /// distance — a deliberately simple fuzzy match, good enough to point a
    /// model at the right function after a typo'd `docs()` call.
    ///
    /// - Parameters:
    ///   - name: the (unknown) name `docs()` was called with.
    ///   - candidates: every known tool path to compare against.
    /// - Returns: one page of Extras `ListPaging.defaultSize` candidates at
    ///   most, nearest first: the rule of the user that each list gives pages
    ///   of that size (card 01M988B2M8R3ZCWRV2Z9W21DQJ). The caller says how
    ///   many it does not show. `sorted`'s guaranteed stability keeps ties in
    ///   `candidates`' original (catalog) order.
    private static func nearestMatches(to name: String, among candidates: [String]) -> [String] {
        candidates
            .map { ($0, levenshteinDistance($0, name)) }
            .sorted { $0.1 < $1.1 }
            .prefix(ListPaging.defaultSize)
            .map(\.0)
    }

    /// The Levenshtein (edit) distance between `lhs` and `rhs`: the minimum
    /// number of single-character insertions, deletions, or substitutions
    /// to turn one into the other. Used only to rank `docs(name)`'s
    /// near-match suggestions — not exposed beyond
    /// `nearestMatches(to:among:)`.
    ///
    /// A standard two-row dynamic-programming implementation. It operates
    /// over `Character`s — extended grapheme clusters — rather than raw
    /// UTF-8/UTF-16 units, matching this package's established posture toward
    /// user- and schema-derived text.
    ///
    /// Two rows rather than the textbook's full
    /// `(a.count + 1) x (b.count + 1)` matrix, because row `i` only ever
    /// reads from row `i-1` and itself. That trades `O(a.count * b.count)`
    /// space for `O(b.count)`, at no cost to the `O(a.count * b.count)` time,
    /// and the only ingredient `nearestMatches` needs is the final
    /// `previousRow[b.count]`.
    private static func levenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }

        var previousRow = Array(0...b.count)
        var currentRow = [Int](repeating: 0, count: b.count + 1)

        for i in 1...a.count {
            currentRow[0] = i
            for j in 1...b.count {
                let substitutionCost = a[i - 1] == b[j - 1] ? 0 : 1
                currentRow[j] = Swift.min(
                    previousRow[j] + 1, // deletion
                    currentRow[j - 1] + 1, // insertion
                    previousRow[j - 1] + substitutionCost // substitution
                )
            }
            previousRow = currentRow
        }
        return previousRow[b.count]
    }
}
