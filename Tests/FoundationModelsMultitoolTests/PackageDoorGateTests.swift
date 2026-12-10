// `PackageDoorGateTests` — a denial of the gate is final at the door of a
// package endpoint (/tmp/sah-shared/direct-endpoint-gate.md, point 4; card
// 01M9EG7APNDA2ADK17W0DVABQS). The endpoints `mcpServers`, `snapshots`,
// `files`, `sessions`, `git` and `environment` run the gate at each of their
// doors (`execute` and `subscribe`), for each caller, and give the response of
// the gate for each code that it gives. A denied document never goes on to the
// engine: the response is the response of the gate, not an error of the
// engine, and a denied mutation applies nothing.
//
// The count: each door runs the engine only in the `run` closure of
// `gatedRun` or `gatedFeed`, so a case counts the calls of that closure. A
// denied document gives a count of 0 and the response of the gate, for each
// code at each door; a document that the gate lets run gives a count of 1.
// The cases of `execute` and `subscribe` show that each door goes through
// these functions. `PERSON_ONLY`, `CHILD_RUN` and `UNMARKED_MUTATION`
// cannot occur at these doors: no mark sets `personOnly` or `parentOnly`, the
// door states no child run, and `GraphQLFieldMarksCoverageTests` shows that
// each mutation has a mark.
//
// No case reads a clock or waits for a time.

import Foundation
import FoundationModelsExtras
import GraphQL
import Graphiti
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("PackageDoorGateTests", .ownsTemporaryDirectories)
struct PackageDoorGateTests {
    /// A door: the endpoint of a package alone.
    enum Door: String, CaseIterable, Sendable {
        /// The `mcpServers` endpoint.
        case mcpServers

        /// The `snapshots` endpoint.
        case snapshots

        /// The `files` endpoint.
        case files

        /// The `sessions` endpoint.
        case sessions
    }

    /// A denial of the gate that a case asks for.
    enum Denial: String, CaseIterable, Sendable {
        /// A mutation of a call with no viewer and no `ToolContext`: `UNKNOWN_CALLER`.
        case unknownCaller

        /// A document that does not parse: `GRAPHQL_PARSE_FAILED`.
        case parseFailed

        /// A document that does not validate: `GRAPHQL_VALIDATION_FAILED`.
        case validationFailed

        /// A document whose operation is not in it, so it cannot run: `GATE_CANNOT_CHECK`.
        case cannotCheck

        /// The code of the denial.
        var code: String {
            switch self {
            case .unknownCaller: GraphQLFieldDenial.unknownCallerCode
            case .parseFailed: GraphQLToolkitError.graphQLParseFailed(detail: "").code
            case .validationFailed: GraphQLToolkitError.graphQLValidationFailed(detail: "").code
            case .cannotCheck: GraphQLFieldDenial.cannotCheckCode
            }
        }

        /// The client of the call: none for an unknown caller, else a person, whose call the gate would let run.
        var viewer: GraphQLViewer? {
            self == .unknownCaller ? nil : .testClient
        }

        /// The name of the operation that the gate cannot find, for ``cannotCheck``.
        static let missingOperation = "Missing"

        /// Gives the document of the denial, from a mutation that changes the store.
        ///
        /// - Parameters:
        ///   - field: The root field of the mutation, with its input.
        ///   - selection: The selection of the result.
        /// - Returns: The document and the operation to run.
        func document(field: String, selection: String) -> (query: String, operationName: String?) {
            switch self {
            case .unknownCaller: ("mutation { \(field) { \(selection) } }", nil)
            case .parseFailed: ("mutation { \(field) { \(selection) }", nil)
            case .validationFailed: ("mutation { \(field) }", nil)
            case .cannotCheck: ("mutation Change { \(field) { \(selection) } }", Self.missingOperation)
            }
        }
    }

    /// One door with a store: the endpoint, a mutation that changes the store, and the check of the change.
    private struct Probe {
        /// The endpoint of the package.
        let endpoint: any GraphQLEndpoint

        /// The root field of the mutation, with its input.
        let field: String

        /// The selection of the result of the mutation.
        let selection: String

        /// Tells if the mutation changed the store: a resolver ran.
        let applied: () async throws -> Bool
    }

