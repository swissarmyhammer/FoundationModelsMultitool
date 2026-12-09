// `SessionsTrashTests` — `trash session` of the `sessions` tool and
// `trashSession` of the `sessions` endpoint (the Trash of a session, Extras
// SHARED-SURFACES Form 3): a trash moves the session to the Trash, and only
// `empty trash` deletes a session.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Tests for ``TrashSession`` and the `trashSession` mutation. The change
/// feed is in ``SessionsGraphChangesTests``.
@Suite("SessionsTrashTests", .ownsTemporaryDirectories)
struct SessionsTrashTests {
    private typealias Fixtures = SessionsToolFixtures

    /// The op string of `trash session`.
    private static let trashOp = "trash session"

    /// The session of each case.
    private static let targetID = ULID()

    /// Makes a directory with the session ``targetID``, runs `body` as the
    /// caller session, and gives the session after it.
    ///
    /// - Parameters:
    ///   - trashed: True for a session that is in the Trash before the call.
    ///   - body: The call.
    /// - Returns: What `body` gave, and the session after it.
    /// - Throws: What the directory or `body` throws.
    private static func session<Answer>(
        trashed: Bool = false, after body: (InMemorySessionDirectory) async throws -> Answer
    ) async throws -> (answer: Answer, session: SessionSummary) {
        let directory = Fixtures.directoryWithLauncher()
        directory.register(Fixtures.summary(id: targetID, title: "build fix"))
        if trashed {
            _ = try await directory.trash(targetID, by: .user(clientID: "test"))
        }
        let answer = try await Fixtures.asCaller(in: directory) { _ in try await body(directory) }
        return (answer, try await Fixtures.summary(of: targetID, in: directory))
    }

    /// Calls one operation of the tool.
    ///
    /// - Parameters:
    ///   - op: The op string.
    ///   - id: The session reference.
    ///   - directory: The directory.
    /// - Returns: The answer of the tool.
    /// - Throws: What the tool throws.
    private static func call(
        _ op: String, _ id: String, on directory: InMemorySessionDirectory
    ) async throws -> String {
        try await SessionsTool(directory: directory).call(arguments: Fixtures.payload(op, [("id", id)]))
    }

    /// Runs one mutation of one session id as the agent.
    ///
    /// - Parameters:
    ///   - field: The name of the mutation.
    ///   - id: The session id.
    ///   - directory: The directory.
    /// - Returns: The response.
    /// - Throws: What the endpoint throws.
    private static func mutate(
        _ field: String, _ id: ULID, on directory: InMemorySessionDirectory
    ) async throws -> GraphQLReply {
        try await GraphQLReply.run(
            "mutation { \(field)(input: {id: \"\(id.ulidString)\"}) { id state trashedAt } }",
            on: SessionsGraph.endpoint(of: directory))
    }

    /// The names of `trash session`: the op, the verb synonyms of the shared
    /// Trash table with the noun, and the bare verbs.
    static let trashOps = [
        "trash session", "remove session", "delete session", "rm session", "del session", "trash", "remove",
        "delete", "rm", "del",
    ]

    @Test("trash session and each of its names move the session to the Trash", arguments: trashOps)
    func eachNameMovesTheSessionToTheTrash(_ op: String) async throws {
        let trashed = try await Self.session { try await Self.call(op, Self.targetID.ulidString, on: $0) }

        #expect(trashed.session.state == .trashed, "answer: \(trashed.answer)")
    }

    @Test("archive session is no name of an operation: the session stays out of the Trash")
    func archiveIsNoName() async throws {
        let archived = try await Self.session {
            try await Self.call("archive session", Self.targetID.ulidString, on: $0)
        }

        #expect(archived.session.state == .idle, "answer: \(archived.answer)")
    }

    @Test("the answer of a trash names the session and restore session")
    func theAnswerNamesRestore() async throws {
        let trashed = try await Self.session { try await Self.call(Self.trashOp, Self.targetID.ulidString, on: $0) }

        #expect(trashed.answer.hasPrefix("Trashed"), "answer: \(trashed.answer)")
        #expect(trashed.answer.contains(Self.targetID.ulidString), "answer: \(trashed.answer)")
        #expect(trashed.answer.contains(RestoreSession.opString), "answer: \(trashed.answer)")
    }

