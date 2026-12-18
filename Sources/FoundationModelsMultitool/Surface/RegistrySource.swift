// `MultiTool.RegistrySource` — the recorded configuration of a
// `MultiTool.Builder`, and the value that gives a `Registry` from it as many
// times as a host asks.
//
// eventplan.md § "Consolidation of the siblings": "A late server, a
// reconnect, or an MCP `tools/list_changed` starts a full rebuild. MultiTool
// renders the new registry complete at the side." The builder records what
// the host registered; this value holds that record after `build()`, so a
// host keeps this value and not the builder. `buildRegistry()` renders the
// record as it stands. `rebuildRegistry()` reads the catalog of each MCP
// server again first, and then renders. Neither touches a `Registry` that
// exists: "The surface never changes in place."
//
// An `OperationDescribing` tool (`FoundationModelsExtras`) is one registration
// and many verbs. The expansion replaces it with one `OperationVerbTool` for
// each operation, under the group the registration gives: the tool name for a
// standalone tool, the group for a grouped tool, the noun for a capability's
// tool. No fused `tools.<name>({op})` entry is mounted beside the verbs.

import FoundationModels
import FoundationModelsExtras

extension MultiTool {
    /// The recorded registrations of a `MultiTool.Builder`, from which a
    /// `Registry` renders one time or many times.
    ///
    /// A value, and `Sendable`: a session keeps it after `build()` and calls
    /// ``rebuildRegistry()`` on it when a server's catalog moves. The builder
    /// itself is a reference type that the fluent chain consumes, so a host
    /// keeps this value instead.
    ///
    /// ```swift
    /// let builder = try await MultiTool.Builder(mode: .open)
    ///     .withShell()
    ///     .withMCP(servers: [github])
    /// let first = try builder.buildRegistry()
    /// let source = builder.registrySource
    ///
    /// // later, after a tools/list_changed re-list of `github`:
    /// let second = try await source.rebuildRegistry()   // `first` is unchanged
    /// ```
    public struct RegistrySource: Sendable {
        /// One registration a builder method recorded, in the exact order the
        /// registration methods were called.
        enum Registration: Sendable {
            /// A standalone tool, destined for a flat `tools.<name>` entry.
            case standalone(any Tool)

            /// A tool under a named group, destined for `tools.<group>.<name>`.
            /// A noun and a group are the same segment, so `register(noun:tool:)`
            /// and `addGroup(named:_:)` both record this case.
            case grouped(group: String, tool: any Tool)

            /// A capability, which claims its noun whole and gives every tool
            /// under it. Kept as the capability, and not as its tools, so a
            /// rebuild can ask an `MCPCapability` for its current tools.
            case capability(any Capability)

            /// A tool that the model calls directly and that owns no noun of a capability: it has no GraphQL
            /// group here. A snippet reaches it too, as one verb for each operation of its model view under
            /// `tools.<name>` (card ^xby99rh). Recorded by `Builder.withDirectOnlyTool(_:)`.
            case directOnly(any OperationDescribing)
        }

        /// One tool queued for rendering, after the capabilities of
        /// ``registrations`` are expanded into their tools, and each
        /// `OperationDescribing` tool into its verbs.
        private enum PendingTool {
            case standalone(any Tool)
            case grouped(group: String, tool: any Tool)
        }

        /// One capability's claim on one noun — the fact that tells an entry
        /// the capability itself queued from an entry another registration
        /// put under the same noun.
        ///
        /// A capability and `addGroup(named:_:)` both queue the same
        /// `.grouped` item, so the queue alone cannot say who registered what.
        /// The claim answers that with the half-open range of queue positions
        /// the capability's own tools fill, and it names the claimant so the
        /// failure can too.
        private struct CapabilityClaim {
            /// The noun this capability owns.
            let noun: String

            /// The name of the capability's own type. A capability holds a
            /// noun and its tools and nothing else, so its type is the only
            /// identity an error message can give it.
            let claimant: String

            /// The half-open range of queue positions holding this
            /// capability's own tools. Expansion queues them together, so one
            /// range covers all of them.
            let toolPositions: Range<Int>
        }

