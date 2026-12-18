import Foundation
import FoundationModels
import FoundationModelsExtras

/// A failure raised by `MultiTool.Builder.build()`.
///
/// Never raised by `addTool`/`addTools`/`addGroup`/`register`/
/// `withCapability`, which only record what was added. Every validation —
/// group-name and noun legality, name collisions, and each tool's own
/// completeness contract through `ToolAPIRenderer` — occurs one time, at
/// `build()`. That is why the fluent chain needs `try` only on its final
/// call.
///
/// `withShell(storeDirectory:outputChunkStream:defaultWorkingDirectory:)`
/// and `withMCP(servers:)` are the two registration methods that throw, and
/// neither throws THIS error: the first prepares the store of the shell on
/// disk, and the second waits for each server to be ready, which is resource
/// acquisition rather than validation. The single leading `try` of the chain
/// covers both.
public struct MultiToolBuilderError: Error, Sendable, Equatable, CustomStringConvertible {
    /// What kind of build-time failure this was.
    public enum Kind: Sendable, Equatable {
        /// Two tools would render at the same top-level snippet call
        /// path: two standalone tools sharing a `name`, two tools in the
        /// same group sharing a `name`, or a standalone tool's `name`
        /// matching a group's name outright. Duplicates *across different
        /// groups* are fine — their fully-qualified paths differ — so this
        /// is never raised for those.
        case duplicateName

        /// A group name passed to `addGroup(named:_:)` — or a noun passed
        /// to `register(noun:tool:)`, which is the same segment under the
        /// other name — isn't a legal TypeScript identifier. The name of a
        /// GraphQL catalog group (`Capability.graphQLGroups`) is also a
        /// `tools.<noun>` name, so it passes the same check.
        /// Schema/user-derived text is never
        /// spliced into a generated `tools.<group>.<name>` namespace
        /// without this check — the same posture `ToolAPIRenderer` takes
        /// toward a tool's own `name`.
        case illegalGroupName

        /// A noun a capability owns was registered a second time. Nouns are
        /// unique, and registration rejects a duplicate noun.
        ///
        /// `withCapability(_:)` claims the whole `tools.<noun>` namespace, so
        /// three shapes raise this: a second capability that claims the same
        /// noun, a tool that `addGroup(named:_:)` or `register(noun:tool:)`
        /// puts under that noun, and a standalone tool whose flat
        /// `tools.<name>` entry wears the noun.
        ///
        /// Distinct from `duplicateName`, which reports two tools that would
        /// render at one path. This case reports ownership, so it is raised
        /// even when every path differs: `tools.demo.first` and
        /// `tools.demo.second` collide nowhere, and a second owner of `demo`
        /// is the failure all the same. But `buildRegistry()` examines the
        /// paths first: when a verb of the second owner has the name of a
        /// verb already under the noun, the failure is `duplicateName`, and
        /// not this case. A second identical capability is that failure.
        case duplicateNoun

        /// A capability was registered that cannot work in the tool mode of
        /// the builder. The error names the noun of that capability.
        ///
        /// In ``ToolMode/sandboxed`` mode, `buildRegistry()` refuses each
        /// capability that starts a child process: a `ShellCapability`, and
        /// an `MCPCapability` whose server connected over a
        /// `StdioServerProcess`. A host that registers such a capability in
        /// `sandboxed` mode has a bug, so the builder gives a loud error, and
        /// does not skip the capability silently. Thus the model never sees
        /// a shell or a stdio MCP server in `sandboxed` mode.
        ///
        /// - Parameter mode: the tool mode in which the capability is not
        ///   available.
        case notAvailable(mode: ToolMode)

        /// Two GraphQL catalog groups of the capabilities
        /// (`Capability.graphQLGroups`) have one name. The error names the
        /// group, and its message names the two owners.
        ///
        /// A group is one field of the root `Query` and of the root
        /// `Mutation` of the one GraphQL namespace of the host, so its name
        /// must be unique. One package instance can give the same group two
        /// times, for example a sessions tool that is top level and also in
        /// the registry. When the two groups give the same endpoint
        /// instance, they are one group, and this error is not raised.
        case duplicateGroup

