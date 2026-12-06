// `SessionsPayloadReaderTests` — how the `sessions` tool reads a key with no
// value next to a key with a value (TestudoApp D250, D86).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Tests for ``SessionsPayloadReader`` through the calls of the tool. The tests
/// of `show sessions` and of the old folder name of `add session` are in the
/// suites of those operations.
@Suite("SessionsPayloadReaderTests", .ownsTemporaryDirectories)
struct SessionsPayloadReaderTests {
    private typealias Fixtures = SessionsToolFixtures

    /// The session that the calls name.
    private static let targetID = ULID()

    /// The title that a call gives.
    private static let newTitle = "new title"

    /// Calls the tool with a JSON payload, over a directory with the session
    /// ``targetID``.
    ///
    /// - Parameter json: The payload.
    /// - Returns: The answer, and the title of the session after the call.
    /// - Throws: What the directory or the tool throws.
    private static func call(_ json: String) async throws -> (answer: String, title: String?) {
        let directory = Fixtures.directoryWithLauncher()
        directory.register(Fixtures.summary(id: targetID, title: "build fix"))
        let answer = try await Fixtures.asCaller(in: directory) { _ in
            try await SessionsTool(directory: directory).call(arguments: GeneratedContent(json: json))
        }
        return (answer, try await Fixtures.summary(of: targetID, in: directory).title)
    }

    @Test(
        "a blank cwd of a list gives its corrective, also next to a folder, which the list does not read",
        arguments: ["list sessions", "all sessions", "sessions_list", "listSessions", "show sessions", "get sessions"])
    func aKeyOfAnotherOperationHidesNoBlank(_ op: String) async throws {
        let alone = try await Self.call(#"{"op": "\#(op)", "cwd": ""}"#)
        let withFolder = try await Self.call(#"{"op": "\#(op)", "cwd": "", "folder": "/b"}"#)

        #expect(alone.answer.contains("absolute path"), "answer: \(alone.answer)")
        #expect(withFolder.answer == alone.answer)
    }

    @Test(
        "a key with no value does not hide an alias with a value in a call with no op",
        arguments: SessionsEditTests.blankValues)
    func aBlankKeyHidesNoAliasWithNoOp(_ blank: String) async throws {
        let changed = try await Self.call(
            """
            {"id": \(blank), "sessionId": "\(Self.targetID.ulidString)", "title": \(blank), "name": "\(Self.newTitle)"}
            """)

        #expect(changed.title == Self.newTitle, "answer: \(changed.answer)")
    }

    @Test("a call with no op does not lose a blank key that no fitting operation reads")
    func aCallWithNoOpKeepsItsCorrective() async throws {
        let blank = try await Self.call(#"{"folder": "", "cwd": "/b"}"#)
        let given = try await Self.call(#"{"folder": "/a", "cwd": "/b"}"#)

        #expect(blank.answer == given.answer)
    }

    /// The payload of a list of the sessions with a tag that no session has.
    private static let filteredList = #"{"op": "show sessions", "tag": "review"}"#

    @Test(
        "the reader reads a payload in one wrapper as it reads the payload",
        arguments: [
            filteredList, #"{"arguments": {"op": "show sessions", "tag": "review"}}"#,
            #"{"arguments": "{\"op\": \"show sessions\", \"tag\": \"review\"}"}"#,
            #"{"Arguments": {"OP": "list sessions", "tag": "review"}}"#,
        ])
    func aPayloadInOneWrapperIsThePayload(_ json: String) async throws {
        let plain = try await Self.call(#"{"op": "list sessions", "tag": "review"}"#)
        let read = try await Self.call(json)

        #expect(!plain.answer.contains(Self.targetID.ulidString), "answer: \(plain.answer)")
        #expect(read.answer == plain.answer)
    }

    @Test("a payload with no op in one wrapper runs as the payload does")
    func aWrappedPayloadWithNoOpRuns() async throws {
        let renamed = try await Self.call(
            #"{"arguments": {"id": "", "sessionId": "\#(Self.targetID.ulidString)", "title": "\#(Self.newTitle)"}}"#)

        #expect(renamed.title == Self.newTitle, "answer: \(renamed.answer)")
    }

    @Test(
        "a payload in two wrappers names no operation",
        arguments: [
            #"{"arguments": {"arguments": {"op": "show sessions", "tag": "review"}}}"#,
            #"{"arguments": {"arguments": {"op": "list sessions"}}}"#,
            #"{"arguments": {"arguments": {"id": "\#(targetID.ulidString)", "title": "\#(newTitle)"}}}"#,
        ])
    func aPayloadInTwoWrappersNamesNoOperation(_ json: String) async throws {
        let unnamed = try await Self.call(#"{"arguments": {"unknown": "value"}}"#)
        let called = try await Self.call(json)

        #expect(called.answer == unnamed.answer)
        #expect(called.title != Self.newTitle)
    }
}