        /// The queue of tools and the claims of the capabilities, which
        /// ``expanded()`` derives from ``registrations``.
        private struct Expansion {
            /// Every tool to render, in registration order.
            let pending: [PendingTool]

            /// Every claim a capability made, in registration order.
            let claims: [CapabilityClaim]
        }

        /// Every registration so far, in registration order.
        var registrations: [Registration] = []

        /// The GraphQL catalog groups of the host that have no tool, in the
        /// order of the calls of `Builder.withGraphQLGroup(_:)`. A rebuild keeps
        /// them, and ``ownedGroups()`` reads them after the groups of the
        /// capabilities.
        var hostGroups: [GraphQLCatalogGroup] = []

        /// The check of the host before each call inside a snippet, or `nil`
        /// — see `Builder.withInnerCallCheck(_:)`. Each registry that this
        /// source renders, also after a rebuild, has it.
        var innerCallCheck: InnerCallCheck?

        /// The tool mode in which this source renders. See
        /// ``validateToolMode()``.
        let mode: ToolMode

        /// Tells if the process is in the App Sandbox, for the shared check
        /// of ``mode``.
        let sandboxProbe: SandboxProbe

        /// Creates an empty source.
        ///
        /// - Parameters:
        ///   - mode: the tool mode in which the source renders.
        ///   - sandboxProbe: tells if the process is in the App Sandbox.
        init(mode: ToolMode, sandboxProbe: SandboxProbe) {
            self.mode = mode
            self.sandboxProbe = sandboxProbe
        }

        // MARK: - Building

