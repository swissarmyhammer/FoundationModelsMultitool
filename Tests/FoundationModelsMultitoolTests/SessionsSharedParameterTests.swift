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
import ULID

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

    /// What an operation with an optional `id` does with no `id`, from the
    /// session that the fakes of the host were asked to change or to read.
    ///
    /// The caller session has one completed turn and is in its second turn. The
    /// directory has one more session, and each of the two has a share. For `share session` they have
    /// none, because it changes only a session with no share.
    ///
    /// - Parameter operation: The operation. The call gives a value to each
    ///   parameter of `fields` that it has.
    /// - Returns: The behavior.
    /// - Throws: What the tool throws.
    private static func realBehavior(of operation: OperationDescriptor) async throws -> WithNoID {
        let fields: [(String, any ConvertibleToGeneratedContent)] = [
            ("title", "new title"), ("tags", ["new"]), ("message", "go"), ("source", "codex"),
        ]
        let names = Set(operation.parameters.map(\.name))
        let folder = TestSupport.makeTemporaryDirectory(named: "sessions-shared-parameters")
        let backing = SessionsToolFixtures.directoryWithLauncher()
        let other = SessionsToolFixtures.summary(title: "other", folder: folder)
        backing.register(other)
        return try await SessionsToolFixtures.asCaller(in: backing, title: "caller", folder: folder) { caller in
            try backing.startUserTurn(of: caller)
            try backing.finishTurn(of: caller, lastSummary: nil)
            try backing.startUserTurn(of: caller)
            let targets = SessionDirectoryTargets()
            let exporter = RecordingTranscriptExporter(text: "text")
            let options = SessionShareOptions(includeThoughts: true, includeToolOutput: true, anyoneWithLink: true)
            let sharedSessions = operation.opString == "share session" ? [] : [caller, other.id]
            let sharer = RecordingSessionSharer(
                shares: Dictionary(
                    uniqueKeysWithValues: sharedSessions.map {
                        ($0, RecordingSessionSharer.share(of: $0, options: options))
                    }))
            let messages = FakeTranscriptMessageSource()
            let tool = try SessionsTool(
                directory: ForwardingSessionDirectory(backing: backing, targets: targets), exporter: exporter,
                sharer: sharer, messageSource: messages)

            let answer = try await tool.call(
                arguments: SessionsToolFixtures.payload(
                    operation.opString, fields.filter { names.contains($0.0) }))

            let shared = await sharer.calls.map(\.session)
            let asked = Set(targets.ids + shared).union(await exporter.requests.map(\.session))
                .union(await messages.sessions)
            if asked == [caller] {
                return .callerSession
            }
            let givesEachSession = [caller, other.id].allSatisfy { answer.contains($0.ulidString) }
            return asked.isEmpty && givesEachSession ? .list : .other(answer)
        }
    }

    @Test("the text of id puts each operation in the group of its real behavior")
    func theTextOfTheIDIsTheRealBehavior() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())
        let text = try #require(try Self.texts(of: tool)["id"])
        let operations = tool.operationDescriptors.filter { $0.parameters.contains { $0.name == "id" } }
        var found: [WithNoID] = []
        for operation in operations {
            let id = try #require(operation.parameters.first { $0.name == "id" })
            let real = id.required ? .needsID : try await Self.realBehavior(of: operation)

            #expect(Self.statedBehavior(of: operation.opString, in: text) == real, "\(operation.opString)")
            found.append(real)
        }

        #expect(found.filter { $0 == .list }.count == 1)
        #expect(found.contains(.needsID) && found.contains(.callerSession))
    }

    @Test("edit session with archived and no id changes no session, as the text of id says")
    func editSessionWithArchivedNeedsTheID() async throws {
        let backing = InMemorySessionDirectory()
        let targets = SessionDirectoryTargets()
        let tool = try SessionsTool(directory: ForwardingSessionDirectory(backing: backing, targets: targets))
        let text = try #require(try Self.texts(of: tool)["id"])

        let answer = try await SessionsToolFixtures.asCaller(in: backing) { _ in
            try await tool.call(arguments: SessionsToolFixtures.payload("edit session", [("archived", true)]))
        }

        #expect(text.contains("`edit session` with archived needs the id"))
        #expect(answer.hasPrefix("INVALID_SESSION: "), "answer: \(answer)")
        #expect(targets.ids == [])
    }
}

extension SessionSharerCall {
    /// The session of the call.
    fileprivate var session: ULID {
        switch self {
        case .share(let session, _), .update(let session, _), .stop(let session): session
        }
    }
}
