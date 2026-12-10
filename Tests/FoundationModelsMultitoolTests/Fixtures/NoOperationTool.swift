// `NoOperationTool` — the tool that the group check reads for a GraphQL
// group with no model tool (git, environment).
//
// `GraphQLCatalogGroupConformance.problems(...)` takes the tool of the noun.
// A group of the form `graph` with no tool has no operation, thus the tests
// give it this tool, which has none (the coordinator, 2026-12-08, Q6).

import FoundationModels
import FoundationModelsExtras

/// A tool with no operation, for the group check of a group that has no model
/// tool.
struct NoOperationTool: OperationDescribing {
    /// The error of each dispatch: the tool has no operation to dispatch.
    struct NoOperation: Error {}

    /// The name of the tool.
    let name = "none"

    /// The description of the tool.
    let description = "A tool with no operation."

    /// The tool has no operation.
    let operationDescriptors: [OperationDescriptor] = []

    /// Gives the name of the tool: the group check does not call it.
    ///
    /// - Parameter arguments: No argument.
    /// - Returns: The name of the tool.
    func call(arguments _: NoArguments) async throws -> String {
        name
    }

    /// Refuses each payload, because the tool has no operation.
    ///
    /// - Parameter arguments: The payload.
    /// - Returns: Never.
    /// - Throws: ``NoOperation`` for each payload.
    func perform(_ arguments: GeneratedContent) async throws -> String {
        throw NoOperation()
    }
}
