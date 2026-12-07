// `ToolParameterDescriptionTests` — each parameter of each tool has a
// description (the schema is the only text that tells a model what to write).
//
// The test reads the JSON of the schema, as the model gets it. A new verb of a
// capability is in the test with no change. A new tool type that is not in the
// test makes the second test fail.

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
    private static let forwardingTypes: Set<String> = ["MCPTool", "RunToCompletionInnerTool"]

    // MARK: - The tools

    /// Each tool of the package: the tools of each capability, the verb of each
    /// operation, `runCode` and `searchTools`.
    ///
    /// - Returns: The tools.
    /// - Throws: What a tool or the registry throws.
    private static func tools() throws -> [any Tool] {
        let root = TestSupport.makeTemporaryDirectory(named: directoryName)
        let snapshots = SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: directoryName))
        let servers = MCPServerRegistry(storage: InMemoryMCPServerStorage([]))
        let builder = try MultiTool.Builder(mode: .open)
            .withShell(storeDirectory: TestSupport.makeTemporaryDirectory(named: directoryName))
            .withFiles(root: root)
            .withGit(root: root)
            .withEnvironment()
            .withWeb(configuration: WebConfiguration(providers: []))
            .withCapability(SnapshotsCapability(store: snapshots))
            .withOperationTool(noun: MCPServersTool.toolName, tool: MCPServersTool(registry: servers) { _ in true })
            .withSessions(SessionsTool(directory: InMemorySessionDirectory()))
        let registered = builder.registrySource.registrations.flatMap { registration -> [any Tool] in
            guard case .capability(let capability) = registration else { return [] }
            return capability.tools
        }
        let verbs = try registered.compactMap { $0 as? any OperationDescribing }.flatMap { tool in
            try tool.operationDescriptors.map { try OperationVerbTool(parent: tool, descriptor: $0) }
        }
        let registry = try builder.buildRegistry()
        return registered + verbs
            + [MultiTool(registry: registry), try SearchToolsTool(registry: registry, selection: nil)]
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
        let declared = ToolConformances.typeNames(in: "FoundationModelsMultitool")
        let checked = try Self.tools().map(ToolConformances.typeName)

        #expect(declared.contains("SessionsTool"))
        #expect(declared.subtracting(checked).subtracting(Self.forwardingTypes) == [])
    }

    /// A type that gets its conformance from an extension.
    fileprivate struct ExtendedTool<Value: Sendable>: Sendable {}

    @Test("the search of the tool types finds a type that names only a refined protocol, and a generic type with an extension")
    func theSearchFindsEachForm() {
        let found = ToolConformances.typeNames(in: "FoundationModelsMultitoolTests")

        #expect(
            found.isSuperset(of: ["NotesOperationTool", "ToolParameterDescriptionTests.ExtendedTool"]),
            "found: \(found.sorted())")
    }

    @Test("a description that is a constant is in the schema")
    func aConstantDescriptionIsInTheSchema() throws {
        let operation = try #require(PinSession.parameterMetadata.first { $0.name == "id" })

        #expect(operation.description == SessionsToolText.optionalSessionReference)
    }

    @Test("the name of the type of a tool is its name in the conformance records")
    func theTwoNamesAreTheSame() {
        let name = ToolConformances.typeName(of: ExtendedTool<Int>())

        #expect(name == "ToolParameterDescriptionTests.ExtendedTool")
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

extension ToolParameterDescriptionTests.ExtendedTool: Tool {
    var name: String { "extended" }
    var description: String { "A tool of a test." }
    var parameters: GenerationSchema { GeneratedContent.generationSchema }

    func call(arguments: GeneratedContent) async throws -> String { "" }
}