        /// The version of a GraphQL catalog group holds a text that
        /// `GraphQLCatalogGroup.isValidVersionPart(_:)` refuses: a `:` or a
        /// `,`. The version of the one endpoint joins the groups as
        /// `<name>:<version>` with commas, so such a version reads in two
        /// ways. The error names the group.
        case illegalGroupVersion

        /// A tool that `Builder.withDirectOnlyTool(_:)` recorded has no operation with tool exposure. A model
        /// reaches a direct-only tool with a direct call and nowhere else, so the tool would be mounted for no
        /// call. The error names the tool.
        case noModelOperation
    }

    /// What kind of failure this was.
    public let kind: Kind

    /// The offending tool or group name.
    public let name: String

    /// A human-readable description of the failure.
    public let message: String

    /// Creates a builder error.
    ///
    /// Explicit because a `public` struct's synthesized initializer is
    /// `internal` only, and this error crosses the
    /// `FoundationModelsMultitool` library product's boundary — a caller
    /// builds one to make a fixture in its own tests.
    public init(kind: Kind, name: String, message: String) {
        self.kind = kind
        self.name = name
        self.message = message
    }

    /// A human-readable description of the error, satisfying
    /// `CustomStringConvertible`.
    public var description: String { message }
}

extension MultiTool {
    /// Collects wrapped `Tool`s into a model-agnostic catalog and renders
    /// them, through `ToolAPIRenderer`, into an `APISurface`. It is a pure
    /// catalog, with no model wiring in it.
    ///
    /// ```swift
    /// let surface = try MultiTool.Builder(mode: .open)
    ///     .addTool(WeatherTool())                 // any FoundationModels.Tool
    ///     .addTool(thirdPartyToolFromSomePackage)
    ///     .addTools(myToolArray)
    ///     .addGroup(named: "github", githubTools)  // many Tools under one namespace
    ///     .withCapability(                         // one noun, its own Tools
    ///         FilesCapability(root: workspaceURL, folderWatch: .watcher(folderWatcher)))
    ///     .build()                                 // rendered APISurface; still model-agnostic
    /// ```
    ///
    /// A `final class` (not a `struct`): every registration method
    /// mutates this builder's recorded registrations in place and returns
    /// `self` so the fluent chain above type-checks with no intermediate
    /// `var builder = ...` — a `struct`'s `mutating` methods can't be called
    /// directly on the un-named temporary `MultiTool.Builder(mode: .open)` returns,
    /// only a reference type's in-place mutation supports this chained
    /// style.
    ///
    /// The builder records; ``MultiTool/RegistrySource`` renders. Every
    /// registration method records into ``registrySource``, and `build()` and
    /// `buildRegistry()` render that value. A host that must render again
    /// later — after a `tools/list_changed` re-list of an MCP server — keeps
    /// ``registrySource`` and calls its `rebuildRegistry()`, so the builder
    /// itself need not outlive the chain.
    public final class Builder {
        /// Every registration so far, in registration order — the value a
        /// session keeps after `build()`.
        private var source: MultiTool.RegistrySource

        /// The folder of the pages that the web capability of this builder
        /// downloads. The builder gives it to the web capability, which writes
        /// the pages, and adds its URL to the additional roots of the files
        /// capability, which reads them. The folder goes away with the
        /// session: when the builder and the capabilities that hold this
        /// object are gone.
        let webSessionFolder = WebSessionFolder()

        /// The servers ``withMCP(servers:)`` recorded, for the shutdown that
        /// follows the session sweep — see ``serverPool``.
        private let pool = MCPServerPool()

        /// Creates an empty builder in a tool mode.
        ///
        /// The host sets the mode one time, here. `buildRegistry()` and
        /// `rebuildRegistry()` apply it each time they render:
        ///
        /// - They call the shared check `ToolMode.validate(probe:)` of
        ///   FoundationModelsExtras first. Thus `open` mode in a process in
        ///   the App Sandbox fails at composition time, and not at the first
        ///   tool call.
        /// - In `sandboxed` mode, a shell capability, or an MCP server that
        ///   connected over a `StdioServerProcess`, makes them throw
        ///   ``MultiToolBuilderError/Kind/notAvailable(mode:)``. Files, git,
        ///   snapshots, web, environment, sessions, operation tools, and an
        ///   MCP server over HTTP or in memory register in both modes.
        ///
        /// - Parameters:
        ///   - mode: the tool mode of the registry. It has no default value,
        ///     so each host names its mode. `open` registers each capability.
        ///   - sandboxProbe: tells if the process is in the App Sandbox.
        ///     Defaults to `.live`, which reads the current process. A test
        ///     gives `.fixed(_:)`.
        public init(mode: ToolMode, sandboxProbe: SandboxProbe = .live) {
            source = MultiTool.RegistrySource(mode: mode, sandboxProbe: sandboxProbe)
            spawnObserver = nil
        }

