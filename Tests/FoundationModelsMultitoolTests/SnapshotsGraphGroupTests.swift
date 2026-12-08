// `SnapshotsGraphGroupTests` — the `snapshots` group of the unified GraphQL
// namespace (step 3, the first half; card 01M9B5X64DK068DCEC7DGYHW6Q): the
// standard fields `snapshots` and `snapshot`, the fields `takeSnapshot` and
// `rollbackSnapshot`, and the group check.
//
// Each test uses the fixture of `SnapshotsGraphTests`: a temporary git
// repository and a `SnapshotStore` with the session key open. No test reads a
// clock or waits for time to pass.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the `snapshots` group and its new root fields.
@Suite("SnapshotsGraphGroupTests", .ownsTemporaryDirectories)
struct SnapshotsGraphGroupTests {

    /// The suite whose fixture these tests use.
    private typealias Base = SnapshotsGraphTests

    /// The card of the second half of step 3, which each known issue names.
    private static let card = "01M9B5X64DK068DCEC7DGYHW6Q"

    /// The problems of the group check that need the second half of step 3
    /// (the exposure marks), by their exact text. The `snapshots` tool gets a
    /// `list snapshots` and a `show snapshot` operation with the exposure
    /// `.graphQL` there; an operation with no exposure now would be in the
    /// model's tool at once.
    private static let knownIssues: [String: String] = [
        "The group snapshots has the field list, and the tool has no operation list snapshots.":
            "card \(card): the snapshots tool gets list snapshots, exposure .graphQL.",
        "The group snapshots has the field show, and the tool has no operation show snapshot.":
            "card \(card): the snapshots tool gets show snapshot, exposure .graphQL.",
    ]

    /// An id that holds no session and no index.
    private static let malformedId = "no-index"

    /// The selection of each snapshot that a test reads.
    private static let selection = "{ id sessionId index trigger }"

    /// The `snapshots` query, with an optional session and page size.
    private static let listQuery =
        "query($sessionId: ID, $first: Int) { snapshots(sessionId: $sessionId, first: $first) "
        + "{ items \(selection) nextCursor unknownKeys } }"

    /// The `snapshot` query of one id.
    private static let showQuery = "query($id: ID!) { snapshot(id: $id) \(selection) }"

    /// The `takeSnapshot` mutation.
    private static let takeMutation =
        "mutation($input: TakeSnapshotInput!) { takeSnapshot(input: $input) \(selection) }"

    /// The `rollbackSnapshot` mutation.
    private static let rollbackMutation =
        "mutation($input: RollbackSnapshotInput!) { rollbackSnapshot(input: $input) \(selection) }"

    /// The id of a checkpoint of the session of the fixture.
    ///
    /// - Parameter index: The index of the checkpoint.
    /// - Returns: The id.
    private static func id(of index: Int) -> String {
        "\(Base.sessionId):\(index)"
    }

    /// Makes the fixture with its two checkpoints.
    ///
    /// - Returns: The fixture.
    /// - Throws: What the repository or the store throws.
    private static func fixtureWithTwoCheckpoints() async throws -> Base.Fixture {
        let fixture = try await Base.makeFixture()
        try await Base.makeTwoCheckpoints(in: fixture)
        return fixture
    }

    /// Runs the `snapshots` query.
    ///
    /// - Parameters:
    ///   - sessionId: The session, or `nil` for the session of the call.
    ///   - first: The size of the page, or `nil` for the default.
    ///   - endpoint: The endpoint that runs the query.
    /// - Returns: The indexes of the items of the page.
    /// - Throws: An error when the response has no page.
    private static func listedIndexes(
        of sessionId: String? = nil, first: Int? = nil, on endpoint: any GraphQLEndpoint
    ) async throws -> [Int] {
        let variables: [String: Map] = [
            "sessionId": sessionId.map(Map.string) ?? .null, "first": first.map { .number(Number($0)) } ?? .null,
        ]
        let reply = try await GraphQLReply.run(listQuery, variables: variables, on: endpoint)
        let items = try #require(try reply.object("snapshots")["items"] as? [[String: Any]], "\(reply.messages)")
        return items.compactMap { item in item["index"] as? Int }
    }

    /// Runs the group check of the group of the capability.
    ///
    /// - Parameter fixture: The fixture whose store the capability reads.
    /// - Returns: The problems.
    /// - Throws: An error when the capability gives no group, or the error of
    ///   the tool.
    private static func groupProblems(of fixture: Base.Fixture) async throws -> [String] {
        let group = try #require(SnapshotsCapability(store: fixture.store).graphQLGroups.first)
        return await GraphQLCatalogGroupConformance.problems(
            group: group, tool: try SnapshotsTool(store: fixture.store), noun: SnapshotNames.snapshot,
            columns: SnapshotsGraph.catalogColumns, exceptions: SnapshotsGraph.standardFieldExceptions)
    }

    // MARK: - The group

    /// The capability gives the one group `snapshots`.
    @Test("the snapshots capability gives the group snapshots")
    func theCapabilityGivesTheGroup() async throws {
        let fixture = try await Base.makeFixture()

        #expect(SnapshotsCapability(store: fixture.store).graphQLGroups.map(\.name) == [SnapshotsGraph.endpointName])
    }

    /// The group check finds no problem other than its named known issues.
    @Test("the group check finds only the named known issues")
    func theGroupCheckFindsOnlyTheKnownIssues() async throws {
        let problems = try await Self.groupProblems(of: try await Base.makeFixture())

        #expect(problems.filter { problem in Self.knownIssues[problem] == nil } == [], "problems: \(problems)")
    }

