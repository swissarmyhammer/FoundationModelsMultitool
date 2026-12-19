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
// the tool itself called with an `op`, `tools.agents({ op: "start", name, prompt })`. When the name of the tool is not
// its noun, `tools.<tool name>` is the same group.
//
// The op of such a call is resolved by the tool itself, as a direct call of the tool resolves it (card ^5m91f20): the
// group function sends the whole payload, `op` included, to one host function (``rootToolVerbHostName``). That
// function asks `operationDescriptor(for:)` of the tool, which is the resolver of Extras for each root-level tool of
// the package (the verb aliases, the verb families, the aliases of a whole op, and the inference of the op from the
// keys), and answers the verb of that operation. The group function then calls that verb binding, so the call runs
// as a call of the verb does. A payload that the tool resolves to no verb gets the answer of a direct call of the
// tool with the same payload: the corrective of its resolver, thrown as the error of the call.
//
// A group that is no root-level tool stays a plain object.

import Foundation
import FoundationModelsExtras
import Logging

extension MultiTool {
    /// One root-level tool as a snippet reaches it: its verb group in `tools.*`, and the verb of each of its
    /// operations.
    struct RootToolGroup: Sendable {
        /// The group of the verbs of the tool, `tools.<group>`.
        let group: String

        /// The tool, whose resolver finds the operation of a call, and whose direct call answers a payload that names
        /// no verb.
        let tool: any OperationDescribing

        /// The verb name of each operation of the tool in the group, by the declared op string of the operation.
        let verbNamesByOpString: [String: String]

        /// The name of the tool, as the model calls it directly.
        var toolName: String { tool.name }

        /// The name of the direct call of the tool, as the records of a run and the check of the host name it.
        var directCallName: InnerCallName {
            InnerCallName(path: group, tool: tool.name, op: tool.name, identifierField: nil)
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
        var verbsOf: [String: [(name: String, verb: OperationVerbTool)]] = [:]
        for entry in registry.surface.entries {
            guard let group = entry.group, let verb = registry.tools[entry.path] as? OperationVerbTool,
                rootNames.contains(verb.parent.name)
            else { continue }
            if verbsOf[group] == nil { order.append(group) }
            verbsOf[group, default: []].append((entry.descriptor.name, verb))
        }
        return order.compactMap { group in
            guard let verbs = verbsOf[group], let first = verbs.first else { return nil }
            let names = Dictionary(verbs.map { ($0.verb.descriptor.opString, $0.name) }) { kept, _ in kept }
            return RootToolGroup(group: group, tool: first.verb.parent, verbNamesByOpString: names)
        }
    }

    /// The preamble line that makes the group of each root-level tool a function that takes an `op`, and that binds
    /// the name of the tool to its group when the two differ and the name is free.
    ///
    /// The function takes a payload object, or an op and a payload object. It asks the host function
    /// ``rootToolVerbHostName`` for the verb of the payload, and calls that verb with the payload without its `op`.
    /// The line keeps the host function in a local constant and deletes the global, so the global surface of the
    /// sandbox does not change (`HardeningTests` enumerates that set).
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
        return """
            (function () { const verbOf = globalThis.\(rootToolVerbHostName); delete globalThis.\(rootToolVerbHostName); \
            const aliases = \(jsonSource(of: aliases, fallback: "{}")); \
            for (const g of \(jsonSource(of: groups.map(\.group), fallback: "[]"))) { \
            const f = async (a, b) => { const payload = typeof a === "string" ? Object.assign({}, b && typeof b === "object" ? b : {}, { op: a }) : a && typeof a === "object" ? a : {}; \
            const verb = await verbOf(g, payload); const rest = Object.assign({}, payload); delete rest.op; return globalThis.tools[g][verb](rest); }; \
            delete f.name; delete f.length; Object.setPrototypeOf(f, Object.prototype); \
            Object.defineProperty(f, \(rootToolMark), { value: true }); tools[g] = f; } \
            for (const name of Object.keys(aliases)) { tools[name] = tools[aliases[name]]; } })();
            """
    }

    /// The JS expression of the symbol that marks the group of a root-level tool, which is a function and still a
    /// group.
    static let rootToolMark = "Symbol.for(\"multitool.rootToolGroup\")"

    /// The flat global that the preamble line of the root-level tools (``rootToolGroupsLine(for:)``) takes the verb
    /// of a call from.
    ///
    /// `__`-prefixed for the reason of ``searchToolsHostName``: the line deletes it before the snippet code runs.
    static let rootToolVerbHostName = "__rootToolVerb"

    /// The error of a call of a root-level tool whose payload the tool resolves to no verb: the answer of the direct
    /// call of the tool with the same payload, which is the corrective of its resolver.
    struct RootToolCallRefused: Error, CustomStringConvertible {
        /// The answer of the direct call, as the model reads a direct call.
        let description: String

        /// Makes the error of the answer of a direct call.
        ///
        /// - Parameter answer: The answer: its text, or any other value, which the error holds as its JSON text.
        /// - Throws: The error of `JSONEncoder` for a value that it cannot encode.
        init(answer: InterpreterValue) throws {
            guard case .string(let text) = answer else {
                description = String(decoding: try JSONEncoder().encode(answer), as: UTF8.self)
                return
            }
            description = text
        }
    }

    /// The host function of the root-level tools of `groups` for one run: it takes the group and the payload of a
    /// call, and answers the name of the verb that the tool of the group resolves the payload to
    /// (`operationDescriptor(for:)`).
    ///
    /// A payload that resolves to no verb of the group runs as a direct call of the tool, with the same payload, the
    /// session of the run and the check of the host; the call throws ``RootToolCallRefused`` with its answer.
    ///
    /// - Parameters:
    ///   - groups: The root-level tools of the bundle of the run.
    ///   - binding: The captured session binding of the run, or `nil`.
    ///   - gate: Gives the check of the host for one binding, or `nil`.
    ///   - logger: The logger of the run.
    /// - Returns: The host function, or none when `groups` is empty: the preamble then has no line that takes it.
    static func makeRootToolVerbHostFunctions(
        for groups: [RootToolGroup], binding: RunBinding?, gate: @escaping @Sendable (InnerCallName) -> InnerCallGate?,
        logger: Logging.Logger
    ) -> [AsyncHostFunction] {
        guard !groups.isEmpty else { return [] }
        let byGroup = Dictionary(groups.map { ($0.group, $0) }) { kept, _ in kept }
        let function = AsyncHostFunction(name: rootToolVerbHostName) { arguments in
            guard arguments.count == 2, case .string(let group) = arguments[0], let root = byGroup[group] else {
                preconditionFailure("The preamble calls \(rootToolVerbHostName) with a root-level group and a payload.")
            }
            let payload = arguments[1]
            let descriptor = root.tool.operationDescriptor(for: try ArgumentMarshaler.marshalArguments(payload))
            guard let verb = descriptor.flatMap({ root.verbNamesByOpString[$0.opString] }) else {
                let answer = try await invokeAsync(
                    tool: root.tool, arguments: [payload], binding: binding, path: root.group,
                    gate: gate(root.directCallName), logger: logger)
                throw try RootToolCallRefused(answer: answer)
            }
            return .string(verb)
        }
        return [function]
    }
}
