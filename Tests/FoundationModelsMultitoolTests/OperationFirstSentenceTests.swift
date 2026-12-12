// `OperationFirstSentenceTests` — the read-only marks and the first sentences
// of the operation tools of the package.
//
// In a fused tool, the model selects an operation before it reads the full
// description. So the first sentence of each operation that changes something
// tells the worst effect of a call, and it is true alone.

import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The tests of the marks and of the first sentences.
@Suite("OperationFirstSentenceTests", .ownsTemporaryDirectories)
struct OperationFirstSentenceTests {
    /// The golden file: the op string and the first sentence of each operation
    /// that changes something, by tool.
    private static let goldenPath = "\(TestResource.surfaceGoldensDirectory)/operation-tool-first-sentences.txt"

    /// Each operation with a read-only mark, by tool. A call of it changes
    /// nothing that the user, another session or a later call can see.
    ///
    /// `read inbox` is not here: it marks the messages read. `export session`
    /// is not here: it writes a file. Each operation of `ask` is here: a
    /// question changes nothing that a later call can see.
    private static let readOnlyOperations = [
        "ask": ["choose ask", "choose many ask", "confirm ask", "form ask", "number ask", "text ask"],
        "mcpServers": ["list diagnostics", "list mcp servers", "search mcp servers", "show mcp server"],
        "sessions": [
            "count external sessions", "list external sessions", "list sessions", "read external session",
            "read message", "read session", "search sessions", "show session", "show share",
        ],
        "files": ["list files", "read file", "search files"],
        "shell": ["read shell", "search shell"],
        "snapshots": [],
        "web": ["read web", "search web"],
    ]

    /// Why an operation with a verb that usually writes is read-only, by the op
    /// string. No operation of the package is such an operation.
    private static let writeVerbReasons: [String: String] = [:]

    /// Finds the operation tools of the package in the one list of tools.
    ///
    /// - Returns: The tools.
    /// - Throws: What a tool throws.
    private static func tools() throws -> [any OperationDescribing] {
        try ToolParameterDescriptionTests.tools().compactMap { $0 as? any OperationDescribing }
    }

    @Test("only the operations that a person checked have a read-only mark")
    func theReadOnlyOperationsAreTheCheckedOnes() throws {
        let marked = try Self.tools().map { tool in
            (tool.name, tool.operationDescriptors.filter(\.isReadOnly).map(\.opString).sorted())
        }

        #expect(Dictionary(uniqueKeysWithValues: marked) == Self.readOnlyOperations)
    }

    @Test("each operation that changes something has a first sentence, and no write verb has a mark with no reason")
    func theMarkCheckFindsNoProblem() throws {
        let operations = try Self.tools().flatMap(\.operationDescriptors)

        #expect(OperationMarkCheck.operationsWithNoFirstSentence(in: operations) == [])
        #expect(
            OperationMarkCheck.readOnlyOperationsWithWriteVerb(in: operations).sorted()
                == Self.writeVerbReasons.keys.sorted())
    }

    @Test("the first sentence of each operation that changes something is the sentence that a person read")
    func theFirstSentencesMatchTheGoldenFile() throws {
        let lines = try Self.tools().flatMap { tool in
            tool.operationDescriptors.filter { !$0.isReadOnly }
                .map { "\(tool.name): \($0.opString)\n  \($0.firstSentence)" }
        }

        #expect(
            GraphQLSchemaGolden.problems(
                of: lines.joined(separator: "\n"),
                against: RepositoryFile.root.appendingPathComponent(Self.goldenPath)
            ) == [])
    }
}
