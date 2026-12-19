// `RootToolGroupResolutionTests` — a snippet call of a root-level tool with an op, `tools.<root>({ op, ... })`,
// resolves its op with the resolver of the tool, as a direct call of the tool does (card ^5m91f20).
//
// The root-level tools have the resolver of Extras: the verb aliases (`create` is `add`), the aliases of a whole op
// (`unshare session` of the `sessions` tool is `remove share`), and the inference of the op from the keys. Each test
// sends one payload both ways, and expects one answer.

import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The tests of the op resolution of a snippet call of a root-level tool.
@Suite("RootToolGroupResolutionTests")
struct RootToolGroupResolutionTests {
    /// A root-level tool, and a snippet surface whose root-level tool is that same tool.
    private struct Setup<Root: OperationDescribing> where Root.Arguments == GeneratedContent, Root.Output == String {
        /// The tool that both calls reach.
        let tool: Root

        /// The `runCode` tool over a registry with ``tool`` as the direct tool of its noun.
        let runCode: MultiTool

        /// Makes the surface of `tool`.
        ///
        /// - Parameter tool: The root-level tool.
        /// - Throws: An error of the build of the registry.
        init(_ tool: Root) throws {
            self.tool = tool
            runCode = MultiTool(
                registry: try MultiTool.Builder(mode: .open).withOperationTool(noun: tool.name, tool: tool)
                    .buildRegistry())
        }

        /// The answer of a direct call of the tool with `payload`.
        ///
        /// - Parameter payload: The JSON text of the payload.
        /// - Returns: The answer text.
        /// - Throws: An error of the payload or of the call.
        func directAnswer(to payload: String) async throws -> String {
            try await tool.call(arguments: try GeneratedContent(json: payload))
        }

        /// The value that `tools.sessions(payload)` gives in a snippet.
        ///
        /// - Parameter payload: The JSON text of the payload, which is also a JS object literal.
        /// - Returns: The value, decoded as a string.
        /// - Throws: An error of the run, or of the decode of its output.
        func snippetAnswer(to payload: String) async throws -> String {
            let output = try await runCode.call(
                arguments: RunCodeArguments(code: "return await tools.\(tool.name)(\(payload));"))
            return try RunOutput.decoded(String.self, from: output)
        }

        /// The message of the error that `tools.sessions(payload)` throws in a snippet.
        ///
        /// - Parameter payload: The JSON text of the payload, which is also a JS object literal.
        /// - Returns: The message, or `ran` when the call threw nothing.
        /// - Throws: An error of the run, or of the decode of its output.
        func snippetRefusal(of payload: String) async throws -> String {
            let code = """
                try { await tools.\(tool.name)(\(payload)); return "ran"; } \
                catch (e) { return String(e.message); }
                """
            let output = try await runCode.call(arguments: RunCodeArguments(code: code))
            return try RunOutput.decoded(String.self, from: output)
        }
    }

    /// A payload of the `books` tool whose op is a verb synonym: `create` for `add`.
    private static let createPayload = #"{"op": "create book", "title": "Dune"}"#

    /// A payload of the `books` tool with no op, whose keys fit one operation: `title` is a name of `add book` only.
    private static let inferredPayload = #"{"title": "Dune"}"#

    /// A payload whose op is an alias of a whole op: `unshare session` is `remove share`, an operation of GraphQL.
    private static let unsharePayload = #"{"op": "unshare session"}"#

    /// A payload whose op names no operation of the tool.
    private static let unknownPayload = #"{"op": "explode session"}"#

    @Test("a verb synonym of an op runs in a snippet as it does in a direct call")
    func verbSynonymRunsAsDirectly() async throws {
        let setup = try Setup(try BooksOperationTool.make())

        let snippet = try await setup.snippetAnswer(to: Self.createPayload)

        #expect(snippet == (try await setup.directAnswer(to: Self.createPayload)))
    }

    @Test("an op inferred from the keys runs in a snippet as it does in a direct call")
    func inferredOpRunsAsDirectly() async throws {
        let setup = try Setup(try BooksOperationTool.make())

        let snippet = try await setup.snippetAnswer(to: Self.inferredPayload)

        #expect(snippet == (try await setup.directAnswer(to: Self.inferredPayload)))
    }

    @Test("an alias of a whole op gets in a snippet the corrective of a direct call")
    func aliasOfAWholeOpGetsTheDirectCorrective() async throws {
        let setup = try Setup(try SessionsTool(directory: InMemorySessionDirectory()))

        let refusal = try await setup.snippetRefusal(of: Self.unsharePayload)

        let direct = try await setup.directAnswer(to: Self.unsharePayload)
        #expect(refusal.contains(direct), "snippet: \(refusal)\ndirect: \(direct)")
    }

    @Test("an unknown op gets in a snippet the corrective of a direct call")
    func unknownOpGetsTheDirectCorrective() async throws {
        let setup = try Setup(try SessionsTool(directory: InMemorySessionDirectory()))

        let refusal = try await setup.snippetRefusal(of: Self.unknownPayload)

        let direct = try await setup.directAnswer(to: Self.unknownPayload)
        #expect(refusal.contains(direct), "snippet: \(refusal)\ndirect: \(direct)")
    }
}
