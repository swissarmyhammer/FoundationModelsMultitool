// The direct tools of a registry: the tool of each noun that the host registered with
// `Builder.withOperationTool(noun:tool:)` (also `withSessions(_:)` and `withAsk(_:)`) and that a model sees at
// least one operation of. `makeSessionTools(selection:embedder:sample:)` mounts them after the three doors, so a
// host has one mount.

import FoundationModels
import FoundationModelsExtras

extension MultiTool.RegistrySource {
    /// The direct tools of ``registrations``: the tool of each `OperationToolCapability` with at least one model
    /// operation (`hasModelOperations`), in registration order.
    ///
    /// A noun whose operations all state `.graphQL` has no model operation, so it adds no tool: its model reaches
    /// it with the tool `graphql`. A capability of this package, a group and a standalone tool are no direct tool:
    /// the host did not register them as the tool of a noun. The direct tool is the instance of the registration,
    /// the one that the verbs of the noun call, and its `call` shows the model view only.
    ///
    /// - Returns: The tools, in registration order.
    /// - Throws: `MultiToolBuilderError` of kind `.duplicateName`, naming the tool, when two direct tools have one
    ///   name or a direct tool has the name of a door: a session cannot mount two tools of one name.
    func directTools() throws -> [any OperationDescribing] {
        var names = MultiTool.siblingToolPaths
        var tools: [any OperationDescribing] = []
        for registration in registrations {
            guard case .capability(let capability) = registration,
                let operationCapability = capability as? OperationToolCapability,
                operationCapability.tool.hasModelOperations
            else { continue }
            let tool = operationCapability.tool
            guard names.insert(tool.name).inserted else {
                throw MultiToolBuilderError(
                    kind: .duplicateName,
                    name: tool.name,
                    message: "The direct tool \"\(tool.name)\" of the noun \"\(operationCapability.noun)\" has the name "
                        + "of a door (runCode, searchTools, graphql) or of another direct tool, and a session mounts "
                        + "one tool for each name. Give the tool a name of its own, or give it no operation with "
                        + "tool exposure."
                )
            }
            tools.append(tool)
        }
        return tools
    }
}
