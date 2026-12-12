// `SessionsCallerSessionTests` — an absent `id` of `fork`, `addShare`,
// `updateShare` and `removeShare` means the caller session (card ^abn6mmm).
//
// A model cannot name its own session, so a call with no `id` acts on the
// caller session; `fork` with no `id` cuts the caller session at the calling
// tool call. The caller session is the session of the call for each rule: the
// field checks see it before the first check runs, so a rule that is limited to
// one session still selects the call that acts on that session, and still lets
// pass a call that acts on the caller session when the rule is about another
// one.
//
// The cases run the mutations through the `graphql` tool and through
// `tools.graphql` in a snippet, over the real group `sessions`, and through the
// endpoint for a client with no caller session.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for the mutations of the sessions that act on the caller
/// session when they get no `id`.
@Suite("SessionsCallerSessionTests", .ownsTemporaryDirectories)
struct SessionsCallerSessionTests {
    // MARK: - The mutations

    /// One mutation that takes an optional `id`, with no `id`.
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

        /// The selection of the field: the id of the result.
        private var selection: String { "(input: {}) { id }" }

        /// The document of the mutation below the group `sessions`.
        var document: String { "mutation { sessions { \(groupField)\(selection) } }" }

        /// The document of the mutation on the endpoint.
        var endpointDocument: String { "mutation { \(endpointField)\(selection) }" }

        /// The operations whose rule must stop the mutation: its own, and each
        /// read that it also does.
        var guardedOps: [String] {
            switch self {
            case .fork: ["fork session", "read session", "read message"]
            case .addShare: ["add share", "show share", "read session", "read message"]
            case .updateShare: ["edit share", "show share"]
            case .removeShare: ["remove share"]
            }
        }

