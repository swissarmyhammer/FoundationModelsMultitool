// `MCPSecretValueViewerTrustTests` — only a viewer of the user's own device
// gives the secret value of an MCP server (the coordinator's decision after
// the user's D100 (d)).
//
// A viewer with the trust `.external` is a client that is not a device of the
// user. Each door with a viewer refuses its secret value with
// `SECRET_VALUE_REFUSED`, the same as the call of a model: the value goes to no
// Keychain item, no stored server, no answer, no notice for the person and no
// log record. A viewer with the trust `.userDevice` keeps the two inputs. The
// doors with a viewer are `execute` and `subscribe` of the `mcpServers`
// endpoint and of the composed endpoint. The resolvers of `addMCPServer` and
// `updateMCPServer` apply the same rule.
//
// The fixtures are those of `MCPSecretValueRefusalTests`. Each case uses its
// own registry. No case reads a clock or waits for a time.

import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the trust of the viewer that gives a secret value of an MCP server.
@Suite("MCPSecretValueViewerTrustTests")
struct MCPSecretValueViewerTrustTests {

    // MARK: - Fixtures

    /// The fixtures of the refusal of a secret value.
    typealias Fixtures = MCPSecretValueRefusalTests

    /// A client that is not a device of the user.
    static let externalViewer = GraphQLViewer(clientId: "client-external", trust: .external)

    /// A device of the user, for example the Mac app.
    static let userDeviceViewer = GraphQLViewer(clientId: "client-device", trust: .userDevice)

    /// A door that takes a viewer.
    enum ViewerDoor: CaseIterable, CustomTestStringConvertible {
        /// `execute` of the `mcpServers` endpoint.
        case endpointExecute

        /// `execute` of the composed endpoint, with the group `mcpServers`.
        case composedExecute

        /// `subscribe` of the `mcpServers` endpoint.
        case endpointSubscribe

        /// `subscribe` of the composed endpoint, with the group `mcpServers`.
        case composedSubscribe

