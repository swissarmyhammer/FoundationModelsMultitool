import Foundation
import FoundationModels
import Testing

@testable import FoundationModelsMultitool

/// M7 coverage for `MultiTool`'s in-snippet `help()`/`docs()` globals —
/// in-language introspection backed by the very same `APISurface`/`Entry`
/// data that backs the registry-backed selection tier's instruction prefix
/// and `searchTools` (M2.5/M6) — plan.md M7: in-language introspection backed
/// by the same `APISurface` (one source of truth with the selection tier's
/// instruction prefix and searchTools).
///
/// Reuses `WeatherTool` (`ToolAPIRendererFixtures.swift`, plan.md's own
/// worked `getWeather` example) and `GithubCreateIssueTool`
/// (`BuilderSurfaceFixtures.swift`, plan.md's own worked grouped example)
/// rather than authoring bespoke fixtures — both are already the package's
/// canonical stand-ins for a standalone and a grouped tool.
@Suite("HelpDocs")
struct HelpDocsTests {
    /// A registry mixing a standalone tool (`getWeather`) and a grouped tool
    /// (`github.createIssue`), so `help()`'s grouped-layout entry (plan.md
    /// Resolved #5) has something real to report.
    private func makeRegistry() throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open)
            .addTool(WeatherTool())
            .addGroup(named: "github", [GithubCreateIssueTool()])
            .buildRegistry()
    }

    // MARK: - help()

    @Test("runCode(\"return help()\") returns every tool's fully-qualified path, including group.name entries")
    func helpReturnsAllNamesIncludingGroupedEntries() async throws {
        let registry = try makeRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(arguments: RunCodeArguments(code: "return help();"))

        let decoded = try JSONDecoder().decode([String].self, from: Data(output.utf8))
        #expect(decoded == ["getWeather", "github.createIssue"])
    }

    // MARK: - docs(name)

    @Test("runCode(\"return docs('getWeather')\") returns the exact rendered block from the surface")
    func docsReturnsExactRenderedBlockForStandaloneTool() async throws {
        let registry = try makeRegistry()
        let multiTool = MultiTool(registry: registry)
        let expectedEntry = try #require(registry.surface.entries.first { $0.path == "getWeather" })

        let output = try await multiTool.call(arguments: RunCodeArguments(code: "return docs('getWeather');"))

        let decoded = try JSONDecoder().decode(String.self, from: Data(output.utf8))
        #expect(decoded == expectedEntry.block)
    }

    @Test("docs('github.createIssue') returns the exact rendered block for a grouped tool")
    func docsReturnsExactRenderedBlockForGroupedTool() async throws {
        let registry = try makeRegistry()
        let multiTool = MultiTool(registry: registry)
        let expectedEntry = try #require(registry.surface.entries.first { $0.path == "github.createIssue" })

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "return docs('github.createIssue');")
        )

        let decoded = try JSONDecoder().decode(String.self, from: Data(output.utf8))
        #expect(decoded == expectedEntry.block)
    }

    @Test("docs('nope') returns a helpful error naming close matches, not a crash")
    func docsUnknownNameReturnsErrorWithNearMatches() async throws {
        let registry = try makeRegistry()
        let multiTool = MultiTool(registry: registry)

        // "getWether" is one deletion away from "getWeather" (edit distance
        // 1), and much farther from "github.createIssue" — so a
        // distance-ranked suggestion list should surface "getWeather" first.
        let output = try await multiTool.call(arguments: RunCodeArguments(code: "return docs('getWether');"))

        let decoded = try JSONDecoder().decode(String.self, from: Data(output.utf8))
        #expect(decoded.contains("getWeather"))
        #expect(decoded.lowercased().contains("unknown"))
    }

    @Test("docs() with no registered tools still returns a helpful, non-crashing message")
    func docsUnknownNameWithNoCandidatesStillDegradesGracefully() async throws {
        let registry = try MultiTool.Builder(mode: .open).buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(arguments: RunCodeArguments(code: "return docs('anything');"))

        let decoded = try JSONDecoder().decode(String.self, from: Data(output.utf8))
        #expect(decoded.lowercased().contains("unknown"))
    }

    @Test("docs() called with a non-string argument returns a usage hint, not a crash")
    func docsWithNonStringArgumentReturnsUsageHint() async throws {
        let registry = try makeRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(arguments: RunCodeArguments(code: "return docs(42);"))

        let decoded = try JSONDecoder().decode(String.self, from: Data(output.utf8))
        #expect(decoded.contains("requires a string"))
    }

    @Test("docs() called with no argument gives the globals page and every tool path")
    func docsWithNoArgumentGivesTheOverview() async throws {
        // noturn24: `tools.docs()` asks for the docs of everything.
        let registry = try makeRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: #"const p = docs(); return [p.includes("tools.getWeather"), p.includes(docs("globals"))];"#))

        #expect(output.contains("[true,true]"), "output was: \(output)")
    }

    // MARK: - Sandbox: help()/docs() alongside the ambient globals

    @Test("no globals beyond tools.*, help, docs, and the five ambient globals are newly reachable")
    func sandboxExposesOnlyTheDocumentedGlobals() async throws {
        let registry = try makeRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: """
                const checks = [
                    typeof help === 'function',
                    typeof docs === 'function',
                    typeof status === 'function',
                    typeof wait === 'function',
                    typeof cancel === 'function',
                    typeof elicit === 'undefined',
                    typeof notify === 'function',
                    typeof progress === 'function',
                    typeof tools.getWeather === 'function',
                    typeof process === 'undefined',
                    typeof require === 'undefined',
                    typeof fetch === 'undefined',
                ];
                return checks.every(c => c === true);
                """)
        )

        #expect(output == "true")
    }
}
