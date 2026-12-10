// The `form ask` operation of the `ask` tool: a form of the restricted MCP
// subset.
//
// The operation conforms to `OperationDefinition` by hand, and not with
// `@Operation`: its `requestedSchema` is a JSON object of any members, and
// `@Operation` takes only the primitive types. The parameter is
// `ParamType.object`, thus a snippet sends a plain object and a model sends
// text that holds one JSON object.
//
// The operation has no `url`: a model has no URL flow to complete. The URL
// mode stays for a tool and an MCP server, through `ToolContext.elicit`.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// Asks the user to fill a form (`form ask`).
struct FormAsk: OperationDefinition {
    /// The shared context of the tool.
    typealias Context = AskToolContext

    /// The JSON text of the answer, or a corrective text.
    typealias Output = String

    /// The question form: `form`.
    static let verb = "form"

    /// The noun of the tool: `ask`.
    static let noun = AskTool.toolName

    /// What the operation does.
    static let operationDescription = """
        Ask the user to fill a form, and wait for the answer (elicit a form). On an accept, content is the object \
        of the fields. With no form, the user gives a free answer.
        """

    /// Asking changes nothing that a later call can see.
    static let isReadOnly = true

    /// The facts of a question (``AskTool/questionFacts``).
    static let facts = AskTool.questionFacts

    /// Tool only: a UI does not ask itself a question.
    static let exposure: Exposure = .tool

    /// The name of the `message` parameter.
    private static let messageKey = "message"

    /// The name of the `requestedSchema` parameter.
    private static let requestedSchemaKey = "requestedSchema"

    /// The name of the `sensitive` parameter.
    private static let sensitiveKey = "sensitive"

    /// The parameters: `message`, and the optional `requestedSchema` and
    /// `sensitive`.
    static let parameterMetadata: [ParamMeta] = [
        ParamMeta(name: messageKey, type: .string, required: true, description: AskToolText.messageGuide),
        ParamMeta(
            name: requestedSchemaKey, type: .object, required: false, description: AskToolText.requestedSchemaGuide),
        ParamMeta(name: sensitiveKey, type: .boolean, required: false, description: AskToolText.sensitiveGuide),
    ]

    /// The schema of the type. The fused schema of the tool comes from
    /// ``parameterMetadata``, thus this one names no property.
    static var generationSchema: GenerationSchema {
        GenerationSchema(type: Self.self, description: operationDescription, properties: [])
    }

    /// The question.
    let message: String

    /// The JSON text of the form, or `nil` for a free answer.
    let requestedSchema: String?

    /// Tells if the answer holds a secret.
    let sensitive: Bool?

    /// Reads the operation from a resolved payload.
    ///
    /// The form is a JSON object, or a text that holds one. Each one is kept
    /// as JSON text, which ``execute(in:)`` decodes.
    ///
    /// - Parameter content: The payload, with the canonical parameter names.
    /// - Throws: What `GeneratedContent.value(_:forProperty:)` throws for a
    ///   missing or mistyped `message` or `sensitive`.
    init(_ content: GeneratedContent) throws {
        message = try content.value(String.self, forProperty: Self.messageKey)
        sensitive = try content.value(Bool?.self, forProperty: Self.sensitiveKey)
        let form = try content.value(GeneratedContent?.self, forProperty: Self.requestedSchemaKey)
        switch form?.kind {
        case .none, .null?: requestedSchema = nil
        case .string(let text)?: requestedSchema = text
        default: requestedSchema = form?.jsonString
        }
    }

    /// The parameters of the operation, as a payload.
    var generatedContent: GeneratedContent {
        var properties: [(String, any ConvertibleToGeneratedContent)] = [(Self.messageKey, message)]
        if let requestedSchema { properties.append((Self.requestedSchemaKey, requestedSchema)) }
        if let sensitive { properties.append((Self.sensitiveKey, sensitive)) }
        return GeneratedContent(properties: properties, uniquingKeysWith: { _, new in new })
    }

    /// Asks the user to fill the form.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The JSON text of the answer, or a corrective for a form that
    ///   is not one JSON object of the restricted MCP subset.
    /// - Throws: What ``AskToolContext/answer(to:)`` throws.
    func execute(in context: AskToolContext) async throws -> String {
        try await context.answer { () throws(ElicitationArgumentError) in
            ElicitationQuestion.form(
                message: message, requestedSchema: try ElicitationLimits.requestedSchema(requestedSchema),
                sensitive: sensitive ?? false)
        }
    }
}
