// `SnapshotsGraphCallerTests` — a session whose snapshots are not available, as
// the CALLER of the `snapshots` endpoint, is refused `SNAPSHOTS_NOT_AVAILABLE`
// for every session that it names (card ^rvcqyr5): a caller that the store
// does not trust acts on nothing.
//
// The session of the fixture has the key open with two checkpoints, so its
// snapshots are available. The caller opens the same key from another work
// tree, so its open fails with a working-directory mismatch. The caller is the
// session of the group endpoint, the session of the tool context, or the
// session of the hooks. A call with no caller session is not refused.
//
// A person, a viewer with the trust `.userDevice`, is not a caller (card
// ^8h11hhm): their call reads and changes a healthy session also when the
// session in the call is not available. A session that is not available stays
// refused for each viewer that names it. No test reads a clock or waits for
// time to pass.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the `snapshots` endpoint with a caller whose snapshots are not available.
@Suite("SnapshotsGraphCallerTests", .ownsTemporaryDirectories)
struct SnapshotsGraphCallerTests {

    // MARK: - Fixtures

    /// The suite whose fixture these tests use.
    private typealias Base = SnapshotsGraphTests

    /// The caller whose snapshots are not available.
    private static let caller = "session-of-the-caller"

    /// A session that the host does not know.
    private static let unknownSession = "session-that-nothing-knows"

    /// The code of the refusal.
    private static let notAvailableCode = "SNAPSHOTS_NOT_AVAILABLE"

    /// The host session of a Router session that a switch of the model replaced.
    private static let replacedHost = "session-whose-live-owner-is-the-caller"

    /// The changes of each session after a cursor, with the session of each change.
    private static let sessionsSubscription = "subscription($after: String) { changes(after: $after) { sessionId } }"

    /// A person: a client that is a device of the user.
    static let person = GraphQLViewer(clientId: "client-of-a-person", trust: .userDevice)

    /// A model, which has no viewer, and a person.
    static let aModelAndAPerson: [GraphQLViewer?] = [nil, person]

    /// Each viewer whose call is refused for its caller: a model, which has no viewer, and a client that is not a
    /// device of the user.
    static let viewersThatAreNotAPerson: [GraphQLViewer?] = [
        nil, GraphQLViewer(clientId: "client-external", trust: .external),
    ]

    /// The file that a take of a test would record.
    private static let newFile = "new-file.txt"

    /// The Router session that replaced the caller as its live owner of the store.
    private static let replacement = "session-that-replaced-the-caller"

    /// A Router session whose host session is the caller.
    private static let routerOfTheCaller = "session-of-a-router-of-the-caller"

    /// The text of each diff of a test diff reader.
    private static let diffText = "text-of-the-diff"

    /// The number of the checkpoints of the setup.
    private static let checkpointCount = 2

    /// The selection of each snapshot that a test reads.
    private static let selection = "{ id sessionId index files }"

    /// The subscription of the changes of a named session after a cursor.
    private static let changesSubscription =
        "subscription($after: String, $sessionId: ID) { changes(after: $after, sessionId: $sessionId) "
        + "{ cursor added } }"

    /// The `snapshot` query of one id, with the diff of each file.
    private static let showQuery = "query($id: ID!) { snapshot(id: $id) { index files changes { path diff } } }"

    /// One query or mutation that names a session.
    enum NamedCall: CaseIterable, CustomTestStringConvertible {
        /// `snapshots(sessionId:)`.
        case list

        /// `snapshot(id:)`, with the diffs.
        case show

        /// `snapshot(id:)`, with no diff.
        case showWithNoDiff

        /// The old root query `checkpoints`.
        case checkpoints

        /// The old root query `checkpoint`.
        case checkpoint

        /// `takeSnapshot`.
        case take

        /// `rollbackSnapshot` to the baseline.
        case rollbackSnapshot

        /// The old root mutation `rollbackTimeline` to the baseline.
        case rollbackTimeline