        /// Renders every registration and assembles the result into a
        /// `MultiTool.Registry`, which pairs the rendered `APISurface` with
        /// the live `any Tool` instances a `MultiTool` dispatches `tools.*`
        /// calls to.
        ///
        /// Validates the namespacing rule: every standalone tool's name is
        /// unique among standalone tools; every tool's name is unique within
        /// its own group; and no standalone tool's name collides with a
        /// group's name, which would make `tools.<name>` ambiguous between a
        /// function and a namespace.
        ///
        /// Validates one rule more: a noun a capability claims is owned whole,
        /// so nothing else may register under it.
        ///
        /// Before all of these, it validates the tool mode — see
        /// ``validateToolMode()``.
        ///
        /// An `OperationDescribing` tool renders as one verb for each of its
        /// operations, under the group its registration gives — see
        /// ``expanded()``. Each verb renders through its own
        /// `OperationVerbTool.render()`, and the live tool of each verb path
        /// is the verb itself, so a `tools.<group>.<verb>` call goes through
        /// the verb to the parent.
        ///
        /// The GraphQL catalog groups of the capabilities, and then the groups
        /// of the host that have no tool, are read before the
        /// expansion, which keeps no capability — see
        /// ``ownedGroups()``. The groups are examined after the tool
        /// paths and the nouns, so that a path collision and a second claim
        /// on a noun keep their own errors.
        ///
        /// - Returns: the rendered catalog paired with its live tool
        ///   instances, the GraphQL catalog groups of its capabilities,
        ///   and its direct tools (``directToolLists()``), in
        ///   `.directMode() == false` (both `runCode` and `searchTools`
        ///   surfaced).
        /// - Throws: `ToolModeError.openModeInSandbox` when ``mode`` is
        ///   `open` and the process is in the App Sandbox.
        ///   `MultiToolBuilderError` with the kind `.notAvailable(mode:)`
        ///   when ``mode`` is `sandboxed` and a capability that starts a
        ///   child process is registered: a shell capability, or an MCP
        ///   server that connected over stdio. `ToolAPIRendererError`, propagated unchanged and never
        ///   wrapped — the same posture `ToolInvoker` takes toward a tool's
        ///   own thrown error — when a queued tool cannot be fully rendered.
        ///   A tool that cannot be fully rendered fails loudly here rather
        ///   than emit a lossy stub. What `OperationVerbTool.init` throws,
        ///   propagated unchanged in the same way, when the parameters of an
        ///   operation do not make a valid schema. `MultiToolBuilderError`
        ///   when a group name isn't a legal TypeScript identifier, when two
        ///   tools would collide at the same top-level snippet call path, or
        ///   when anything other than the owning capability registers under a
        ///   noun a capability claimed. `MultiToolBuilderError` of kind
        ///   `.illegalGroupName`, `.illegalGroupVersion` or `.duplicateGroup`
        ///   for a GraphQL catalog group, of a capability or of the host, that
        ///   ``validatedGroups(_:)`` refuses. `MultiToolBuilderError` of kind
        ///   `.duplicateName` when two direct tools, or a direct tool and a
        ///   door, have one name (``directToolLists()``).
        public func buildRegistry() throws -> MultiTool.Registry {
            try validateToolMode()
            let groupsToExamine = ownedGroups()
            // First, so a name that two direct tools share fails on the name of the tool, not on a verb of it.
            let direct = try directToolLists()
            let expansion = try expanded()
            var entries: [APISurface.Entry] = []
            var toolsByPath: [String: any Tool] = [:]
            var standaloneNames: Set<String> = []
            var groupNames: Set<String> = []
            var namesByGroup: [String: Set<String>] = [:]

            for item in expansion.pending {
                switch item {
                case .standalone(let tool):
                    let descriptor = try Self.descriptor(of: tool)
                    guard standaloneNames.insert(descriptor.name).inserted else {
                        throw MultiToolBuilderError(
                            kind: .duplicateName,
                            name: descriptor.name,
                            message: "Duplicate standalone tool name \"\(descriptor.name)\"; every "
                                + "standalone tool renders flat at tools.\(descriptor.name), so its "
                                + "name must be unique. Wrap one of them in a named group via "
                                + "addGroup(named:_:) to disambiguate."
                        )
                    }
                    entries.append(APISurface.Entry(path: descriptor.name, group: nil, descriptor: descriptor))
                    toolsByPath[descriptor.name] = tool

                case .grouped(let group, let tool):
                    try Self.validateGroupName(group)
                    let descriptor = try Self.descriptor(of: tool)
                    var namesInGroup = namesByGroup[group] ?? []
                    guard namesInGroup.insert(descriptor.name).inserted else {
                        throw MultiToolBuilderError(
                            kind: .duplicateName,
                            name: descriptor.name,
                            message: "Duplicate tool name \"\(descriptor.name)\" within group "
                                + "\"\(group)\"; every tool in a group renders at "
                                + "tools.\(group).\(descriptor.name), so its name must be unique "
                                + "within that group."
                        )
                    }
                    namesByGroup[group] = namesInGroup
                    groupNames.insert(group)
                    let path = "\(group).\(descriptor.name)"
                    entries.append(APISurface.Entry(path: path, group: group, descriptor: descriptor))
                    toolsByPath[path] = tool
                }
            }

            try Self.validateNounOwnership(of: expansion, standaloneNames: standaloneNames)

            if let collision = standaloneNames.intersection(groupNames).first {
                throw MultiToolBuilderError(
                    kind: .duplicateName,
                    name: collision,
                    message: "Tool name \"\(collision)\" collides with group \"\(collision)\"; a "
                        + "standalone tool and a group can't share the same top-level name — "
                        + "tools.\(collision) would be ambiguous between a function and a namespace."
                )
            }

            let graphQLGroups = try Self.validatedGroups(groupsToExamine)

            return MultiTool.Registry(
                surface: APISurface(entries: entries),
                tools: toolsByPath,
                graphQLGroups: graphQLGroups,
                innerCallCheck: innerCallCheck,
                directTools: direct.nounTools,
                directOnlyTools: direct.directOnlyTools,
                capabilityCloses: capabilityCloses()
            )
        }

