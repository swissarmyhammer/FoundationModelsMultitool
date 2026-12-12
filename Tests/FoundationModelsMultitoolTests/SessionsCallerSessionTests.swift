// `SessionsCallerSessionTests` — an absent `id` of `fork`, `addShare`,
// `updateShare` and `removeShare` means the caller session (card ^abn6mmm).
//
// A model cannot name its own session, so a call with no `id` acts on the
// caller session, and `fork` with no `id` cuts it at the calling tool call. A
// client has no session of its own: a call with a viewer and no `id` is
// refused with `MISSING_CALLER`. A blank `id` is an `id`, which the endpoint
// refuses.
//
// The cases call the mutations through the `graphql` tool and through
// `tools.graphql` in a snippet, over the real group `sessions`, and through the
// endpoint for a client.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for the mutations of the sessions that act on the caller
/// session when they get no `id`.
@Suite("SessionsCallerSessionTests", .ownsTemporaryDirectories)
struct SessionsCallerSessionTests {
    // MARK: - The mutations

    /// One mutation that takes an optional `id`.
    enum Change: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// `fork`.
        case fork
        /// `addShare`.
        case addShare
        /// `updateShare`.
        case updateShare
        /// `removeShare`.
        case removeShare

        /// The name of the case in the test report.
        var testDescription: String { rawValue }

        /// The name of the field in the group `sessions`.
        var groupField: String { rawValue }

        /// The name of the field of the endpoint.
        var endpointField: String { self == .fork ? "forkSession" : rawValue }

        /// The document of the mutation below the group `sessions`, with no id.
        var document: String { "mutation { sessions { \(groupField)(input: {}) { id } } }" }

        /// The document of the mutation on the endpoint, with no id.
        var endpointDocument: String { "mutation { \(endpointField)(input: {}) { id } }" }

