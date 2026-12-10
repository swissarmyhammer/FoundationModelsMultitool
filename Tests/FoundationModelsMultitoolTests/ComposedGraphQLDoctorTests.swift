// `ComposedGraphQLDoctorTests` — the doctor of the one GraphQL endpoint `sah`
// and the wire list of its groups (card 01M9BDR3H9VS8RSRT0CRZVW336; ACPAgent
// need B). The doctor composes the groups through
// `ComposedGraphQLEndpoint(groups:gate:)` and gives Extras `HealthCheck` rows: an
// error for a composition that fails, a pass for each group, and a warning for
// each group that the host left out. The wire list gives the name, the scope,
// the owner and the version of each group, sorted by name.
//
// Each case uses the real groups of the package over empty stores, or the
// test groups of the composition. No case reads a clock or waits for a time.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("ComposedGraphQLDoctorTests", .ownsTemporaryDirectories)
struct ComposedGraphQLDoctorTests {
    /// The name of each temporary folder of a test.
    private static let testDirectoryName = "ComposedGraphQLDoctorTests"

    /// The owner of each real group: the name of this Swift package.
    private static let packageOwner = "FoundationModelsMultitool"

    /// One real group of the package, with the facts that its wire entry gives.
    struct RealGroup: Sendable, CustomTestStringConvertible {
        /// The name of the group.
        let name: String

        /// The scope of the group.
        let scope: GraphQLEndpointScope

        /// The version of the endpoint of the group.
        let version: String

        /// The name of the case in the test report.
        var testDescription: String { name }
    }

    /// The real groups of the package, by the name, the scope and the version of the endpoint of each one, sorted by
    /// name.
    static let realGroups = [
        RealGroup(name: EnvironmentGraph.endpointName, scope: .server, version: "1"),
        RealGroup(name: FilesGraph.endpointName, scope: .sessionFolder, version: "1"),
        RealGroup(name: GitGraph.endpointName, scope: .sessionFolder, version: "1"),
        RealGroup(name: MCPServersGraph.endpointName, scope: .server, version: "3"),
        RealGroup(name: SessionsGraph.endpointName, scope: .server, version: "6"),
        RealGroup(name: SnapshotsGraph.endpointName, scope: .server, version: "1"),
    ]

    /// The JSON of the wire list of the real groups, with sorted keys.
    static let realGroupsJSON =
        #"[{"name":"environment","owner":"FoundationModelsMultitool","scope":"server","version":"1"},"#
        + #"{"name":"files","owner":"FoundationModelsMultitool","scope":"sessionFolder","version":"1"},"#
        + #"{"name":"git","owner":"FoundationModelsMultitool","scope":"sessionFolder","version":"1"},"#
        + #"{"name":"mcpServers","owner":"FoundationModelsMultitool","scope":"server","version":"3"},"#
        + #"{"name":"sessions","owner":"FoundationModelsMultitool","scope":"server","version":"6"},"#
        + #"{"name":"snapshots","owner":"FoundationModelsMultitool","scope":"server","version":"1"}]"#

    /// A group that the host left out, with its reason.
    static let leftOut = LeftOutGraphQLGroup(name: "skills", reason: "the package FoundationModelsSkills did not load")

    /// A second group that the host left out, with its reason. Its name comes before the name of ``leftOut``, so a
    /// doctor that sorts the warnings by name does not keep the order of the host.
    static let secondLeftOut = LeftOutGraphQLGroup(name: "kanban", reason: "the package KanbanKit did not load")

    /// The message of the warning of ``leftOut``.
    static let leftOutMessage =
        "The group skills is left out of the endpoint sah: the package FoundationModelsSkills did not load."

    /// The message of the warning of ``secondLeftOut``.
    static let secondLeftOutMessage =
        "The group kanban is left out of the endpoint sah: the package KanbanKit did not load."

    // MARK: - Helpers