    /// Gives the probe of a door, with a new store.
    ///
    /// - Parameter door: The door.
    /// - Returns: The probe.
    /// - Throws: An error of the store.
    private static func probe(of door: Door) async throws -> Probe {
        switch door {
        case .mcpServers:
            let registry = MCPServerRegistry(
                storage: InMemoryMCPServerStorage([]), secrets: MCPServerSecretsTests.RecordingSecrets(),
                connections: MCPServersCatalogTests.RecordingConnections())
            return Probe(
                endpoint: MCPServersGraph.endpoint(of: registry),
                field: #"addMCPServer(input: {id: "probe", url: "https://example.com/mcp", enabled: false})"#,
                selection: "id", applied: { try await registry.server(named: "probe") != nil })
        case .snapshots:
            typealias Base = SnapshotsGraphTests
            let fixture = try await Base.makeFixture()
            try fixture.repository.write("one\n", to: Base.firstFile)
            return Probe(
                endpoint: fixture.graph,
                field: #"takeSnapshot(input: {sessionId: "\#(Base.sessionId)", label: "\#(Base.firstLabel)"})"#,
                selection: "index",
                applied: {
                    try await !fixture.store.checkpoints(sessionKey: Base.sessionKey, owner: Base.sessionId).isEmpty
                })
        case .files:
            let setup = FilesGraphTests.Setup()
            return Probe(
                endpoint: setup.graph, field: #"addFile(input: {id: "probe.txt", content: "x"})"#, selection: "id",
                applied: { setup.text(of: "probe.txt") != nil })
        case .sessions:
            let directory = SessionsToolFixtures.directoryWithLauncher()
            let target = SessionsToolFixtures.summary()
            directory.register(target)
            return Probe(
                endpoint: SessionsGraph.endpoint(of: directory),
                field: #"trashSession(input: {id: "\#(target.id.ulidString)"})"#, selection: "id",
                applied: { try await SessionsToolFixtures.summary(of: target.id, in: directory).state == .trashed })
        }
    }

    /// What one call at a door gave.
    struct Outcome: Equatable {
        /// The response.
        let json: String

        /// Whether the mutation changed the store.
        let applied: Bool
    }

    /// Sends the document of a denial to a door.
    ///
    /// - Parameters:
    ///   - denial: The denial.
    ///   - probe: The door with its store.
    /// - Returns: What the call gave.
    /// - Throws: A fault of the run.
    private static func send(_ denial: Denial, to probe: Probe) async throws -> Outcome {
        let document = denial.document(field: probe.field, selection: probe.selection)
        let json = try await probe.endpoint.execute(
            query: document.query, variables: [:], operationName: document.operationName, viewer: denial.viewer)
        return Outcome(json: json, applied: try await probe.applied())
    }

    /// Gives the response of the gate for the document of a denial, as the door must give it.
    ///
    /// - Parameters:
    ///   - denial: The denial.
    ///   - probe: The door with its store.
    /// - Returns: The response of the gate, or `nil` when the gate lets the document run.
    /// - Throws: An error of the JSON encoder.
    private static func gateResponse(of denial: Denial, at probe: Probe) async throws -> String? {
        let document = denial.document(field: probe.field, selection: probe.selection)
        return try await GraphQLGate.check(
            query: document.query, variables: [:], operationName: document.operationName, endpoint: probe.endpoint,
            schema: GraphQLGateSchema(endpoint: probe.endpoint),
            viewer: denial.viewer, checks: [], isChildRun: false, refusesUnknownCaller: true, nameHints: [:]
        )?.responseJSON()
    }

    @Test("the gate gives each denial of a case", arguments: Door.allCases, Denial.allCases)
    func theGateGivesTheDenial(_ door: Door, _ denial: Denial) async throws {
        let probe = try await Self.probe(of: door)

        let json = try #require(try await Self.gateResponse(of: denial, at: probe))

        #expect(try GraphQLReply(json: json).codes == [denial.code])
    }

    @Test(
        "a document that the gate denies gets the response of the gate at the door, and no resolver runs",
        arguments: Door.allCases, Denial.allCases)
    func aDeniedDocumentReachesNoResolver(_ door: Door, _ denial: Denial) async throws {
        let probe = try await Self.probe(of: door)
        let gate = try #require(try await Self.gateResponse(of: denial, at: probe))

        let outcome = try await Self.send(denial, to: probe)

        #expect(outcome == Outcome(json: gate, applied: false))
    }