        /// Reads the current catalog of each MCP server again, and then
        /// renders every registration into a new `MultiTool.Registry` — the
        /// first half of rebuild-and-swap.
        ///
        /// For each `MCPCapability`, the server's catalog is read again and
        /// new `MCPTool` verbs are made from it. A server that the user turned
        /// off gives no verb. Every other capability and
        /// every tool is the same instance the first build rendered, so the
        /// store of the shell and the context of the files capability hold
        /// across the rebuild. Then the same validation as
        /// ``buildRegistry()`` runs.
        ///
        /// A `Registry` that exists is never touched: the result is a new
        /// value, and a failure leaves the caller with the registry it holds.
        ///
        /// - Returns: the registry rendered from the current catalogs.
        /// - Throws: what `MCPCapability.init(server:)` throws when a server
        ///   that the user did not turn off cannot reach `.ready`, and what ``buildRegistry()`` throws when
        ///   the current catalogs no longer render — a verb that is not a
        ///   legal identifier, two tools at one path, or an operation of an
        ///   `OperationDescribing` tool whose parameters do not make a valid
        ///   schema. Each error propagates unchanged.
        public func rebuildRegistry() async throws -> MultiTool.Registry {
            try await refreshed().buildRegistry()
        }

        /// A copy of this source in which each `MCPCapability` is replaced by
        /// one read from its server's current catalog.
        ///
        /// A server that the user turned off (`MCPServer.disconnect(refusing:)`)
        /// gives no capability: the copy has no verb of it. This source keeps
        /// its registration, so a rebuild after its next connect has its verbs
        /// again. A server that the host disconnected for another reason
        /// (`MCPServer.disconnect()`) still makes the rebuild throw.
        ///
        /// - Returns: the refreshed source.
        /// - Throws: what `MCPCapability.refreshed()` throws.
        private func refreshed() async throws -> RegistrySource {
            var refreshed = RegistrySource(mode: mode, sandboxProbe: sandboxProbe)
            refreshed.innerCallCheck = innerCallCheck
            refreshed.hostGroups = hostGroups
            for registration in registrations {
                guard case .capability(let capability) = registration,
                    let mcp = capability as? MCPCapability
                else {
                    refreshed.registrations.append(registration)
                    continue
                }
                guard await !mcp.server.isTurnedOff else { continue }
                refreshed.registrations.append(.capability(try await mcp.refreshed()))
            }
            return refreshed
        }

        // MARK: - Tool mode

        /// The fix that the `sandboxed` refusal of a shell capability gives:
        /// the shell always starts a child process, so the host removes it,
        /// or uses `open` mode.
        static let shellRefusalHint =
            "Remove the shell from the builder in the \(ToolMode.sandboxed.rawValue) tool mode, "
            + "or use the \(ToolMode.open.rawValue) tool mode."

        /// The fix that the `sandboxed` refusal of an MCP server over stdio
        /// gives: the same server over HTTP starts no child process.
        static let stdioServerRefusalHint =
            "Connect the MCP server over HTTP, not over stdio, "
            + "or use the \(ToolMode.open.rawValue) tool mode."

        /// Makes sure that each registration can work in ``mode``.
        ///
        /// It calls the shared check `ToolMode.validate(probe:)` of
        /// FoundationModelsExtras first, so `open` mode in a process in the
        /// App Sandbox fails at composition time. Then, in `sandboxed` mode,
        /// it refuses a capability that starts a child process — the shell,
        /// or an MCP server that connected over stdio: the App Sandbox does
        /// not let a process spawn a command, and a host that registers such
        /// a capability in this mode has a bug. The other capabilities, and
        /// an MCP server over HTTP or in memory, work in both modes.
        ///
        /// - Throws: `ToolModeError.openModeInSandbox` from the shared check.
        ///   `MultiToolBuilderError` with the kind `.notAvailable(mode:)`,
        ///   named for the noun of the first capability that starts a child
        ///   process, when ``mode`` is `sandboxed` and such a capability is
        ///   registered. Its message ends with the fix for that kind of
        ///   capability — see ``refusalHint(for:)``.
        private func validateToolMode() throws {
            try mode.validate(probe: sandboxProbe)
            guard mode == .sandboxed, let refused = childProcessCapability() else { return }
            throw MultiToolBuilderError(
                kind: .notAvailable(mode: mode),
                name: refused.noun,
                message: "The \(refused.noun) capability starts a child process, "
                    + "which the \(mode.rawValue) tool mode does not permit. "
                    + Self.refusalHint(for: refused))
        }

