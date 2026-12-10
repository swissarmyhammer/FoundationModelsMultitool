// `UnknownCallerTests` — the gate fails closed for a caller that it cannot
// resolve (the user's rule; Extras SHARED-SURFACES, "UNKNOWN CALLER"). A
// mutation of the groups `mcpServers`, `snapshots`, `files` and `sessions`
// runs from each of the four origins of a call, through the composed
// endpoint and through the package endpoint alone:
//
// - a person: a call with a viewer;
// - the root model: a call in a `ToolContext` of a root session;
// - a child run: a call in a `ToolContext` of a child session;
// - an unknown caller: a call with no viewer and no `ToolContext`.
//
// A known origin gets what the rules of the group allow. An unknown caller
// gets `UNKNOWN_CALLER`, and nothing changes. No case reads a clock or waits
// for a time.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("UnknownCallerTests", .ownsTemporaryDirectories)
struct UnknownCallerTests {
    /// The origin of a call.
    enum Origin: String, CaseIterable, Sendable {
        /// A person: a call with a viewer and no `ToolContext`.
        case person

        /// The root model: a call in a `ToolContext` of a root session, with no viewer.
        case rootModel

        /// A child run: a call in a `ToolContext` of a child session, with no viewer.
        case childRun

        /// An unknown caller: a call with no viewer and no `ToolContext`.
        case unknown
    }

    /// The endpoint that a call goes through.
    enum Path: String, CaseIterable, Sendable {
        /// The composed endpoint `sah`, with the group of the package.
        case composed

        /// The endpoint of the package alone.
        case package
    }

    /// A group whose mutation a case runs.
    enum Group: String, CaseIterable, Sendable {
        /// `mcpServers`: the add of a server that is off.
        case mcpServers

        /// `snapshots`: the take of a snapshot.
        case snapshots

        /// `files`: the add of a file.
        case files

        /// `sessions`: the trash of a session.
        case sessions
    }

    /// The session of each composed call.
    private static let session = "s1"

    /// The code of a mutation whose caller is not known.
    private static let unknownCaller = GraphQLFieldDenial.unknownCallerCode

    /// What one call gave.
    struct Outcome: Equatable {
        /// The code of each error, in order.
        let codes: [String]

        /// Whether the mutation changed its group.
        let applied: Bool
    }

    /// One group of a case: its endpoint, its mutation and the check of its change.
    private struct Probe {
        /// The endpoint of the package.
        let package: any GraphQLEndpoint

        /// The group of the package in the composed endpoint.
        let group: GraphQLCatalogGroup

        /// The mutation on the package endpoint.
        let packageMutation: String

        /// The same mutation on the composed endpoint.
        let composedMutation: String

        /// Tells if the mutation changed its group.
        let applied: () async throws -> Bool
    }

    // MARK: - The probes

    /// The probe of a group, with a new store.
    ///
    /// - Parameter group: The group.
    /// - Returns: The probe.
    /// - Throws: An error of the store.
    private static func probe(of group: Group) async throws -> Probe {
        switch group {
        case .mcpServers: try mcpServersProbe()
        case .snapshots: try await snapshotsProbe()
        case .files: filesProbe()
        case .sessions: sessionsProbe()
        }
    }

