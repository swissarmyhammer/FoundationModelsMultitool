// `PackageDoorGateTests` — a denial of the gate is final at the door of a
// package endpoint (/tmp/sah-shared/direct-endpoint-gate.md, point 4; card
// 01M9EG7APNDA2ADK17W0DVABQS). The endpoints `mcpServers`, `snapshots`,
// `files` and `sessions` run the gate at their own door, for each caller, and
// give the response of the gate for each code that it gives. A denied document
// never goes on to the engine: its mutation applies nothing, and the response
// is the response of the gate, not an error of the engine.
//
// No case reads a clock or waits for a time.

import Foundation
import FoundationModelsExtras
import GraphQL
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
            viewer: denial.viewer, checks: [], refusesUnknownCaller: true, nameHints: [:]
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
}
