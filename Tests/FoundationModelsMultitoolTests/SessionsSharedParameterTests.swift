// `SessionsSharedParameterTests` — the text of `id` of each operation of the
// `sessions` tool tells what the operation does with no `id`.
//
// `SharedParameterTextTests` has the texts of each shared parameter.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// The tests of the text of `id`.
@Suite("SessionsSharedParameterTests", .ownsTemporaryDirectories)
struct SessionsSharedParameterTests {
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

    /// What the text of `id` of an operation says about a call with no `id`.
    ///
    /// - Parameter text: The text.
    /// - Returns: The behavior in the text.
    private static func statedBehavior(in text: String) -> WithNoID {
        guard text.hasPrefix("Optional. ") else { return .needsID }
        if text.contains("With no id, you get the list of the sessions.") { return .list }
        return text.contains("The default is your session") ? .callerSession : .other(text)
    }

    /// What an operation with an optional `id` does with no `id`, from the
    /// session that the fakes of the host were asked to change or to read.
    ///
    /// The caller session has one completed turn and is in its second turn. The
    /// directory has one more session, and each of the two has a share. For `add share` they have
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
            let sharedSessions = operation.opString == "add share" ? [] : [caller, other.id]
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

            let shared = await sharer.calls.map(\.session) + sharer.reads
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
        let operations = tool.operationDescriptors.filter { $0.parameters.contains { $0.name == "id" } }
        var found: [WithNoID] = []
        for operation in operations {
            let id = try #require(operation.parameters.first { $0.name == "id" })
            let real = id.required ? .needsID : try await Self.realBehavior(of: operation)

            #expect(Self.statedBehavior(in: id.description) == real, "\(operation.opString)")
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
        let edit = try #require(tool.operationDescriptors.first { $0.opString == EditSession.opString })
        let id = try #require(edit.parameters.first { $0.name == "id" })

        let answer = try await SessionsToolFixtures.asCaller(in: backing) { _ in
            try await tool.call(arguments: SessionsToolFixtures.payload("edit session", [("archived", true)]))
        }

        #expect(id.description.contains("A change of archived needs the id."))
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
