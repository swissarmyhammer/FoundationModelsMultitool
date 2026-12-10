// `SnapshotsBaselineTests` — the baseline of a timeline (index 0, the state of
// the work tree when the session opened) as an item of the group `snapshots`
// (TestudoApp D100 (a): each thing that a person can do, the agent can do
// with a tool).
//
// The list gives the baseline as its last item, of kind `BASELINE`, with an
// opaque id. `show` and `rollbackSnapshot` take that id. The old root field
// `rollbackTimeline` is gone: `rollbackSnapshot` is the one path of a
// rollback.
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

/// Behavioral tests for the baseline item of the group `snapshots`.
@Suite("SnapshotsBaselineTests", .ownsTemporaryDirectories)
struct SnapshotsBaselineTests {

    /// The suite whose fixture these tests use.
    private typealias Base = SnapshotsGraphTests

    /// The value of the field `kind` of the baseline.
    private static let baselineKind = "BASELINE"

    /// The value of the field `kind` of each snapshot after the baseline.
    private static let checkpointKind = "CHECKPOINT"

    /// The fields of the baseline that the store does not record.
    private static let absentFields = ["trigger", "toolCallId", "files", "at", "owner", "changes"]

    /// The `snapshots` query of the session of the fixture, with an optional
    /// filter. Each item gives each field of a snapshot.
    private static let listQuery =
        "query($sessionId: ID, $filter: String) { snapshots(sessionId: $sessionId, filter: $filter) "
        + "{ items { id index kind trigger toolCallId files at owner changes { path } } } }"

    /// The `snapshot` query of one id.
    private static let showQuery = "query($id: ID!) { snapshot(id: $id) { id index kind } }"

    /// The `list` of the group `snapshots` of the session of the fixture,
    /// as the model writes it in the tool `graphql`.
    private static let groupListQuery =
        "{ snapshots { list(sessionId: \"\(Base.sessionId)\") { items { id kind } } } }"

    /// The `rollbackSnapshot` of the group `snapshots` of an id, as the model
    /// writes it in the tool `graphql`.
    ///
    /// - Parameter id: The id of the snapshot.
    /// - Returns: The document.
    private static func groupRollback(to id: String) -> String {
        "mutation { snapshots { rollbackSnapshot(input: {id: \"\(id)\"}) { index } } }"
    }

    /// The file that the work tree holds when the session opens.
    private static let baselineFiles: Set<String> = [Base.baseFile]

    /// The size of a page when a test reads the list one item at a time.
    private static let onePerPage = 1

    /// The `snapshots` query of one page of the session of the fixture.
    private static let pageQuery =
        "query($sessionId: ID, $first: Int, $after: String) { snapshots(sessionId: $sessionId, first: $first, "
        + "after: $after) { items { index kind } nextCursor } }"

    // MARK: - Helpers

    /// Makes the fixture with its two checkpoints.
    ///
    /// - Returns: The fixture.
    /// - Throws: What the repository or the store throws.
    private static func fixtureWithTwoCheckpoints() async throws -> Base.Fixture {
        let fixture = try await Base.makeFixture()
        try await Base.makeTwoCheckpoints(in: fixture)
        return fixture
    }

    /// Runs the `snapshots` query of the session of the fixture.
    ///
    /// - Parameters:
    ///   - filter: The filter of the list, or `nil` for none.
    ///   - fixture: The fixture whose endpoint runs the query.
    /// - Returns: The items of the page.
    /// - Throws: An error when the response has no page.
    private static func listedItems(filter: String? = nil, of fixture: Base.Fixture) async throws
        -> [[String: Any]]
    {
        let variables: [String: Map] = ["sessionId": .string(Base.sessionId), "filter": filter.map(Map.string) ?? .null]
        let reply = try await GraphQLReply.run(listQuery, variables: variables, on: fixture.graph)
        return try #require(try reply.object("snapshots")["items"] as? [[String: Any]], "\(reply.messages)")
    }

    /// The baseline item of the list of the session of the fixture.
    ///
    /// - Parameter fixture: The fixture whose endpoint runs the query.
    /// - Returns: The item of kind `BASELINE`.
    /// - Throws: An error when the list has no baseline.
    private static func baselineItem(of fixture: Base.Fixture) async throws -> [String: Any] {
        try #require(try await listedItems(of: fixture).first { $0["kind"] as? String == baselineKind })
    }

