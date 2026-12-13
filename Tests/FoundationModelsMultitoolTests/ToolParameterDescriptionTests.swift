// `ToolParameterDescriptionTests` — each parameter of each tool has a
// description (the schema is the only text that tells a model what to write).
//
// The test reads the JSON of the schema, as the model gets it. A new verb of a
// capability is in the test with no change. A new tool type that is not in the
// test makes the second test fail. `ToolConformances` tells which forms of a
// type it finds, and names the two forms that it does not find.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsHooks
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The tests of the descriptions of the parameters.
@Suite("ToolParameterDescriptionTests", .ownsTemporaryDirectories)
struct ToolParameterDescriptionTests {
    /// The name of the temporary folders of this suite.
    private static let directoryName = "ToolParameterDescriptionTests"

    /// The tool types with no parameters of their own: the schema comes from
    /// an MCP server or from the tool that the type wraps.
    private static let forwardingTypes: [any Tool.Type] = [
        MCPTool.self, RunToCompletionInnerTool<MCPTool>.self, MultiTool.DirectOnlyTool<SessionsTool>.self,
    ]

    /// The engines of the noun tools and of the GraphQL groups of the
    /// package: `Tool` types that no registry mounts. A noun tool and an
    /// endpoint call each one as an engine, so the model reads no
    /// description of them.
    private static let engineTypes: [any Tool.Type] = [
        Read.self, Write.self, MakeDirectory.self, RemoveDirectory.self, Delete.self, Edit.self, Patch.self,
        List.self, Glob.self, Grep.self, Execute.self, GetLines.self, GrepHistory.self, Search.self, Fetch.self,
        Log.self, Blame.self, Branches.self, Changes.self, Commit.self, Diff.self, Now.self, OperatingSystem.self,
        Variables.self,
    ]

    // MARK: - The tools