        /// Creates an empty builder in a tool mode, with a spawn observer.
        ///
        /// This is an internal hook for the tests. The rules of
        /// ``init(mode:sandboxProbe:)`` apply.
        ///
        /// - Parameters:
        ///   - mode: the tool mode of the registry.
        ///   - sandboxProbe: tells if the process is in the App Sandbox.
        ///   - spawnObserver: the closure that each shell capability of this
        ///     builder calls before it spawns a child process — see
        ///     ``spawnObserver``.
        init(mode: ToolMode, sandboxProbe: SandboxProbe, spawnObserver: @escaping SpawnObserver) {
            source = MultiTool.RegistrySource(mode: mode, sandboxProbe: sandboxProbe)
            self.spawnObserver = spawnObserver
        }

        /// A closure that a capability calls before it spawns a child process.
        typealias SpawnObserver = @Sendable () -> Void

        /// The closure that each shell capability of this builder calls
        /// before it spawns a child process, or `nil` for none.
        ///
        /// This is an internal hook for the tests. It belongs to one builder,
        /// thus a test counts the spawns of its own registry. Other tests that
        /// start processes in parallel do not change that count.
        ///
        /// The builder does not make a `StdioServerProcess`, because the host
        /// makes it. Thus this observer does not see a stdio spawn. A test of
        /// a stdio server gives the process a private `ProcessRegistry`.
        let spawnObserver: SpawnObserver?

        /// The pool that holds every server ``withMCP(servers:)`` recorded.
        ///
        /// A host keeps this pool beside ``registrySource``, adds the
        /// `shutdownHandle` of each `StdioServerProcess` it spawned, through
        /// `MCPServerPool.add(process:)`, and calls
        /// `MCPServerPool.shutdownAll()` after the session sweep at session
        /// end. A builder that never called ``withMCP(servers:)`` holds an
        /// empty pool, whose `shutdownAll()` does nothing.
        public var serverPool: MCPServerPool { pool }

        /// The recorded registrations of this builder, as the `Sendable`
        /// value a session keeps after `build()`.
        ///
        /// It holds the recorded items, and nothing else. Its
        /// `rebuildRegistry()` reads the catalog of each MCP server again
        /// and renders a new `Registry`, so a host keeps this value and not
        /// the builder.
        public var registrySource: MultiTool.RegistrySource { source }

        /// Queues `tool` as a standalone tool, destined to render flat at
        /// `tools.<tool.name>`.
        ///
        /// Generic over `T: Tool`, and not `any Tool`, to capture the
        /// concrete type. A concrete `T` and an already-erased `any Tool`
        /// both work at this call site — Swift's implicit existential
        /// opening (SE-0352) binds `T` to the underlying concrete type
        /// either way — and the `any Tool` recorded is what a later
        /// `ToolInvoker.invoke` opens again to make the native call.
        ///
        /// - Parameter tool: the tool to add.
        @discardableResult
        public func addTool<T: Tool>(_ tool: T) -> Self {
            source.registrations.append(.standalone(tool))
            return self
        }

        /// Queues every tool in `tools` as a standalone tool, in order —
        /// equivalent to calling `addTool(_:)` once per element.
        @discardableResult
        public func addTools(_ tools: [any Tool]) -> Self {
            enqueue(tools) { addTool($0) }
        }

