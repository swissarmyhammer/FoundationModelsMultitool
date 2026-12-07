// `SharedParameterTextTests` — the texts of a parameter that several operations
// of one tool have.
//
// The schema of an operation tool has one property for each name. A parameter
// with one text has only that text. A parameter with different texts has each
// text with the names of its operations, and the model gets it in each session.
// So a different text needs a reason: the behavior of the operations is
// different.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Testing

@testable import FoundationModelsMultitool

/// The tests of the texts of the shared parameters.
@Suite("SharedParameterTextTests")
struct SharedParameterTextTests {
    /// The golden file: each shared parameter of each operation tool, with its
    /// operations, its text in the schema, and the reason of a difference.
    private static let goldenPath = "\(TestResource.surfaceGoldensDirectory)/operation-tool-shared-parameters.txt"

    /// The part of the JSON schema that has the texts.
    private struct Schema: Decodable {
        /// One property of the schema.
        struct Property: Decodable {
            /// The text that the model reads.
            let description: String?
        }

        /// Each property by its name.
        let properties: [String: Property]
    }

    /// One operation tool of the package.
    private struct OperationToolCase {
        /// The tool.
        let tool: any OperationDescribing

        /// The differences of the texts of the tool.
        let differences: [ParameterTextDifference]

        /// Why the texts of a parameter are different, by its name.
        let reasons: [String: String]
    }

    /// Makes each operation tool of the package.
    ///
    /// - Returns: The tools.
    /// - Throws: What a tool throws.
    private static func makeCases() throws -> [OperationToolCase] {
        let sessions = try SessionsTool(directory: InMemorySessionDirectory())
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage([]))
        let servers = try MCPServersTool(registry: registry) { _ in true }
        return [
            OperationToolCase(
                tool: sessions, differences: sessions.operationTool.parameterTextDifferences,
                reasons: [
                    "agent": "One finds sessions, and one selects the agent of a new session and has a default.",
                    "archived": "One changes a session, and one makes a search wider.",
                    "folder": "One group finds sessions, and two make a session with a different default.",
                    "id": "The call with no id is different, and an external session has no short id and no slug.",
                    "limit": "The maximum is different, and one operation counts messages or turns.",
                    "message": "Only a fork can have no message.",
                    "source": "Only the operations that find sessions can have no source.",
                    "tags": "One group replaces the list, one adds to it, and one removes from it.",
                    "thoughts": "The default of a share is true.",
                    "title": "Only a rename needs the title.",
                ]),
            OperationToolCase(tool: servers, differences: servers.operationTool.parameterTextDifferences, reasons: [:]),
        ]
    }

    @Test("each parameter with different texts has a reason, and each reason has a difference")
    func eachDifferenceHasAReason() throws {
        for toolCase in try Self.makeCases() {
            let parameters = Set(toolCase.differences.map(\.parameter))

            #expect(parameters == Set(toolCase.reasons.keys), "\(toolCase.tool.name): \(toolCase.differences)")
        }
    }

    @Test("the text of each shared parameter is the text that a person read for each of its operations")
    func theTextsMatchTheGoldenFile() throws {
        let blocks = try Self.makeCases().flatMap { toolCase in
            let texts = try JSONDecoder().decode(Schema.self, from: JSONEncoder().encode(toolCase.tool.parameters))
                .properties.compactMapValues(\.description)
            let uses = toolCase.tool.operationDescriptors.flatMap { operation in
                operation.parameters.map { (name: $0.name, opString: operation.opString) }
            }
            let shared = Dictionary(grouping: uses, by: \.name).filter { $0.value.count > 1 }
            return try shared.keys.sorted().map { name in
                let operations = shared[name, default: []].map(\.opString).joined(separator: ", ")
                let text = try #require(texts[name]).replacing("\n", with: "\n    ")
                let reason = toolCase.reasons[name].map { "\n  reason: \($0)" } ?? ""
                return "\(toolCase.tool.name).\(name)\n  operations: \(operations)\(reason)\n  text:\n    \(text)"
            }
        }

        #expect(
            GraphQLSchemaGolden.problems(
                of: blocks.joined(separator: "\n\n"),
                against: RepositoryFile.root.appendingPathComponent(Self.goldenPath)
            ) == [])
    }
}