    /// Each named known issue is still a problem of the group check, so a
    /// known issue that the work removes leaves this list.
    @Test("each named known issue is still a problem of the group check")
    func eachKnownIssueIsStillAProblem() async throws {
        let problems = try await Self.groupProblems(of: try await Base.makeFixture())

        #expect(Set(Self.knownIssues.keys).subtracting(problems).isEmpty, "problems: \(problems)")
    }

    // MARK: - snapshots

    /// `snapshots(sessionId:)` gives the checkpoints of the session, newest
    /// first.
    @Test("snapshots gives the checkpoints of the session, newest first")
    func snapshotsGivesTheNewestFirst() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let indexes = try await Self.listedIndexes(of: Base.sessionId, on: fixture.graph)

        #expect(indexes == [Base.secondIndex, Base.firstIndex])
    }

    /// `snapshots` with no `sessionId` gives the checkpoints of the session of
    /// the call: the session that the group gives to its endpoint.
    @Test("snapshots with no sessionId gives the checkpoints of the session of the call")
    func snapshotsWithNoSessionIdReadsTheSessionOfTheCall() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()
        let endpoint = fixture.graph.catalogGroup.endpoint(Base.sessionId)

        let indexes = try await Self.listedIndexes(on: endpoint)

        #expect(indexes == [Base.secondIndex, Base.firstIndex])
    }

    /// `snapshots` with no `sessionId` and no session of the call gives an
    /// empty page.
    @Test("snapshots with no sessionId and no session of the call gives an empty page")
    func snapshotsWithNoSessionGivesAnEmptyPage() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let indexes = try await Self.listedIndexes(on: fixture.graph)

        #expect(indexes == [])
    }

    /// `snapshots(first:)` gives a page of that size.
    @Test("snapshots with first 1 gives the newest checkpoint")
    func snapshotsGivesAPageOfTheSize() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let indexes = try await Self.listedIndexes(of: Base.sessionId, first: 1, on: fixture.graph)

        #expect(indexes == [Base.secondIndex])
    }

    /// Each snapshot gives the session whose timeline holds it.
    @Test("each snapshot gives its sessionId")
    func eachSnapshotGivesItsSessionId() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let reply = try await GraphQLReply.run(
            Self.showQuery, variables: ["id": .string(Self.id(of: Base.firstIndex))], on: fixture.graph)

        #expect(try reply.object("snapshot")["sessionId"] as? String == Base.sessionId)
    }

    // MARK: - snapshot

    /// `snapshot(id:)` gives the checkpoint of the id.
    @Test("snapshot gives the checkpoint of the id")
    func snapshotGivesTheCheckpointOfTheId() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let reply = try await GraphQLReply.run(
            Self.showQuery, variables: ["id": .string(Self.id(of: Base.secondIndex))], on: fixture.graph)

        #expect(try reply.object("snapshot")["index"] as? Int == Base.secondIndex)
    }

    /// `snapshot(id:)` gives null for an id that names no checkpoint.
    @Test("snapshot gives null for an id that names no checkpoint")
    func snapshotGivesNullForAMalformedId() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let reply = try await GraphQLReply.run(
            Self.showQuery, variables: ["id": .string(Self.malformedId)], on: fixture.graph)

        #expect(reply.isNull("snapshot"), "errors: \(reply.messages)")
    }

    // MARK: - takeSnapshot

    /// `takeSnapshot` takes a manual checkpoint with the label.
    @Test("takeSnapshot takes a checkpoint with the label")
    func takeSnapshotTakesALabelledCheckpoint() async throws {
        let fixture = try await Base.makeFixture()
        try fixture.repository.write("one\n", to: Base.firstFile)
        let input: Map = ["sessionId": .string(Base.sessionId), "label": .string(Base.firstLabel)]

        let reply = try await GraphQLReply.run(Self.takeMutation, variables: ["input": input], on: fixture.graph)

        let expected = SnapshotCheckpoint.text(of: .manual(label: Base.firstLabel))
        #expect(try reply.object("takeSnapshot")["trigger"] as? String == expected, "errors: \(reply.messages)")
    }

    // MARK: - rollbackSnapshot

    /// `rollbackSnapshot` rolls back to the checkpoint of the id, and gives
    /// the new rollback checkpoint.
    @Test("rollbackSnapshot gives the new rollback checkpoint")
    func rollbackSnapshotGivesTheNewCheckpoint() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()
        let input: Map = ["id": .string(Self.id(of: Base.firstIndex))]

        let reply = try await GraphQLReply.run(Self.rollbackMutation, variables: ["input": input], on: fixture.graph)

        #expect(try reply.object("rollbackSnapshot")["index"] as? Int == Base.rollbackIndex, "\(reply.messages)")
    }

    /// `rollbackSnapshot` with an id that names no checkpoint gives
    /// `NOT_FOUND`.
    @Test("rollbackSnapshot with an id that names no checkpoint gives NOT_FOUND")
    func rollbackSnapshotOfAMalformedIdGivesNotFound() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()
        let input: Map = ["id": .string(Self.malformedId)]

        let reply = try await GraphQLReply.run(Self.rollbackMutation, variables: ["input": input], on: fixture.graph)

        #expect(reply.codes == [Base.notFoundCode])
    }
}
