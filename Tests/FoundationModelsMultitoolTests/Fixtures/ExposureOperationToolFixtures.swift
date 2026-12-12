import FoundationModels
import FoundationModelsExtras

// MARK: - `ExposureOperationTool` — one operation for each exposure
//
// `OperationExposureMountTests` mounts this tool on each mount path, and reads
// which operations become a verb in `tools.*` and an entry of the searchTools
// index. Three operations state an exposure (`.graphQL`, `.tool`, `.both`), and
// one operation states none, so Extras gives it `.both` with `statesExposure`
// false.

/// The typed arguments of ``ExposureOperationTool/call(arguments:)``: the `op`
/// key only, because no operation of the fixture has a parameter.
@Generable
struct ExposureCallArguments {
    @Guide(description: "The operation to do, for example `add item`.")
    var op: String
}

/// An `OperationDescribing` tool with one operation for each exposure.
///
/// The tool does no work. ``perform(_:)`` gives back the `op` of the payload,
/// so that a call shows which operation it reached.
struct ExposureOperationTool: OperationDescribing {
    /// The noun of every operation of this fixture.
    static let noun = "item"

    /// The op of the operation that states `.graphQL`: the GraphQL group has
    /// it, and the model view does not.
    static let graphQLOp = "list item"

    /// The op of a second operation that states `.graphQL`, for the tool
    /// whose operations all state `.graphQL`.
    static let secondGraphQLOp = "show item"

    /// The op of the operation that states `.tool`: the model view has it, and
    /// the GraphQL group does not.
    static let toolOp = "add item"

    /// The op of the operation that states `.both`.
    static let bothOp = "get item"

    /// The op of the operation that states no exposure. Extras gives it
    /// `.both`, with `statesExposure` false.
    static let unstatedOp = "edit item"

    /// The ops of the model view, in descriptor order: each op whose exposure
    /// includes the tool.
    static let modelViewOps = [toolOp, bothOp, unstatedOp]

    /// The key of the `op` string in a payload.
    private static let opParameter = "op"

    /// The name of a tool that the init gives no name.
    static let defaultName = "items"

    /// The name of the tool, which is the name of the direct tool of its noun. The default is
    /// ``defaultName``.
    let name: String

    let description = "Keeps items. Each operation has a different exposure."

    /// The descriptors of the four operations, one for each exposure: the full
    /// list, which the field view also reads.
    static let eachExposureDescriptors: [OperationDescriptor] = [
        descriptor(verb: "list", opString: graphQLOp, exposure: .graphQL),
        descriptor(verb: "add", opString: toolOp, exposure: .tool),
        descriptor(verb: "get", opString: bothOp, exposure: .both),
        OperationDescriptor(
            verb: "edit", noun: noun, opString: unstatedOp,
            description: "Edits one item. The operation states no exposure.", parameters: []),
    ]

    /// The descriptors of a tool whose operations all state `.graphQL`. Its
    /// model view is empty, which means that the noun has no model tool.
    static let graphQLOnlyDescriptors: [OperationDescriptor] = [
        descriptor(verb: "list", opString: graphQLOp, exposure: .graphQL),
        descriptor(verb: "show", opString: secondGraphQLOp, exposure: .graphQL),
    ]

    /// The descriptors of the operations of this tool: the full list.
    let operationDescriptors: [OperationDescriptor]

    /// Makes a tool with the operations of `operationDescriptors`.
    ///
    /// - Parameters:
    ///   - name: The name of the tool. The default is ``defaultName``.
    ///   - operationDescriptors: The full list of operations. The
    ///     default is one operation for each exposure.
    init(name: String = Self.defaultName, operationDescriptors: [OperationDescriptor] = Self.eachExposureDescriptors) {
        self.name = name
        self.operationDescriptors = operationDescriptors
    }

    /// The model-facing entry. It dispatches the payload with ``perform(_:)``.
    ///
    /// - Parameter arguments: The typed payload of one operation.
    /// - Returns: The `op` of the payload.
    func call(arguments: ExposureCallArguments) async throws -> String {
        try await perform(arguments.generatedContent)
    }

    /// Gives back the `op` of the payload.
    ///
    /// - Parameter arguments: The payload with the `op` key.
    /// - Returns: The `op` of the payload.
    /// - Throws: The decode error when the payload has no `op` string.
    func perform(_ arguments: GeneratedContent) async throws -> String {
        try arguments.value(String.self, forProperty: Self.opParameter)
    }

    /// A descriptor with no parameters that states `exposure`.
    ///
    /// - Parameters:
    ///   - verb: The verb of the operation.
    ///   - opString: The op string of the operation.
    ///   - exposure: The exposure that the operation states.
    /// - Returns: The descriptor, with `statesExposure` true.
    private static func descriptor(verb: String, opString: String, exposure: OperationExposure) -> OperationDescriptor {
        OperationDescriptor(
            verb: verb, noun: noun, opString: opString,
            description: "The operation `\(opString)`. It states the exposure `\(exposure)`.", parameters: [],
            exposure: exposure, statesExposure: true)
    }
}

// MARK: - `ForwardingExposureTool` — the shape of `SessionsTool` and `MCPServersTool`

/// An `OperationDescribing` tool that holds an ``ExposureOperationTool`` and
/// forwards each member to it.
///
/// `SessionsTool` and `MCPServersTool` have this shape: each holds an
/// operation tool, and gives its `operationDescriptors` as its own. The host
/// mounts each one with `withOperationTool(noun:tool:)`, and `withSessions(_:)`
/// is that call under the noun `sessions`.
struct ForwardingExposureTool: OperationDescribing {
    /// The tool that holds the operations.
    let operationTool: ExposureOperationTool

    var name: String { operationTool.name }

    var description: String { operationTool.description }

    var operationDescriptors: [OperationDescriptor] { operationTool.operationDescriptors }

    func call(arguments: ExposureCallArguments) async throws -> String {
        try await operationTool.call(arguments: arguments)
    }

    func perform(_ arguments: GeneratedContent) async throws -> String {
        try await operationTool.perform(arguments)
    }
}