        /// The fix that the refusal of `capability` gives — see
        /// ``shellRefusalHint`` and ``stdioServerRefusalHint``.
        ///
        /// - Parameter capability: a capability that ``startsChildProcess(_:)``
        ///   accepts: a shell capability, or an MCP capability whose server
        ///   connected over stdio.
        /// - Returns: the hint for the kind of `capability`.
        private static func refusalHint(for capability: any Capability) -> String {
            capability is ShellCapability ? shellRefusalHint : stdioServerRefusalHint
        }

        /// The first capability of ``registrations`` that starts a child
        /// process — see ``startsChildProcess(_:)``.
        ///
        /// - Returns: the capability, or `nil` when no registered capability
        ///   starts a child process.
        private func childProcessCapability() -> (any Capability)? {
            registrations.lazy.compactMap { registration -> (any Capability)? in
                guard case .capability(let capability) = registration, Self.startsChildProcess(capability)
                else { return nil }
                return capability
            }.first
        }

        /// Tells if `capability` starts a child process: a shell capability
        /// always does, and an MCP capability does when its server connected
        /// over stdio.
        ///
        /// - Parameter capability: the registered capability.
        /// - Returns: `true` when `capability` starts a child process.
        private static func startsChildProcess(_ capability: any Capability) -> Bool {
            if capability is ShellCapability {
                return true
            }
            return (capability as? MCPCapability)?.connectsOverChildProcess ?? false
        }

        // MARK: - Expansion

        /// Expands every registration into the queue of tools to render and
        /// the claims of the capabilities.
        ///
        /// A capability's tools are queued together under its noun, and the
        /// claim records the positions they fill, so a later validation can
        /// tell the capability's own entries from an entry another
        /// registration put under the same noun.
        ///
        /// An `OperationDescribing` tool is queued as one `OperationVerbTool`
        /// for each of its `modelOperationDescriptors` (``verbs(of:)``), in
        /// descriptor order. A
        /// standalone operation tool becomes a group named for the tool, so
        /// `notes` gives `tools.notes.addNote`; a grouped one flattens its
        /// verbs into its group; a capability's one flattens its verbs under
        /// the noun, inside the positions the claim covers.
        ///
        /// - Returns: the queue and the claims.
        /// - Throws: what `OperationVerbTool.init` throws when the parameters
        ///   of an operation do not make a valid schema.
        private func expanded() throws -> Expansion {
            var pending: [PendingTool] = []
            var claims: [CapabilityClaim] = []
            for registration in registrations {
                switch registration {
                case .standalone(let tool):
                    pending.append(contentsOf: try Self.standalonePendingTools(for: tool))
                case .grouped(let group, let tool):
                    pending.append(contentsOf: try Self.groupedPendingTools(for: tool, under: group))
                case .capability(let capability):
                    let firstPosition = pending.count
                    for tool in capability.tools {
                        pending.append(contentsOf: try Self.groupedPendingTools(for: tool, under: capability.noun))
                    }
                    claims.append(
                        CapabilityClaim(
                            noun: capability.noun,
                            claimant: String(describing: type(of: capability)),
                            toolPositions: firstPosition..<pending.count
                        )
                    )
                case .directOnly(let tool):
                    // A root-level tool is also a verb group of the same name over the same instance (card
                    // ^xby99rh), and it owns that noun as a capability does.
                    let firstPosition = pending.count
                    pending.append(contentsOf: try Self.groupedPendingTools(for: tool, under: tool.name))
                    claims.append(
                        CapabilityClaim(
                            noun: tool.name,
                            claimant: "withDirectOnlyTool(\"\(tool.name)\")",
                            toolPositions: firstPosition..<pending.count
                        )
                    )
                }
            }
            return Expansion(pending: pending, claims: claims)
        }