        /// True when the caller session has a share before the call.
        var callerHasShare: Bool { self == .updateShare || self == .removeShare }
    }

    /// A way to call the mutation as a model.
    enum Door: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The tool `graphql`.
        case graphqlTool
        /// `tools.graphql` in a `runCode` snippet.
        case snippet

        /// The name of the case in the test report.
        var testDescription: String { rawValue }
    }

    /// The sessions of one case.
    private struct World: Sendable {
        /// The `sessions` tool.
        let tool: SessionsTool

        /// The directory.
        let directory: InMemorySessionDirectory

        /// The sharer.
        let sharer: RecordingSessionSharer

        /// The caller session, which works.
        let caller: ULID

        /// A session that is not the caller session.
        let other: SessionSummary
    }

    /// Runs work as a caller session that works, with another session.
    ///
    /// - Parameters:
    ///   - change: The mutation of the case, which says if the caller session has a share.
    ///   - body: The work.
    /// - Throws: A fault of the mount or of the work.
    private static func inWorld(_ change: Change, _ body: (World) async throws -> Void) async throws {
        let directory = SessionsToolFixtures.directoryWithLauncher()
        let other = SessionsToolFixtures.summary()
        directory.register(other)
        try await SessionsToolFixtures.asCaller(in: directory) { caller in
            try directory.startUserTurn(of: caller)
            let shares =
                change.callerHasShare ? [caller: RecordingSessionSharer.share(of: caller, options: .defaults)] : [:]
            let sharer = RecordingSessionSharer(shares: shares)
            let tool = try SessionsTool(directory: directory, sharer: sharer)
            try await body(World(tool: tool, directory: directory, sharer: sharer, caller: caller, other: other))
        }
    }

    /// Calls a document as a model.
    ///
    /// - Parameters:
    ///   - document: The document, with the group `sessions`.
    ///   - door: The way to call it.
    ///   - world: The sessions.
    /// - Returns: The answer of the tool.
    /// - Throws: A fault of the mount or of the call.
    private static func answer(document: String, through door: Door, in world: World) async throws -> String {
        let registry = try MultiTool.Builder(mode: .open).withSessions(world.tool).buildRegistry()
        switch door {
        case .graphqlTool:
            let tool = try #require(
                try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
            return try await tool.call(arguments: GraphQLArguments(query: document))
        case .snippet:
            let literal = document.replacingOccurrences(of: "\"", with: "\\\"")
            let code = """
                try { return JSON.stringify(await tools.graphql("\(literal)")); } \
                catch (error) { return "refused: " + String(error); }
                """
            return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
        }
    }

    /// The sessions whose share a sharer changed, in order.
    ///
    /// - Parameter sharer: The sharer.
    /// - Returns: The sessions.
    private static func sharedSessions(of sharer: RecordingSessionSharer) async -> [ULID] {
        await sharer.calls.map { call in
            switch call {
            case .share(let id, _), .update(let id, _), .stop(let id): id
            }
        }
    }

    /// The sessions that a mutation acted on.
    ///
    /// - Parameters:
    ///   - change: The mutation.
    ///   - world: The sessions.
    /// - Returns: The sessions that it forked, or whose share it changed.
    /// - Throws: What the directory throws.
    private static func actedOn(_ change: Change, in world: World) async throws -> [ULID] {
        guard change == .fork else {
            return await sharedSessions(of: world.sharer)
        }
        let forks = try await world.directory.sessions(matching: SessionQuery(kind: .fork))
        return forks.compactMap(\.parentID)
    }

    /// The code of the refusal of a blank `id`: the id names no session.
    private static let blankIDCode = "NOT_FOUND"

    // MARK: - No id: the caller session

    @Test("a mutation with no id acts on the caller session", arguments: Change.allCases, Door.allCases)
    func aMutationWithNoIDActsOnTheCaller(_ change: Change, through door: Door) async throws {
        try await Self.inWorld(change) { world in
            let answer = try await Self.answer(document: change.document, through: door, in: world)

            #expect(try await Self.actedOn(change, in: world) == [world.caller], "answer: \(answer)")
        }
    }

    @Test("fork with no id cuts the caller session at the calling tool call", arguments: Door.allCases)
    func forkWithNoIDCutsAtTheCallingToolCall(through door: Door) async throws {
        try await Self.inWorld(.fork) { world in
            _ = try await Self.answer(document: Change.fork.document, through: door, in: world)

            let fork = try #require(try await world.directory.sessions(matching: SessionQuery(kind: .fork)).first)
            let request = try #require(world.directory.forkRequest(of: fork.id))
            #expect(request.sourceID == world.caller)
            #expect(request.cut == .callingToolCall)
        }
    }

    @Test("fork with the id of another session still cuts it at its last completed turn")
    func forkWithAnIDCutsAtTheLastCompletedTurn() async throws {
        try await Self.inWorld(.fork) { world in
            let document = #"mutation { sessions { fork(input: { id: "\#(world.other.id.ulidString)" }) { id } } }"#

            _ = try await Self.answer(document: document, through: .graphqlTool, in: world)

            let fork = try #require(try await world.directory.sessions(matching: SessionQuery(kind: .fork)).first)
            let request = try #require(world.directory.forkRequest(of: fork.id))
            #expect(request.sourceID == world.other.id)
            #expect(request.cut == .lastCompletedTurn)
        }
    }

    @Test("fork with the caller's own id given cuts it at its last completed turn")
    func forkWithTheCallersOwnIDCutsAtTheLastCompletedTurn() async throws {
        try await Self.inWorld(.fork) { world in
            let document = #"mutation { sessions { fork(input: { id: "\#(world.caller.ulidString)" }) { id } } }"#

            _ = try await Self.answer(document: document, through: .graphqlTool, in: world)

            let fork = try #require(try await world.directory.sessions(matching: SessionQuery(kind: .fork)).first)
            let request = try #require(world.directory.forkRequest(of: fork.id))
            #expect(request.sourceID == world.caller)
            #expect(request.cut == .lastCompletedTurn)
        }
    }

    // MARK: - Other ways to write the call

    @Test("an id that a variable leaves out is no id", arguments: Change.allCases)
    func anUnsetVariableIsNoID(_ change: Change) async throws {
        try await Self.inWorld(change) { world in
            let document = "mutation($i: ID) { sessions { \(change.groupField)(input: { id: $i }) { id } } }"

            let answer = try await Self.answer(document: document, through: .graphqlTool, in: world)

            #expect(try await Self.actedOn(change, in: world) == [world.caller], "answer: \(answer)")
        }
    }

    @Test("a null id is no id", arguments: Change.allCases)
    func aNullIDIsNoID(_ change: Change) async throws {
        try await Self.inWorld(change) { world in
            let document = "mutation { sessions { \(change.groupField)(input: { id: null }) { id } } }"

            let answer = try await Self.answer(document: document, through: .graphqlTool, in: world)

            #expect(try await Self.actedOn(change, in: world) == [world.caller], "answer: \(answer)")
        }
    }

    @Test("an alias of the field acts on the caller session", arguments: Change.allCases, Door.allCases)
    func anAliasActsOnTheCaller(_ change: Change, through door: Door) async throws {
        try await Self.inWorld(change) { world in
            let document = "mutation { sessions { renamed: \(change.groupField)(input: {}) { id } } }"

            let answer = try await Self.answer(document: document, through: door, in: world)

            #expect(try await Self.actedOn(change, in: world) == [world.caller], "answer: \(answer)")
        }
    }

    @Test("two mutations with no id in one document both act on the caller session", arguments: Door.allCases)
    func twoMutationsActOnTheCaller(through door: Door) async throws {
        try await Self.inWorld(.fork) { world in
            let document =
                "mutation { sessions { first: fork(input: {}) { id } second: addShare(input: {}) { id } } }"

            let answer = try await Self.answer(document: document, through: door, in: world)

            #expect(try await Self.actedOn(.fork, in: world) == [world.caller], "answer: \(answer)")
            #expect(await Self.sharedSessions(of: world.sharer) == [world.caller], "answer: \(answer)")
        }
    }

    @Test(
        "a blank id is an id that is refused, and the caller session is not used", arguments: Change.allCases,
        Door.allCases)
    func aBlankIDIsRefused(_ change: Change, through door: Door) async throws {
        try await Self.inWorld(change) { world in
            let document = #"mutation { sessions { \#(change.groupField)(input: { id: "  " }) { id } } }"#

            let answer = try await Self.answer(document: document, through: door, in: world)

            #expect(answer.contains(Self.blankIDCode), "answer: \(answer)")
            #expect(try await Self.actedOn(change, in: world).isEmpty)
        }
    }

    // MARK: - No caller session

    @Test("a client with no session gets MISSING_CALLER for no id", arguments: Change.allCases)
    func noIDAndNoCallerIsRefused(_ change: Change) async throws {
        let directory = SessionsToolFixtures.directoryWithLauncher()
        let sharer = RecordingSessionSharer()
        let graph = SessionsGraph.endpoint(of: directory, sharer: sharer)

        let reply = try await GraphQLReply.run(change.endpointDocument, viewer: GraphQLViewer.testClient, on: graph)

        #expect(reply.codes == ["MISSING_CALLER"], "errors: \(reply.messages)")
        #expect(await sharer.calls.isEmpty)
    }

    @Test("a client has no own session, also inside a session: no id gives MISSING_CALLER", arguments: Change.allCases)
    func aClientHasNoOwnSession(_ change: Change) async throws {
        try await Self.inWorld(change) { world in
            let graph = SessionsGraph.endpoint(of: world.directory, sharer: world.sharer)

            let reply = try await GraphQLReply.run(
                change.endpointDocument, viewer: GraphQLViewer.testClient, on: graph)

            #expect(reply.codes == ["MISSING_CALLER"], "errors: \(reply.messages)")
            #expect(try await Self.actedOn(change, in: world).isEmpty)
        }
    }
}