        /// `cursor`, which names no session.
        case cursor

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .list: "snapshots"
            case .show: "snapshot"
            case .showWithNoDiff: "snapshot with no diff"
            case .checkpoints: "checkpoints"
            case .checkpoint: "checkpoint"
            case .take: "takeSnapshot"
            case .rollbackSnapshot: "rollbackSnapshot"
            case .rollbackTimeline: "rollbackTimeline"
            case .cursor: "cursor"
            }
        }

        /// The document of the call.
        var document: String {
            let selection = SnapshotsGraphCallerTests.selection
            return switch self {
            case .list: "query($sessionId: ID!) { snapshots(sessionId: $sessionId) { items \(selection) } }"
            case .show: SnapshotsGraphCallerTests.showQuery
            case .showWithNoDiff: "query($id: ID!) { snapshot(id: $id) { index } }"
            case .checkpoints: "query($sessionId: ID!) { checkpoints(sessionId: $sessionId) \(selection) }"
            case .checkpoint: "query($sessionId: ID!) { checkpoint(sessionId: $sessionId, index: 1) \(selection) }"
            case .take: "mutation($input: TakeSnapshotInput!) { takeSnapshot(input: $input) \(selection) }"
            case .rollbackSnapshot:
                "mutation($input: RollbackSnapshotInput!) { rollbackSnapshot(input: $input) \(selection) }"
            case .rollbackTimeline:
                "mutation($input: RollbackTimelineInput!) { rollbackTimeline(input: $input) \(selection) }"
            case .cursor: "{ cursor }"
            }
        }

        /// The variables of the call that names a session.
        ///
        /// - Parameter session: The session.
        /// - Returns: The variables.
        func variables(naming session: String) -> [String: Map] {
            switch self {
            case .list, .checkpoints, .checkpoint: ["sessionId": .string(session)]
            case .show, .showWithNoDiff: ["id": .string("\(session):1")]
            case .take: ["input": ["sessionId": .string(session)]]
            case .rollbackSnapshot: ["input": ["id": .string("\(session):0")]]
            case .rollbackTimeline: ["input": ["sessionId": .string(session), "index": 0]]
            case .cursor: [:]
            }
        }
    }

    // MARK: - Setup

    /// Makes a fixture with two checkpoints of its session, whose key `caller` then opens from another work tree.
    ///
    /// - Parameter caller: The session whose open fails.
    /// - Returns: The fixture.
    /// - Throws: What the repository, the store or the endpoint throws.
    private static func fixture(refusing caller: String = caller) async throws -> Base.Fixture {
        let fixture = try await Base.makeFixture(resolver: { session in
            session == unknownSession ? nil : Base.sessionKey
        })
        try await Base.makeTwoCheckpoints(in: fixture)
        try await failTheOpen(of: caller, on: fixture.store)
        return fixture
    }

    /// Opens the key of the fixture for a session from another work tree: the open fails with a mismatch.
    ///
    /// - Parameters:
    ///   - session: The session.
    ///   - store: The store.
    /// - Throws: What the repository throws.
    private static func failTheOpen(of session: String, on store: SnapshotStore) async throws {
        let otherTree = try TemporaryGitRepository()
        await #expect(throws: SnapshotError.workingDirectoryMismatch) {
            try await store.open(sessionKey: Base.sessionKey, owner: session, workingDirectory: otherTree.workDirectory)
        }
        withExtendedLifetime(otherTree) {}
    }

    /// Tells if a reply is the refusal of the caller: the one code `SNAPSHOTS_NOT_AVAILABLE`.
    ///
    /// - Parameter reply: The reply.
    /// - Returns: `true` for that refusal.
    private static func isRefusal(_ reply: GraphQLReply) -> Bool {
        reply.codes == [notAvailableCode]
    }

    // MARK: - The queries and the mutations

    @Test(
        "a not-available caller is refused for a session whose snapshots are available",
        arguments: NamedCall.allCases, viewersThatAreNotAPerson)
    func theCallerIsRefused(_ call: NamedCall, viewer: GraphQLViewer?) async throws {
        let fixture = try await Self.fixture()

        let reply = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Base.sessionId), viewer: viewer,
            on: fixture.graph.catalogGroup.endpoint(Self.caller))

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    @Test(
        "a not-available caller is refused for a session that the host does not know",
        arguments: [NamedCall.list, .show, .checkpoints, .checkpoint, .take, .rollbackSnapshot, .rollbackTimeline])
    func theCallerIsRefusedForAnUnknownSession(_ call: NamedCall) async throws {
        let fixture = try await Self.fixture()

        let reply = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Self.unknownSession),
            on: fixture.graph.catalogGroup.endpoint(Self.caller))

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    @Test(
        "a take and a rollback of a not-available caller change nothing",
        arguments: [NamedCall.take, .rollbackSnapshot, .rollbackTimeline])
    func theCallerChangesNothing(_ call: NamedCall) async throws {
        let fixture = try await Self.fixture()
        try fixture.repository.write("new\n", to: Self.newFile)

        _ = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Base.sessionId),
            on: fixture.graph.catalogGroup.endpoint(Self.caller))

        let count = try await fixture.store.timelineCheckpoints(sessionKey: Base.sessionKey).count
        let keepsTheFile = FileManager.default.fileExists(
            atPath: fixture.repository.workDirectory.appendingPathComponent(Base.firstFile).path)
        #expect(count == Self.checkpointCount && keepsTheFile, "checkpoints: \(count), file: \(keepsTheFile)")
    }

    @Test("the composed endpoint refuses a not-available caller for another session")
    func theComposedCallerIsRefused() async throws {
        let fixture = try await Self.fixture()
        let composed = try ComposedGraphQLEndpoint(groups: [fixture.graph.catalogGroup], gate: .rootRunWithNoHostRule)

        let reply = try await GraphQLReply.run(
            "query($sessionId: ID!) { snapshots { list(sessionId: $sessionId) { items \(Self.selection) } } }",
            variables: NamedCall.list.variables(naming: Base.sessionId),
            on: composed.with(session: Self.caller, gate: .rootRunWithNoHostRule))

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    // MARK: - The caller of the tool context and of the hooks

    @Test(
        "the session of the tool context is a caller of the package endpoint",
        arguments: [NamedCall.list, .checkpoints, .rollbackTimeline])
    func theSessionOfTheToolContextIsACaller(_ call: NamedCall) async throws {
        let session = LeasedSession(workingDirectory: nil)
        let fixture = try await Self.fixture(refusing: session.sessionID.ulidString)

        let reply = try await ToolContext.$current.withValue(session.context) {
            try await GraphQLReply.run(
                call.document, variables: call.variables(naming: Base.sessionId), on: fixture.graph)
        }

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    @Test(
        "the session of the hooks is a caller of the package endpoint",
        arguments: [NamedCall.list, .checkpoints, .rollbackTimeline])
    func theSessionOfTheHooksIsACaller(_ call: NamedCall) async throws {
        let fixture = try await Self.fixture()
        let session = HookSession(
            sessionID: Self.caller, sessionKey: Base.sessionKey, parentSessionID: nil,
            workingDirectory: fixture.repository.workDirectory,
            dataDirectory: TestSupport.makeTemporaryDirectory(named: "SnapshotsGraphCallerTests"))

        let reply = try await HookSession.$current.withValue(session) {
            try await GraphQLReply.run(
                call.document, variables: call.variables(naming: Base.sessionId), on: fixture.graph)
        }

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    @Test(
        "the key of the hooks session is checked also when the host gives the caller another key or none",
        arguments: [NamedCall.list, .show, .checkpoints, .take, .rollbackSnapshot, .rollbackTimeline], [nil, caller])
    func theKeyOfTheHooksSessionIsChecked(_ call: NamedCall, hostKey: String?) async throws {
        let fixture = try await Base.makeFixture(resolver: { session in
            session == Self.caller ? hostKey : Base.sessionKey
        })
        try await Base.makeTwoCheckpoints(in: fixture)
        try await Self.failTheOpen(of: Self.caller, on: fixture.store)
        let session = HookSession(
            sessionID: Self.caller, sessionKey: Base.sessionKey, parentSessionID: nil,
            workingDirectory: fixture.repository.workDirectory,
            dataDirectory: TestSupport.makeTemporaryDirectory(named: "SnapshotsGraphCallerTests"))

        let reply = try await HookSession.$current.withValue(session) {
            try await GraphQLReply.run(
                call.document, variables: call.variables(naming: Base.sessionId),
                on: fixture.graph.catalogGroup.endpoint(Self.caller))
        }

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    // MARK: - A caller that the host maps

    @Test(
        "a caller whose own open failed is refused also when the host gives it another live owner",
        arguments: [NamedCall.list, .rollbackSnapshot])
    func theOwnOpenOfAReplacedCallerCounts(_ call: NamedCall) async throws {
        let fixture = try await Self.fixture()
        try await fixture.store.open(
            sessionKey: Base.sessionKey, owner: Self.replacement,
            workingDirectory: fixture.repository.workDirectory)
        let graph = SnapshotsGraph(
            store: fixture.store, sessionKey: { _ in Base.sessionKey },
            storeOwner: { session in session == Self.caller ? Self.replacement : nil })

        let reply = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Base.sessionId),
            on: graph.catalogGroup.endpoint(Self.caller))

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    @Test("a Router caller whose host session is not available is refused for another session")
    func theHostSessionOfARouterCallerCounts() async throws {
        let fixture = try await Self.fixture()
        let graph = SnapshotsGraph(
            store: fixture.store,
            sessionKey: { session in session == Self.routerOfTheCaller ? nil : Base.sessionKey },
            hostSession: { owner in owner == Self.routerOfTheCaller ? Self.caller : nil })

        let reply = try await GraphQLReply.run(
            NamedCall.list.document, variables: NamedCall.list.variables(naming: Base.sessionId),
            on: graph.catalogGroup.endpoint(Self.routerOfTheCaller))

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    // MARK: - The calls of a model

    /// Runs a call of a model whose session is not available, on a registry with the snapshots capability.
    ///
    /// The capability treats a session id as its session key, so the caller has a key of its own, which it opens
    /// from another work tree than the first owner of that key.
    ///
    /// - Parameter call: The call, over the registry. It runs with the tool context of the caller.
    /// - Returns: The answer of the call.
    /// - Throws: What the fixture, the registry or the call throws.
    private static func answer(
        of call: @Sendable (MultiTool.Registry) async throws -> String
    ) async throws -> String {
        let fixture = try await Base.makeFixture(key: Base.sessionId)
        try await Base.makeTwoCheckpoints(in: fixture, key: Base.sessionId)
        let registry = try MultiTool.Builder(mode: .open)
            .withCapability(SnapshotsCapability(store: fixture.store))
            .buildRegistry()
        return try await withOuterRunContext(workingDirectory: fixture.repository.workDirectory) { context in
            let session = context.sessionID.ulidString
            try await fixture.store.open(
                sessionKey: session, owner: Self.replacement, workingDirectory: fixture.repository.workDirectory)
            let otherTree = try TemporaryGitRepository()
            await #expect(throws: SnapshotError.workingDirectoryMismatch) {
                try await fixture.store.open(
                    sessionKey: session, owner: session, workingDirectory: otherTree.workDirectory)
            }
            return try await ToolContext.$current.withValue(context) { try await call(registry) }
        }
    }

    /// The document of a model that lists the snapshots of the healthy session.
    private static var modelDocument: String {
        "{ snapshots { list(sessionId: \"\(SnapshotsGraphTests.sessionId)\") { items { id } } } }"
    }

    @Test("the graphql tool refuses a model whose session is not available")
    func theGraphQLToolRefusesTheCaller() async throws {
        let answer = try await Self.answer { registry in
            let tool = try #require(
                try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
            return try await tool.call(arguments: GraphQLArguments(query: Self.modelDocument))
        }

        #expect(answer.contains(Self.notAvailableCode), "answer: \(answer)")
    }

    @Test("tools.graphql of a snippet refuses a model whose session is not available")
    func aSnippetRefusesTheCaller() async throws {
        let answer = try await Self.answer { registry in
            try await MultiTool(registry: registry).call(
                arguments: RunCodeArguments(
                    code: "try { return JSON.stringify(await tools.graphql(`\(Self.modelDocument)`)); } "
                        + "catch (error) { return String(error); }"))
        }

        #expect(answer.contains(Self.notAvailableCode), "answer: \(answer)")
    }

    // MARK: - The feed

    @Test(
        "the changes of a not-available caller are refused for another session",
        arguments: viewersThatAreNotAPerson)
    func theChangesOfTheCallerAreRefused(viewer: GraphQLViewer?) async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        let cursor = try await GraphQLReply.cursor(of: fixture.graph)
        try await Base.makeTwoCheckpoints(in: fixture)
        try await Self.failTheOpen(of: Self.caller, on: fixture.store)
        var responses = try await fixture.graph.catalogGroup.endpoint(Self.caller).subscribe(
            query: Self.changesSubscription,
            variables: ["after": .string(cursor), "sessionId": .string(Base.sessionId)], operationName: nil,
            viewer: viewer
        ).makeAsyncIterator()

        let reply = try GraphQLReply(json: try #require(try await responses.next()))

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    @Test("a running subscription refuses a change after its caller is not available", arguments: [true, false])
    func aRunningSubscriptionRefusesItsCaller(namesASession: Bool) async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        try await fixture.store.open(
            sessionKey: Base.sessionKey, owner: Self.caller, workingDirectory: fixture.repository.workDirectory)
        var variables: [String: Map] = ["after": .string(try await GraphQLReply.cursor(of: fixture.graph))]
        variables["sessionId"] = namesASession ? .string(Base.sessionId) : nil
        var responses = try await fixture.graph.catalogGroup.endpoint(Self.caller).subscribe(
            query: Self.changesSubscription, variables: variables, operationName: nil, viewer: nil
        ).makeAsyncIterator()
        try await Self.failTheOpen(of: Self.caller, on: fixture.store)
        try fixture.repository.write("new\n", to: Self.newFile)
        _ = try await fixture.store.take(
            sessionKey: Base.sessionKey, owner: Base.sessionId, trigger: .manual(label: nil))

        let reply = try GraphQLReply(json: try #require(try await responses.next()))

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    // MARK: - A state that changes during a read

    @Test(
        "a caller that is not available after the read of a timeline gets no snapshot",
        arguments: [NamedCall.list, .showWithNoDiff, .checkpoints, .checkpoint])
    func aCallerThatFailsDuringATimelineReadIsRefused(_ call: NamedCall) async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        try await Base.makeTwoCheckpoints(in: fixture)
        let store = fixture.store
        try await store.open(
            sessionKey: Base.sessionKey, owner: Self.caller, workingDirectory: fixture.repository.workDirectory)
        // The read maps the owner of each snapshot to its host session, after the first check of the caller.
        let graph = SnapshotsGraph(
            store: store, sessionKey: { _ in Base.sessionKey },
            hostSession: { owner in
                if owner == Base.sessionId {
                    try? await Self.failTheOpen(of: Self.caller, on: store)
                }
                return nil
            })

        let reply = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Base.sessionId),
            on: graph.catalogGroup.endpoint(Self.caller))

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    @Test("a caller that is not available after the read of a diff gets no diff")
    func aCallerThatFailsDuringADiffReadIsRefused() async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        try await Base.makeTwoCheckpoints(in: fixture)
        let store = fixture.store
        try await store.open(
            sessionKey: Base.sessionKey, owner: Self.caller, workingDirectory: fixture.repository.workDirectory)
        let graph = SnapshotsGraph(
            store: store, sessionKey: { _ in Base.sessionKey },
            diff: { _, _, _ in
                try await Self.failTheOpen(of: Self.caller, on: store)
                return Self.diffText
            })

        let reply = try await GraphQLReply.run(
            Self.showQuery, variables: NamedCall.show.variables(naming: Base.sessionId),
            on: graph.catalogGroup.endpoint(Self.caller))

        let data = String(describing: reply.data)
        #expect(
            reply.codes.contains(Self.notAvailableCode) && !data.contains(Self.diffText),
            "codes: \(reply.codes), data: \(data)")
    }

    @Test(
        "a caller that is not available just before a change makes no change",
        arguments: [NamedCall.take, .rollbackSnapshot, .rollbackTimeline])
    func aCallerThatFailsBeforeAChangeIsRefused(_ call: NamedCall) async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        try await Base.makeTwoCheckpoints(in: fixture)
        let store = fixture.store
        try await store.open(
            sessionKey: Base.sessionKey, owner: Self.caller, workingDirectory: fixture.repository.workDirectory)
        try fixture.repository.write("new\n", to: Self.newFile)
        // The change asks for the live owner of the named session after the first check of the caller.
        let graph = SnapshotsGraph(
            store: store, sessionKey: { _ in Base.sessionKey },
            storeOwner: { session in
                if session == Base.sessionId {
                    try? await Self.failTheOpen(of: Self.caller, on: store)
                }
                return nil
            })

        let reply = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Base.sessionId),
            on: graph.catalogGroup.endpoint(Self.caller))

        let count = try await store.timelineCheckpoints(sessionKey: Base.sessionKey).count
        #expect(Self.isRefusal(reply) && count == Self.checkpointCount, "codes: \(reply.codes), count: \(count)")
    }

    @Test(
        "a caller that is not available after the check of the named session makes no change",
        arguments: [NamedCall.take, .rollbackTimeline])
    func aCallerThatFailsDuringTheCheckOfTheNamedSessionIsRefused(_ call: NamedCall) async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        try await Base.makeTwoCheckpoints(in: fixture)
        let store = fixture.store
        try await store.open(
            sessionKey: Base.sessionKey, owner: Self.caller, workingDirectory: fixture.repository.workDirectory)
        try fixture.repository.write("new\n", to: Self.newFile)
        // The change asks for the host session of the named session when it checks that session.
        let graph = SnapshotsGraph(
            store: store, sessionKey: { _ in Base.sessionKey },
            hostSession: { owner in
                if owner == Base.sessionId {
                    try? await Self.failTheOpen(of: Self.caller, on: store)
                }
                return nil
            })

        let reply = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Base.sessionId),
            on: graph.catalogGroup.endpoint(Self.caller))

        let count = try await store.timelineCheckpoints(sessionKey: Base.sessionKey).count
        #expect(Self.isRefusal(reply) && count == Self.checkpointCount, "codes: \(reply.codes), count: \(count)")
    }

    // MARK: - A person is not a caller

    @Test(
        "a person reads and changes a healthy session when the session of the call is not available",
        arguments: NamedCall.allCases)
    func aPersonActs(_ call: NamedCall) async throws {
        let fixture = try await Self.fixture()

        let reply = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Base.sessionId), viewer: Self.person,
            on: fixture.graph.catalogGroup.endpoint(Self.caller))

        #expect(reply.codes.isEmpty, "codes: \(reply.codes)")
    }

    @Test(
        "a rollback of a person is made when the session of the call is not available",
        arguments: [NamedCall.rollbackSnapshot, .rollbackTimeline])
    func aPersonRollsBack(_ call: NamedCall) async throws {
        let fixture = try await Self.fixture()

        _ = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Base.sessionId), viewer: Self.person,
            on: fixture.graph.catalogGroup.endpoint(Self.caller))

        let count = try await fixture.store.timelineCheckpoints(sessionKey: Base.sessionKey).count
        #expect(count == Self.checkpointCount + 1, "checkpoints: \(count)")
    }

    @Test(
        "the session of the tool context and of the hooks is not a caller for a person",
        arguments: [NamedCall.list, .checkpoints, .rollbackTimeline])
    func theSessionsOfTheTaskAreNotCallersForAPerson(_ call: NamedCall) async throws {
        let context = LeasedSession(workingDirectory: nil)
        let fixture = try await Self.fixture(refusing: context.sessionID.ulidString)
        try await Self.failTheOpen(of: Self.caller, on: fixture.store)
        let hooks = HookSession(
            sessionID: Self.caller, sessionKey: Base.sessionKey, parentSessionID: nil,
            workingDirectory: fixture.repository.workDirectory,
            dataDirectory: TestSupport.makeTemporaryDirectory(named: "SnapshotsGraphCallerTests"))

        let reply = try await ToolContext.$current.withValue(context.context) {
            try await HookSession.$current.withValue(hooks) {
                try await GraphQLReply.run(
                    call.document, variables: call.variables(naming: Base.sessionId), viewer: Self.person,
                    on: fixture.graph)
            }
        }

        #expect(reply.codes.isEmpty, "codes: \(reply.codes)")
    }

    @Test("the composed endpoint serves a person whose session of the call is not available")
    func theComposedEndpointServesAPerson() async throws {
        let fixture = try await Self.fixture()
        let composed = try ComposedGraphQLEndpoint(groups: [fixture.graph.catalogGroup], gate: .rootRunWithNoHostRule)

        let reply = try await GraphQLReply.run(
            "query($sessionId: ID!) { snapshots { list(sessionId: $sessionId) { items \(Self.selection) } } }",
            variables: NamedCall.list.variables(naming: Base.sessionId), viewer: Self.person,
            on: composed.with(session: Self.caller, gate: .rootRunWithNoHostRule))

        #expect(reply.codes.isEmpty, "codes: \(reply.codes)")
    }

    @Test(
        "a person follows the changes when the session of the call is not available",
        arguments: [true, false])
    func aPersonFollows(namesASession: Bool) async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        var variables: [String: Map] = ["after": .string(try await GraphQLReply.cursor(of: fixture.graph))]
        variables["sessionId"] = namesASession ? .string(Base.sessionId) : nil
        try await Base.makeTwoCheckpoints(in: fixture)
        try await Self.failTheOpen(of: Self.caller, on: fixture.store)
        var responses = try await fixture.graph.catalogGroup.endpoint(Self.caller).subscribe(
            query: Self.changesSubscription, variables: variables, operationName: nil, viewer: Self.person
        ).makeAsyncIterator()

        let reply = try GraphQLReply(json: try #require(try await responses.next()))

        #expect(reply.codes.isEmpty, "codes: \(reply.codes)")
    }

    @Test(
        "a person is refused for a session that they name and that is not available",
        arguments: [NamedCall.list, .show, .checkpoints, .checkpoint, .take, .rollbackSnapshot, .rollbackTimeline])
    func aPersonIsRefusedForTheNamedSession(_ call: NamedCall) async throws {
        let fixture = try await Self.fixture()

        let reply = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Self.caller), viewer: Self.person, on: fixture.graph)

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    @Test("a person is refused for the snapshots of the session of the call when it is not available")
    func aPersonIsRefusedForTheSessionOfTheCall() async throws {
        let fixture = try await Self.fixture()

        let reply = try await GraphQLReply.run(
            "{ snapshots { items \(Self.selection) } }", viewer: Self.person,
            on: fixture.graph.catalogGroup.endpoint(Self.caller))

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    @Test("a person is refused the changes of a session that they name and that is not available")
    func aPersonIsRefusedTheChangesOfTheNamedSession() async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        let cursor = try await GraphQLReply.cursor(of: fixture.graph)
        try await Base.makeTwoCheckpoints(in: fixture)
        try await Self.failTheOpen(of: Self.caller, on: fixture.store)
        var responses = try await fixture.graph.subscribe(
            query: Self.changesSubscription,
            variables: ["after": .string(cursor), "sessionId": .string(Self.caller)], operationName: nil,
            viewer: Self.person
        ).makeAsyncIterator()

        let reply = try GraphQLReply(json: try #require(try await responses.next()))

        #expect(Self.isRefusal(reply), "codes: \(reply.codes), data: \(String(describing: reply.data))")
    }

    @Test("a subscription of a person with no session gives no change of a not-available session of the call")
    func aPersonGetsNoChangeOfANotAvailableSession() async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        try await fixture.store.open(
            sessionKey: Base.sessionKey, owner: Self.caller, workingDirectory: fixture.repository.workDirectory)
        let cursor = try await GraphQLReply.cursor(of: fixture.graph)
        try await Self.failTheOpen(of: Self.caller, on: fixture.store)
        var responses = try await fixture.graph.catalogGroup.endpoint(Self.caller).subscribe(
            query: Self.sessionsSubscription, variables: ["after": .string(cursor)], operationName: nil,
            viewer: Self.person
        ).makeAsyncIterator()
        try await Base.makeTwoCheckpoints(in: fixture)

        var sessions: [String] = []
        for _ in 0..<Self.checkpointCount {
            let reply = try GraphQLReply(json: try #require(try await responses.next()))
            sessions.append(try #require(try reply.object("changes")["sessionId"] as? String))
        }

        #expect(sessions == Array(repeating: Base.sessionId, count: Self.checkpointCount), "sessions: \(sessions)")
    }

    @Test(
        "a change that names a Router session whose host session is not available is refused",
        arguments: [NamedCall.take, .rollbackSnapshot, .rollbackTimeline], aModelAndAPerson)
    func aChangeOfAReplacedRouterSessionIsRefused(_ call: NamedCall, viewer: GraphQLViewer?) async throws {
        let fixture = try await Self.fixture()
        try fixture.repository.write("new\n", to: Self.newFile)
        // The session of the fixture still has the key open. Its host session now has the caller as its live owner.
        let graph = SnapshotsGraph(
            store: fixture.store, sessionKey: { _ in Base.sessionKey },
            hostSession: { owner in owner == Base.sessionId ? Self.replacedHost : nil },
            storeOwner: { session in session == Self.replacedHost ? Self.caller : nil })

        let reply = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Base.sessionId), viewer: viewer, on: graph)

        let count = try await fixture.store.timelineCheckpoints(sessionKey: Base.sessionKey).count
        #expect(Self.isRefusal(reply) && count == Self.checkpointCount, "codes: \(reply.codes), count: \(count)")
    }

    // MARK: - A call that is not refused

    @Test("a call with no caller session reads the session that it names")
    func aCallWithNoCallerReads() async throws {
        let fixture = try await Self.fixture()

        let reply = try await GraphQLReply.run(
            NamedCall.list.document, variables: NamedCall.list.variables(naming: Base.sessionId), on: fixture.graph)

        #expect(reply.codes.isEmpty, "codes: \(reply.codes)")
    }

    @Test(
        "a caller whose snapshots are available reads and changes the session that it names",
        arguments: [NamedCall.list, .show, .checkpoints, .checkpoint, .cursor, .take, .rollbackSnapshot, .rollbackTimeline])
    func anAvailableCallerActs(_ call: NamedCall) async throws {
        let fixture = try await Self.fixture()

        let reply = try await GraphQLReply.run(
            call.document, variables: call.variables(naming: Base.sessionId),
            on: fixture.graph.catalogGroup.endpoint(Base.sessionId))

        #expect(reply.codes.isEmpty, "codes: \(reply.codes)")
    }

    @Test("a caller whose snapshots are available follows the changes of the session that it names")
    func anAvailableCallerFollows() async throws {
        let fixture = try await Base.makeFixture(resolver: { _ in Base.sessionKey })
        var responses = try await fixture.graph.catalogGroup.endpoint(Base.sessionId).subscribe(
            query: Self.changesSubscription,
            variables: [
                "after": .string(try await GraphQLReply.cursor(of: fixture.graph)),
                "sessionId": .string(Base.sessionId),
            ],
            operationName: nil, viewer: nil
        ).makeAsyncIterator()
        try await Base.makeTwoCheckpoints(in: fixture)

        let reply = try GraphQLReply(json: try #require(try await responses.next()))

        #expect(reply.codes.isEmpty, "codes: \(reply.codes)")
    }
}