        /// Queues `tool` under the namespace `noun`, destined to render at
        /// `tools.<noun>.<tool.name>` — the registration primitive.
        ///
        /// The method supplies the noun, and nothing else. The tool supplies
        /// the verb, because `Tool.name` is the verb. Thus a `Tool` conformer
        /// that exists needs no change to register: the two segments of the
        /// path come from the two sides of this one call.
        ///
        /// `addGroup(named:_:)` comes through here, so both registrations
        /// make the same `tools.<noun>.<verb>` entry and obey the same
        /// validation at `buildRegistry()`. `withCapability(_:)` records the
        /// capability itself, so a rebuild can ask it for its current tools;
        /// its entries render under the same rule.
        ///
        /// - Parameters:
        ///   - noun: the namespace `tool` renders under. Must be a legal
        ///     TypeScript identifier; examined at `buildRegistry()`, and not
        ///     here — see ``MultiToolBuilderError`` for why no registration
        ///     method throws.
        ///   - tool: the tool to add under `noun`.
        @discardableResult
        public func register(noun: String, tool: any Tool) -> Self {
            source.registrations.append(.grouped(group: noun, tool: tool))
            return self
        }

        /// Queues every tool of `capability` under that capability's own
        /// noun, in order.
        ///
        /// A capability is only a noun plus its tools, so at render time this
        /// is only `register(noun:tool:)` applied one time for each tool.
        /// Built-in capabilities and user capabilities come through the same
        /// door.
        ///
        /// The method also CLAIMS the noun for that capability, which is
        /// where it parts from `addGroup(named:_:)`. A group name is a merge:
        /// two calls with one name put their tools in one namespace. A noun
        /// is owned: the capability holds the whole `tools.<noun>` namespace,
        /// and a second registration under it — another capability, an
        /// `addGroup(named:_:)` call, a `register(noun:tool:)` call, or a
        /// standalone tool of that name — is a failure at `buildRegistry()`.
        /// `buildRegistry()` examines the verb paths before the nouns. Thus
        /// when a verb of the second registration has the name of a verb
        /// already under the noun, the failure is `.duplicateName`, and it
        /// names that verb. Otherwise the failure is `.duplicateNoun`, also
        /// when every path differs.
        ///
        /// - Parameter capability: the capability to register.
        @discardableResult
        public func withCapability(_ capability: any Capability) -> Self {
            source.registrations.append(.capability(capability))
            return self
        }

        /// Adds a GraphQL catalog group that no tool of this package gives, to
        /// the one GraphQL namespace of the session.
        ///
        /// A host that holds a catalog of its own, for example the
        /// elicitations that its agents ask, gives the group here. The group
        /// then composes with the groups of the capabilities into the one
        /// schema of the endpoint `sah` and of the model tool `graphql`: the
        /// host runs a query, a mutation or a subscription of it through the
        /// composed endpoint, with the same rules as for each other group.
        ///
        /// - The group is one field of the root `Query` and of the root
        ///   `Mutation`. Its `name` must be a legal TypeScript identifier and
        ///   unique among all groups, those of the capabilities and those of
        ///   other calls of this method; `buildRegistry()` refuses a second
        ///   group of the name with `MultiToolBuilderError` of kind
        ///   `.duplicateGroup`, a name that is not legal with
        ///   `.illegalGroupName`, and a version of its endpoint that
        ///   `GraphQLCatalogGroup.isValidVersionPart(_:)` refuses with
        ///   `.illegalGroupVersion`. The same instance of one endpoint class
        ///   under one name is one group.
        /// - `buildRegistry()` calls `group.endpoint` one time with `nil`, to
        ///   read the version. Each call on the composed schema calls it again,
        ///   with the session of the call, or with `nil` for a call with no
        ///   session. The closure of the host gets only that session id.
        /// - The scope of the group decides what a call needs. A group of
        ///   scope `.server` has no session folder: `SESSION_REQUIRED` does
        ///   not apply to it, and a call with no session runs it. A group of
        ///   scope `.sessionFolder` needs a session, as the group of a
        ///   capability does.
        /// - Every session has the group: it is in the set of groups of the
        ///   model tool `graphql`, so `UNKNOWN_GROUP` never names it.
        /// - A host rule sees a call of the group, for example a mutation, as
        ///   a part of one `graphql` call or one `sah` call, like any other
        ///   call. No field of the group has a viewer-only mark.
        /// - The groups of the host come after the groups of the capabilities
        ///   in the registry, in the order of the calls.
        ///
        /// A rebuild of ``registrySource`` keeps the group.
        ///
        /// - Parameter group: the group to add. It is examined at
        ///   `buildRegistry()`, and not here — see ``MultiToolBuilderError``
        ///   for why no registration method throws.
        @discardableResult
        public func withGraphQLGroup(_ group: GraphQLCatalogGroup) -> Self {
            source.hostGroups.append(group)
            return self
        }