    /// Reads the list of the session of the fixture one item for each page,
    /// from the first page to the last.
    ///
    /// - Parameter fixture: The fixture whose endpoint runs the queries.
    /// - Returns: The pages, each with its items and its next cursor.
    /// - Throws: An error when a response has no page.
    private static func pagesOfOne(of fixture: Base.Fixture) async throws
        -> [(items: [[String: Any]], nextCursor: String?)]
    {
        var pages: [(items: [[String: Any]], nextCursor: String?)] = []
        var after: String?
        repeat {
            let variables: [String: Map] = [
                "sessionId": .string(Base.sessionId), "first": .number(Number(onePerPage)),
                "after": after.map(Map.string) ?? .null,
            ]
            let reply = try await GraphQLReply.run(pageQuery, variables: variables, on: fixture.graph)
            let page = try reply.object("snapshots")
            let items = try #require(page["items"] as? [[String: Any]], "\(reply.messages)")
            after = page["nextCursor"] as? String
            pages.append((items, after))
        } while after != nil
        return pages
    }

    /// The tool `graphql` of a registry with the group `snapshots` of a
    /// fixture.
    ///
    /// - Parameter fixture: The fixture whose group the registry holds.
    /// - Returns: The tool.
    /// - Throws: An error of the mount, or no `graphql` tool in it.
    private static func graphQLTool(of fixture: Base.Fixture) throws -> UnifiedGraphQLTool {
        let registry = MultiTool.Registry(
            surface: APISurface(entries: []), tools: [:], graphQLGroups: [fixture.graph.catalogGroup])
        return try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
    }

