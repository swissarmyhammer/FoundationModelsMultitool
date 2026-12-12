import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the scope check of a run on the composed schema (M3b of the unified namespace): the scope of each
/// group is checked before any group runs. When a group is refused, no group runs.
@Suite("ComposedGraphQLScopeTests")
struct ComposedGraphQLScopeTests {
    /// The decoded response of a run.
    struct Response: Decodable {
        /// The `data` of the response.
        let data: Map?

        /// The `errors` of the response, each as a map.
        let errors: [Map]?

        /// The `extensions` of the response, or `nil` when it has none.
        let extensions: Map?

        /// The `extensions.code` of the first error, or `nil` when the response has no error.
        var firstCode: String? {
            errors?.first?.dictionary?["extensions"]?.dictionary?["code"]?.string
        }

        /// The `extensions.correction` of the first error, or `nil` when the response has no error or the error has
        /// no correction.
        var firstCorrection: String? {
            errors?.first?.dictionary?["extensions"]?.dictionary?["correction"]?.string
        }

        /// The `message` of the first error, or `nil` when the response has no error.
        var firstMessage: String? {
            errors?.first?.dictionary?["message"]?.string
        }

        /// The message of each error, then each key of its `extensions` with its text value, sorted by key.
        var errorTexts: [[String]] {
            (errors ?? []).map { error in
                let extensions = error.dictionary?["extensions"]?.dictionary ?? [:]
                return [error.dictionary?["message"]?.string ?? ""]
                    + extensions.keys.sorted().map { key in "\(key)=\(extensions[key]?.string ?? "")" }
            }
        }
    }

    /// The session of the calls that have one.
    static let session = "s1"

    /// A device of the user: a viewer that is a person.
    static let person = GraphQLViewer(clientId: "device")

    /// The probe of the case.
    let probe = CompositionProbe()

    // MARK: - Helpers

    /// Composes the `notes` and `tags` groups over ``probe``.
    ///
    /// - Parameter notesScope: The scope of the `notes` group.
    /// - Returns: The composed schema.
    /// - Throws: When a package schema or the composition fails.
    private func composed(notesScope: GraphQLEndpointScope = .server) throws -> ComposedGraphQLSchema {
        var notes = try CompositionGroups.notes(probe: probe)
        notes.scope = notesScope
        return try ComposedGraphQLSchema(groups: [notes, CompositionGroups.tags(probe: probe)])
    }

    /// Runs a document on the composed schema, and gives the decoded response.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - session: The session of the call.
    ///   - gate: The gate of the call.
    ///   - notesScope: The scope of the `notes` group.
    /// - Returns: The response.
    /// - Throws: A fault of the run, or a response that does not decode.
    private func run(
        _ query: String, session: String? = nil, gate: ComposedGraphQLGate = .rootRunWithNoHostRule,
        notesScope: GraphQLEndpointScope = .server
    ) async throws -> Response {
        let json = try await asRootModel {
            try await composed(notesScope: notesScope).execute(
                query: query, viewer: nil, session: session, gate: gate, formattedWith: .sortedKeys)
        }
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// Starts a subscription on the composed schema, and gives its first response, decoded.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - session: The session of the call.
    ///   - gate: The gate of the call.
    ///   - notesScope: The scope of the `notes` group.
    /// - Returns: The first response.
    /// - Throws: A fault of the run, a stream with no response, or a response that does not decode.
    private func firstEvent(
        of query: String, session: String? = nil, gate: ComposedGraphQLGate = .rootRunWithNoHostRule,
        notesScope: GraphQLEndpointScope = .server
    ) async throws -> Response {
        let stream = try await composed(notesScope: notesScope).subscribe(
            query: query, viewer: nil, session: session, gate: gate, formattedWith: .sortedKeys)
        var iterator = stream.makeAsyncIterator()
        let json = try #require(try await iterator.next())
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// The subscription to the standard feed of the `notes` group.
    private static let notesFeed = "subscription { notesChanged { cursor } }"

    // MARK: - The scope of each group

    @Test("a group that the session does not have gives UNKNOWN_GROUP")
    func groupThatTheSessionDoesNotHaveGivesUnknownGroup() async throws {
        let response = try await run(
            "{ notes { cursor } }", session: Self.session,
            gate: .rootRun(sessionGroups: ["tags"]))

        #expect(response.firstCode == ComposedGraphQLRefusal.unknownGroupCode)
    }

    @Test("UNKNOWN_GROUP names the group and the groups of the session")
    func unknownGroupNamesTheGroupAndTheSessionGroups() async throws {
        let response = try await run(
            "{ notes { cursor } }", session: Self.session,
            gate: .rootRun(sessionGroups: ["tags"]))

        #expect(
            response.firstMessage
                == ComposedGraphQLRefusal.unknownGroup(group: "notes", sessionGroups: ["tags"]).message)
    }

    @Test("a group that the session does not have runs no group of the document")
    func unknownGroupRunsNoGroup() async throws {
        _ = try await run(
            "{ tags { list { name } } notes { cursor } }", session: Self.session,
            gate: .rootRun(sessionGroups: ["tags"]))

        #expect(probe.current.runs.isEmpty)
    }

    @Test("a session folder group with no session gives SESSION_REQUIRED")
    func sessionFolderGroupWithNoSessionGivesSessionRequired() async throws {
        let response = try await run("{ notes { cursor } }", notesScope: .sessionFolder)

        #expect(response.firstCode == ComposedGraphQLRefusal.sessionRequiredCode)
    }

    @Test("SESSION_REQUIRED names the group path")
    func sessionRequiredNamesTheGroupPath() async throws {
        let response = try await run("{ notes { cursor } }", notesScope: .sessionFolder)

        #expect(response.firstMessage == ComposedGraphQLRefusal.sessionRequired(groupPath: "query.notes").message)
    }

    @Test("a server group with no session runs")
    func serverGroupWithNoSessionRuns() async throws {
        let response = try await run("{ notes { cursor } }")

        #expect(response.data == ["notes": ["cursor": "2"]])
    }

    // MARK: - Feeds

    @Test("a feed of a group that the session does not have gives UNKNOWN_GROUP")
    func feedOfAnUnknownGroupGivesUnknownGroup() async throws {
        let response = try await firstEvent(
            of: Self.notesFeed, session: Self.session,
            gate: .rootRun(sessionGroups: ["tags"]))

        #expect(response.firstCode == ComposedGraphQLRefusal.unknownGroupCode)
    }

    @Test("a feed of a session folder group with no session gives SESSION_REQUIRED with the path of the feed")
    func feedOfASessionFolderGroupWithNoSessionGivesSessionRequired() async throws {
        let response = try await firstEvent(of: Self.notesFeed, notesScope: .sessionFolder)

        #expect(
            response.firstMessage
                == ComposedGraphQLRefusal.sessionRequired(groupPath: "subscription.notesChanged").message)
    }
}