        /// Queues `tool` as a direct tool with no noun of a capability: the model calls it directly, and a snippet
        /// of `runCode` calls the same instance as `tools.<name>.<verb>`, or as `tools.<name>({ op, ... })`
        /// (card ^xby99rh: each root-level tool of a session is also a function of `tools.*`).
        ///
        /// `Registry.makeSessionTools(selection:embedder:sample:)` mounts the tool after the three doors and the
        /// direct tools of the nouns (``withOperationTool(noun:tool:)``), and the host checks a direct call at its
        /// tool-call event, as one event for each call, as for each other direct tool. Its verbs are in the catalog
        /// that `searchTools`, `help()` and `docs()` read, and in the description of `runCode`; a snippet call goes
        /// through `runCode`, so `InnerCallCheck` sees it. The tool owns `tools.<name>` as a noun, and it has no
        /// GraphQL group here: a host that wants one gives it with ``withGraphQLGroup(_:)``. Use it for a tool such
        /// as the one that starts an agent.
        ///
        /// `buildRegistry()` fails when the tool has no operation with tool exposure
        /// (`MultiToolBuilderError` of kind `.noModelOperation`), because a model could never call it, when
        /// its name is the name of a door, of the direct tool of a noun or of another direct-only tool
        /// (`.duplicateName`), and when another registration has a group of its name (`.duplicateNoun`).
        ///
        /// **A replacement for a live session.** A second registration of a name in one builder is a failure. A
        /// session replaces the tool through the staged swap: the mounted tool reads the current registry of its
        /// session, so a registry staged on the `RegistryStaging` of the mount (see
        /// `Registry.makeSessionToolsAndStaging(selection:embedder:sample:)`) that holds another tool of this
        /// name, of the same type, makes each call after the swap reach that tool, and makes the model read the
        /// description and the schema of that tool. The name stays. When a staged registry has no tool of the
        /// name, or one of another type, the calls of the mounted tool fail with a corrective error, and the model
        /// reads that the session does not offer the tool.
        ///
        /// - Parameter tool: the tool to mount as a direct tool only.
        @discardableResult
        public func withDirectOnlyTool(_ tool: any OperationDescribing) -> Self {
            source.registrations.append(.directOnly(tool))
            return self
        }

        /// Queues `capability` in place of the first recorded capability that
        /// `isReplaced` selects. When no recorded capability matches, it
        /// queues `capability` at the end, as `withCapability(_:)` does.
        ///
        /// The replacement keeps the position of the earlier registration,
        /// and gives no error. A short form that holds at most one
        /// capability of its kind calls this, so the last call wins. The
        /// storage stays `private`: this method is the only way that code
        /// out of this file changes a registration that is recorded.
        ///
        /// Internal, and not `private`, because the capability short forms in
        /// `MultiToolBuilder+Capabilities.swift` call it from another file.
        ///
        /// - Parameters:
        ///   - capability: the capability to register.
        ///   - isReplaced: tells whether a recorded capability is the one
        ///     that `capability` replaces.
        @discardableResult
        func withCapability(
            _ capability: any Capability,
            replacing isReplaced: (any Capability) -> Bool
        ) -> Self {
            let earlier = source.registrations.firstIndex { registration in
                guard case .capability(let registered) = registration else { return false }
                return isReplaced(registered)
            }
            guard let earlier else { return withCapability(capability) }
            source.registrations[earlier] = .capability(capability)
            return self
        }

