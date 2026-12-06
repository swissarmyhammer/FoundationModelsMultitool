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
// A value in a snippet uses no tokens of the model. Thus a tool that cuts its
// text for a model gives its full text to a snippet (`SnippetFormTool`).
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

/// A tool that cuts its output for a model, and that has a form with no cut for
/// a snippet.
protocol SnippetFormTool: Tool {
    /// The form of this tool that a snippet calls. It gives the full output.
    var snippetForm: Self { get }
}

/// The value that an inner `tools.*` call gives a snippet.
enum SnippetOutput {
    /// The tool that an inner `tools.*` call of a snippet calls for `tool`.
    ///
    /// - Parameter tool: The registered tool.
    /// - Returns: The snippet form of a ``SnippetFormTool``, else `tool`.
    static func snippetForm(of tool: any Tool) -> any Tool {
        (tool as? any SnippetFormTool)?.snippetForm ?? tool
    }

    /// The value that a snippet gets for the output of `tool`.
    ///
    /// A ``SnippetOutputShaping`` tool decides for itself. Every other output
    /// goes through `ArgumentMarshaler.renderOutput`.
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
        return try ArgumentMarshaler.renderOutput(output)
    }
}
