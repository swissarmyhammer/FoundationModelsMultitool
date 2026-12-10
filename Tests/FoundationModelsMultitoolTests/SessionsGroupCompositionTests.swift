// `SessionsGroupCompositionTests` — the group `sessions` in the one composed
// GraphQL endpoint `sah` (Extras `docs/SHARED-SURFACES.md`, "The unified
// namespace", part 5; card 01M9B5X1D5DZMNG7END1EZ7EQN): a host that mounts the
// `sessions` tool gets the group, a document of the group runs on the
// endpoint of the directory, a near-miss name is refused with a correction
// (Extras SHARED-SURFACES, "GraphQL is strict"), and the gate reads the
// content marks of the group. `ComposedGraphQLReleaseTests` shows that the
// end of a composed endpoint releases the endpoint of the group.
//
// Each case uses its own `InMemorySessionDirectory`. No case reads a clock or
// waits for a time.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

@Suite("SessionsGroupCompositionTests", .ownsTemporaryDirectories)
struct SessionsGroupCompositionTests {
    /// The decoded response of a call.
    typealias Response = ComposedGraphQLPrePassTests.Response

    /// The session of the calls through a gate.
    private static let session = "s1"

    /// The new title of the update case.
    private static let title = "Parser review"

    /// The noun of the `sessions` tool in a registry.
    private static let toolNoun = SessionsGraph.endpointName

    /// The first message of the add case.
    private static let firstMessage = "Review the parser."

    /// The client of the add case: a client starts a root session.
    private static let clientViewer = GraphQLViewer(clientId: "client-test")

    /// A directory with one session and a launcher, and its endpoint.
    private struct Setup {
        /// The directory, whose launcher knows the default agent.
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

        /// The endpoint `sah` over the group of the endpoint of ``directory``.
        ///
        /// - Returns: The endpoint.
        /// - Throws: An error of the build of the endpoint.
        func composed() throws -> ComposedGraphQLEndpoint {
            try ComposedGraphQLEndpoint(
                groups: [SessionsGraph.endpoint(of: directory).catalogGroup], gate: .rootRunWithNoHostRule)
        }
    }

    // MARK: - Helpers

    /// Runs one document on an endpoint for ``session``, through a gate that
    /// denies each field that runs `read session`.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - endpoint: The endpoint.
    /// - Returns: The response.
    /// - Throws: A fault of the run, or a response that does not decode.
    private static func runDenyingReadSession(_ query: String, on endpoint: ComposedGraphQLEndpoint) async throws
        -> Response
    {
        let check = ComposedGraphQLPrePassTests.RecordingCheck(
            denial: ComposedGraphQLPrePassTests.denial, deniedOp: ReadSession.opString)
        return try await ComposedGraphQLReleaseTests.run(
            query,
            on: endpoint.with(
                session: session,
                gate: ComposedGraphQLGate(checks: [check], isChildRun: false, sessionGroups: nil, folderCheck: nil)))
    }

    /// The value of the field `sessions` of the `data` of a response.
    ///
    /// - Parameter response: The response.
    /// - Returns: The value, or `nil` when the response has none.
    private static func group(of response: Response) -> Map? {
        response.data?.dictionary?[toolNoun]
    }

    // MARK: - The mount