    /// Gives the real groups of the package over empty stores, NOT in the order of their names.
    ///
    /// - Returns: The groups `sessions`, `mcpServers`, `files`, `snapshots`, `git` and `environment`.
    private static func makeRealGroups() -> [GraphQLCatalogGroup] {
        [
            SessionsGraph.endpoint(of: InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) })).catalogGroup,
            ComposedGraphQLReleaseTests.makeGraph().catalogGroup,
            FilesGraphTests.Setup().graph.catalogGroup,
            SnapshotsGraph(
                store: SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: testDirectoryName)),
                sessionKey: { _ in nil }
            ).catalogGroup,
            GitGraph(root: TestSupport.makeTemporaryDirectory(named: testDirectoryName), deniedPaths: .none).catalogGroup,
            EnvironmentGraph().catalogGroup,
        ]
    }

    /// Runs the doctor over a new graph of the group `mcpServers`. The case holds no other reference to the graph.
    ///
    /// - Returns: The weak references after the check: only the graph is set.
    private static func checkedGraph() -> ComposedGraphQLReleaseTests.Watches {
        var watch = ComposedGraphQLReleaseTests.Watches()
        do {
            let graph = ComposedGraphQLReleaseTests.makeGraph()
            watch.graph = graph
            _ = ComposedGraphQLDoctor.healthChecks(groups: [graph.catalogGroup], leftOutGroups: [])
        }
        return watch
    }

    // MARK: - The pass of each group

    @Test("the doctor gives one pass for each group, in the order of the names")
    func theDoctorGivesOnePassForEachGroup() {
        let rows = ComposedGraphQLDoctor.healthChecks(groups: Self.makeRealGroups(), leftOutGroups: [])

        #expect(rows.map(\.name) == Self.realGroups.map(\.name))
    }

    @Test("each row of a composition that works is a pass")
    func eachRowOfAWorkingCompositionIsAPass() {
        let rows = ComposedGraphQLDoctor.healthChecks(groups: Self.makeRealGroups(), leftOutGroups: [])

        #expect(rows.map(\.status) == Self.realGroups.map { _ in HealthStatus.ok })
    }

    @Test("the pass of a real group names its scope, its owner and its version", arguments: realGroups)
    func thePassOfARealGroupNamesItsOwner(_ group: RealGroup) throws {
        let rows = ComposedGraphQLDoctor.healthChecks(groups: Self.makeRealGroups(), leftOutGroups: [])
        let row = try #require(rows.first { row in row.name == group.name })

        #expect(
            row.message
                == "The group \(group.name) composes into the endpoint sah: scope \(group.scope.rawValue), owner "
                + "\(Self.packageOwner), version \(group.version).")
    }

    // MARK: - A composition that fails

    @Test("a composition that fails gives one error with the text of the composer")
    func aFailedCompositionGivesOneErrorWithTheComposerText() {
        let servers = ComposedGraphQLReleaseTests.makeGraph().catalogGroup

        let rows = ComposedGraphQLDoctor.healthChecks(groups: [servers, servers], leftOutGroups: [])

        #expect(
            rows.filter { row in row.status == .error }.map(\.message)
                == [GraphQLCompositionError.duplicateGroup(name: MCPServersGraph.endpointName).description])
    }

    @Test("a composition that fails gives no pass")
    func aFailedCompositionGivesNoPass() {
        let servers = ComposedGraphQLReleaseTests.makeGraph().catalogGroup

        let rows = ComposedGraphQLDoctor.healthChecks(groups: [servers, servers], leftOutGroups: [])

        #expect(rows.filter { row in row.status == .ok } == [])
    }

    @Test("the error of a composition that fails names the endpoint sah")
    func theErrorNamesTheEndpoint() throws {
        let servers = ComposedGraphQLReleaseTests.makeGraph().catalogGroup

        let rows = ComposedGraphQLDoctor.healthChecks(groups: [servers, servers], leftOutGroups: [])

        #expect(try #require(rows.first).name == ComposedGraphQLEndpoint.oneEndpointName)
    }

    // MARK: - A group that the host left out

    @Test("a group that the host left out gives a warning with its reason")
    func aLeftOutGroupGivesAWarningWithItsReason() {
        let rows = ComposedGraphQLDoctor.healthChecks(
            groups: [ComposedGraphQLReleaseTests.makeGraph().catalogGroup], leftOutGroups: [Self.leftOut])

        #expect(
            rows.filter { row in row.status == .warning }.map(\.message)
                == [Self.leftOutMessage])
    }

    @Test("the warning of a group that the host left out has the name of the group")
    func theWarningHasTheNameOfTheGroup() {
        let rows = ComposedGraphQLDoctor.healthChecks(
            groups: [ComposedGraphQLReleaseTests.makeGraph().catalogGroup], leftOutGroups: [Self.leftOut])

        #expect(rows.filter { row in row.status == .warning }.map(\.name) == [Self.leftOut.name])
    }

    @Test("each group that the host left out gives a warning, in the order of the host")
    func eachLeftOutGroupGivesAWarningInTheOrderOfTheHost() {
        let rows = ComposedGraphQLDoctor.healthChecks(
            groups: [ComposedGraphQLReleaseTests.makeGraph().catalogGroup],
            leftOutGroups: [Self.leftOut, Self.secondLeftOut])

        #expect(
            rows.filter { row in row.status == .warning }.map(\.message)
                == [Self.leftOutMessage, Self.secondLeftOutMessage])
    }

    @Test("a group that the host left out gives a warning when the composition fails")
    func aLeftOutGroupGivesAWarningWhenTheCompositionFails() {
        let servers = ComposedGraphQLReleaseTests.makeGraph().catalogGroup

        let rows = ComposedGraphQLDoctor.healthChecks(groups: [servers, servers], leftOutGroups: [Self.leftOut])

        #expect(rows.map(\.status) == [.error, .warning])
    }

    @Test("the Doctorable component gives the rows of the doctor function")
    func theComponentGivesTheRowsOfTheFunction() async {
        let groups = [ComposedGraphQLReleaseTests.makeGraph().catalogGroup]
        let doctor = ComposedGraphQLDoctor(groups: groups, leftOutGroups: [Self.leftOut])

        #expect(
            await doctor.runHealthChecks()
                == ComposedGraphQLDoctor.healthChecks(groups: groups, leftOutGroups: [Self.leftOut]))
    }

    // MARK: - The wire list

    @Test("the wire list of the endpoint is sorted by the name of each group")
    func theWireListIsSorted() throws {
        let endpoint = try ComposedGraphQLEndpoint(groups: Self.makeRealGroups(), gate: .rootRunWithNoHostRule)

        #expect(endpoint.wireGroups.map(\.name) == Self.realGroups.map(\.name))
    }

    @Test("the JSON of the wire list of the real groups is stable")
    func theJSONOfTheWireListIsStable() throws {
        let endpoint = try ComposedGraphQLEndpoint(groups: Self.makeRealGroups(), gate: .rootRunWithNoHostRule)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        let json = String(decoding: try encoder.encode(endpoint.wireGroups), as: UTF8.self)

        #expect(json == Self.realGroupsJSON)
    }

    @Test("the JSON of the wire list decodes to the same list")
    func theJSONOfTheWireListDecodes() throws {
        let endpoint = try ComposedGraphQLEndpoint(groups: Self.makeRealGroups(), gate: .rootRunWithNoHostRule)

        let decoded = try JSONDecoder().decode(
            [ComposedGraphQLWireGroup].self, from: try JSONEncoder().encode(endpoint.wireGroups))

        #expect(decoded == endpoint.wireGroups)
    }

    @Test("the wire list stays after the close of the endpoint")
    func theWireListStaysAfterTheClose() throws {
        let endpoint = try ComposedGraphQLEndpoint(groups: Self.makeRealGroups(), gate: .rootRunWithNoHostRule)

        endpoint.close()

        #expect(endpoint.wireGroups.map(\.name) == Self.realGroups.map(\.name))
    }

    // MARK: - The release

    @Test("the doctor keeps no group after the check")
    func theDoctorKeepsNoGroup() {
        let watch = Self.checkedGraph()

        #expect(watch.graph == nil)
    }
}
