// `SessionsRemoveTests` — `remove session` of the `sessions` tool and
// `removeSession` of the `sessions` endpoint (TestudoApp D250): a remove is an
// archive, and nothing deletes a session.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Tests for ``RemoveSession`` and the `removeSession` mutation. The access
/// rules of an external client that sees no session are in
/// ``SessionsGraphMutationTests``, and the change feed is in
/// ``SessionsGraphChangesTests``.
@Suite("SessionsRemoveTests", .ownsTemporaryDirectories)
struct SessionsRemoveTests {
    private typealias Fixtures = SessionsToolFixtures

    /// The name `archive session`: an alias of `remove session`.
    private static let archiveOp = "archive session"

    /// The op string of `edit session`, which archives with `archived` true.
    private static let editOp = "edit session"

    /// The op string of `remove session`.
    private static let removeOp = "remove session"

    /// The session of each case.
    private static let targetID = ULID()

    /// Makes a directory with the session ``targetID``, runs `body` as the
    /// caller session, and gives the session after it.
    ///
    /// - Parameters:
    ///   - archived: True for a session that is archived before the call.
    ///   - body: The call.
    /// - Returns: What `body` gave, and the session after it.
    /// - Throws: What the directory or `body` throws.
    private static func session<Answer>(
        archived: Bool = false, after body: (InMemorySessionDirectory) async throws -> Answer
    ) async throws -> (answer: Answer, session: SessionSummary) {
        let directory = Fixtures.directoryWithLauncher()
        directory.register(Fixtures.summary(id: targetID, title: "build fix"))
        if archived {
            _ = try await directory.archive(targetID, by: .user(clientID: "test"))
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

    /// Calls `edit session` with `archived` on one session.
    ///
    /// - Parameters:
    ///   - archived: True to archive the session, false to unarchive it.
    ///   - id: The session reference.
    ///   - directory: The directory.
    /// - Returns: The answer of the tool.
    /// - Throws: What the tool throws.
    private static func edit(
        archived: Bool, _ id: String, on directory: InMemorySessionDirectory
    ) async throws -> String {
        try await SessionsTool(directory: directory).call(
            arguments: Fixtures.payload(editOp, [("id", id), ("archived", archived)]))
    }

    /// Runs `removeSession` of one id.
    ///
    /// - Parameters:
    ///   - id: The session id.
    ///   - viewer: The client, or `nil` for the agent.
    ///   - directory: The directory.
    /// - Returns: The response.
    /// - Throws: What the endpoint throws.
    private static func remove(
        _ id: ULID, viewer: GraphQLViewer? = nil, on directory: InMemorySessionDirectory
    ) async throws -> GraphQLReply {
        try await GraphQLReply.run(
            "mutation { removeSession(input: {id: \"\(id.ulidString)\"}) { id session { id state } } }", viewer: viewer,
            on: SessionsGraph.endpoint(of: directory))
    }

    /// The names of `remove session`, also its alias `archive session`.
    static let removeOps = [
        "remove session", "delete session", "rm session", "del session", "remove", "delete", "archive session",
        "archive",
    ]

    @Test("remove session gives the state and the answer of edit session with archived true", arguments: removeOps)
    func aRemoveIsAnArchive(_ op: String) async throws {
        let archived = try await Self.session {
            try await Self.edit(archived: true, Self.targetID.ulidString, on: $0)
        }
        let removed = try await Self.session { try await Self.call(op, Self.targetID.ulidString, on: $0) }

        #expect(archived.session.state == .archived)
        #expect(removed.session == archived.session)
        #expect(removed.answer == archived.answer)
    }

    /// The references that an archive refuses, for a session that is
    /// archived before the call: that session, an unknown id and the slug of
    /// an archived session.
    static let refusedReferences = [targetID.ulidString, ULID().ulidString, "@build-fix"]

    @Test("remove session refuses a call as edit session with archived true does", arguments: refusedReferences)
    func aRemoveHasTheRefusalsOfAnArchive(_ id: String) async throws {
        let archived = try await Self.session(archived: true) { try await Self.edit(archived: true, id, on: $0) }
        let removed = try await Self.session(archived: true) { try await Self.call(Self.removeOp, id, on: $0) }

        #expect(!archived.answer.hasPrefix("Archived"), "answer: \(archived.answer)")
        #expect(removed.answer == archived.answer)
        #expect(removed.session == archived.session)
    }

    @Test(
        "archive session, the alias of remove session, gives the answer of remove session",
        arguments: refusedReferences + [""])
    func theArchiveAliasGivesTheAnswerOfARemove(_ id: String) async throws {
        let archived = try await Self.session(archived: true) { try await Self.call(Self.archiveOp, id, on: $0) }
        let removed = try await Self.session(archived: true) { try await Self.call(Self.removeOp, id, on: $0) }

        #expect(!removed.answer.hasPrefix("Archived"), "answer: \(removed.answer)")
        #expect(archived.answer == removed.answer)
        #expect(archived.session == removed.session)
    }

    @Test("a remove with no caller session gives the corrective of an operation with no caller, and archives nothing")
    func aRemoveWithNoCallerIsRefused() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary()
        directory.register(target)

        let answer = try await Self.call(Self.removeOp, target.id.ulidString, on: directory)
        let reply = try await Self.remove(target.id, on: directory)

        #expect(answer.hasPrefix("\(Self.removeOp) acts for your own session"), "answer: \(answer)")
        #expect(reply.codes == ["MISSING_CALLER"])
        #expect(reply.messages == [answer])
        #expect(try await Fixtures.summary(of: target.id, in: directory).state == .idle)
    }

    @Test("a remove with a slug of two sessions gives the answer of an edit with archived true, and archives nothing")
    func aRemoveOfTwoSessionsIsRefused() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let targets = [Fixtures.summary(title: "api tests"), Fixtures.summary(title: "api tests")]
        targets.forEach(directory.register)

        let (archived, removed) = try await Fixtures.asCaller(in: directory) { _ in
            (
                try await Self.edit(archived: true, "@api-tests", on: directory),
                try await Self.call(Self.removeOp, "@api-tests", on: directory)
            )
        }

        #expect(removed == archived)
        for target in targets {
            #expect(removed.contains(target.id.ulidString), "answer: \(removed)")
            #expect(try await Fixtures.summary(of: target.id, in: directory).state == .idle)
        }
    }