    // MARK: - Each door of each endpoint

    /// An endpoint of the package, for the cases of each door.
    enum Endpoint: String, CaseIterable, Sendable {
        /// The `mcpServers` endpoint.
        case mcpServers

        /// The `snapshots` endpoint.
        case snapshots

        /// The `files` endpoint.
        case files

        /// The `sessions` endpoint.
        case sessions

        /// The `git` endpoint.
        case git

        /// The `environment` endpoint.
        case environment

        /// Gives the endpoint, over a new store.
        ///
        /// - Returns: The endpoint.
        /// - Throws: An error of the store.
        func make() async throws -> any GraphQLEndpoint {
            switch self {
            case .mcpServers: try await PackageDoorGateTests.probe(of: .mcpServers).endpoint
            case .snapshots: try await PackageDoorGateTests.probe(of: .snapshots).endpoint
            case .files: try await PackageDoorGateTests.probe(of: .files).endpoint
            case .sessions: try await PackageDoorGateTests.probe(of: .sessions).endpoint
            case .git:
                GitGraph(root: TestSupport.makeTemporaryDirectory(named: PackageDoorGateTests.testDirectoryName), deniedPaths: .none)
            case .environment:
                EnvironmentGraph()
            }
        }
    }

    /// The name of each temporary folder of a case.
    static let testDirectoryName = "PackageDoorGateTests"

    /// A document that the gate denies at each door, and the code of the denial.
    struct DoorDocument: Sendable, CustomTestStringConvertible {
        /// The name of the case.
        let name: String

        /// The document.
        let query: String

        /// The operation to run, or `nil`.
        let operationName: String?

        /// The name of the case in the test report.
        var testDescription: String { name }
    }

    /// The documents of a query that the gate denies: one that does not parse, one that does not validate, and one
    /// that cannot run.
    static let queryDocuments = [
        DoorDocument(name: "a query that does not parse", query: "{ __typename", operationName: nil),
        DoorDocument(name: "a query that does not validate", query: "{ zzzNoField }", operationName: nil),
        DoorDocument(
            name: "a query that cannot run", query: "query Read { __typename }",
            operationName: Denial.missingOperation),
    ]

    /// The documents of a subscription that the gate denies: one that does not parse, and one that does not
    /// validate.
    static let subscriptionDocuments = [
        DoorDocument(name: "a subscription that does not parse", query: "subscription { changes", operationName: nil),
        DoorDocument(
            name: "a subscription that does not validate", query: "subscription { zzzNoFeed }", operationName: nil),
        DoorDocument(
            name: "a document that cannot run", query: "query Read { __typename }",
            operationName: Denial.missingOperation),
    ]

    /// A query that the gate lets run at each endpoint: it reads the name of the root type only.
    static let allowedQuery = DoorDocument(
        name: "a query that the gate lets run", query: "{ __typename }", operationName: nil)

    /// Gives the response of the gate for a document at an endpoint, for a person.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - endpoint: The endpoint.
    /// - Returns: The response of the gate, or `nil` when the gate lets the document run.
    /// - Throws: An error of the JSON encoder.
    private static func gateResponse(of document: DoorDocument, at endpoint: any GraphQLEndpoint) async throws
        -> String?
    {
        try await GraphQLGate.check(
            query: document.query, variables: [:], operationName: document.operationName, endpoint: endpoint,
            schema: GraphQLGateSchema(endpoint: endpoint),
            viewer: .testClient, checks: [], isChildRun: false, refusesUnknownCaller: true, nameHints: [:]
        )?.responseJSON()
    }

    @Test("execute gives the response of the gate for a denied query", arguments: Endpoint.allCases, queryDocuments)
    func executeGivesTheDenial(_ kind: Endpoint, _ document: DoorDocument) async throws {
        let endpoint = try await kind.make()
        let gate = try #require(try await Self.gateResponse(of: document, at: endpoint))

        let json = try await endpoint.execute(
            query: document.query, variables: [:], operationName: document.operationName, viewer: .testClient)

        #expect(json == gate)
    }

