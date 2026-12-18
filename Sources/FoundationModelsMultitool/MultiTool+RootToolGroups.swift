// `MultiTool+RootToolGroups` — each root-level tool of a session is also a function of `tools.*` (card ^xby99rh).
//
// default24c django__django-13710: the root model wrote `tools.agents.start({...})` in a snippet, and the snippet
// failed with "agents is a top-level tool, not a runCode group". The model then started its planner another way,
// which the harness did not count as work, and the task ended with an empty patch. The rule of the user: "our root
// level tools should also be available via multitool".
//
// The registry already gives each root-level tool (the direct tool of a noun, and each direct-only tool) one verb for
// each operation of its model view, `tools.<group>.<verb>`, over the same instance: an `OperationVerbTool` whose
// `call` is the `perform(_:)` of that tool. Thus there is one implementation and one decoder; a snippet call runs on
// the context of the calling session (`RunBinding`). This file adds the one shape of a direct call that a verb lacks:
// the tool itself called with an `op`, `tools.agents({ op: "start", name, prompt })`. The group of a root-level tool
// is a function that finds the verb of the `op` and calls it, so the call goes through the same verb binding. When
// the name of the tool is not its noun, `tools.<tool name>` is the same group.
//
// A group that is no root-level tool stays a plain object.

import FoundationModelsExtras

extension MultiTool {
    /// One root-level tool as a snippet reaches it: its verb group in `tools.*`, and the verb of each spelling of an
    /// op.
    struct RootToolGroup: Sendable, Equatable {
        /// The group of the verbs of the tool, `tools.<group>`.
        let group: String

        /// The name of the tool, as the model calls it directly.
        let toolName: String

        /// The verb names of the group, in catalog order.
        let verbs: [String]

        /// The verb of each spelling of an op, by its ``opKey(_:)``: the op string (`start agent`), the verb name
        /// (`start`), and the bare verb of the operation when one operation of the tool has it.
        let verbsByOpKey: [String: String]

        /// The key of an op spelling: lowercase, with no space, `_` or `-`. The JS of ``rootToolGroupsLine(for:)``
        /// computes the same key.
        ///
        /// - Parameter op: An op as a call spells it.
        /// - Returns: The key.
        static func opKey(_ op: String) -> String {
            op.lowercased().filter { !$0.isWhitespace && $0 != "_" && $0 != "-" }
        }
    }

    /// The root-level tools of `registry` that have at least one verb, in catalog order of their first verb.
    ///
    /// A verb belongs to a root-level tool when its tool is the `OperationVerbTool` of one of the direct tools of the
    /// registry (``Registry/directTools`` and ``Registry/directOnlyTools``), by name: a registry has one direct tool
    /// of each name.
    ///
    /// - Parameter registry: The registry of the snippet.
    /// - Returns: The groups.
    static func rootToolGroups(of registry: Registry) -> [RootToolGroup] {
        let rootNames = Set((registry.directTools + registry.directOnlyTools).map(\.name))
        var order: [String] = []
        var verbsOf: [String: [(verb: String, descriptor: OperationDescriptor, toolName: String)]] = [:]
        for entry in registry.surface.entries {
            guard let group = entry.group, let verb = registry.tools[entry.path] as? OperationVerbTool,
                rootNames.contains(verb.parent.name)
            else { continue }
            if verbsOf[group] == nil { order.append(group) }
            verbsOf[group, default: []].append((entry.descriptor.name, verb.descriptor, verb.parent.name))
        }
        return order.compactMap { group in
            guard let verbs = verbsOf[group], let first = verbs.first else { return nil }
            return RootToolGroup(
                group: group, toolName: first.toolName, verbs: verbs.map(\.verb),
                verbsByOpKey: verbsByOpKey(of: verbs.map { ($0.verb, $0.descriptor) }))
        }
    }

    /// The verb of each op key of the verbs of one group. A key that two verbs give names neither: the call gets
    /// the list of the verbs.
    ///
    /// - Parameter verbs: The verb name and the operation of each verb.
    /// - Returns: The table.
    private static func verbsByOpKey(of verbs: [(verb: String, descriptor: OperationDescriptor)]) -> [String: String] {
        var table: [String: Set<String>] = [:]
        for (verb, descriptor) in verbs {
            for spelling in [descriptor.opString, verb, descriptor.verb] {
                table[RootToolGroup.opKey(spelling), default: []].insert(verb)
            }
        }
        return table.compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    /// The preamble line that makes the group of each root-level tool a function that takes an `op`, and that binds
    /// the name of the tool to its group when the two differ and the name is free.
    ///
    /// It runs before the verbs are bound, which keep the function the line puts there
    /// (`tools.<group> = tools.<group> || {}`). The function has the prototype of an object and no `name` or
    /// `length`, so the names of a group read as on a plain group, and the forgiving bindings know it as a group by
    /// its mark (``rootToolMark``). One line, as each preamble line moves the line numbers of the snippet.
    ///
    /// - Parameter registry: The registry of the snippet.
    /// - Returns: The line, or the empty text when the registry has no root-level tool with a verb.
    static func rootToolGroupsLine(for registry: Registry) -> String {
        let groups = rootToolGroups(of: registry)
        guard !groups.isEmpty else { return "" }
        let topNames = Set(registry.surface.entries.map { $0.group ?? $0.path }).union(siblingToolPaths)
        var table: [String: Any] = [:]
        var aliases: [String: String] = [:]
        for root in groups {
            table[root.group] = ["verbs": root.verbs, "ops": root.verbsByOpKey]
            if root.toolName != root.group, !topNames.contains(root.toolName),
                ToolAPIRenderer.isLegalTSIdentifier(root.toolName)
            {
                aliases[root.toolName] = root.group
            }
        }
        return """
            (function () { const table = \(jsonSource(of: table, fallback: "{}")); const aliases = \(jsonSource(of: aliases, fallback: "{}")); \
            const opKey = (k) => String(k).toLowerCase().replace(/[\\s_-]/g, ""); \
            for (const g of Object.keys(table)) { const { verbs, ops } = table[g]; \
            const listed = verbs.map((v) => `tools.${g}.${v}`).join(", "); \
            const f = (a, b) => { const payload = typeof a === "string" ? Object.assign({}, b && typeof b === "object" ? b : {}, { op: a }) : a && typeof a === "object" ? a : {}; \
            const asked = payload.op; const named = asked !== undefined && asked !== null; \
            const verb = named ? ops[opKey(asked)] : verbs.length === 1 ? verbs[0] : undefined; \
            if (verb === undefined) { throw new TypeError(named ? `tools.${g} has no op "${asked}". Its verbs: ${listed}. Call one of them, or tools.${g}({ op: "${verbs[0]}", ... }).` : `tools.${g}(...) needs an op. Its verbs: ${listed}.`); } \
            const rest = Object.assign({}, payload); delete rest.op; return globalThis.tools[g][verb](rest); }; \
            delete f.name; delete f.length; Object.setPrototypeOf(f, Object.prototype); \
            Object.defineProperty(f, \(rootToolMark), { value: true }); tools[g] = f; } \
            for (const name of Object.keys(aliases)) { tools[name] = tools[aliases[name]]; } })();
            """
    }

    /// The JS expression of the symbol that marks the group of a root-level tool, which is a function and still a
    /// group.
    static let rootToolMark = "Symbol.for(\"multitool.rootToolGroup\")"
}