    /// The tool, with no caller session, gives the corrective of
    /// `MISSING_CALLER`. The mutation, with no viewer and no `ToolContext`,
    /// has no known origin, and gives `UNKNOWN_CALLER` first.
    @Test("a trash with no caller session is refused by the tool and the mutation, and trashes nothing")
    func aTrashWithNoCallerIsRefused() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary()
        directory.register(target)

        let answer = try await Self.call(Self.trashOp, target.id.ulidString, on: directory)
        let reply = try await GraphQLReply.runAsUnknownCaller(
            "mutation { trashSession(input: {id: \"\(target.id.ulidString)\"}) { id } }",
            on: SessionsGraph.endpoint(of: directory))

        #expect(answer.hasPrefix("\(Self.trashOp) acts for your own session"), "answer: \(answer)")
        #expect(reply.codes == [GraphQLFieldDenial.unknownCallerCode])
        #expect(try await Fixtures.summary(of: target.id, in: directory).state == .idle)
    }

    @Test("a trash with a slug of two sessions lists each match, and trashes nothing")
    func aTrashOfTwoSessionsIsRefused() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let targets = [Fixtures.summary(title: "api tests"), Fixtures.summary(title: "api tests")]
        targets.forEach(directory.register)

        let answer = try await Fixtures.asCaller(in: directory) { _ in
            try await Self.call(Self.trashOp, "@api-tests", on: directory)
        }

        for target in targets {
            #expect(answer.contains(target.id.ulidString), "answer: \(answer)")
            #expect(try await Fixtures.summary(of: target.id, in: directory).state == .idle)
        }
    }

    @Test("restore session puts a trashed session back")
    func aRestorePutsTheSessionBack() async throws {
        let restored = try await Self.session { directory in
            _ = try await Self.call(Self.trashOp, Self.targetID.ulidString, on: directory)
            return try await Self.call(RestoreSession.opString, Self.targetID.ulidString, on: directory)
        }

        #expect(restored.session.state == .idle, "answer: \(restored.answer)")
    }

    @Test("trashSession gives the session in the Trash, with the state TRASHED and the time of the trash")
    func theMutationGivesTheSession() async throws {
        let trashed = try await Self.session { try await Self.mutate("trashSession", Self.targetID, on: $0) }
        let session = try trashed.answer.object("trashSession")

        #expect(session["id"] as? String == Self.targetID.ulidString)
        #expect(session["state"] as? String == "TRASHED")
        #expect(session["trashedAt"] is String)
        #expect(trashed.session.state == .trashed)
    }

    @Test("a session in the Trash uncovers no other session: uncovered is null")
    func aTrashedSessionUncoversNothing() async throws {
        let trashed = try await Self.session(trashed: true) { directory in
            try await GraphQLReply.run(
                "{ session(id: \"\(Self.targetID.ulidString)\") { id uncovered { id } } }",
                on: SessionsGraph.endpoint(of: directory))
        }

        #expect(trashed.answer.codes.isEmpty, "errors: \(trashed.answer.messages)")
        #expect(try trashed.answer.object("session")["uncovered"] is NSNull)
    }

    @Test("removeSession is refused with a correction that names trashSession, and the session stays out of the Trash")
    func removeSessionIsRefused() async throws {
        let removed = try await Self.session { try await Self.mutate("removeSession", Self.targetID, on: $0) }

        #expect(removed.answer.refusesWrongName(correctingTo: "trashSession"), "codes: \(removed.answer.codes)")
        #expect(removed.session.state == .idle)
    }

    @Test("archiveSession is no field of the endpoint: the session stays out of the Trash")
    func archiveSessionIsNoField() async throws {
        let archived = try await Self.session { try await Self.mutate("archiveSession", Self.targetID, on: $0) }

        #expect(!archived.answer.codes.isEmpty)
        #expect(archived.session.state == .idle)
    }

    @Test("trashSession of a session in the Trash gives TRASHED_SESSION with the text of the tool")
    func aSecondTrashIsRefused() async throws {
        let byTool = try await Self.session(trashed: true) { directory in
            try await Self.call(Self.trashOp, Self.targetID.ulidString, on: directory)
        }
        let byGraph = try await Self.session(trashed: true) {
            try await Self.mutate("trashSession", Self.targetID, on: $0)
        }

        #expect(byGraph.answer.codes == ["TRASHED_SESSION"])
        #expect(byGraph.answer.messages == [byTool.answer])
    }
}