        /// True when the caller session has a share before the call.
        var callerHasShare: Bool { self != .addShare && self != .fork }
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
            let shares = change.callerHasShare ? [caller: RecordingSessionSharer.share(of: caller, options: .defaults)] : [:]
            let sharer = RecordingSessionSharer(shares: shares)
            let tool = try SessionsTool(directory: directory, sharer: sharer)
            try await body(World(tool: tool, directory: directory, sharer: sharer, caller: caller, other: other))
        }
    }

    /// Calls the mutation as a model.
    ///
    /// - Parameters:
    ///   - change: The mutation.
    ///   - door: The way to call it.
    ///   - checks: The field checks of the host.
    ///   - world: The sessions.
    /// - Returns: The answer of the tool.
    /// - Throws: A fault of the mount or of the call.
    private static func answer(
        of change: Change, through door: Door, checks: [any GraphQLFieldCheck], in world: World
    ) async throws -> String {
        let registry = try MultiTool.Builder(mode: .open)
            .withSessions(world.tool)
            .withGraphQLFieldChecks(checks)
            .buildRegistry()
        switch door {
        case .graphqlTool:
            let tool = try #require(
                try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
            return try await tool.call(arguments: GraphQLArguments(query: change.document))
        case .snippet:
            let code = """
                try { return JSON.stringify(await tools.graphql("\(change.document)")); } \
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

    /// Tells the sessions that a mutation acted on.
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

    // MARK: - The caller session is the session

    @Test("a mutation with no id acts on the caller session", arguments: Change.allCases, Door.allCases)
    func aMutationWithNoIDActsOnTheCaller(_ change: Change, through door: Door) async throws {
        try await Self.inWorld(change) { world in
            let answer = try await Self.answer(of: change, through: door, checks: [], in: world)

            #expect(try await Self.actedOn(change, in: world) == [world.caller], "answer: \(answer)")
        }
    }

    @Test("fork with no id cuts the caller session at the calling tool call", arguments: Door.allCases)
    func forkWithNoIDCutsAtTheCallingToolCall(through door: Door) async throws {
        try await Self.inWorld(.fork) { world in
            _ = try await Self.answer(of: .fork, through: door, checks: [], in: world)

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
            let registry = try MultiTool.Builder(mode: .open).withSessions(world.tool).buildRegistry()
            let tool = try #require(
                try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)

            _ = try await tool.call(arguments: GraphQLArguments(query: document))

            let fork = try #require(try await world.directory.sessions(matching: SessionQuery(kind: .fork)).first)
            let request = try #require(world.directory.forkRequest(of: fork.id))
            #expect(request.sourceID == world.other.id)
            #expect(request.cut == .lastCompletedTurn)
        }
    }

    // MARK: - The rules see the caller session

    @Test(
        "a rule of the caller session refuses a mutation with no id", arguments: Change.allCases, Door.allCases)
    func aRuleOfTheCallerRefusesTheMutation(_ change: Change, through door: Door) async throws {
        for op in change.guardedOps {
            try await Self.inWorld(change) { world in
                let rule = PersonRule(commands: [op], sessions: [world.caller.ulidString])

                let answer = try await Self.answer(of: change, through: door, checks: [rule.fieldCheck], in: world)

                #expect(answer.contains(PersonRule.deniedCode), "\(op): \(answer)")
                #expect(try await Self.actedOn(change, in: world).isEmpty, "\(op): the call ran")
            }
        }
    }

    @Test(
        "a rule of another session lets a mutation with no id run on the caller session",
        arguments: Change.allCases, Door.allCases)
    func aRuleOfAnotherSessionLetsTheMutationRun(_ change: Change, through door: Door) async throws {
        for op in change.guardedOps {
            try await Self.inWorld(change) { world in
                let rule = PersonRule(commands: [op], sessions: [world.other.id.ulidString])

                let answer = try await Self.answer(of: change, through: door, checks: [rule.fieldCheck], in: world)

                #expect(!answer.contains(PersonRule.deniedCode), "\(op): \(answer)")
                #expect(try await Self.actedOn(change, in: world) == [world.caller], "\(op): \(answer)")
            }
        }
    }

    /// A field check that keeps the work that the gate gives it.
    private final class RecordingFieldCheck: GraphQLFieldCheck, @unchecked Sendable {
        /// The arguments of each work, as JSON.
        private let seen = Mutex<[String]>([])

        /// The arguments of each work that the check got.
        var arguments: [String] { seen.withLock { $0 } }

        /// Keeps the arguments, and allows the work.
        ///
        /// - Parameter work: The work of the field.
        /// - Returns: `nil`: no denial.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            seen.withLock { $0.append(work.fieldArgumentsJSON) }
            return nil
        }
    }

    @Test("each field check of a mutation with no id gets the caller session", arguments: Change.allCases)
    func eachCheckGetsTheCaller(_ change: Change) async throws {
        try await Self.inWorld(change) { world in
            let recorder = RecordingFieldCheck()

            _ = try await Self.answer(of: change, through: .graphqlTool, checks: [recorder], in: world)

            let seen = recorder.arguments
            #expect(!seen.isEmpty)
            for arguments in seen {
                #expect(arguments.contains(world.caller.ulidString), "arguments: \(arguments)")
            }
        }
    }

    // MARK: - No caller session

    @Test("a mutation with no id and no caller session is refused with MISSING_CALLER", arguments: Change.allCases)
    func noIDAndNoCallerIsRefused(_ change: Change) async throws {
        let directory = SessionsToolFixtures.directoryWithLauncher()
        let sharer = RecordingSessionSharer()
        let graph = SessionsGraph.endpoint(of: directory, sharer: sharer)

        let reply = try await GraphQLReply.run(
            change.endpointDocument, viewer: GraphQLViewer.testClient, on: graph)

        #expect(reply.codes == ["MISSING_CALLER"], "errors: \(reply.messages)")
        #expect(await sharer.calls.isEmpty)
    }

    // MARK: - The check gets the caller session

    @Test("the check of a field gives the caller session as the id of a mutation that names none", arguments: Change.allCases)
    func theFieldCheckGivesTheCallerAsTheID(_ change: Change) throws {
        let caller = ULID()
        let operation = try #require(Self.operation(of: change))

        let arguments = SessionCheckArguments.ofCallerMutation(operation, argumentsJSON: "{}", caller: caller)

        #expect(arguments.contains(caller.ulidString), "arguments: \(arguments)")
    }

    @Test("the check of a field takes a null id as no id", arguments: Change.allCases)
    func theFieldCheckTakesANullIDAsNoID(_ change: Change) throws {
        let caller = ULID()
        let operation = try #require(Self.operation(of: change))

        let arguments = SessionCheckArguments.ofCallerMutation(
            operation, argumentsJSON: #"{"id":null}"#, caller: caller)

        #expect(arguments.contains(caller.ulidString), "arguments: \(arguments)")
    }

    @Test("the check of a field keeps the id that a mutation names", arguments: Change.allCases)
    func theFieldCheckKeepsTheNamedID(_ change: Change) throws {
        let named = ULID()
        let operation = try #require(Self.operation(of: change))

        let arguments = SessionCheckArguments.ofCallerMutation(
            operation, argumentsJSON: #"{"id":"\#(named.ulidString)"}"#, caller: ULID())

        #expect(arguments.contains(named.ulidString), "arguments: \(arguments)")
    }

    @Test("the check of a field gives no id to a mutation with no caller session", arguments: Change.allCases)
    func theFieldCheckGivesNoIDWithNoCaller(_ change: Change) throws {
        let operation = try #require(Self.operation(of: change))

        let arguments = SessionCheckArguments.ofCallerMutation(operation, argumentsJSON: "{}", caller: nil)

        #expect(!arguments.contains("\"id\""), "arguments: \(arguments)")
    }

    /// The op string of the first operation of a mutation.
    ///
    /// - Parameter change: The mutation.
    /// - Returns: The op string.
    private static func operation(of change: Change) -> String? {
        switch change {
        case .fork: ForkSession.opString
        case .addShare: AddShare.opString
        case .updateShare: EditShare.opString
        case .removeShare: RemoveShare.opString
        }
    }
}
