// `SessionsSharedParameterTests` — the text of a parameter that several
// operations of the `sessions` tool have.
//
// The schema of the tool has one property for each name, with the text of the
// first operation. A text that is true only for that operation makes a model
// send a wrong call of another operation.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The tests of the parameters that several operations have.
@Suite("SessionsSharedParameterTests", .ownsTemporaryDirectories)
struct SessionsSharedParameterTests {
    /// The golden file: the operations and the text of each shared parameter.
    private static let goldenPath = "\(TestResource.surfaceGoldensDirectory)/sessions-shared-parameters.txt"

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

    /// The texts that the schema of a tool gives to the model.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: Each text by the name of its parameter.
    /// - Throws: When the schema has no JSON form.
    private static func texts(of tool: SessionsTool) throws -> [String: String] {
        try JSONDecoder().decode(Schema.self, from: JSONEncoder().encode(tool.parameters)).properties
            .compactMapValues(\.description)
    }

    @Test("the text of each shared parameter is the text that a person read for each of its operations")
    func theSharedTextsMatchTheGoldenFile() throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())
        let texts = try Self.texts(of: tool)
        let uses = tool.operationDescriptors.flatMap { operation in
            operation.parameters.map { (name: $0.name, opString: operation.opString) }
        }
        let shared = Dictionary(grouping: uses, by: \.name).filter { $0.value.count > 1 }
        let blocks = try shared.keys.sorted().map { name in
            let operations = shared[name, default: []].map(\.opString).joined(separator: ", ")
            return "\(name)\n  operations: \(operations)\n  text: \(try #require(texts[name]))"
        }

        #expect(
            GraphQLSchemaGolden.problems(
                of: blocks.joined(separator: "\n\n"),
                against: RepositoryFile.root.appendingPathComponent(Self.goldenPath)
            ) == [])
    }

    // MARK: - A call with no id

    /// What an operation does with no `id`.
    private enum WithNoID: Equatable {
        /// It gives the list of the sessions.
        case list

        /// It refuses the call.
        case needsID

        /// It acts on the session of the caller.
        case callerSession

        /// It does something else.
        case other(String)
    }

    /// What the text of `id` says that an operation does with no `id`.
    ///
    /// - Parameters:
    ///   - opString: The op string of the operation.
    ///   - text: The text of `id`.
    /// - Returns: The group of the operation in the text.
    private static func statedBehavior(of opString: String, in text: String) -> WithNoID {
        let sentences = text.components(separatedBy: ". ").filter { $0.contains("`\(opString)`") }
        if sentences.contains(where: { $0.contains("gives the list of the sessions") }) {
            return .list
        }
        return sentences.contains { $0.contains("need the id") } ? .needsID : .callerSession
    }

    /// Runs one operation as a caller session with one completed turn, in its
    /// second turn, in a directory with one more session.
    ///
    /// - Parameters:
    ///   - operation: The operation. The call gives a value to each parameter
    ///     of `fields` that it has.
    ///   - givesID: True to give the id of the caller.
    /// - Returns: The answer, with no id, no short id and no number, because
    ///   each run has other ids.
    /// - Throws: What the tool throws.
    private static func answer(of operation: OperationDescriptor, givesID: Bool) async throws -> String {
        let fields: [(String, any ConvertibleToGeneratedContent)] = [
            ("title", "new title"), ("tags", ["new"]), ("message", "go"), ("source", "codex"),
        ]
        let names = Set(operation.parameters.map(\.name))
        let folder = TestSupport.makeTemporaryDirectory(named: "sessions-shared-parameters")
        let directory = SessionsToolFixtures.directoryWithLauncher()
        directory.register(SessionsToolFixtures.summary(title: "other", folder: folder))
        let answer = try await SessionsToolFixtures.asCaller(in: directory, title: "caller", folder: folder) { caller in
            try directory.startUserTurn(of: caller)
            try directory.finishTurn(of: caller, lastSummary: nil)
            try directory.startUserTurn(of: caller)
            let tool = try SessionsTool(
                directory: directory, exporter: RecordingTranscriptExporter(text: "text"),
                sharer: RecordingSessionSharer(), messageSource: FakeTranscriptMessageSource())
            let id: [(String, any ConvertibleToGeneratedContent)] = givesID ? [("id", caller.ulidString)] : []
            return try await tool.call(
                arguments: SessionsToolFixtures.payload(
                    operation.opString, id + fields.filter { names.contains($0.0) }))
        }
        return answer.replacing(folder.path, with: "")
            .replacing(#/\b([0-9A-Z]{26}|[0-9a-z]{7}|[0-9]+)\b/#, with: "")
    }

    @Test("the text of id puts each operation in the group of its real behavior")
    func theTextOfTheIDIsTheRealBehavior() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())
        let text = try #require(try Self.texts(of: tool)["id"])
        let list = try #require(tool.operationDescriptors.first { $0.opString == "list sessions" })
        let listAnswer = try await Self.answer(of: list, givesID: false)
        for operation in tool.operationDescriptors {
            guard let id = operation.parameters.first(where: { $0.name == "id" }) else {
                continue
            }
            let real: WithNoID
            if id.required {
                real = .needsID
            } else {
                let answer = try await Self.answer(of: operation, givesID: false)
                let callerAnswer = try await Self.answer(of: operation, givesID: true)
                real = answer == listAnswer ? .list : answer == callerAnswer ? .callerSession : .other(answer)
            }

            #expect(Self.statedBehavior(of: operation.opString, in: text) == real, "\(operation.opString)")
        }
    }
}