    @Test("edit session with archived false puts a removed session back")
    func anUnarchivePutsTheSessionBack() async throws {
        let restored = try await Self.session { directory in
            _ = try await Self.call(Self.removeOp, Self.targetID.ulidString, on: directory)
            return try await Self.edit(archived: false, Self.targetID.ulidString, on: directory)
        }

        #expect(restored.session.state == .idle, "answer: \(restored.answer)")
    }

    @Test("removeSession gives the id and the archived session")
    func theMutationGivesTheSession() async throws {
        let archived = try await Self.session {
            try await Self.edit(archived: true, Self.targetID.ulidString, on: $0)
        }
        let removed = try await Self.session { try await Self.remove(Self.targetID, on: $0) }
        let payload = try removed.answer.object("removeSession")
        let session = try #require(payload["session"] as? [String: Any])

        #expect(payload["id"] as? String == Self.targetID.ulidString)
        #expect(session["id"] as? String == Self.targetID.ulidString)
        #expect(session["state"] as? String == "ARCHIVED")
        #expect(removed.session == archived.session)
    }

    @Test("removeSession of an archived session gives ARCHIVED_SESSION with the text of the tool")
    func aSecondRemoveIsRefused() async throws {
        let byTool = try await Self.session(archived: true) { directory in
            try await Self.call(Self.removeOp, Self.targetID.ulidString, on: directory)
        }
        let byGraph = try await Self.session(archived: true) { try await Self.remove(Self.targetID, on: $0) }

        #expect(byGraph.answer.codes == ["ARCHIVED_SESSION"])
        #expect(byGraph.answer.messages == [byTool.answer])
    }

    @Test("an external client removes a session that it sees but does not own, as an archive of updateSession does")
    func anExternalClientRemovesASeenSession() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let owned = Fixtures.summary()
        let subagent = Fixtures.summary(kind: .subagent, parentID: owned.id)
        directory.register(owned)
        directory.register(subagent)

        let reply = try await Self.remove(
            subagent.id, viewer: GraphQLViewer.external(owning: [owned.id.ulidString]), on: directory)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(try await Fixtures.summary(of: subagent.id, in: directory).state == .archived)
    }
}