        /// The queue items of one standalone registration.
        ///
        /// A plain tool is one `.standalone` item. An `OperationDescribing`
        /// tool is one `.grouped` item for each verb, under the group that is
        /// the tool's name, so the group-name rule of ``buildRegistry()``
        /// checks that name and the standalone-name rule sees the group.
        ///
        /// - Parameter tool: the registered tool.
        /// - Returns: the items, in the order they render.
        /// - Throws: what ``verbs(of:)`` throws.
        private static func standalonePendingTools(for tool: any Tool) throws -> [PendingTool] {
            guard let operationTool = tool as? any OperationDescribing else {
                return [.standalone(tool)]
            }
            return try groupedPendingTools(for: operationTool, under: operationTool.name)
        }

        /// The queue items of one tool under `group`.
        ///
        /// A plain tool is one `.grouped` item. An `OperationDescribing` tool
        /// is one `.grouped` item for each verb, so the verbs flatten into the
        /// group with no level named for the tool.
        ///
        /// - Parameters:
        ///   - tool: the registered tool.
        ///   - group: the group the tool renders under.
        /// - Returns: the items, in the order they render.
        /// - Throws: what ``verbs(of:)`` throws.
        private static func groupedPendingTools(for tool: any Tool, under group: String) throws -> [PendingTool] {
            try verbs(of: tool).map { .grouped(group: group, tool: $0) }
        }

        /// The tools that stand for `tool` in the queue: one
        /// `OperationVerbTool` for each operation of the model view of an
        /// `OperationDescribing` tool, in descriptor order, else the tool
        /// itself.
        ///
        /// The model view is `modelOperationDescriptors`: each operation whose
        /// exposure includes the tool. A hand-written `OperationDescriptor` that
        /// states no exposure is `.both`, so it is in the model view. An
        /// `@Operation` always states its exposure. A `.graphQL` operation is not a
        /// verb, thus it is not in `tools.*` and not in the searchTools index.
        /// The GraphQL group of the noun reads the field view, and this
        /// function does not change it. `operationDescriptors` stays the full
        /// list.
        ///
        /// A tool whose operations all state `.graphQL` has no model
        /// operation (`hasModelOperations` is `false`). That is legal, and
        /// means that the noun has no model tool: the tool gives no verb. The
        /// check reads the same model view as the verbs, so that an empty view
        /// is the same answer as `hasModelOperations`.
        ///
        /// The function reads the model view one time and builds the
        /// short-name table of the tool (`ModelOperationName.of`) one time,
        /// and gives each verb its descriptor and its model name. It does not
        /// build the view and the table again for each verb, because that
        /// made N verbs read N views. The function keeps nothing after it
        /// returns: each build of the surface reads the tool again.
        ///
        /// Internal, not `private`: `OperationResolutionTests` makes the verbs
        /// of each operation tool with it, as the registry makes them.
        ///
        /// - Parameter tool: the registered tool.
        /// - Returns: the tools to render.
        /// - Throws: what `OperationVerbTool.init` throws when the parameters
        ///   of an operation do not make a valid schema.
        static func verbs(of tool: any Tool) throws -> [any Tool] {
            guard let operationTool = tool as? any OperationDescribing else { return [tool] }
            let view = operationTool.modelOperationDescriptors
            guard !view.isEmpty else { return [] }
            let names = OperationVerbTool.modelNames(of: view, in: operationTool)
            return try view.map { descriptor in
                let name = OperationVerbTool.modelName(of: descriptor, in: operationTool, names: names)
                return try OperationVerbTool(parent: operationTool, descriptor: descriptor, name: name.snippet)
            }
        }

        // MARK: - Rendering

        /// The rendered descriptor of one queued tool.
        ///
        /// An `OperationVerbTool` renders from its operation descriptor
        /// through its own `render()`, so the parameters keep descriptor
        /// order and their choices. Every other tool renders through
        /// `ToolAPIRenderer.render(_:)`.
        ///
        /// - Parameter tool: the queued tool.
        /// - Returns: the descriptor.
        /// - Throws: `ToolAPIRendererError` when the tool cannot be fully
        ///   rendered.
        private static func descriptor(of tool: any Tool) throws -> ToolDescriptor {
            guard let verb = tool as? OperationVerbTool else {
                return try ToolAPIRenderer.render(tool)
            }
            return try verb.render()
        }

        // MARK: - Validation

