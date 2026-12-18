// The direct tools of a registry: the tool of each noun that the host registered with
// `Builder.withOperationTool(noun:tool:)` (also `withSessions(_:)` and `withAsk(_:)`) and that a model sees at
// least one operation of, and then each tool that the host registered with `Builder.withDirectOnlyTool(_:)`.
// `makeSessionTools(selection:embedder:sample:)` mounts them after the three doors, so a host has one mount.

import FoundationModels
import FoundationModelsExtras

extension MultiTool.RegistrySource {
    /// The two lists of direct tools of a registry.
    struct DirectToolLists {
        /// The tool of each `OperationToolCapability` with at least one model operation, in registration order.
        var nounTools: [any OperationDescribing] = []

        /// The tool of each `withDirectOnlyTool(_:)` registration, in registration order.
        var directOnlyTools: [any OperationDescribing] = []
    }

    /// The direct tools of ``registrations``.
    ///
    /// A noun whose operations all state `.graphQL` has no model operation, so it adds no tool: its model reaches
    /// it with the tool `graphql`. A capability of this package, a group and a standalone tool are no direct tool:
    /// the host did not register them as the tool of a noun. The tool of a noun is the instance of the
    /// registration, the one that the verbs of the noun call, and its `call` shows the model view only. The verbs
    /// of a direct-only tool call the direct-only tool itself, under its own name.
    ///
    /// - Returns: The tools, in registration order, in the two lists.
    /// - Throws: `MultiToolBuilderError` of kind `.duplicateName`, naming the tool, when two direct tools have one
    ///   name or a direct tool has the name of a door: a session cannot mount two tools of one name. Of kind
    ///   `.noModelOperation` when a direct-only tool has no operation with tool exposure.
    func directToolLists() throws -> DirectToolLists {
        var names = MultiTool.siblingToolPaths
        var lists = DirectToolLists()
        for registration in registrations {
            switch registration {
            case .capability(let capability):
                guard let operationCapability = capability as? OperationToolCapability,
                    operationCapability.tool.hasModelOperations
                else { continue }
                let tool = operationCapability.tool
                try Self.claim(tool.name, in: &names, owner: "of the noun \"\(operationCapability.noun)\"")
                lists.nounTools.append(tool)
            case .directOnly(let tool):
                guard tool.hasModelOperations else {
                    throw MultiToolBuilderError(
                        kind: .noModelOperation,
                        name: tool.name,
                        message: "The direct-only tool \"\(tool.name)\" has no operation with tool exposure, so a "
                            + "model could not call it. Give at least one of its operations the exposure `.tool` or "
                            + "`.both`, or do not register it with withDirectOnlyTool(_:).")
                }
                try Self.claim(tool.name, in: &names, owner: "registered as a direct tool only")
                lists.directOnlyTools.append(tool)
            case .standalone, .grouped:
                continue
            }
        }
        return lists
    }

    /// Takes `name` for one direct tool.
    ///
    /// - Parameters:
    ///   - name: The name of the tool.
    ///   - names: The names that the doors and the earlier direct tools have.
    ///   - owner: What the message says the tool is, for example `of the noun "sessions"`.
    /// - Throws: `MultiToolBuilderError` of kind `.duplicateName` when `names` has `name`.
    private static func claim(_ name: String, in names: inout Set<String>, owner: String) throws {
        guard names.insert(name).inserted else {
            throw MultiToolBuilderError(
                kind: .duplicateName,
                name: name,
                message: "The direct tool \"\(name)\" \(owner) has the name "
                    + "of a door (runCode, searchTools, graphql) or of another direct tool, and a session mounts "
                    + "one tool for each name. Give the tool a name of its own, or give it no operation with "
                    + "tool exposure."
            )
        }
    }
}