        /// Queues every tool in `tools` under the named `group`, destined
        /// to render at `tools.<group>.<name>`. Calling `addGroup(named:_:)`
        /// more than once with the same `group` merges every call's tools
        /// into that one namespace, in the order added.
        ///
        /// The group is the noun, so this method registers through
        /// `register(noun:tool:)`.
        ///
        /// - Parameters:
        ///   - group: the namespace every tool in `tools` renders under.
        ///     Must be a legal TypeScript identifier; examined at
        ///     `buildRegistry()`, and not here — see ``MultiToolBuilderError``
        ///     for why no registration method throws.
        ///   - tools: the tools to add under `group`.
        @discardableResult
        public func addGroup(named group: String, _ tools: [any Tool]) -> Self {
            enqueue(tools) { register(noun: group, tool: $0) }
        }

        /// Queues every tool in `tools`, in order, through the single-tool
        /// registration method `add` names.
        ///
        /// Each caller passes its own primitive: `addTool(_:)` for a flat
        /// entry, `register(noun:tool:)` for a `tools.<noun>.<verb>` entry.
        /// Thus one method queues one tool, and this loop holds the only
        /// copy of the fluent tail.
        @discardableResult
        private func enqueue(_ tools: [any Tool], by add: (any Tool) -> Void) -> Self {
            for tool in tools {
                add(tool)
            }
            return self
        }

        /// Renders every queued tool into an `APISurface` — the rendered
        /// catalog alone, with no live tool instances attached.
        ///
        /// Its own entry point for a caller that only wants the
        /// model-agnostic catalog — the registry-backed selection tier's
        /// instruction prefix, `help()`/`docs()`, or a host UI listing — and
        /// not an executable `MultiTool`.
        ///
        /// - Throws: see `buildRegistry()` — this delegates to it entirely.
        public func build() throws -> APISurface {
            try buildRegistry().surface
        }

        /// Gives the check of the host that runs before each call inside a
        /// `runCode` snippet (card ^drzap7y): each verb of a capability, each
        /// verb of an operation tool, each tool of an MCP server, and
        /// `searchTools`. A call of `tools.runCode` runs nothing, so the check
        /// does not see it. The check gets the path,
        /// the op, the arguments as JSON and the operation of the call (no declared facts). A denied
        /// call does not run, and the snippet gets ``InnerCallDenied`` with the
        /// code and the message. With no check, each call runs as before.
        ///
        /// The host checks the whole snippet first, and then each call with
        /// this check, for example with `RuleGate.check(_:inside:)` of
        /// FoundationModelsRules and the verdict of the whole snippet.
        ///
        /// Give the check before you read ``registrySource``: a source is a
        /// value, so a copy that you read before this call, for example for a
        /// refresher of the MCP servers, has no check, and a rebuild from it
        /// mounts each call with no check.
        ///
        /// - Parameter check: The check.
        /// - Returns: This builder.
        @discardableResult
        public func withInnerCallCheck(_ check: @escaping InnerCallCheck) -> Self {
            source.innerCallCheck = check
            return self
        }

        /// Renders every queued tool and assembles the result into a
        /// `MultiTool.Registry`, which pairs the same rendered `APISurface`
        /// `build()` returns with the live `any Tool` instances a `MultiTool`
        /// dispatches `tools.*` calls to. This is the primary entry point;
        /// `build()` above is the thin, surface-only wrapper over it.
        ///
        /// Delegates to ``MultiTool/RegistrySource/buildRegistry()`` on
        /// ``registrySource``, which holds every validation.
        ///
        /// - Returns: the rendered catalog paired with its live tool
        ///   instances, in `.directMode() == false` (both `runCode` and
        ///   `searchTools` surfaced).
        /// - Throws: what ``MultiTool/RegistrySource/buildRegistry()`` throws.
        public func buildRegistry() throws -> MultiTool.Registry {
            try source.buildRegistry()
        }

        /// Reads the current catalog of each MCP server again, and then
        /// renders a new `MultiTool.Registry` from the same registrations —
        /// the first half of rebuild-and-swap.
        ///
        /// Delegates to ``MultiTool/RegistrySource/rebuildRegistry()`` on
        /// ``registrySource``. A host that no longer holds the builder calls
        /// that method on the source it kept; the result is the same.
        ///
        /// - Returns: the registry rendered from the current catalogs.
        /// - Throws: what ``MultiTool/RegistrySource/rebuildRegistry()``
        ///   throws.
        public func rebuildRegistry() async throws -> MultiTool.Registry {
            try await source.rebuildRegistry()
        }
    }
}
