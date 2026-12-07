// `GuideNamesTests` — `docs/GUIDE.md` lists each verb, field, alias and code of
// the nouns `file` and `mcpServer`, and of the nouns of the `sessions` tool.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Tests for the name tables of the guide.
@Suite("GuideNamesTests", .ownsTemporaryDirectories)
struct GuideNamesTests {

    /// Reads the texts between two backticks in one section of the guide.
    ///
    /// - Parameter heading: The heading of the section, with no `#`.
    /// - Returns: The texts.
    /// - Throws: The read error of the guide, or the failure of a requirement.
    private static func codeTexts(ofSection heading: String) throws -> Set<String> {
        let guide = try RepositoryFile.read(relativePath: "docs/GUIDE.md")
        let sections = guide.components(separatedBy: "\n### ")
        let section = try #require(sections.first { $0.hasPrefix("\(heading)\n") })
        return Set(section.matches(of: /`([^`\n]+)`/).map { String($0.output.1) })
    }

    /// Gives the coordinate of each root field of an endpoint.
    ///
    /// - Parameter schema: The SDL of the endpoint.
    /// - Returns: The coordinates, for example `Query.files`.
    /// - Throws: An error from the schema.
    private static func rootFields(of schema: String) throws -> [String] {
        let schema = try buildSchema(source: schema)
        return try [schema.queryType, schema.mutationType, schema.subscriptionType].compactMap { $0 }.flatMap { type in
            try type.fields().keys.map { "\(type.name).\($0)" }
        }
    }

    /// Gives each alias of a noun, at each position, and each name that has an
    /// alias.
    ///
    /// - Parameter table: The table of the noun.
    /// - Returns: The names. A root field is not here: the schema gives it.
    private static func names(of table: NounAliasTable) -> Set<String> {
        let verbsAndParameters = [table.verbs, table.parameters] + table.arguments.values
        return Set(verbsAndParameters.flatMap { names in names.flatMap { [$0.key] + $0.value } })
            .union(table.rootFields.values.flatMap { $0.values.flatMap { $0 } })
            .union(table.nouns)
    }

    /// The codes of the toolkit that the two endpoints give.
    private static let toolkitCodes: Set = ["NOT_FOUND", "RESYNC_REQUIRED"]

    @Test("the section Files lists each verb, field, alias and code of the noun file")
    func theFilesSectionIsComplete() throws {
        let graph = FilesGraphTests.Setup().graph
        let expected = try Set(FileNames.operations.map(\.toolVerb))
            .union(Self.names(of: FileNames.file))
            .union(Self.rootFields(of: graph.schema))
            .union(FilesGraphError.codes)
            .union(Self.toolkitCodes)
            .union(["EXTERNAL_CLIENT_READ_ONLY"])

        let missing = try expected.subtracting(Self.codeTexts(ofSection: "Files")).sorted()
        #expect(missing == [], "the guide does not name: \(missing)")
    }

    @Test("the section The MCP server registry lists each operation, field, alias and code of the noun mcpServer")
    func theServersSectionIsComplete() throws {
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage([]))
        let tool = try MCPServersTool(registry: registry) { _ in true }
        let expected = try Set(tool.operationDescriptors.map(\.opString))
            .union(Self.names(of: MCPServerNames.server).subtracting(MCPServerNames.server.verbs.keys))
            .union(Self.rootFields(of: MCPServersGraph.endpoint(of: registry).schema))
            .union(MCPServersRefusal.codes)
            .union(Self.toolkitCodes)
            .union([
                MCPServersPageError.invalidCursorCode, SearchQueryError.code,
                PageError.pageSizeBelowOne.code, "EXTERNAL_CLIENT_READ_ONLY",
            ])

        let missing = try expected.subtracting(Self.codeTexts(ofSection: "The MCP server registry")).sorted()
        #expect(missing == [], "the guide does not name: \(missing)")
    }

    @Test("the section Sessions lists each operation, field, alias and code of the sessions tool and endpoint")
    func theSessionsSectionIsComplete() throws {
        let directory = InMemorySessionDirectory()
        let expected = try SessionNames.tables.reduce(into: Set<String>()) { names, table in
            names.formUnion(Self.names(of: table).subtracting(table.verbs.keys))
        }
        .union(SessionsTool(directory: directory).operationDescriptors.map(\.opString))
        .union(Self.rootFields(of: SessionsGraph.endpoint(of: directory).schema))
        .union(["export", "messages"].flatMap { field in
            ["Session.\(field)"] + SessionsGraph.rules.aliases.aliases(of: field, in: .selection(type: "Session"))
        })
        .union(SessionsRefusal.codes)
        .union(Self.toolkitCodes)

        let missing = try expected.subtracting(Self.codeTexts(ofSection: "Sessions")).sorted()
        #expect(missing == [], "the guide does not name: \(missing)")
    }
}
