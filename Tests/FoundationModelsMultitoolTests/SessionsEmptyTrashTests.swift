// `SessionsEmptyTrashTests` — `empty trash` of the `sessions` tool and
// `emptyTrash` of the `sessions` endpoint: the one delete of a session (Extras
// SHARED-SURFACES, the Trash). With no `ids` it deletes each session in the
// Trash; with `ids` only those. Each case reads the directory after the call,
// so it proves the delete and not only the text of the answer. No case waits.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Tests for ``EmptyTrash`` and the `emptyTrash` mutation. The change feed is
/// in ``SessionsGraphChangesTests``.
@Suite("SessionsEmptyTrashTests", .ownsTemporaryDirectories)
struct SessionsEmptyTrashTests {
    private typealias Fixtures = SessionsToolFixtures

    /// The op string of `empty trash`.
    private static let emptyOp = "empty trash"

    /// A directory with two sessions in the Trash and one live session.
    private struct Setup {
        /// The directory.
        let directory = Fixtures.directoryWithLauncher()

        /// The first session in the Trash.
        let first = Fixtures.summary(title: "build fix")

        /// The second session in the Trash.
        let second = Fixtures.summary(title: "api tests")

        /// The session that is not in the Trash.
        let live = Fixtures.summary(title: "parser review")

        /// Registers the three sessions, and moves ``first`` and ``second`` to
        /// the Trash.
        ///
        /// - Throws: What the directory throws.
        func trashTwo() async throws {
            [first, second, live].forEach(directory.register)
            for session in [first, second] {
                _ = try await directory.trash(session.id, by: .user(clientID: "test"))
            }
        }

        /// Tells if the directory still has the session `id`.
        ///
        /// - Parameter id: The session id.
        /// - Returns: `true` when the directory has a summary of the session.
        /// - Throws: What the directory throws.
        func has(_ id: ULID) async throws -> Bool {
            try await directory.summary(of: id) != nil
        }

        /// Calls `empty trash` of the tool as the caller session.
        ///
        /// - Parameter fields: The fields of the call.
        /// - Returns: The answer of the tool.
        /// - Throws: What the tool throws.
        func call(_ fields: [(String, any ConvertibleToGeneratedContent)] = []) async throws -> String {
            let tool = try SessionsTool(directory: directory)
            return try await Fixtures.asCaller(in: directory) { _ in
                try await tool.call(arguments: Fixtures.payload(SessionsEmptyTrashTests.emptyOp, fields))
            }
        }

        /// Runs one document on the endpoint as the caller session.
        ///
        /// - Parameter document: The GraphQL document.
        /// - Returns: The response.
        /// - Throws: What the endpoint throws.
        func run(_ document: String) async throws -> GraphQLReply {
            try await Fixtures.asCaller(in: directory) { _ in
                try await GraphQLReply.run(document, on: SessionsGraph.endpoint(of: directory))
            }
        }
    }

    @Test("empty trash with no ids deletes each session in the Trash")
    func anEmptyTrashWithNoIDsDeletesEachTrashedSession() async throws {
        let setup = Setup()
        try await setup.trashTwo()

        let answer = try await setup.call()

        #expect(try await !setup.has(setup.first.id), "answer: \(answer)")
        #expect(try await !setup.has(setup.second.id), "answer: \(answer)")
    }

    @Test("empty trash keeps each session that is not in the Trash")
    func anEmptyTrashKeepsALiveSession() async throws {
        let setup = Setup()
        try await setup.trashTwo()

        let answer = try await setup.call()

        #expect(try await setup.has(setup.live.id), "answer: \(answer)")
    }

    @Test("the answer of empty trash names the count and each deleted session")
    func theAnswerNamesTheCountAndTheIDs() async throws {
        let setup = Setup()
        try await setup.trashTwo()

        let answer = try await setup.call()

        #expect(answer.contains("2"), "answer: \(answer)")
        #expect(answer.contains(setup.first.id.ulidString), "answer: \(answer)")
        #expect(answer.contains(setup.second.id.ulidString), "answer: \(answer)")
    }

    @Test("empty trash with ids deletes only those sessions")
    func anEmptyTrashWithIDsDeletesOnlyThose() async throws {
        let setup = Setup()
        try await setup.trashTwo()

        let answer = try await setup.call([("ids", [setup.first.id.ulidString])])

        #expect(try await !setup.has(setup.first.id), "answer: \(answer)")
        #expect(try await setup.has(setup.second.id), "answer: \(answer)")
    }

    @Test("empty trash with the id of a session that is not in the Trash deletes nothing")
    func anIDOutsideTheTrashDeletesNothing() async throws {
        let setup = Setup()
        try await setup.trashTwo()

        let answer = try await setup.call([("ids", [setup.first.id.ulidString, setup.live.id.ulidString])])

        #expect(answer.contains(setup.live.id.ulidString), "answer: \(answer)")
        #expect(try await setup.has(setup.first.id), "answer: \(answer)")
        #expect(try await setup.has(setup.live.id), "answer: \(answer)")
    }

    @Test("emptyTrash with an empty input deletes each session in the Trash and gives the count and the ids")
    func theMutationWithAnEmptyInputDeletesEachTrashedSession() async throws {
        let setup = Setup()
        try await setup.trashTwo()

        let reply = try await setup.run("mutation { emptyTrash(input: {}) { count ids } }")
        let payload = try reply.object("emptyTrash")

        #expect(payload["count"] as? Int == 2, "errors: \(reply.messages)")
        #expect(
            Set(payload["ids"] as? [String] ?? []) == [setup.first.id.ulidString, setup.second.id.ulidString])
        #expect(try await setup.has(setup.live.id))
    }

    @Test("emptyTrash takes id as an alias of ids", arguments: ["ids", "id"])
    func theMutationTakesTheIDs(_ name: String) async throws {
        let setup = Setup()
        try await setup.trashTwo()

        let reply = try await setup.run(
            "mutation { emptyTrash(input: {\(name): [\"\(setup.first.id.ulidString)\"]}) { count ids } }")
        let payload = try reply.object("emptyTrash")

        #expect(payload["ids"] as? [String] == [setup.first.id.ulidString], "errors: \(reply.messages)")
        #expect(try await setup.has(setup.second.id))
    }

    @Test("emptyTrash with the id of a session that is not in the Trash gives NOT_IN_TRASH with the text of the tool")
    func theMutationOfAnIDOutsideTheTrashIsRefused() async throws {
        let setup = Setup()
        try await setup.trashTwo()

        let byTool = try await setup.call([("ids", [setup.live.id.ulidString])])
        let byGraph = try await setup.run(
            "mutation { emptyTrash(input: {ids: [\"\(setup.live.id.ulidString)\"]}) { count } }")

        #expect(byGraph.codes == ["NOT_IN_TRASH"])
        #expect(byGraph.messages == [byTool])
    }
}
