// `SessionsToolPinTests` — the behavioral suite of the `pinned` field of the
// `edit session` operation of the `sessions` tool (MT-2, D118, D100 (a)).
//
// Each case uses its own `InMemorySessionDirectory` with a fixed clock, and
// reads the pin through the directory and through the `pinnedSessions` query
// of the endpoint of the same tool. No case waits.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for `edit session` with `pinned` true and with `pinned`
/// false, of the `sessions` tool.
@Suite("SessionsToolPinTests", .ownsTemporaryDirectories)
struct SessionsToolPinTests {

    // MARK: - Constants

    /// The shared fixtures of the sessions tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The words of the answer of a pin.
    private static let pinnedWords = "is pinned"

    /// The words of the answer of an unpin.
    private static let unpinnedWords = "is not pinned"

    /// The call of the code-mode verb `list` that the corrective about a
    /// session id names. `listSessions` is no name of the verb.
    private static let listSessionsVerb = "Call list (op `list sessions`)"

    /// The `pinnedSessions` query of the endpoint.
    private static let pinnedQuery = "{ pinnedSessions { id } }"

    /// A session id that no session has.
    private static let absentID = ULID()

    // MARK: - Helpers

    /// The ids of the Pinned list of the endpoint of `tool`.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The ids, in pin order.
    /// - Throws: What the endpoint throws.
    private static func pinnedIDs(of tool: SessionsTool) async throws -> [String] {
        let endpoint = try #require(tool.graphQLEndpoints.first as? SessionsGraph)
        let json = try await endpoint.execute(query: pinnedQuery, variables: [:], operationName: nil, viewer: nil)
        return try GraphQLReply(json: json).list("pinnedSessions").compactMap { $0["id"] as? String }
    }

    // MARK: - edit session with pinned true

    @Test("edit session with pinned true pins the session and the endpoint shows it in the Pinned list")
    func editSessionPinsTheSession() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let other = Fixtures.summary()
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload("edit session", [("id", other.id.ulidString), ("pinned", true)]))
        }

        #expect(output.contains(Self.pinnedWords), "output was: \(output)")
        #expect(try await SessionsToolFixtures.summary(of: other.id, in: directory).isPinned)
        #expect(try await Self.pinnedIDs(of: tool) == [other.id.ulidString])
    }

    @Test("edit session with pinned true and no id pins the caller session")
    func editSessionWithNoIDPinsTheCaller() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let callerID = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(arguments: Fixtures.payload("edit session", [("pinned", true)]))
            return callerID
        }

        #expect(try await SessionsToolFixtures.summary(of: callerID, in: directory).isPinned)
    }

    @Test("edit session with pinned true of an unknown id gives a corrective with the id and listSessions")
    func editSessionPinOfAnUnknownIDIsACorrective() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload("edit session", [("id", Self.absentID.ulidString), ("pinned", true)]))
        }

        #expect(output.contains(Self.absentID.ulidString), "output was: \(output)")
        #expect(output.contains(Self.listSessionsVerb), "output was: \(output)")
    }

    @Test("edit session with pinned true and no ToolContext gives a corrective and pins nothing")
    func editSessionPinWithNoCallerIsACorrective() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let other = Fixtures.summary()
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await tool.call(arguments: Fixtures.payload("edit session", [("id", other.id.ulidString), ("pinned", true)]))

        #expect(output.contains("session"), "output was: \(output)")
        #expect(try await SessionsToolFixtures.summary(of: other.id, in: directory).isPinned == false)
    }

    // MARK: - edit session with pinned false

    @Test("edit session with pinned false unpins the session and the endpoint removes it from the Pinned list")
    func editSessionUnpinsTheSession() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let other = Fixtures.summary(pinnedAt: Fixtures.fixedDate)
        directory.register(other)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload("edit session", [("id", other.id.ulidString), ("pinned", false)]))
        }

        #expect(output.contains(Self.unpinnedWords), "output was: \(output)")
        #expect(try await SessionsToolFixtures.summary(of: other.id, in: directory).isPinned == false)
        #expect(try await Self.pinnedIDs(of: tool).isEmpty)
    }

    // MARK: - list sessions

    @Test("list sessions shows a pinned session as pinned")
    func listSessionsShowsThePin() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let pinned = Fixtures.summary(title: "Pinned one", pinnedAt: Fixtures.fixedDate)
        directory.register(pinned)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload("list sessions"))
        }

        let line = output.split(separator: "\n").first { $0.contains(pinned.id.ulidString) }
        #expect(line?.contains("pinned") == true, "output was: \(output)")
    }
}