        /// Refuses a group name that is not a legal TypeScript identifier.
        ///
        /// A group of tools renders as `tools.<group>.<name>`, and a GraphQL
        /// catalog group is also a `tools.<noun>` name, so both names pass
        /// this one check.
        ///
        /// - Parameter group: the name of the group.
        /// - Throws: `MultiToolBuilderError` of kind `.illegalGroupName`,
        ///   naming the group, when the name is not a legal TypeScript
        ///   identifier.
        static func validateGroupName(_ group: String) throws {
            guard ToolAPIRenderer.isLegalTSIdentifier(group) else {
                throw MultiToolBuilderError(
                    kind: .illegalGroupName,
                    name: group,
                    message: "Group name \"\(group)\" is not a legal TypeScript identifier "
                        + "(must match ^[A-Za-z_$][A-Za-z0-9_$]*$); refusing to emit a "
                        + "tools.\(group).<name> namespace for it."
                )
            }
        }

        /// Answers which capability owns each claimed noun.
        ///
        /// - Parameter claims: every claim a capability made, in order.
        /// - Returns: the owning claim of each noun.
        /// - Throws: `MultiToolBuilderError` of kind `.duplicateNoun`, naming
        ///   the noun and both capabilities, when one noun holds two claims.
        private static func capabilityOwnersByNoun(
            of claims: [CapabilityClaim]
        ) throws -> [String: CapabilityClaim] {
            var owners: [String: CapabilityClaim] = [:]
            for claim in claims {
                guard let standing = owners[claim.noun] else {
                    owners[claim.noun] = claim
                    continue
                }
                throw MultiToolBuilderError(
                    kind: .duplicateNoun,
                    name: claim.noun,
                    message: "Noun \"\(claim.noun)\" is claimed by two capabilities, "
                        + "\(standing.claimant) and \(claim.claimant); a capability owns its "
                        + "whole tools.\(claim.noun) namespace, so a second capability can't "
                        + "claim it. Give one of the two a noun of its own."
                )
            }
            return owners
        }

        /// Holds each capability to the whole noun it claims.
        ///
        /// Runs after the render loop of ``buildRegistry()``, so two tools
        /// that would render at one path are still reported as the
        /// `.duplicateName` collision they are. What is left for this method
        /// is the ownership rule, which holds even where every path differs.
        ///
        /// - Parameters:
        ///   - expansion: the queue and the claims the render loop rendered.
        ///   - standaloneNames: the rendered name of every standalone tool,
        ///     which the render loop collected.
        /// - Throws: `MultiToolBuilderError` of kind `.duplicateNoun` when two
        ///   capabilities claim one noun, when a registration no capability
        ///   made lands under a claimed noun, or when a standalone tool wears
        ///   a claimed noun as its own flat name.
        private static func validateNounOwnership(
            of expansion: Expansion, standaloneNames: Set<String>
        ) throws {
            let owners = try capabilityOwnersByNoun(of: expansion.claims)

            for (position, item) in expansion.pending.enumerated() {
                guard case .grouped(let noun, let tool) = item,
                    let owner = owners[noun],
                    !owner.toolPositions.contains(position)
                else { continue }
                throw MultiToolBuilderError(
                    kind: .duplicateNoun,
                    name: noun,
                    message: "Noun \"\(noun)\" is owned by the capability \(owner.claimant), and "
                        + "the tool \"\(tool.name)\" was registered under it by "
                        + "addGroup(named:_:) or register(noun:tool:); a capability owns its "
                        + "whole tools.\(noun) namespace. Register that tool under a noun of "
                        + "its own, or put it in the capability's own tools."
                )
            }

            for claim in expansion.claims where standaloneNames.contains(claim.noun) {
                throw MultiToolBuilderError(
                    kind: .duplicateNoun,
                    name: claim.noun,
                    message: "Noun \"\(claim.noun)\" is owned by the capability "
                        + "\(claim.claimant), and a standalone tool of that name renders flat at "
                        + "tools.\(claim.noun); the one path would be ambiguous between a "
                        + "function and the namespace of the capability. Rename the standalone "
                        + "tool, or give the capability a noun of its own."
                )
            }
        }
    }
}