    /// Runs one document through the tool `graphql`, as the root model.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - tool: The tool.
    /// - Returns: The response.
    /// - Throws: A fault of the call, or a response that is not a JSON object.
    private static func call(_ document: String, on tool: UnifiedGraphQLTool) async throws -> GraphQLReply {
        try GraphQLReply(json: try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: document)) })
    }

    /// The names of the files of the work tree of a fixture, with no `.git`.
    ///
    /// - Parameter fixture: The fixture.
    /// - Returns: The names.
    /// - Throws: An error of the file manager.
    private static func workTreeFiles(of fixture: Base.Fixture) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: fixture.repository.workDirectory.path))
            .subtracting([".git"])
    }

    // MARK: - The model through `graphql`

    /// A model lists the snapshots through the tool `graphql`, takes the id of
    /// the baseline from the list, and rolls back to it: the work tree equals
    /// the baseline.
    @Test("a model rolls the work tree back to the baseline through graphql")
    func aModelRollsBackToTheBaseline() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()
        let tool = try Self.graphQLTool(of: fixture)
        let list = try await Self.call(Self.groupListQuery, on: tool)
        let items = try #require(
            ((list.data?["snapshots"] as? [String: Any])?["list"] as? [String: Any])?["items"] as? [[String: Any]],
            "\(list.messages)")
        let baselineId = try #require(items.first { $0["kind"] as? String == Self.baselineKind }?["id"] as? String)

        let rollback = try await Self.call(Self.groupRollback(to: baselineId), on: tool)

        #expect(try Self.workTreeFiles(of: fixture) == Self.baselineFiles, "\(rollback.messages)")
    }

    /// A model cannot remove the baseline: the group has no `remove` field.
    @Test("a remove of the baseline through graphql gives GRAPHQL_VALIDATION_FAILED")
    func aRemoveOfTheBaselineIsRefused() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()
        let baselineId = try #require(try await Self.baselineItem(of: fixture)["id"] as? String)

        let reply = try await Self.call(
            "mutation { snapshots { remove(input: {id: \"\(baselineId)\"}) { id } } }",
            on: try Self.graphQLTool(of: fixture))

        #expect(reply.codes == [GraphQLReply.validationFailedCode], "\(reply.messages)")
    }

    /// A model cannot trash the baseline: the group has no `trash` field.
    @Test("a trash of the baseline through graphql gives GRAPHQL_VALIDATION_FAILED")
    func aTrashOfTheBaselineIsRefused() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()
        let baselineId = try #require(try await Self.baselineItem(of: fixture)["id"] as? String)

        let reply = try await Self.call(
            "mutation { snapshots { trash(input: {id: \"\(baselineId)\"}) { id } } }",
            on: try Self.graphQLTool(of: fixture))

        #expect(reply.codes == [GraphQLReply.validationFailedCode], "\(reply.messages)")
    }

    // MARK: - The list

    /// The list gives the baseline, of kind `BASELINE`, as its last item:
    /// the list is newest first, and the baseline is the oldest.
    @Test("the list gives the baseline as its last item, of kind BASELINE")
    func theListGivesTheBaselineLast() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let items = try await Self.listedItems(of: fixture)

        #expect(items.last?["kind"] as? String == Self.baselineKind)
    }

    /// The baseline has the index 0.
    @Test("the baseline has the index 0")
    func theBaselineHasTheIndexZero() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let item = try await Self.baselineItem(of: fixture)

        #expect(item["index"] as? Int == 0)
    }

    /// A session with a timeline and no checkpoint has the baseline alone.
    @Test("a session with no checkpoint lists the baseline alone")
    func aSessionWithNoCheckpointListsTheBaseline() async throws {
        let fixture = try await Base.makeFixture()

        let kinds = try await Self.listedItems(of: fixture).map { $0["kind"] as? String }

        #expect(kinds == [Self.baselineKind])
    }

    /// Each item of the list after the baseline is of kind `CHECKPOINT`, the
    /// word of the store.
    @Test("the list gives each item after the baseline as kind CHECKPOINT")
    func eachItemAfterTheBaselineIsACheckpoint() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let kinds = try await Self.listedItems(of: fixture).map { $0["kind"] as? String }

        #expect(kinds == [Self.checkpointKind, Self.checkpointKind, Self.baselineKind])
    }

    /// The store records no trigger, no tool call, no files, no time and no
    /// owner for the baseline, so each of these fields is null.
    @Test("each field of the baseline that the store does not record is null", arguments: absentFields)
    func eachAbsentFieldIsNull(_ field: String) async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let item = try await Self.baselineItem(of: fixture)

        #expect(item[field] is NSNull, "\(field): \(String(describing: item[field]))")
    }

    /// The filter `kind:baseline` gives the baseline alone.
    @Test("the filter kind:baseline gives the baseline alone")
    func theKindFilterGivesTheBaseline() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let indexes = try await Self.listedItems(filter: "kind:baseline", of: fixture).map { $0["index"] as? Int }

        #expect(indexes == [0])
    }

    /// The filter `kind:checkpoint` gives the checkpoints, and not the
    /// baseline.
    @Test("the filter kind:checkpoint gives the checkpoints and not the baseline")
    func theKindFilterGivesTheCheckpoints() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let indexes = try await Self.listedItems(filter: "kind:checkpoint", of: fixture).map { $0["index"] as? Int }

        #expect(indexes == [Base.secondIndex, Base.firstIndex])
    }

    /// A list read one item for each page gives the baseline as the one
    /// item of the last page, which has no next cursor.
    @Test("the baseline is the item of the last page")
    func theBaselineIsOnTheLastPage() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()

        let lastPage = try #require(try await Self.pagesOfOne(of: fixture).last)

        #expect(lastPage.items.map { $0["kind"] as? String } == [Self.baselineKind])
    }

    // MARK: - show

    /// `snapshot(id:)` with the id of the baseline gives the baseline.
    @Test("snapshot with the id of the baseline gives the baseline")
    func showGivesTheBaseline() async throws {
        let fixture = try await Self.fixtureWithTwoCheckpoints()
        let baselineId = try #require(try await Self.baselineItem(of: fixture)["id"] as? String)

        let reply = try await GraphQLReply.run(
            Self.showQuery, variables: ["id": .string(baselineId)], on: fixture.graph)

        #expect(try reply.object("snapshot")["kind"] as? String == Self.baselineKind, "\(reply.messages)")
    }

    // MARK: - The schema

    /// The old root field `rollbackTimeline` is not in the schema:
    /// `rollbackSnapshot` is the one path of a rollback.
    @Test("the schema has no rollbackTimeline")
    func theSchemaHasNoRollbackTimeline() throws {
        let schema = try SnapshotsGraphAPI.builtSchema.get().schema

        #expect(try schema.mutationType?.fields()["rollbackTimeline"] == nil)
    }
}
