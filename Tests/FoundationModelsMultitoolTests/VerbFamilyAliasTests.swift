// `VerbFamilyAliasTests` — the verb families `start` = `run` = `use` and `read` = `fetch` = `open` come from the
// shared table of Extras (`VerbFamilies`), with no copy in the alias tables of the package (card ^7j3ejsh).
//
// The resolver of a tool reads the families for the `op` string, and `VerbSynonyms` reads them for the names of code
// mode. A table that repeats a family fails the group check of Extras (`repeatedAliases`), so no table here does.

import FoundationModels
import FoundationModelsExtras
import Operations
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The tests of the verb families in the tools of the package.
@Suite("VerbFamilyAliasTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct VerbFamilyAliasTests {
    /// The alias table of each noun of the package that a tool or a group reads.
    private static let tables: [NounAliasTable] =
        [FileNames.file, ShellNames.command, ShellNames.shell, WebNames.web, SnapshotNames.snapshot, GitNames.commit]
        + SessionNames.tables + MCPServerNames.tables

    /// The tool of the package with a name.
    ///
    /// - Parameter name: The name of the tool.
    /// - Returns: The tool.
    /// - Throws: When the tools do not build, or the package has no such tool.
    private static func tool(named name: String) throws -> any OperationDescribing {
        try #require(
            try ToolParameterDescriptionTests.tools().compactMap { $0 as? any OperationDescribing }
                .first { $0.name == name })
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

    /// Runs a snippet on the surface of the package.
    ///
    /// - Parameter code: The snippet.
    /// - Returns: The output of the snippet.
    /// - Throws: What the surface throws.
    private static func run(_ code: String) async throws -> String {
        let registry = try ToolParameterDescriptionTests.makeBuilder().buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    @Test("no alias table repeats a verb family of Extras")
    func noTableRepeatsAFamily() {
        let repeated = Self.tables.map { VerbFamilies.repeatedAliases(in: $0) }.filter { !$0.isEmpty }

        #expect(repeated.isEmpty, "repeated: \(repeated)")
    }

    @Test("the door of the tool reads the family of read for the web", arguments: ["fetch web", "open web"])
    func theFamilyOfReadResolvesTheWeb(_ op: String) throws {
        #expect(Self.resolved(by: try Self.tool(named: "web"), op: op) == "read web")
    }

    @Test("the door of the tool reads the family of run for the shell", arguments: ["start shell", "use shell"])
    func theFamilyOfRunResolvesTheShell(_ op: String) throws {
        #expect(Self.resolved(by: try Self.tool(named: "shell"), op: op) == "run shell")
    }

    @Test("code mode takes the family of read on the web and the family of run on the shell")
    func codeModeTakesTheFamilies() async throws {
        let output = try await Self.run(
            """
            return [tools.web.fetch === tools.web.read, tools.web.open === tools.web.read,
                tools.shell.start === tools.shell.run, tools.shell.use === tools.shell.run].join(",");
            """)

        #expect(output.contains("true,true,true,true"), "output was: \(output)")
    }
}
