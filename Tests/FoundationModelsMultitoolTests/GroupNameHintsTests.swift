// `GroupNameHintsTests` — the name hints of the groups of this package
// (Extras `docs/SHARED-SURFACES.md`, "GraphQL is strict"; card
// 01M9ECYW3Q35KG21SRFCZC4H6X): each group gives a hint for a verb synonym of
// its noun table and for an old long name, the composer and a package
// endpoint alone give the hint in the correction of a wrong name, and a hint
// never rewrites a name: the wrong name still fails, and the exact name runs.
//
// Each case uses its own directory or temporary folder. No case reads a clock
// or waits for a time.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL
import Testing

@testable import FoundationModelsMultitool

@Suite("GroupNameHintsTests", .ownsTemporaryDirectories)
struct GroupNameHintsTests {
    /// The decoded response of a call.
    typealias Response = ComposedGraphQLPrePassTests.Response

    /// The name of each temporary folder of a test.
    private static let testDirectoryName = "GroupNameHintsTests"

    /// The client of each call that changes something: a person.
    private static let clientViewer = GraphQLViewer(clientId: "client-test")

    /// The "Did you mean" text of a correction for a real name.
    ///
    /// - Parameter name: The real name.
    /// - Returns: The text, for example `Did you mean "trash"`.
    private static func didYouMean(_ name: String) -> String {
        "Did you mean \"\(name)\""
    }

    /// A group of the package.
    enum Group: String, CaseIterable, Sendable, CustomTestStringConvertible {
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

        /// Gives the catalog group, over a new directory or temporary folder.
        ///
        /// - Returns: The group.
        func catalogGroup() -> GraphQLCatalogGroup {
            endpoint().group
        }

