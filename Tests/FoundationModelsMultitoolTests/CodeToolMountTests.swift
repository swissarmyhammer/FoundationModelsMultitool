// `CodeToolMountTests` — the `code` noun tool of FoundationModelsCodeContext,
// mounted the way a host mounts it: `withOperationTool(noun: CodeTool.name,
// tool: CodeTool.make(context:))`.
//
// The model view of the tool becomes the verbs `tools.code.search`,
// `tools.code.searchSymbols` and `tools.code.detectProjects`. The forgiving
// bindings read each page that they give as its list (`resultShapes`).
//
// The suite opens a real `CodeContext` over a temporary folder with no
// project marker, thus no language server starts and auto-install is off. The
// embedder is a fake, and no selection model runs.

import Foundation
import FoundationModelsCodeContext
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("CodeToolMountTests", .ownsTemporaryDirectories)
struct CodeToolMountTests {

    /// The name of the temporary folder of one test.
    private static let directoryName = "CodeToolMountTests"

    /// The path of each verb of the mounted `code` tool, in render order.
    private static let codePaths = ["code.search", "code.searchSymbols", "code.detectProjects"]

    /// The error of the selection factory: no test of this suite runs a
    /// selection.
    private struct SelectionNotUsed: Error {}

    /// Opens a `CodeContext` over a new folder, makes its `code` tool, and
    /// gives a registry that mounts it to `body`.
    ///
    /// - Parameter body: The work with the registry.
    /// - Throws: What the open of the context, the tool or `body` throws.
    private static func withMountedCode(_ body: (MultiTool.Registry) async throws -> Void) async throws {
        let root = TestSupport.makeTemporaryDirectory(named: directoryName)
        let manager = await CodeContextManager(
            embedder: RecordingEmbedder(), selection: { _ in throw SelectionNotUsed() },
            autoInstall: LspAutoInstall(isEnabled: false), eventSource: nil)
        do {
            let tool = try CodeTool.make(context: try await manager.context(for: root))
            let registry = try MultiTool.Builder(mode: .open)
                .withOperationTool(noun: CodeTool.name, tool: tool)
                .buildRegistry()
            try await body(registry)
        } catch {
            await manager.shutdown()
            throw error
        }
        await manager.shutdown()
    }

    @Test("withOperationTool mounts the model view of the code tool as tools.code verbs")
    func theCodeToolRendersItsVerbs() async throws {
        try await Self.withMountedCode { registry in
            #expect(registry.surface.entries.map(\.path) == Self.codePaths)
        }
    }

    @Test("a page of detect projects reads as its list in a snippet")
    func aPageOfTheCodeToolReadsAsItsList() async throws {
        try await Self.withMountedCode { registry in
            let output = try await MultiTool(registry: registry).call(
                arguments: RunCodeArguments(
                    code: "const p = await tools.code.detectProjects({}); return [Array.isArray(p.items), p.length];"))

            #expect(output.hasPrefix("[true,0]"), "output was: \(output)")
        }
    }
}
