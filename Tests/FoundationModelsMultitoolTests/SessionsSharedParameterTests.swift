// `SessionsSharedParameterTests` — the text of `id` of each operation of the
// `sessions` tool tells what the operation does with no `id`.
//
// `SharedParameterTextTests` has the texts of each shared parameter.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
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
        if text.contains("With no id, you get the first page of `list sessions`, with no filter.") { return .list }
        guard text.hasPrefix("Optional. ") else { return .needsID }
        return text.contains("The default is your session") ? .callerSession : .other(text)
    }

    /// What an operation does with no `id`, from the session that the fakes
    /// of the host were asked to change or to read. An absent required `id`
    /// can also give the list: the operation tool of Extras gives the first
    /// page of `list sessions` for `show session` with no id.
    ///
    /// The caller session has one completed turn and is in its second turn. The
    /// directory has one more session, and each of the two has a share. For `add share` they have
    /// none, because it changes only a session with no share.
    ///
    /// The call runs as a host runs it (`perform`), so that an operation in
    /// GraphQL only also runs. The text of an error that `perform` throws is
    /// the answer.
    ///
    /// - Parameter operation: The operation. For each entry of `fields` whose
    ///   name is a parameter of the operation, the call gives the value of
    ///   that entry. It finds the parameter by its name, and not by an alias.
    ///   A parameter with no entry in `fields`, such as `id`, gets no value.
    /// - Returns: The behavior.
    /// - Throws: What the tool throws.
    private static func realBehavior(of operation: OperationDescriptor) async throws -> WithNoID {
        let names = Set(operation.parameters.map(\.name))
        let folder = TestSupport.makeTemporaryDirectory(named: "sessions-shared-parameters")
        let backing = SessionsToolFixtures.directoryWithLauncher()
        let other = SessionsToolFixtures.summary(title: "other", folder: folder)
        backing.register(other)
        let fields: [(String, any ConvertibleToGeneratedContent)] = [
            ("title", "new title"), ("tags", ["new"]), ("message", "go"), ("source", "codex"),
            ("sessionId", other.id.ulidString),
        ]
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

            let payload = SessionsToolFixtures.payload(operation.opString, fields.filter { names.contains($0.0) })
            let answer: String
            do {
                answer = try await tool.perform(payload)
            } catch {
                answer = String(describing: error)
            }

            let shared = await sharer.calls.map(\.session) + sharer.reads
            let asked = Set(targets.values + shared).union(await exporter.requests.map(\.session))
                .union(await messages.sessions)
            if asked == [caller] {
                return .callerSession
            }
            let givesEachSession = [caller, other.id].allSatisfy { answer.contains($0.ulidString) }
            if asked.isEmpty && givesEachSession {
                return .list
            }
            return answer.contains(Self.missingIDRefusal) ? .needsID : .other(answer)
        }
    }

    /// The refusal of the operation tool of Extras for a call with no
    /// required `id`.
    private static let missingIDRefusal = OperationError.missingRequired(["id"]).description

    @Test("the text of id puts each operation in the group of its real behavior")
    func theTextOfTheIDIsTheRealBehavior() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())
        let operations = tool.operationDescriptors.filter { $0.parameters.contains { $0.name == "id" } }
        var found: [WithNoID] = []
        for operation in operations {
            let id = try #require(operation.parameters.first { $0.name == "id" })
            let real = try await Self.realBehavior(of: operation)

            #expect(Self.statedBehavior(in: id.description) == real, "\(operation.opString)")
            found.append(real)
        }

        #expect(found.filter { $0 == .list }.count == 1)
        #expect(found.contains(.needsID) && found.contains(.callerSession))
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
