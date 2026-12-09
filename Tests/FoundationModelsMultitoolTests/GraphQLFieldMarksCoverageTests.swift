// `GraphQLFieldMarksCoverageTests` — the field marks of each GraphQL group of
// the package: `sessions`, `mcpServers`, `files`, `snapshots`, `git` and
// `environment`. Each root field and each feed of a group has a mark, so the
// gate never gives a mutation of a group to `checkUnresolved`, and each
// mutation has the facts of the operations whose work it does.
//
// The marks read only the schema and the declarations of the operations, so
// no case needs a session, a server or a repository.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the field marks of each group of the package.
@Suite("GraphQLFieldMarksCoverageTests", .ownsTemporaryDirectories)
struct GraphQLFieldMarksCoverageTests {
    /// A group of the package.
    enum Group: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The `sessions` endpoint. It has no group yet, so its marks are the
        /// marks of the endpoint.
        case sessions

        /// The `mcpServers` group.
        case mcpServers

        /// The `files` group.
        case files

        /// The `snapshots` group.
        case snapshots

        /// The `git` group.
        case git

        /// The `environment` group.
        case environment

        /// The name of the case in the test report.
        var testDescription: String { rawValue }
    }

    /// The name of each temporary folder of a test.
    private static let testDirectoryName = "GraphQLFieldMarksCoverageTests"

    /// Gives the endpoint of a group, and the marks of the group: the marks of
    /// its catalog group, or of the endpoint for `sessions`.
    ///
    /// - Parameter group: The group.
    /// - Returns: The endpoint and the marks.
    private static func endpoint(_ group: Group) -> (endpoint: any GraphQLEndpoint, marks: GraphQLFieldMarks) {
        switch group {
        case .sessions:
            let sessions = SessionsGraph.endpoint(of: InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) }))
            return (sessions, sessions.fieldMarks)
        case .mcpServers:
            let servers = MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage()))
            return (servers, servers.catalogGroup.fieldMarks)
        case .files:
            let files = FilesGraphTests.Setup().graph
            return (files, files.catalogGroup.fieldMarks)
        case .snapshots:
            let snapshots = SnapshotsGraph(
                store: SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: testDirectoryName)),
                sessionKey: { _ in nil })
            return (snapshots, snapshots.catalogGroup.fieldMarks)
        case .git:
            let git = GitGraph(root: TestSupport.makeTemporaryDirectory(named: testDirectoryName))
            return (git, git.catalogGroup.fieldMarks)
        case .environment:
            let environment = EnvironmentGraph()
            return (environment, environment.catalogGroup.fieldMarks)
        }
    }

    /// Gives the coordinate of each root field of an endpoint, for example
    /// `Mutation.trashSession`.
    ///
    /// - Parameters:
    ///   - endpoint: The endpoint.
    ///   - roots: The root types to read. The default is each root type.
    /// - Returns: The coordinates, sorted.
    /// - Throws: The error of a schema that does not build.
    private static func rootFields(
        of endpoint: any GraphQLEndpoint, roots: Set<String> = ["Query", "Mutation", "Subscription"]
    ) throws -> [String] {
        let schema = try buildSchema(source: endpoint.schema)
        let types = [schema.queryType, schema.mutationType, schema.subscriptionType].compactMap { $0 }
        return try types.filter { roots.contains($0.name) }.flatMap { type in
            try type.fields().keys.map { name in "\(type.name).\(name)" }
        }.sorted()
    }

    @Test("each root field of each group has a mark", arguments: Group.allCases)
    func eachRootFieldHasAMark(_ group: Group) throws {
        let (endpoint, marks) = Self.endpoint(group)

        #expect(try Self.rootFields(of: endpoint).filter { coordinate in marks[coordinate] == nil } == [])
    }

    @Test("each feed of each group has a mark", arguments: Group.allCases)
    func eachFeedHasAMark(_ group: Group) throws {
        let (endpoint, marks) = Self.endpoint(group)

        let unmarked = try Self.rootFields(of: endpoint, roots: ["Subscription"]).filter { marks[$0] == nil }

        #expect(unmarked == [])
    }

    @Test("the mcpServers group gives the marks of its endpoint")
    func theServersGroupGivesTheMarksOfItsEndpoint() {
        let servers = MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage()))

        #expect(servers.catalogGroup.fieldMarks == servers.fieldMarks)
    }

    // MARK: - The facts of each mutation

    /// The facts of one mutation: the facts of each operation of its mark.
    struct MutationFacts: Sendable, CustomTestStringConvertible {
        /// The group of the mutation.
        let group: Group

        /// The coordinate of the mutation, for example `Mutation.tagSession`.
        let coordinate: String

        /// The facts.
        let facts: Set<OperationFact>

        /// The name of the case in the test report.
        var testDescription: String { "\(group.rawValue) \(coordinate)" }
    }

    /// Makes the facts of each mutation of a group.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - facts: The facts, by the name of the mutation field.
    /// - Returns: The facts of each mutation.
    private static func facts(of group: Group, _ facts: [String: Set<OperationFact>]) -> [MutationFacts] {
        facts.sorted { $0.key < $1.key }.map { name, facts in
            MutationFacts(group: group, coordinate: "Mutation.\(name)", facts: facts)
        }
    }

    /// The facts of each mutation of each group. A plain change has `change`
    /// only, a delete has `delete`, and a send has `send`.
    static let mutationFacts =
        facts(
            of: .sessions,
            [
                "addSession": [.change, .delegate], "startSession": [.change, .delegate],
                "updateSession": [.change], "tagSession": [.change], "untagSession": [.change],
                "trashSession": [.change], "restoreSession": [.change], "emptyTrash": [.delete],
                "forkSession": [.change, .delegate], "sendMessage": [.send, .delegate],
                "replyMessage": [.send, .delegate], "updateMessage": [.change], "addShare": [.change, .send],
                "updateShare": [.change, .send], "removeShare": [.change, .delete],
                "continueExternalSession": [.change, .delegate], "rebuildExternalSessionIndex": [.change, .delete],
            ])
        + facts(
            of: .mcpServers,
            [
                "addMCPServer": [.change, .network], "updateMCPServer": [.change, .delete, .network],
                "trashMCPServer": [.change], "restoreMCPServer": [.change], "emptyTrash": [.delete],
            ])
        + facts(
            of: .files,
            [
                "addFile": [.change], "updateFile": [.change], "removeFile": [.change], "patchFiles": [.change],
                "addFolder": [.change], "removeFolder": [.change], "trashFile": [.change],
            ])
        + facts(
            of: .snapshots,
            ["takeSnapshot": [.change], "rollbackSnapshot": [.change, .delete], "rollbackTimeline": [.change, .delete]])

    @Test("each mutation has the facts of its operations", arguments: mutationFacts)
    func eachMutationHasItsFacts(_ mutation: MutationFacts) {
        let marks = Self.endpoint(mutation.group).marks

        let facts = Set(marks[mutation.coordinate]?.operations.flatMap(\.facts) ?? [])

        #expect(facts == mutation.facts)
    }

    @Test("the table of the facts names each mutation of each group", arguments: Group.allCases)
    func theTableNamesEachMutation(_ group: Group) throws {
        let named = Set(Self.mutationFacts.filter { $0.group == group }.map(\.coordinate))

        #expect(try Self.rootFields(of: Self.endpoint(group).endpoint, roots: ["Mutation"]) == named.sorted())
    }
}