    @Test(
        "subscribe gives the response of the gate for a denied subscription, and then ends",
        arguments: Endpoint.allCases, subscriptionDocuments)
    func subscribeGivesTheDenial(_ kind: Endpoint, _ document: DoorDocument) async throws {
        let endpoint = try await kind.make()
        let gate = try #require(try await Self.gateResponse(of: document, at: endpoint))

        let stream = try await endpoint.subscribe(
            query: document.query, variables: [:], operationName: document.operationName, viewer: .testClient)
        let responses = try await stream.reduce(into: [String]()) { responses, response in responses.append(response) }

        #expect(responses == [gate])
    }

    // MARK: - The count of the runs of the engine

    @Test(
        "gatedRun runs no engine for a denied document, and gives the response of the gate",
        arguments: Endpoint.allCases, queryDocuments + subscriptionDocuments)
    func gatedRunRunsNoEngine(_ kind: Endpoint, _ document: DoorDocument) async throws {
        let endpoint = try await kind.make()
        let gate = try #require(try await Self.gateResponse(of: document, at: endpoint))
        var runs = 0

        let json = try await endpoint.gatedRun(
            query: document.query, variables: [:], operationName: document.operationName, viewer: .testClient,
            nameHints: [:], gateSchema: GraphQLGateSchema(endpoint: endpoint)
        ) {
            runs += 1
            return ""
        }

        #expect(runs == 0 && json == gate)
    }

    @Test(
        "gatedFeed runs no engine for a denied document, and gives the one response of the gate",
        arguments: Endpoint.allCases, queryDocuments + subscriptionDocuments)
    func gatedFeedRunsNoEngine(_ kind: Endpoint, _ document: DoorDocument) async throws {
        let endpoint = try await kind.make()
        let gate = try #require(try await Self.gateResponse(of: document, at: endpoint))
        var runs = 0

        let stream = try await endpoint.gatedFeed(
            query: document.query, variables: [:], operationName: document.operationName, viewer: .testClient,
            nameHints: [:], gateSchema: GraphQLGateSchema(endpoint: endpoint)
        ) {
            runs += 1
            return .single("")
        }
        let responses = try await stream.reduce(into: [String]()) { responses, response in responses.append(response) }

        #expect(runs == 0 && responses == [gate])
    }

    @Test("gatedRun runs the engine one time for a document that the gate lets run", arguments: Endpoint.allCases)
    func gatedRunRunsTheEngineOfAnAllowedDocument(_ kind: Endpoint) async throws {
        let endpoint = try await kind.make()
        var runs = 0

        _ = try await endpoint.gatedRun(
            query: Self.allowedQuery.query, variables: [:], operationName: nil, viewer: .testClient, nameHints: [:],
            gateSchema: GraphQLGateSchema(endpoint: endpoint)
        ) {
            runs += 1
            return ""
        }

        #expect(runs == 1)
    }

    @Test(
        "gatedFeed runs the engine one time for a document that the gate lets run, and gives its stream",
        arguments: Endpoint.allCases)
    func gatedFeedRunsTheEngineOfAnAllowedDocument(_ kind: Endpoint) async throws {
        let endpoint = try await kind.make()
        let engineResponse = "engine"
        var runs = 0

        let stream = try await endpoint.gatedFeed(
            query: Self.allowedQuery.query, variables: [:], operationName: nil, viewer: .testClient, nameHints: [:],
            gateSchema: GraphQLGateSchema(endpoint: endpoint)
        ) {
            runs += 1
            return .single(engineResponse)
        }
        let responses = try await stream.reduce(into: [String]()) { responses, response in responses.append(response) }

        #expect(runs == 1 && responses == [engineResponse])
    }

    // MARK: - A schema that did not build

    /// The fault of a schema build that failed.
    private struct SchemaBuildFault: Error {}

    @Test("the gate schema of an endpoint whose schema did not build refuses each call with GATE_CANNOT_CHECK")
    func aSchemaThatDidNotBuildCannotBeChecked() async {
        let failed = Result<Schema<EnvironmentGraphResolver, EnvironmentGraphContext>, any Error>.failure(
            SchemaBuildFault())

        let denial = await GraphQLGate.check(
            query: "{ now }", variables: [:], operationName: nil, endpoint: EnvironmentGraph(),
            schema: .package(named: EnvironmentGraph.endpointName, built: failed), viewer: .testClient, checks: [],
            isChildRun: false, refusesUnknownCaller: true, nameHints: [:])

        #expect(denial?.code == GraphQLFieldDenial.cannotCheckCode)
    }
}