        /// Gives the catalog group and the name hints of the endpoint alone, over a new directory or temporary
        /// folder.
        ///
        /// - Returns: The group and the hints of the endpoint.
        func endpoint() -> (group: GraphQLCatalogGroup, packageHints: [String: String]) {
            switch self {
            case .sessions:
                let sessions = SessionsGraph.endpoint(
                    of: InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) }))
                return (sessions.catalogGroup, sessions.nameHints)
            case .mcpServers:
                let servers = MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage()))
                return (servers.catalogGroup, servers.nameHints)
            case .files:
                let files = FilesGraphTests.Setup().graph
                return (files.catalogGroup, files.nameHints)
            case .snapshots:
                let snapshots = SnapshotsGraph(
                    store: SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: testDirectoryName)),
                    sessionKey: { _ in nil })
                return (snapshots.catalogGroup, snapshots.nameHints)
            case .git:
                let git = GitGraph(root: TestSupport.makeTemporaryDirectory(named: testDirectoryName), deniedPaths: .none)
                return (git.catalogGroup, git.nameHints)
            case .environment:
                let environment = EnvironmentGraph()
                return (environment.catalogGroup, environment.nameHints)
            }
        }
    }

    /// One name hint that a group must give.
    struct HintCase: Sendable, CustomTestStringConvertible {
        /// The group.
        let group: Group

        /// The key of the hint: `<Type>.<wrong name>`.
        let key: String

        /// The real name of the hint.
        let name: String

        /// The name of the case in the test report.
        var testDescription: String { "\(group.rawValue) \(key) to \(name)" }
    }

    /// A verb synonym of the noun table, and an old long name, of each group.
    static let hintCases = [
        HintCase(group: .sessions, key: "Mutation.delete", name: GraphQLCatalogGroup.Standard.trash),
        HintCase(group: .sessions, key: "Mutation.putBack", name: GraphQLCatalogGroup.Standard.restore),
        HintCase(group: .sessions, key: "Mutation.putBackSession", name: GraphQLCatalogGroup.Standard.restore),
        HintCase(group: .sessions, key: "Query.listSessions", name: GraphQLCatalogGroup.Standard.list),
        HintCase(group: .mcpServers, key: "Mutation.rm", name: GraphQLCatalogGroup.Standard.trash),
        HintCase(group: .mcpServers, key: "Mutation.untrash", name: GraphQLCatalogGroup.Standard.restore),
        HintCase(group: .files, key: "Mutation.delete", name: GraphQLCatalogGroup.Standard.trash),
        HintCase(group: .files, key: "Query.cat", name: GraphQLCatalogGroup.Standard.show),
        HintCase(group: .files, key: "Query.readTextFile", name: GraphQLCatalogGroup.Standard.show),
        HintCase(group: .files, key: "Query.searchFiles", name: GraphQLCatalogGroup.Standard.search),
        HintCase(group: .files, key: "Mutation.mkdir", name: "addFolder"),
        HintCase(group: .files, key: "Mutation.makeDirectory", name: "addFolder"),
        HintCase(group: .files, key: "Mutation.rmdir", name: "removeFolder"),
        HintCase(group: .files, key: "Mutation.patch", name: "patchFiles"),
        HintCase(group: .files, key: "Query.find", name: GraphQLCatalogGroup.Standard.search),
        HintCase(group: .files, key: "Query.findFiles", name: GraphQLCatalogGroup.Standard.search),
        HintCase(group: .snapshots, key: "Mutation.rewind", name: SnapshotsGraph.rollbackSnapshotField),
        HintCase(group: .snapshots, key: "Query.listSnapshots", name: GraphQLCatalogGroup.Standard.list),
        HintCase(group: .git, key: "Query.getCommit", name: "commit"),
        HintCase(group: .environment, key: "Query.listVariables", name: "variables"),
    ]

    // MARK: - The hints of each group

    @Test("each group gives the hint of a verb synonym or of an old long name", arguments: hintCases)
    func eachGroupGivesTheHint(_ hintCase: HintCase) {
        #expect(hintCase.group.catalogGroup().nameHints[hintCase.key] == hintCase.name)
    }

    @Test("no hint of a group has a real field of the group as its wrong name", arguments: Group.allCases)
    func noHintNamesARealField(_ group: Group) {
        let catalogGroup = group.catalogGroup()
        let fields = { (root: String, names: [String: String]...) in
            names.flatMap(\.keys).map { name in "\(root).\(name)" }
        }
        let realNames = Set(
            fields("Query", catalogGroup.standardFields.query, catalogGroup.extraFields.query)
                + fields("Mutation", catalogGroup.standardFields.mutation, catalogGroup.extraFields.mutation))

        #expect(catalogGroup.nameHints.keys.filter(realNames.contains) == [])
    }

    @Test(
        "no hint of an endpoint alone has a real root field of the endpoint as its wrong name",
        arguments: Group.allCases)
    func noPackageHintNamesARealRootField(_ group: Group) throws {
        let (catalogGroup, packageHints) = group.endpoint()
        let schema = try buildSchema(source: catalogGroup.sdl)
        let roots = try [schema.queryType, schema.mutationType].compactMap { $0 }.flatMap { root in
            try root.fields().keys.map { name in "\(root.name).\(name)" }
        }

        #expect(packageHints.keys.filter(Set(roots).contains) == [])
    }

    // MARK: - The correction of a wrong name

    /// A directory with one session, and the endpoints over it.
    private struct SessionsSetup {
        /// The directory.
        let directory = SessionsToolFixtures.directoryWithLauncher()

        /// The one session of ``directory``.
        let summary = SessionsToolFixtures.summary()

        /// Registers the session.
        init() {
            directory.register(summary)
        }

        /// The id of the session, as the endpoint writes it.
        var id: String {
            summary.id.ulidString
        }

        /// The endpoint `sessions` of ``directory``.
        var package: SessionsGraph {
            SessionsGraph.endpoint(of: directory)
        }

        /// The endpoint `sah` over the group of ``package``.
        ///
        /// - Returns: The endpoint.
        /// - Throws: An error of the build of the endpoint.
        func composed() throws -> ComposedGraphQLEndpoint {
            try ComposedGraphQLEndpoint(groups: [package.catalogGroup], gate: .rootRunWithNoHostRule)
        }
    }

    @Test("sah { sessions { delete } } is refused, and its correction says Did you mean trash")
    func theComposerGivesTheHintOfTheGroup() async throws {
        let setup = SessionsSetup()

        let response = try await ComposedGraphQLReleaseTests.run(
            #"mutation { sessions { delete(input: {id: "\#(setup.id)"}) { id } } }"#, on: try setup.composed(),
            viewer: Self.clientViewer)

        #expect(
            response.firstCorrection?.contains(Self.didYouMean(GraphQLCatalogGroup.Standard.trash)) == true,
            "errors: \(response.errors ?? [])")
    }

    @Test("the sessions endpoint alone gives its own hint: delete is Did you mean trashSession")
    func thePackageEndpointGivesItsOwnHint() async throws {
        let setup = SessionsSetup()

        let json = try await setup.package.execute(
            query: #"mutation { delete(input: {id: "\#(setup.id)"}) { id } }"#, variables: [:], operationName: nil,
            viewer: Self.clientViewer)
        let response = try JSONDecoder().decode(Response.self, from: Data(json.utf8))

        #expect(
            response.firstCorrection?.contains(Self.didYouMean("trashSession")) == true,
            "errors: \(response.errors ?? [])")
    }

    @Test("the gate on the composed endpoint refuses a document that cannot run with GATE_CANNOT_CHECK")
    func aDocumentThatCannotRunCannotBeChecked() async throws {
        let setup = SessionsSetup()
        let composed = try setup.composed()

        let denial = await GraphQLGate.check(
            query: #"mutation { sessions { trash(input: {id: "\#(setup.id)"}) { id } } }"#, variables: [:],
            operationName: "Missing", endpoint: composed, schema: GraphQLGateSchema(endpoint: composed),
            viewer: Self.clientViewer, checks: [],
            isChildRun: false, refusesUnknownCaller: true,
            nameHints: GraphQLCatalogGroup.composedNameHints(of: [setup.package.catalogGroup]))

        #expect(denial?.code == GraphQLFieldDenial.cannotCheckCode)
    }

    @Test("the gate on the composed endpoint refuses a document that does not parse with GRAPHQL_PARSE_FAILED")
    func aDocumentThatDoesNotParseIsAParseFailure() async throws {
        let setup = SessionsSetup()
        let composed = try setup.composed()

        let denial = await GraphQLGate.check(
            query: "mutation { sessions { trash(", variables: [:], operationName: nil, endpoint: composed,
            schema: GraphQLGateSchema(endpoint: composed),
            viewer: Self.clientViewer, checks: [], isChildRun: false, refusesUnknownCaller: true,
            nameHints: GraphQLCatalogGroup.composedNameHints(of: [setup.package.catalogGroup]))

        #expect(denial?.code == GraphQLToolkitError.graphQLParseFailed(detail: "").code)
    }

    @Test("sah { sessions { trash } }, the exact name, runs with the hints of the group")
    func theExactNameRuns() async throws {
        let setup = SessionsSetup()
        let composed = try setup.composed()

        let response = try await SessionsToolFixtures.asCaller(in: setup.directory) { _ in
            try await ComposedGraphQLReleaseTests.run(
                #"mutation { sessions { trash(input: {id: "\#(setup.id)"}) { id } } }"#, on: composed)
        }

        #expect(
            response.data?.dictionary?[SessionsGraph.endpointName]?.dictionary?["trash"]?.dictionary?["id"]?.string
                == setup.id,
            "errors: \(response.errors ?? [])")
    }
}