        /// `execute` of the composed endpoint, with the schema-only group `mcpServers` bound to the endpoint of the
        /// registry.
        case schemaOnlyExecute

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .endpointExecute: "execute of the mcpServers endpoint"
            case .composedExecute: "execute of the composed endpoint"
            case .endpointSubscribe: "subscribe of the mcpServers endpoint"
            case .composedSubscribe: "subscribe of the composed endpoint"
            case .schemaOnlyExecute: "execute of the composed endpoint with the schema-only group"
            }
        }

        /// The doors that run a mutation.
        static let mutationDoors: [ViewerDoor] = [.endpointExecute, .composedExecute, .schemaOnlyExecute]

        /// Runs a change through this door with a viewer.
        ///
        /// - Parameters:
        ///   - change: The change.
        ///   - setup: The registry and the tools.
        ///   - viewer: The viewer of the call.
        /// - Returns: The text of the answer: the first response of a subscription.
        /// - Throws: What the door throws.
        func run(
            _ change: Fixtures.Change, on setup: Fixtures.Setup, viewer: GraphQLViewer
        ) async throws -> String {
            switch self {
            case .endpointExecute:
                try await setup.graph.execute(
                    query: change.endpointDocument, variables: change.variables, operationName: nil, viewer: viewer)
            case .composedExecute:
                try await setup.composed().execute(
                    query: change.composedDocument, variables: change.variables, operationName: nil, viewer: viewer)
            case .endpointSubscribe:
                try await Self.firstResponse(
                    of: try await setup.graph.subscribe(
                        query: change.endpointDocument, variables: change.variables, operationName: nil,
                        viewer: viewer))
            case .composedSubscribe:
                try await Self.firstResponse(
                    of: try await setup.composed().subscribe(
                        query: change.composedDocument, variables: change.variables, operationName: nil,
                        viewer: viewer))
            case .schemaOnlyExecute:
                try await Self.schemaOnlyEndpoint(of: setup).execute(
                    query: change.composedDocument, variables: change.variables, operationName: nil, viewer: viewer)
            }
        }

        /// The composed endpoint with the schema-only group `mcpServers`, bound to the endpoint of the registry of a
        /// setup.
        ///
        /// - Parameter setup: The registry and the tools.
        /// - Returns: The endpoint.
        /// - Throws: An error of the group or of the composition.
        private static func schemaOnlyEndpoint(of setup: Fixtures.Setup) throws -> ComposedGraphQLEndpoint {
            let graph = setup.graph
            return try ComposedGraphQLEndpoint(
                groups: [try MCPServersGraph.schemaOnlyGroup().with(endpoint: { _ in graph })],
                gate: .rootRunWithNoHostRule)
        }

        /// The first response of a stream, or an empty text when the stream ends with no response.
        ///
        /// - Parameter stream: The stream.
        /// - Returns: The first response.
        /// - Throws: The error of the stream.
        private static func firstResponse(of stream: AsyncThrowingStream<String, Error>) async throws -> String {
            for try await response in stream {
                return response
            }
            return ""
        }
    }

    /// One call of an external viewer: a door and a change with a secret value.
    typealias ViewerCall = (door: ViewerDoor, change: Fixtures.Change)

    /// Each door with a viewer with each change with a secret value.
    static let externalCalls: [ViewerCall] = ViewerDoor.allCases.flatMap { door in
        Fixtures.secretChanges.map { change in (door, change) }
    }

    /// Runs one call of the external viewer.
    ///
    /// - Parameter call: The door and the change.
    /// - Returns: What the call left behind.
    /// - Throws: An error of the setup or of the door.
    static func outcome(of call: ViewerCall) async throws -> Fixtures.Outcome {
        try await Fixtures.outcome { setup in
            try await call.door.run(call.change, on: setup, viewer: externalViewer)
        }
    }

    /// The context of a resolver call of the `mcpServers` endpoint with a viewer.
    ///
    /// - Parameter viewer: The viewer.
    /// - Returns: The context.
    /// - Throws: An error of the setup.
    static func resolverContext(of viewer: GraphQLViewer) throws -> MCPServersGraphContext {
        MCPServersGraphContext(registry: try Fixtures.Setup().registry, log: IDChangeLog(), viewer: viewer)
    }

    /// A secret header value of a resolver call.
    static let resolverSecrets: [MCPSecretKey: String] = [.header(Fixtures.headerName): Fixtures.token]

    // MARK: - An external viewer

    @Test("an external viewer's secret value gets SECRET_VALUE_REFUSED at each door", arguments: externalCalls)
    func anExternalSecretValueIsRefused(_ call: ViewerCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(outcome.answer.contains(Fixtures.refusalCode), "answer: \(outcome.answer)")
    }

    @Test("an external viewer's secret value writes no server and no Keychain item", arguments: externalCalls)
    func anExternalSecretValueWritesNothing(_ call: ViewerCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(outcome.servers == [Fixtures.github] && outcome.keychain.isEmpty, "answer: \(outcome.answer)")
    }

    @Test("the answer to an external viewer does not hold its secret value", arguments: externalCalls)
    func theExternalAnswerDoesNotHoldTheValue(_ call: ViewerCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(!outcome.answer.contains(Fixtures.token), "answer: \(outcome.answer)")
    }

    @Test("no notice for the person holds an external viewer's secret value", arguments: externalCalls)
    func noNoticeHoldsTheExternalValue(_ call: ViewerCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(!outcome.notices.map(\.text).joined().contains(Fixtures.token))
    }

    @Test("no log record, span or metric holds an external viewer's secret value", arguments: externalCalls)
    func noLogHoldsTheExternalValue(_ call: ViewerCall) async throws {
        let outcome = try await Self.outcome(of: call)

        #expect(outcome.leaks.isEmpty, "\(outcome.leaks)")
    }

    @Test("the resolver refuses the secret value of an external viewer")
    func theResolverRefusesAnExternalViewer() throws {
        let context = try Self.resolverContext(of: Self.externalViewer)

        #expect(throws: MCPServersRefusal.self) {
            try context.refuseSecretValuesOfAnUntrustedCall(Self.resolverSecrets)
        }
    }

    // MARK: - The root search

    /// A root `search` call of the composed endpoint with a secret value: in a directive argument of the document,
    /// or in an extra variable.
    enum RootSearchCall: CaseIterable, CustomTestStringConvertible {
        /// A secret value in a directive argument of the root field `search`.
        case directive

        /// A secret value in an extra variable of the call.
        case variables

        /// The name of the case in the test report.
        var testDescription: String {
            switch self {
            case .directive: "a secret value in a directive of the root search"
            case .variables: "a secret value in a variable of the root search"
            }
        }

        /// The document.
        var document: String {
            let secret = "[{name: \"\(Fixtures.headerName)\", value: \"\(Fixtures.token)\"}]"
            return switch self {
            case .directive:
                "{ search(query: \"github\") @include(if: {headerSecrets: \(secret)}) { sections { noun } } }"
            case .variables:
                "query($q: String!) { search(query: $q) { sections { noun } } }"
            }
        }

        /// The variables.
        var variables: [String: Map] {
            switch self {
            case .directive:
                [:]
            case .variables:
                [
                    "q": "github",
                    "extra": [
                        "headerSecrets": [["name": .string(Fixtures.headerName), "value": .string(Fixtures.token)]]
                    ],
                ]
            }
        }
    }

    @Test(
        "a secret value in a root search call of a model or an external viewer gets SECRET_VALUE_REFUSED",
        arguments: RootSearchCall.allCases, [nil, externalViewer] as [GraphQLViewer?])
    func aSecretValueInARootSearchIsRefused(_ call: RootSearchCall, _ viewer: GraphQLViewer?) async throws {
        let setup = try Fixtures.Setup()

        let answer = try await KeepingNoticeSink.withSession { _ in
            try await setup.composed().execute(
                query: call.document, variables: call.variables, operationName: nil, viewer: viewer)
        }

        #expect(answer.contains(Fixtures.refusalCode) && !answer.contains(Fixtures.token), "answer: \(answer)")
    }

    @Test("redact removes a secret value of a root search call", arguments: RootSearchCall.allCases)
    func redactRemovesASecretValueOfARootSearch(_ call: RootSearchCall) {
        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: call.document, variables: call.variables))

        #expect(
            !redacted.query.contains(Fixtures.token) && !"\(redacted.variables)".contains(Fixtures.token),
            "redacted: \(redacted.query) \(redacted.variables)")
    }

    @Test("a root search call of a user-device viewer with no secret value runs")
    func aRootSearchOfAUserDeviceRuns() async throws {
        let setup = try Fixtures.Setup()

        let answer = try await KeepingNoticeSink.withSession { _ in
            try await setup.composed().execute(
                query: "{ search(query: \"github\") { sections { noun } } }", variables: [:], operationName: nil,
                viewer: Self.userDeviceViewer)
        }

        #expect(!answer.contains("\"errors\""), "answer: \(answer)")
    }

    // MARK: - A device of the user

    @Test(
        "a user-device viewer's secret value goes to the Keychain at each door that runs a mutation",
        arguments: ViewerDoor.mutationDoors, Fixtures.personChanges)
    func aUserDeviceSecretValueGoesToTheKeychain(_ door: ViewerDoor, _ change: Fixtures.Change) async throws {
        let setup = try Fixtures.Setup()

        let answer = try await door.run(change, on: setup, viewer: Self.userDeviceViewer)

        #expect(setup.keychain.values.contains(Fixtures.token), "answer: \(answer)")
    }

    @Test(
        "each path of a secret value sends the value of a user-device viewer to the Keychain",
        arguments: SecretArgumentPaths.paths)
    func eachPathSendsItsValueToTheKeychain(_ path: SecretArgumentPath) async throws {
        let setup = try Fixtures.Setup()

        let answer = try await setup.graph.execute(
            query: Self.document(giving: path), variables: [:], operationName: nil, viewer: Self.userDeviceViewer)

        #expect(setup.keychain.values.contains(Fixtures.token), "answer: \(answer)")
    }

    /// A mutation of the `mcpServers` endpoint that gives a secret value at a path: an add of a new server, or an
    /// update of ``MCPSecretValueRefusalTests/github``, with the transport of the input field of the path.
    ///
    /// - Parameter path: The path.
    /// - Returns: The document.
    static func document(giving path: SecretArgumentPath) -> String {
        let id = path.mutation == MCPServersGraph.addServerMutation ? Fixtures.remoteName : Fixtures.github.name
        let transport =
            path.inputField == MCPServersGraph.headerSecretsField
            ? "url: \"\(Fixtures.remoteURL)\"" : "command: \"/usr/local/bin/plain-mcp\""
        let secret = "[{name: \"\(Fixtures.headerName)\", value: \"\(Fixtures.token)\"}]"
        return "mutation { \(path.mutation)(\(path.argument): {id: \"\(id)\", \(transport), "
            + "\(path.inputField): \(secret)}) { name } }"
    }

    @Test("the resolver takes the secret value of a user-device viewer")
    func theResolverTakesAUserDeviceViewer() throws {
        let context = try Self.resolverContext(of: Self.userDeviceViewer)

        #expect(throws: Never.self) { try context.refuseSecretValuesOfAnUntrustedCall(Self.resolverSecrets) }
    }
}
