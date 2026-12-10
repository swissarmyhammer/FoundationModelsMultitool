// `AskTool` — the `ask` tool: the operations that ask the user one question
// in the middle of the work of a model (the unified namespace, the user
// decision of 2026-12-08: "we need an ask/elicit top level tool as well").
//
// The tool has the shape of `SnapshotsTool`: a public struct that holds an
// `OperationTool` of its operations. Each operation is tool only: it has no
// GraphQL field, because a UI does not ask itself a question.
//
// **A host mounts the tool only when a person is present.** The host gives
// the same instance as the direct tool of the session and to
// `MultiTool.Builder.withAsk(_:)`, and it does both only when the user
// presence of the session is not `.headless` ("elicit should not be installed
// unless a person is present"). Multitool keeps the run-time rule of the user
// presence only for the hint of a `tools.ask` call in a headless run (see
// `AskToolHint`).
//
// Each operation goes to `ToolContext.elicit`, the path of each question of a
// tool, through the shared question engine (`AskQuestion.swift`). An
// elicitation of an MCP server does not go through this tool.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// The `ask` tool: ask the user for a text, a number, a yes or a no, one
/// option, some options, or a form, and get the answer of the user.
///
/// ```swift
/// let ask = try AskTool()
/// builder.withAsk(ask)        // tools.ask.<verb> in a runCode snippet
/// // and give `ask` as a direct tool of the session.
/// // The model calls: ask({ op: "confirm", message: "Delete the branch?" })
/// ```
///
/// Each answer is the JSON text of `{ action, content, reason }`: `action` is
/// `accept`, `decline` or `cancel`; `content` is the answer of an accept, and
/// `null` for a decline or a cancel; `reason` is the reason of a decline or a
/// cancel, and `null` when there is none. Arguments that are not a question
/// that the form can hold give a corrective text, and no question goes to the
/// user.
///
/// **The tool is a value type, and a host copies it.** A copy holds no state.
public struct AskTool: Tool, OperationDescribing {
    /// The raw payload: an `op` and the fields of one operation.
    public typealias Arguments = GeneratedContent

    /// The JSON text of the answer, or a corrective text.
    public typealias Output = String

    /// The model-facing name of the tool, and the noun of its verbs in code
    /// mode.
    static let toolName = "ask"

    /// What each question does, for the deny rules: it sends the question to
    /// the person, and its answer shows what the person gives. Each operation
    /// is still read-only: it changes nothing that a later call can see.
    static let questionFacts: [OperationFact] = [.read, .send]

    /// The operations of the tool, in the order of the schema.
    static let operations: [AnyOperation<AskToolContext>] = [
        AnyOperation(TextAsk.self),
        AnyOperation(NumberAsk.self),
        AnyOperation(ConfirmAsk.self),
        AnyOperation(ChooseAsk.self),
        AnyOperation(ChooseManyAsk.self),
        AnyOperation(FormAsk.self),
    ]

    /// The tool that resolves and dispatches each call.
    let operationTool: OperationTool<AskToolContext>

    /// Makes the `ask` tool.
    ///
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    public init() throws {
        operationTool = try OperationTool(
            name: Self.toolName,
            description: AskToolText.toolDescription,
            context: AskToolContext(),
            operations: Self.operations,
            namesOperationsInTexts: true)
    }

    /// The model-facing name of the tool: `ask`.
    public var name: String {
        operationTool.name
    }

    /// The description that the model reads.
    public var description: String {
        operationTool.description
    }

    /// The fused schema of the operations.
    public var parameters: GenerationSchema {
        operationTool.parameters
    }

    /// Whether FoundationModels puts ``parameters`` into the prompt. The same
    /// value as the operation tool.
    public var includesSchemaInInstructions: Bool {
        operationTool.includesSchemaInInstructions
    }

    /// One descriptor for each operation, in tool order. The registry of
    /// `runCode` mounts one verb for each.
    public var operationDescriptors: [OperationDescriptor] {
        operationTool.operationDescriptors
    }

    /// The descriptor of the operation that ``call(arguments:)`` runs for
    /// `arguments`: the answer of the operation tool, which reads the short
    /// form, the verb synonyms and the verb families.
    ///
    /// - Parameter arguments: The payload of the model call.
    /// - Returns: The descriptor, or `nil` when the call runs no operation.
    public func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
        operationTool.operationDescriptor(for: arguments)
    }

    /// Resolves `arguments` to one operation and asks its question.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The JSON text of the answer, or a corrective text.
    /// - Throws: The error of `OperationTool.call(arguments:)`.
    public func call(arguments: GeneratedContent) async throws -> String {
        OperationToolAnswer.plainText(of: try await operationTool.call(arguments: arguments))
    }

    /// Asks the question of one operation for a host, as a `runCode` verb
    /// does.
    ///
    /// - Parameter arguments: The payload with the `op` key and the fields of
    ///   one operation.
    /// - Returns: The JSON text of the answer, or a corrective text.
    /// - Throws: The refusal of `OperationTool.perform(_:)` for a payload
    ///   that names no operation or lacks a required field.
    public func perform(_ arguments: GeneratedContent) async throws -> String {
        OperationToolAnswer.plainText(of: try await operationTool.perform(arguments))
    }
}
