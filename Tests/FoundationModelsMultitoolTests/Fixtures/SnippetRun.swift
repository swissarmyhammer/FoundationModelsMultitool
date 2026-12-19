// `SnippetRun` — one `runCode` snippet over a registry, for the tests that read what the snippet gave.
//
// `DirectOnlyToolMountTests` and `RootToolGroupResolutionTests` each run a snippet over a registry that they built,
// and read its output, or the string that it returned. The run and the decode are written one time here.

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Runs one snippet of `runCode` over a registry.
enum SnippetRun {
    /// The output of a snippet: the text that the `runCode` tool answers.
    ///
    /// - Parameters:
    ///   - code: The code of the snippet.
    ///   - registry: The registry of the `runCode` tool.
    /// - Returns: The output.
    /// - Throws: An error of the run.
    static func output(of code: String, over registry: MultiTool.Registry) async throws -> String {
        try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    /// The string that a snippet returned.
    ///
    /// - Parameters:
    ///   - code: The code of the snippet, which returns a string.
    ///   - registry: The registry of the `runCode` tool.
    /// - Returns: The string.
    /// - Throws: An error of the run, or of the decode of its output.
    static func returnedText(of code: String, over registry: MultiTool.Registry) async throws -> String {
        try RunOutput.decoded(String.self, from: try await output(of: code, over: registry))
    }
}