    /// The builder of the one surface that holds each capability of the package: the `files`, `shell`, `git`,
    /// `environment`, `web`, `snapshots`, `mcpServers`, `sessions` and `ask` tools.
    ///
    /// - Returns: The builder.
    /// - Throws: What a capability throws.
    static func makeBuilder() throws -> MultiTool.Builder {
        let root = TestSupport.makeTemporaryDirectory(named: directoryName)
        let snapshots = SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: directoryName))
        let servers = MCPServerRegistry(storage: InMemoryMCPServerStorage([]))
        return try MultiTool.Builder(mode: .open)
            .withShell(storeDirectory: TestSupport.makeTemporaryDirectory(named: directoryName))
            .withFiles(root: root, folderWatch: .none)
            .withGit(root: root)
            .withEnvironment()
            .withWeb(configuration: WebConfiguration(providers: []))
            .withCapability(try SnapshotsCapability(store: snapshots))
            .withOperationTool(noun: MCPServersTool.toolName, tool: MCPServersTool(registry: servers) { _ in true })
            .withSessions(SessionsTool(directory: InMemorySessionDirectory()))
            .withAsk(AskTool())
    }

    /// Each tool of the package: the tools of each capability (the `files`,
    /// `shell`, `snapshots` and `web` noun tools), the verb of each operation,
    /// `runCode`, `searchTools` and `graphql`.
    ///
    /// - Returns: The tools.
    /// - Throws: What a tool or the registry throws.
    static func tools() throws -> [any Tool] {
        let builder = try makeBuilder()
        let registered = builder.registrySource.registrations.flatMap { registration -> [any Tool] in
            guard case .capability(let capability) = registration else { return [] }
            return capability.tools
        }
        let verbs = try registered.compactMap { $0 as? any OperationDescribing }.flatMap { tool in
            try tool.operationDescriptors.map { try OperationVerbTool(parent: tool, descriptor: $0) }
        }
        let registry = try builder.buildRegistry()
        // The three doors of the mount of a session: `searchTools`, `runCode` and `graphql`. The direct tools after
        // them are the tools of `mcpServers`, `sessions` and `ask`, which `registered` already holds.
        let doors = try registry.makeSessionToolsAndStaging(selection: nil).tools.filter {
            MultiTool.siblingToolPaths.contains($0.name)
        }
        return registered + verbs + doors
    }

    /// The paths of the properties with no description in a JSON schema.
    ///
    /// - Parameters:
    ///   - schema: The schema, or a part of it.
    ///   - path: The path of the part.
    /// - Returns: The paths.
    private static func undescribedProperties(of schema: Any, at path: String) -> [String] {
        if let list = schema as? [Any] {
            return list.flatMap { undescribedProperties(of: $0, at: path) }
        }
        guard let object = schema as? [String: Any] else {
            return []
        }
        let properties = object["properties"] as? [String: Any] ?? [:]
        let undescribed = properties.compactMap { name, property -> String? in
            let description = (property as? [String: Any])?["description"] as? String ?? ""
            return description.allSatisfy(\.isWhitespace) ? "\(path).\(name)" : nil
        }
        let nested = properties.flatMap { name, property in
            undescribedProperties(of: property, at: "\(path).\(name)")
        }
        let others = object.filter { $0.key != "properties" }.flatMap { _, value in
            undescribedProperties(of: value, at: path)
        }
        return undescribed + nested + others
    }

    // MARK: - The tests

    @Test("each parameter of each tool has a description")
    func eachParameterHasADescription() throws {
        let undescribed = try Self.tools().flatMap { tool in
            let schema = try JSONSerialization.jsonObject(with: JSONEncoder().encode(tool.parameters))
            return Self.undescribedProperties(of: schema, at: tool.name)
        }

        #expect(undescribed.sorted() == [])
    }

    @Test("each tool type of the module is in the check of the descriptions")
    func eachToolTypeIsInTheCheck() throws {
        let declared = ToolConformances.types(in: "FoundationModelsMultitool")
        let checked = try Self.tools().map { type(of: $0) as any Tool.Type } + Self.forwardingTypes + Self.engineTypes
        let descriptors = Set(checked.compactMap(ToolConformances.descriptor))

        #expect(declared.contains { $0.descriptor == ToolConformances.descriptor(of: SessionsTool.self) })
        #expect(declared.filter { !descriptors.contains($0.descriptor) }.map(\.name) == [])
        #expect(declared.filter(\.isClass).map(\.name) == [], "a tool type must be a struct or an enum")
    }

    /// A type that gets its conformance from an extension.
    fileprivate struct ExtendedTool<Value: Sendable>: Sendable {}

    /// A generic type with a tool.
    private enum Outer<Value: Sendable> {
        /// A tool with the name of the type in the suite.
        struct ExtendedTool: TestTool {}
    }

    @Test("the search of the tool types finds each form of a type, and two types with one name are two types")
    func theSearchFindsEachForm() throws {
        let found = Set(ToolConformances.types(in: "FoundationModelsMultitoolTests").map(\.descriptor))
        let types: [any Tool.Type] = [
            ExtendedTool<Int>.self, Outer<Int>.ExtendedTool.self, String.ExtendedTool.self,
        ]
        let descriptors = try types.map { try #require(ToolConformances.descriptor(of: $0)) }

        #expect(found.isSuperset(of: descriptors))
        #expect(Set(descriptors).count == types.count)
        #expect(
            ToolConformances.descriptor(of: ExtendedTool<Int>.self)
                == ToolConformances.descriptor(of: ExtendedTool<String>.self))
    }

    @Test("a description that is a constant is in the schema")
    func aConstantDescriptionIsInTheSchema() throws {
        let operation = try #require(TagSession.parameterMetadata.first { $0.name == "id" })

        #expect(operation.description == SessionsToolText.optionalSessionReference)
    }

    @Test("the text of the tags of tag session has the limit and the punctuation of the tag rule")
    func theTextOfTheTagsHasTheTagRule() throws {
        let text = try #require(TagSession.parameterMetadata.first { $0.name == "tags" }).description
        let numbers = text.matches(of: #/\d+/#).compactMap { Int($0.output) }
        let punctuation = try #require(text.split(separator: " and ").last).split(separator: " ")

        #expect(numbers == [1, SessionTagRule.lengthLimit])
        #expect(Set(punctuation.map(String.init)) == Set(SessionTagRule.punctuation.map(String.init)))
    }
}

/// A tool of a test, which refines `Tool` and is never called.
private protocol TestTool: Tool where Arguments == GeneratedContent, Output == String {}

extension TestTool {
    var name: String { "test" }
    var description: String { "A tool of a test." }
    var parameters: GenerationSchema { GeneratedContent.generationSchema }

    func call(arguments: GeneratedContent) async throws -> String { "" }
}

extension ToolParameterDescriptionTests.ExtendedTool: TestTool {}

extension String {
    /// A tool in an extension of a type of another module.
    fileprivate struct ExtendedTool: TestTool {}
}
