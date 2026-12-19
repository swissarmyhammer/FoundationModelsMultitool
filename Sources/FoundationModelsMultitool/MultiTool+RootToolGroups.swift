// `MultiTool+RootToolGroups` — each root-level tool of a session is also a function of `tools.*` (card ^xby99rh).
//
// default24c django__django-13710: the root model wrote `tools.agents.start({...})` in a snippet, and the snippet
// failed with "agents is a top-level tool, not a runCode group". The model then started its planner another way,
// which the harness did not count as work, and the task ended with an empty patch. The rule of the user: "our root
// level tools should also be available via multitool".
//
// The registry already gives each root-level tool (the direct tool of a noun, and each direct-only tool) one verb for
// each operation of its model view, `tools.<group>.<verb>`, over the same instance: an `OperationVerbTool` whose
// `call` is the `perform(_:)` of that tool. This file adds the one shape of a direct call that a verb lacks: the tool
// itself called with an `op`, `tools.agents({ op: "start", name, prompt })`. When the name of the tool is not its
// noun, `tools.<tool name>` is the same group.
//
// That call IS the direct call of the tool (card ^5m91f20): the group function hands the whole payload, `op`
// included, to a host function bound as each standalone tool of a snippet is bound, and that host function runs the
// `call(arguments:)` of the same instance. Multitool resolves no op of its own: the resolution of the tool is the
// only one, so the answer, the corrective and the synonyms of a snippet call are those of a direct call by the
// model. The call is recorded and checked under the name of the tool, as a direct call is, and a value that the
// snippet forgets to await warns as the value of each bound tool does.
//
// A group that is no root-level tool stays a plain object.

import Foundation
import FoundationModels
import FoundationModelsExtras

extension MultiTool {
    /// One root-level tool as a snippet reaches it: its verb group in `tools.*`, which is also the direct call of the
    /// tool.
    struct RootToolGroup: Sendable {
        /// The group of the verbs of the tool, `tools.<group>`.
        let group: String

        /// The binding of the direct call of the tool: the tool itself, at the path of its group, bound as each
        /// standalone tool of a snippet is. It journals no `"verb noun"` pair, so the records of a run and the check
        /// of the host name the call by the name of the tool, as for a direct call by the model.
        let directCall: LiveTool

        /// The name of the tool, as the model calls it directly.
        var toolName: String { directCall.tool.name }
    }

    /// The root-level tools of `registry` that have at least one verb, in catalog order of their first verb, each
    /// with the binding of its direct call under the flat global ``rootToolHostName(at:)``.
    ///
    /// A verb belongs to a root-level tool when its tool is the `OperationVerbTool` of one of the direct tools of the
    /// registry (``Registry/directTools`` and ``Registry/directOnlyTools``), by name: a registry has one direct tool
    /// of each name.
    ///
    /// - Parameter registry: The registry of the snippet.
    /// - Returns: The groups.
    static func rootToolGroups(of registry: Registry) -> [RootToolGroup] {
        let rootNames = Set((registry.directTools + registry.directOnlyTools).map(\.name))
        let rootVerbs = registry.surface.entries.compactMap { entry -> (group: String, tool: any Tool)? in
            guard let group = entry.group, let verb = registry.tools[entry.path] as? OperationVerbTool,
                rootNames.contains(verb.parent.name)
            else { return nil }
            return (group, verb.parent)
        }
        var seen: Set<String> = []
        return rootVerbs.filter { seen.insert($0.group).inserted }.enumerated().map { index, root in
            RootToolGroup(
                group: root.group,
                directCall: LiveTool(
                    hostFunctionName: rootToolHostName(at: index), tool: root.tool, journalOp: nil, path: root.group))
        }
    }

    /// The preamble line that makes the group of each root-level tool a function that takes an `op`, and that binds
    /// the name of the tool to its group when the two differ and the name is free.
    ///
    /// The function takes a payload object, or an op and a payload object, whose `op` it then sets. It calls the host
    /// function of the direct call of the tool (``RootToolGroup/directCall``) with the payload, and returns the
    /// value of that call. The function is not `async`, so the value is the one that the host function gives, as for
    /// each bound tool. The line keeps each host function in a local constant and deletes the global, so the global
    /// surface of the sandbox does not change (`HardeningTests` enumerates that set).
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
        var aliases: [String: String] = [:]
        for root in groups
        where root.toolName != root.group && !topNames.contains(root.toolName)
            && ToolAPIRenderer.isLegalTSIdentifier(root.toolName)
        {
            aliases[root.toolName] = root.group
        }
        let hostNames = Dictionary(uniqueKeysWithValues: groups.map { ($0.group, $0.directCall.hostFunctionName) })
        return """
            (function () { const hostNames = \(jsonSource(of: hostNames, fallback: "{}")); \
            const aliases = \(jsonSource(of: aliases, fallback: "{}")); \
            for (const g of Object.keys(hostNames)) { const call = globalThis[hostNames[g]]; delete globalThis[hostNames[g]]; \
            const f = (a, b) => call(typeof a === "string" ? Object.assign({}, b && typeof b === "object" ? b : {}, { op: a }) : a && typeof a === "object" ? a : {}); \
            delete f.name; delete f.length; Object.setPrototypeOf(f, Object.prototype); \
            Object.defineProperty(f, \(rootToolMark), { value: true }); tools[g] = f; } \
            for (const name of Object.keys(aliases)) { tools[name] = tools[aliases[name]]; } })();
            """
    }

    /// The JS expression of the symbol that marks the group of a root-level tool, which is a function and still a
    /// group.
    static let rootToolMark = "Symbol.for(\"multitool.rootToolGroup\")"

    /// The flat global that the host function of the direct call of the `index`th root-level tool installs under.
    ///
    /// `__`-prefixed and positional, as each registry tool's `__tool<N>` is: the preamble line of the root-level
    /// tools (``rootToolGroupsLine(for:)``) moves it into `tools.*` and deletes it before the snippet code runs.
    ///
    /// - Parameter index: The position of the tool in ``rootToolGroups(of:)``.
    /// - Returns: The name.
    static func rootToolHostName(at index: Int) -> String {
        "__rootTool\(index)"
    }
}