    @Test("a host that mounts the sessions tool gets the group sessions")
    func theMountGivesTheGroup() throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())
        let registry = try MultiTool.Builder(mode: .open).withOperationTool(noun: Self.toolNoun, tool: tool)
            .buildRegistry()

        #expect(registry.graphQLGroups.map(\.name) == [SessionsGraph.endpointName])
    }

    @Test("the group is a field of the root Query of the endpoint sah")
    func theGroupComposesIntoSah() throws {
        let composed = try Setup().composed()
        let query = try buildSchema(source: composed.schema).queryType

        #expect(try query?.fields()[SessionsGraph.endpointName] != nil)
    }

    // MARK: - The runs

    @Test("sessions { list } gives the sessions of the directory")
    func listGivesTheSessions() async throws {
        let setup = Setup()

        let response = try await ComposedGraphQLReleaseTests.run(
            "{ sessions { list { items { id } } } }", on: try setup.composed())
        let items = Self.group(of: response)?.dictionary?["list"]?.dictionary?["items"]?.array

        #expect(items?.compactMap { item in item.dictionary?["id"]?.string } == [setup.id])
    }

    @Test("sessions { update } changes the title of a session")
    func updateChangesTheTitle() async throws {
        let setup = Setup()

        let response = try await ComposedGraphQLReleaseTests.run(
            #"mutation { sessions { update(input: {id: "\#(setup.id)", title: "\#(Self.title)"}) { title } } }"#,
            on: try setup.composed())

        #expect(Self.group(of: response)?.dictionary?["update"]?.dictionary?["title"]?.string == Self.title)
    }

    @Test("sessions { add } starts a session")
    func addStartsASession() async throws {
        let response = try await ComposedGraphQLReleaseTests.run(
            #"mutation { sessions { add(input: {message: "\#(Self.firstMessage)"}) { id } } }"#,
            on: try Setup().composed(), viewer: Self.clientViewer)

        #expect(Self.group(of: response)?.dictionary?["add"]?.dictionary?["id"]?.string != nil)
    }

    @Test("sessions { start }, the old name of add, gets the ordinary unknown-field answer")
    func startIsNotAField() async throws {
        let response = try await ComposedGraphQLReleaseTests.run(
            #"mutation { sessions { start(input: {message: "\#(Self.firstMessage)"}) { id } } }"#,
            on: try Setup().composed(), viewer: Self.clientViewer)

        #expect(response.firstCode == GraphQLReply.validationFailedCode)
    }

    // MARK: - The strict names

    @Test("sessions { delete } is refused with GRAPHQL_VALIDATION_FAILED")
    func deleteIsRefused() async throws {
        let setup = Setup()

        let response = try await ComposedGraphQLReleaseTests.run(
            #"mutation { sessions { delete(input: {id: "\#(setup.id)"}) { id } } }"#, on: try setup.composed())

        #expect(response.firstCode == GraphQLReply.validationFailedCode)
    }

    @Test("the correction of sessions { delete } names trash")
    func deleteCorrectionNamesTrash() async throws {
        let setup = Setup()

        let response = try await ComposedGraphQLReleaseTests.run(
            #"mutation { sessions { delete(input: {id: "\#(setup.id)"}) { id } } }"#, on: try setup.composed())

        let realNames = GraphQLReply.names(in: response.firstCorrection ?? "")

        #expect(realNames.contains(GraphQLCatalogGroup.Standard.trash), "names: \(realNames)")
    }

    @Test("sessions { delete } trashes no session")
    func deleteTrashesNothing() async throws {
        let setup = Setup()

        _ = try await ComposedGraphQLReleaseTests.run(
            #"mutation { sessions { delete(input: {id: "\#(setup.id)"}) { id } } }"#, on: try setup.composed())
        let summary = try #require(try await setup.directory.summary(of: setup.summary.id))

        #expect(summary.trashedAt == nil)
    }

    @Test("the correction of sessions { listSessions } names list among the fields of the group")
    func listSessionsCorrectionNamesList() async throws {
        let response = try await ComposedGraphQLReleaseTests.run(
            "{ sessions { listSessions { items { id } } } }", on: try Setup().composed())

        let realNames = GraphQLReply.names(in: response.firstCorrection ?? "")

        #expect(realNames.contains(GraphQLCatalogGroup.Standard.list), "names: \(realNames)")
    }

    @Test("sessions { trash }, the exact name, trashes the session")
    func trashRuns() async throws {
        let setup = Setup()

        let composed = try setup.composed()
        let response = try await SessionsToolFixtures.asCaller(in: setup.directory) { _ in
            try await ComposedGraphQLReleaseTests.run(
                #"mutation { sessions { trash(input: {id: "\#(setup.id)"}) { id } } }"#, on: composed)
        }

        #expect(
            Self.group(of: response)?.dictionary?["trash"]?.dictionary?["id"]?.string == setup.id,
            "errors: \(response.errors ?? [])")
    }

    @Test("a refused near-miss name gives no extensions.rewrites")
    func aRefusalHasNoRewrites() async throws {
        let setup = Setup()

        let response = try await ComposedGraphQLReleaseTests.run(
            #"mutation { sessions { delete(input: {id: "\#(setup.id)"}) { id } } }"#, on: try setup.composed())

        #expect(response.extensions?.dictionary?["rewrites"] == nil)
    }

    // MARK: - The gate

    @Test("the gate denies the messages of a session when a rule denies read session")
    func theGateDeniesTheMessages() async throws {
        let setup = Setup()

        let response = try await Self.runDenyingReadSession(
            #"{ sessions { show(id: "\#(setup.id)") { messages { messages { text } } } } }"#,
            on: try setup.composed())

        #expect(response.firstCode == ComposedGraphQLPrePassTests.ruleDeniedCode)
    }

    @Test("the gate lets the id of a session run when a rule denies read session")
    func theGateLetsTheIdRun() async throws {
        let setup = Setup()

        let response = try await Self.runDenyingReadSession(
            #"{ sessions { show(id: "\#(setup.id)") { id } } }"#, on: try setup.composed())

        #expect(Self.group(of: response)?.dictionary?["show"]?.dictionary?["id"]?.string == setup.id)
    }
}