    /// The probe of `mcpServers`: the add of an HTTP server that is off.
    ///
    /// - Returns: The probe.
    /// - Throws: An error of the tool.
    private static func mcpServersProbe() throws -> Probe {
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage([]), secrets: MCPSecretFixtures.RecordingSecrets(),
            connections: MCPServersCatalogTests.RecordingConnections())
        let endpoint = MCPServersGraph.endpoint(of: registry)
        let input = #"{id: "probe", url: "https://example.com/mcp", enabled: false}"#
        return Probe(
            package: endpoint, group: endpoint.catalogGroup,
            packageMutation: "mutation { addMCPServer(input: \(input)) { id } }",
            composedMutation: "mutation { mcpServers { add(input: \(input)) { id } } }",
            applied: { try await registry.server(named: "probe") != nil })
    }

    /// The probe of `snapshots`: the take of a snapshot of a work tree with a new file.
    ///
    /// - Returns: The probe.
    /// - Throws: An error of the repository or the store.
    private static func snapshotsProbe() async throws -> Probe {
        typealias Base = SnapshotsGraphTests
        let fixture = try await Base.makeFixture()
        try fixture.repository.write("one\n", to: Base.firstFile)
        let input = #"{sessionId: "\#(Base.sessionId)", label: "\#(Base.firstLabel)"}"#
        return Probe(
            package: fixture.graph, group: fixture.graph.catalogGroup,
            packageMutation: "mutation { takeSnapshot(input: \(input)) { index } }",
            composedMutation: "mutation { snapshots { takeSnapshot(input: \(input)) { index } } }",
            applied: {
                try await !fixture.store.checkpoints(sessionKey: Base.sessionKey, owner: Base.sessionId).isEmpty
            })
    }

    /// The probe of `files`: the add of a new file in the session folder.
    ///
    /// - Returns: The probe.
    private static func filesProbe() -> Probe {
        let setup = FilesGraphTests.Setup()
        let input = #"{id: "probe.txt", content: "x"}"#
        return Probe(
            package: setup.graph, group: setup.graph.catalogGroup,
            packageMutation: "mutation { addFile(input: \(input)) { id } }",
            composedMutation: "mutation { files { add(input: \(input)) { id } } }",
            applied: { setup.text(of: "probe.txt") != nil })
    }

    /// The probe of `sessions`: the trash of a session.
    ///
    /// - Returns: The probe.
    private static func sessionsProbe() -> Probe {
        let directory = SessionsToolFixtures.directoryWithLauncher()
        let target = SessionsToolFixtures.summary()
        directory.register(target)
        let endpoint = SessionsGraph.endpoint(of: directory)
        let input = #"{id: "\#(target.id.ulidString)"}"#
        return Probe(
            package: endpoint, group: endpoint.catalogGroup,
            packageMutation: "mutation { trashSession(input: \(input)) { id } }",
            composedMutation: "mutation { sessions { trash(input: \(input)) { id } } }",
            applied: { try await SessionsToolFixtures.summary(of: target.id, in: directory).state == .trashed })
    }

    // MARK: - The runs

    /// Runs the mutation of a probe from an origin, through a path.
    ///
    /// - Parameters:
    ///   - probe: The probe.
    ///   - origin: The origin of the call.
    ///   - path: The endpoint that the call goes through.
    /// - Returns: What the call gave.
    /// - Throws: A fault of the run.
    private static func run(_ probe: Probe, from origin: Origin, through path: Path) async throws -> Outcome {
        let viewer = origin == .person ? GraphQLViewer.testClient : nil
        let call: () async throws -> String = {
            switch path {
            case .package:
                try await probe.package.execute(
                    query: probe.packageMutation, variables: [:], operationName: nil, viewer: viewer)
            case .composed:
                try await ComposedGraphQLEndpoint(groups: [probe.group], gate: .rootRunWithNoHostRule)
                    .with(
                        session: session,
                        gate: origin == .childRun ? .childRunWithNoHostRule : .rootRunWithNoHostRule
                    )
                    .execute(query: probe.composedMutation, variables: [:], operationName: nil, viewer: viewer)
            }
        }
        let json: String
        switch origin {
        case .person, .unknown:
            json = try await call()
        case .rootModel:
            // No folder: the calls of this session have no root folder.
            json = try await ToolContext.$current.withValue(LeasedSession(workingDirectory: nil).context) {
                try await call()
            }
        case .childRun:
            // No folder: the calls of these sessions have no root folder.
            let child = try await LeasedSession(workingDirectory: nil).makeChild(workingDirectory: nil)
            json = try await ToolContext.$current.withValue(child.context) { try await call() }
        }
        return Outcome(codes: try GraphQLReply(json: json).codes, applied: try await probe.applied())
    }

    // MARK: - The cases

    @Test(
        "a mutation from a known origin runs, through the composed endpoint and the package endpoint",
        arguments: Group.allCases, [Origin.person, .rootModel, .childRun])
    func aKnownOriginRuns(_ group: Group, _ origin: Origin) async throws {
        for path in Path.allCases {
            let outcome = try await Self.run(try await Self.probe(of: group), from: origin, through: path)

            #expect(outcome == Outcome(codes: [], applied: true), "path: \(path)")
        }
    }

    @Test(
        "a mutation from an unknown caller gives UNKNOWN_CALLER and changes nothing, through each endpoint",
        arguments: Group.allCases, Path.allCases)
    func anUnknownCallerIsRefused(_ group: Group, _ path: Path) async throws {
        let outcome = try await Self.run(try await Self.probe(of: group), from: .unknown, through: path)

        #expect(outcome == Outcome(codes: [Self.unknownCaller], applied: false))
    }

    /// The two codes of `sessions`: a call whose origin is not known gets `UNKNOWN_CALLER` from the mutation, and a
    /// call of the tool that has no caller session gets the corrective of `MISSING_CALLER`. A person (a viewer)
    /// trashes a session as the user, so on the endpoint `MISSING_CALLER` has no caller to refuse after the
    /// unknown-caller rule.
    @Test("sessions: an unknown caller gets UNKNOWN_CALLER, and the tool with no caller session gets MISSING_CALLER")
    func theTwoCodesOfSessions() async throws {
        let directory = SessionsToolFixtures.directoryWithLauncher()
        let target = SessionsToolFixtures.summary()
        directory.register(target)

        let reply = try await GraphQLReply.runAsUnknownCaller(
            #"mutation { trashSession(input: {id: "\#(target.id.ulidString)"}) { id } }"#,
            on: SessionsGraph.endpoint(of: directory))
        let answer = try await SessionsTool(directory: directory).call(
            arguments: SessionsToolFixtures.payload(TrashSession.opString, [("id", target.id.ulidString)]))

        #expect(reply.codes == [Self.unknownCaller])
        #expect(answer == SessionsToolText.noCallerSession(TrashSession.opString))
        #expect(try await SessionsToolFixtures.summary(of: target.id, in: directory).state == .idle)
    }

    /// A document shape whose mutation an unknown caller sends: the operation, the variables and the code that the
    /// call gives. The mutation of each shape adds the server `probe`, so a refused shape changes nothing.
    struct Shape: Sendable, CustomTestStringConvertible {
        /// The name of the shape.
        let name: String

        /// The document on the package endpoint.
        let package: String

        /// The document on the composed endpoint.
        let composed: String

        /// The operation to run, or `nil`.
        let operationName: String?

        /// The values of the variables.
        let variables: [String: Map]

        /// The codes of the call.
        let codes: [String]

        var testDescription: String {
            name
        }
    }

    /// The input of each shape.
    private static let shapeInput = #"{id: "probe", url: "https://example.com/mcp", enabled: false}"#

    /// The document of a query `Q` and a mutation `M` that adds the server `probe`, on the package endpoint.
    private static let queryAndMutationPackage =
        "query Q { cursor } mutation M { addMCPServer(input: \(shapeInput)) { id } }"

    /// The document of a query `Q` and a mutation `M` that adds the server `probe`, on the composed endpoint.
    private static let queryAndMutationComposed =
        "query Q { mcpServers { cursor } } mutation M { mcpServers { add(input: \(shapeInput)) { id } } }"

    /// The shapes of a document of an unknown caller.
    static let shapes = [
        Shape(
            name: "a document with a query and a mutation that names the mutation",
            package: queryAndMutationPackage, composed: queryAndMutationComposed,
            operationName: "M", variables: [:], codes: [unknownCaller]),
        Shape(
            name: "a mutation in a fragment",
            package: "mutation { ...F } fragment F on Mutation { addMCPServer(input: \(shapeInput)) { id } }",
            composed: "mutation { ...F } fragment F on Mutation { mcpServers { add(input: \(shapeInput)) { id } } }",
            operationName: nil, variables: [:], codes: [unknownCaller]),
        Shape(
            name: "a mutation under a skip that a variable turns off",
            package: "mutation($skip: Boolean!) { addMCPServer(input: \(shapeInput)) @skip(if: $skip) { id } }",
            composed:
                "mutation($skip: Boolean!) { mcpServers { add(input: \(shapeInput)) @skip(if: $skip) { id } } }",
            operationName: nil, variables: ["skip": .bool(false)], codes: [unknownCaller]),
    ]

    @Test("each shape of a mutation of an unknown caller gives UNKNOWN_CALLER and adds nothing", arguments: shapes)
    func eachShapeOfAnUnknownMutationIsRefused(_ shape: Shape) async throws {
        for path in Path.allCases {
            let probe = try Self.mcpServersProbe()
            let json =
                switch path {
                case .package:
                    try await probe.package.execute(
                        query: shape.package, variables: shape.variables, operationName: shape.operationName,
                        viewer: nil)
                case .composed:
                    try await ComposedGraphQLEndpoint(groups: [probe.group], gate: .rootRunWithNoHostRule).execute(
                        query: shape.composed, variables: shape.variables, operationName: shape.operationName,
                        viewer: nil)
                }

            #expect(try GraphQLReply(json: json).codes == shape.codes, "path: \(path)")
            #expect(try await !probe.applied(), "path: \(path)")
        }
    }

    /// Runs the document of a query `Q` and a mutation `M` that adds the server `probe`, as an unknown caller.
    ///
    /// - Parameters:
    ///   - operationName: The operation to run, or `nil`.
    ///   - path: The endpoint that the call goes through.
    /// - Returns: The codes of the call, and whether the server was added.
    /// - Throws: A fault of the run.
    private static func runQueryAndMutation(named operationName: String?, through path: Path) async throws -> Outcome {
        let probe = try mcpServersProbe()
        let json =
            switch path {
            case .package:
                try await probe.package.execute(
                    query: queryAndMutationPackage, variables: [:], operationName: operationName, viewer: nil)
            case .composed:
                try await ComposedGraphQLEndpoint(groups: [probe.group], gate: .rootRunWithNoHostRule).execute(
                    query: queryAndMutationComposed, variables: [:], operationName: operationName, viewer: nil)
            }
        return Outcome(codes: try GraphQLReply(json: json).codes, applied: try await probe.applied())
    }

    @Test(
        "a document with a query and a mutation that names the query runs the query and adds nothing",
        arguments: Path.allCases)
    func theQueryOfADocumentWithAMutationRuns(_ path: Path) async throws {
        let outcome = try await Self.runQueryAndMutation(named: "Q", through: path)

        #expect(outcome == Outcome(codes: [], applied: false))
    }

    @Test("a document with two operations and no operation name changes nothing", arguments: Path.allCases)
    func aDocumentWithNoOperationNameChangesNothing(_ path: Path) async throws {
        let outcome = try await Self.runQueryAndMutation(named: nil, through: path)

        #expect(!outcome.codes.isEmpty && !outcome.applied)
    }

    /// A gate that says child run lets the call through the rule of the composer, but the package endpoint reads only
    /// the viewer and the `ToolContext`, so a call with neither stays refused.
    @Test("a composed call with a child-run gate and no ToolContext gives UNKNOWN_CALLER, and adds nothing")
    func aChildRunGateWithNoToolContextIsRefused() async throws {
        let probe = try Self.mcpServersProbe()

        let json = try await ComposedGraphQLEndpoint(groups: [probe.group], gate: .rootRunWithNoHostRule)
            .with(
                session: Self.session,
                gate: .childRunWithNoHostRule
            )
            .execute(query: probe.composedMutation, variables: [:], operationName: nil, viewer: nil)

        #expect(try GraphQLReply(json: json).codes == [Self.unknownCaller])
        #expect(try await !probe.applied())
    }

    @Test("a query from an unknown caller runs, through each endpoint: the rule refuses only a change")
    func aQueryOfAnUnknownCallerRuns() async throws {
        let endpoint = SessionsGraph.endpoint(of: SessionsToolFixtures.directoryWithLauncher())

        let package = try await GraphQLReply.runAsUnknownCaller("{ sessions { items { id } } }", on: endpoint)
        let composed = try await GraphQLReply.runAsUnknownCaller(
            "{ sessions { list { items { id } } } }",
            on: try ComposedGraphQLEndpoint(groups: [endpoint.catalogGroup], gate: .rootRunWithNoHostRule))

        #expect(package.codes.isEmpty && package.data != nil)
        #expect(composed.codes.isEmpty && composed.data != nil)
    }
}
