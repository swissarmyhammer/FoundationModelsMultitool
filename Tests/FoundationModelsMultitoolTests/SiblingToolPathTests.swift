import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The two `tools.*` paths `MultiTool` binds itself, beyond the registry's
/// own entries.
///
/// A real-model discovery run wrote `tools.searchTools(...)` in a snippet, got an
/// invented-path error, and spent the whole answer thrashing (task `bwk7knm`).
/// The guess was reasonable, so the surface accepts it: both siblings are real
/// bindings, reachable the same way every catalog tool is.
@Suite("Sibling tools.* paths")
struct SiblingToolPathTests {
    // MARK: - tools.runCode

    /// The decision of the user (2026-12-07): no nesting. A snippet does the
    /// whole work itself, thus no number limits the depth of a nesting.
    @Test("a snippet that calls tools.runCode gets the corrective, and the inner snippet does not run")
    func aNestedRunCodeIsRefusedAndRunsNothing() async throws {
        let counted = CountedCitiesTool()
        let multiTool = MultiTool(registry: try Self.registry(with: counted))

        let output = try await multiTool.call(
            arguments: RunCodeArguments(
                code: #"""
                    try {
                      await tools.runCode("await tools.countedCities({}); return 1;");
                      return "ran";
                    } catch (error) {
                      return String(error.message ?? error);
                    }
                    """#))

        let message = try JSONDecoder().decode(String.self, from: Data(output.utf8))
        #expect(message.hasSuffix(MultiTool.nestedRunCodeRefusal), "output was: \(output)")
        #expect(counted.calls.count == 0)
    }

    @Test("an uncaught call of tools.runCode is a repairable error that names no missing path")
    func anUncaughtNestedRunCodeIsARepairableError() async throws {
        let multiTool = MultiTool(registry: try Self.registry())

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: #"return await tools.runCode("return 1;");"#))

        #expect(output.contains(MultiTool.nestedRunCodeRefusal), "output was: \(output)")
        #expect(output.contains(RepairDirective.repairSnippet.closingLine))
        #expect(!output.contains("tools.runCode \(UnknownToolHint.missingPathPhrase)"))
    }

    /// The refused call is no inner call: no record of a returned value, of an
    /// error, or of a call in flight. Thus the answer is the value alone.
    @Test("a refused tools.runCode call records nothing, and the answer has no notice")
    func aRefusedNestedRunCodeRecordsNothing() async throws {
        let multiTool = MultiTool(registry: try Self.registry())

        let output = try await multiTool.call(
            arguments: RunCodeArguments(
                code: #"try { await tools.runCode({ code: "return 7;" }); } catch (error) {} return "done";"#))

        #expect(output == #""done""#)
    }

    // MARK: - tools.searchTools

    @Test("tools.searchTools is bound when the session mounts a discovery tool")
    func searchToolsIsBoundWhenMounted() async throws {
        let registry = try Self.registry()
        let searchTools = try SearchToolsTool(registry: registry, selection: nil)
        let multiTool = MultiTool(registry: registry, searchTools: searchTools)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "return typeof tools.searchTools;")
        )

        #expect(output == #""function""#)
    }

    @Test("a snippet's tools.searchTools returns exactly what the mounted tool returns")
    func searchToolsInASnippetMatchesTheMountedTool() async throws {
        let registry = try Self.registry()
        let searchTools = try SearchToolsTool(registry: registry, selection: nil)
        let multiTool = MultiTool(registry: registry, searchTools: searchTools)
        let query = "the cities on the trip"

        let direct = try await searchTools.call(arguments: SearchToolsArguments(task: query))
        let fromSnippet = try await multiTool.call(
            arguments: RunCodeArguments(code: "return await tools.searchTools(\(Self.jsString(query)));")
        )

        // The snippet's value is JSON, so the tool's own text is compared
        // against the decoded value rather than against a re-quoted copy.
        let decoded = try JSONDecoder().decode(String.self, from: Data(fromSnippet.utf8))
        #expect(decoded == direct)
    }

    @Test("tools.searchTools is absent when the registry mounts no discovery tool")
    func searchToolsIsAbsentInDirectMode() async throws {
        let multiTool = MultiTool(registry: try Self.registry())

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "return typeof tools.searchTools;")
        )

        #expect(output == #""undefined""#)
    }

    // MARK: - Forgiving argument shapes

    @Test("tools.searchTools takes the object form the generated signatures teach")
    func searchToolsAcceptsTheObjectForm() async throws {
        let registry = try Self.registry()
        let searchTools = try SearchToolsTool(registry: registry, selection: nil)
        let multiTool = MultiTool(registry: registry, searchTools: searchTools)

        let searched = try await multiTool.call(
            arguments: RunCodeArguments(code: #"return await tools.searchTools({ task: "the cities" });"#)
        )

        #expect(searched.contains("tools.getCities"))
    }

    // MARK: - Fixtures

    /// A registry carrying one real tool, so `tools.searchTools` has a
    /// catalog entry to find beyond the siblings themselves.
    ///
    /// - Parameter extra: One more tool, or `nil`.
    /// - Returns: The registry.
    /// - Throws: What the builder throws.
    private static func registry(with extra: (any Tool)? = nil) throws -> MultiTool.Registry {
        var builder = MultiTool.Builder(mode: .open).addTool(CitiesTool())
        if let extra {
            builder = builder.addTools([extra])
        }
        return try builder.buildRegistry()
    }

    /// A tool that counts its calls: the proof that a refused nested snippet
    /// ran nothing.
    private struct CountedCitiesTool: Tool {
        let name = "countedCities"
        let description = "The cities on the trip, with a count of the calls."

        /// The count of the calls.
        let calls = CallCounter()

        func call(arguments: NoArguments) async throws -> CitiesOutput {
            calls.increment()
            return CitiesOutput(cities: ["AAA"])
        }
    }

    /// Renders `value` as a JavaScript string literal.
    ///
    /// `JSONEncoder` escapes the text the same way JavaScript reads it.
    ///
    /// - Parameter value: the text to embed in generated JavaScript.
    /// - Returns: `value` as a quoted, escaped JS string literal.
    private static func jsString(_ value: String) -> String {
        String(decoding: (try? JSONEncoder().encode(value)) ?? Data(), as: UTF8.self)
    }
}
