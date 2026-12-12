// `FindAliasTests` — `find` means one thing on each noun: it is an alias of `search`.
//
// The decision of the user (card ^jdxgekt, "find = search everywhere"): `find <noun>` is `search <noun>` on each
// noun that has a search, at the door of the tool and in code mode (`tools.<noun>.find`). A noun with no search has
// no `find`. On the files, `find` is the search of the files, by name or by text, and `glob` keeps its own name.
//
// The check reads each operation tool of the package, as `ToolParameterDescriptionTests.tools()` builds them, so a
// new tool or a new search is in it with no change here: a search with no `find` makes the first test fail.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The tests of `find` as the alias of `search` on each noun.
@Suite("FindAliasTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FindAliasTests {
    /// The universal alias of a search.
    private static let findVerb = "find"

    /// The verb of a search.
    private static let searchVerb = "search"

    /// The nouns of the tools that have a search: the check must find each one, so that a check that reads no tool
    /// does not pass.
    private static let toolsWithASearch: Set = ["files", "mcpServers", "sessions", "shell", "web"]

    /// Each operation tool of the package, as the model mounts it.
    ///
    /// - Returns: The tools.
    /// - Throws: What a tool or the registry throws.
    private static func operationTools() throws -> [any OperationDescribing] {
        try ToolParameterDescriptionTests.tools().compactMap { $0 as? any OperationDescribing }
    }

    /// The operations of a tool that a model sees and that search.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The operations, none for a tool with no search.
    private static func searches(of tool: any OperationDescribing) -> [OperationDescriptor] {
        tool.modelOperationDescriptors.filter { NameMatcher.hasSameWords($0.verb, as: searchVerb) }
    }

    /// The declared op that a tool resolves for a call with one op text.
    ///
    /// - Parameters:
    ///   - tool: The tool.
    ///   - text: The op text.
    /// - Returns: The declared op, or `nil`.
    private static func resolved(by tool: any OperationDescribing, op text: String) -> String? {
        tool.operationDescriptor(for: GeneratedContent(properties: ["op": text]))?.opString
    }

    // MARK: - The door of the tool

    @Test("the check reads each tool that has a search")
    func theCheckReadsEachToolThatHasASearch() throws {
        let names = try Self.operationTools().filter { !Self.searches(of: $0).isEmpty }.map(\.name)

        #expect(Set(names) == Self.toolsWithASearch)
    }

    @Test("find <noun> is the declared search <noun> in each tool that has a search")
    func findIsTheSearchAtTheDoorOfTheTool() throws {
        let failures = try Self.operationTools().flatMap { tool in
            Self.searches(of: tool).compactMap { search -> String? in
                let got = Self.resolved(by: tool, op: "\(Self.findVerb) \(search.noun)")
                return got == search.opString ? nil : "\(tool.name): find \(search.noun) gave \(got ?? "nil")"
            }
        }

        #expect(failures == [])
    }

    @Test("find <noun> is no operation of a tool that has no search")
    func findIsNoOperationOfAToolWithNoSearch() throws {
        let failures = try Self.operationTools().filter { Self.searches(of: $0).isEmpty }.flatMap { tool in
            tool.modelOperationDescriptors.compactMap { operation -> String? in
                let got = Self.resolved(by: tool, op: "\(Self.findVerb) \(operation.noun)")
                return got == nil ? nil : "\(tool.name): find \(operation.noun) gave \(got ?? "nil")"
            }
        }

        #expect(failures == [])
    }

    @Test("glob keeps its own name on the files: glob files is the search of the files")
    func globIsTheSearchOfTheFiles() throws {
        let files = try #require(try Self.operationTools().first { $0.name == "files" })

        #expect(Self.resolved(by: files, op: "glob files") == "search files")
    }

    // MARK: - Code mode

    @Test("tools.<noun>.find is tools.<noun>.search in code mode, for each tool that has a search")
    func findIsTheSearchInCodeMode() async throws {
        let groups = try Self.operationTools().filter { !Self.searches(of: $0).isEmpty }.map(\.name).sorted()
        let list = groups.map { "\"\($0)\"" }.joined(separator: ", ")
        let registry = try ToolParameterDescriptionTests.makeBuilder().buildRegistry()
        let code = "return [\(list)].map((g) => g + \":\" + (tools[g].find === tools[g].search)).join(\",\");"

        let output = try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))

        #expect(output.contains(groups.map { "\($0):true" }.joined(separator: ",")), "output was: \(output)")
    }
}
