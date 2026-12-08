import Foundation
import FoundationModels

// MARK: - The value an inner `tools.*` call gives a snippet
//
// A tool whose output is a `@Generable` value crosses into a snippet as an
// object, through `ArgumentMarshaler.renderOutput`, which also parses a text
// that is one whole JSON object or array. What this file adds is the step for
// a tool that knows more about its own text than a parse does:
// `tools.shell.execute` adds the whole stored output of the command.
//
// A value in a snippet uses no tokens of the model. Thus an inner call has no
// budget (`ToolContext.modelTextBudget` is `nil`), and each tool gives its full
// text to a snippet.
//
// An inner call never gives a snippet a pending object: each inner call runs
// to completion, and only the outer `runCode` call goes to the background
// (see `RunToCompletionInnerTool`, task `^6nnykct`).

/// A tool whose `String` output has a structured value for a snippet.
///
/// The model reads the text as it is. Only an inner `tools.*` call of a
/// snippet reads the value that ``snippetValue(ofOutput:)`` gives.
protocol SnippetOutputShaping {
    /// The value that a snippet gets for one output of this tool.
    ///
    /// - Parameter output: The text that the call gave.
    /// - Returns: The value for the snippet.
    func snippetValue(ofOutput output: String) async -> InterpreterValue
}

/// An `OperationDescribing` tool whose answer of an operation has a
/// structured value for a snippet: the parent of an ``OperationVerbTool``.
protocol OperationSnippetShaping {
    /// The value that a snippet gets for one answer of one operation.
    ///
    /// - Parameters:
    ///   - answer: The text that the operation gave.
    ///   - opString: The op string of the operation.
    /// - Returns: The value for the snippet, or `nil` to keep the parsed
    ///   answer.
    func snippetValue(ofAnswer answer: String, forOperation opString: String) async -> InterpreterValue?
}

/// The value that an inner `tools.*` call gives a snippet.
enum SnippetOutput {
    /// The value that a snippet gets for the output of `tool`.
    ///
    /// A ``SnippetOutputShaping`` tool decides for itself, and the
    /// ``OperationSnippetShaping`` parent of an operation verb decides for the
    /// verb. Every other output goes through `ArgumentMarshaler.renderOutput`.
    ///
    /// - Parameters:
    ///   - output: The output of the call.
    ///   - tool: The tool that gave it.
    /// - Returns: The value for the snippet.
    /// - Throws: What `ArgumentMarshaler.renderOutput` throws.
    static func value<Output: PromptRepresentable>(
        of output: Output, from tool: any Tool
    ) async throws -> InterpreterValue {
        if let text = output as? String, let shaping = tool as? any SnippetOutputShaping {
            return await shaping.snippetValue(ofOutput: text)
        }
        if let verb = tool as? OperationVerbTool, let content = output as? GeneratedContent,
            let shaping = verb.parent as? any OperationSnippetShaping,
            let value = await shaping.snippetValue(ofAnswer: content.jsonString, forOperation: verb.descriptor.opString)
        {
            return value
        }
        return try ArgumentMarshaler.renderOutput(output)
    }
}
