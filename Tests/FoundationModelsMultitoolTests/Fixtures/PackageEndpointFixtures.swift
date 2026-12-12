import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// A GraphQL group of this package, for the cases that run the same document at each endpoint.
enum PackageGroup: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// The `sessions` group.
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

    /// The name of each temporary folder of a case.
    private static let testDirectoryName = "PackageGroupFixtures"

    /// Gives the endpoint of the group, and its catalog group.
    ///
    /// - Returns: The endpoint and the catalog group.
    func endpoint() -> (endpoint: any GraphQLEndpoint, catalogGroup: GraphQLCatalogGroup) {
        switch self {
        case .sessions:
            let sessions = SessionsGraph.endpoint(of: InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) }))
            return (sessions, sessions.catalogGroup)
        case .mcpServers:
            let servers = MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage()))
            return (servers, servers.catalogGroup)
        case .files:
            let files = FilesGraphTests.Setup().graph
            return (files, files.catalogGroup)
        case .snapshots:
            let snapshots = SnapshotsGraph(
                store: SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName)),
                sessionKey: { _ in nil })
            return (snapshots, snapshots.catalogGroup)
        case .git:
            let git = GitGraph(root: TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName))
            return (git, git.catalogGroup)
        case .environment:
            let environment = EnvironmentGraph()
            return (environment, environment.catalogGroup)
        }
    }
}

extension [String] {
    /// The problems of a group check without the problems about field marks: Extras still asks each query field and
    /// each mutation of a group for a mark, and this package has none.
    var withoutMarkProblems: [String] {
        filter { problem in !problem.localizedCaseInsensitiveContains("mark") }
    }
}
