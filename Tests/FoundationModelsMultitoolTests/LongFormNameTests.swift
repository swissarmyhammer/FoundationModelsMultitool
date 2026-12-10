// `LongFormNameTests` — another spelling of a name is not an alias (the
// coordinator, 2026-12-08; Extras SHARED-SURFACES part 4, rule 5).
//
// The long form of a field of a group (`pinNote` for `pin`) and the long form
// of a verb of `tools.sessions` (`tools.sessions.listSessions` for
// `tools.sessions.list`) get the ordinary unknown-name answer. A verb synonym
// of the noun table stays a name of its verb.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("LongFormNameTests")
struct LongFormNameTests {
    /// The decoded response of a run.
    typealias Response = ComposedGraphQLPrePassTests.Response

    /// The probe of the case.
    let probe = CompositionProbe()

    /// The mutation that writes the long form of the declared extra field `pin`.
    static let longFormMutation = #"mutation { notes { pinNote(input: {id: "n1"}) { id } } }"#

    /// The mutation that writes the declared extra field `pin`.
    static let shortFormMutation = #"mutation { notes { pin(input: {id: "n1"}) { id } } }"#

    /// Runs a document on the composed schema of the `notes` group that declares `pin` with its verb and its noun,
    /// as the root model (``asRootModel(viewer:_:)``).
    ///
    /// - Parameter query: The document.
    /// - Returns: The decoded response.
    /// - Throws: A fault of the composition or of the run.
    private func response(_ query: String) async throws -> Response {
        let composed = try ComposedGraphQLSchema(groups: [CompositionGroups.notes(probe: probe, declaresPin: true)])
        let text = try await asRootModel {
            try await composed.execute(query: query, viewer: nil, session: nil, gate: .rootRunWithNoHostRule)
        }
        return try JSONDecoder().decode(Response.self, from: Data(text.utf8))
    }

    // MARK: - A field of a group

    @Test("the long form of a declared extra field gives GRAPHQL_VALIDATION_FAILED")
    func longFormOfAGroupFieldIsUnknown() async throws {
        let response = try await response(Self.longFormMutation)

        #expect(response.firstCode == GraphQLToolkitError.graphQLValidationFailed(detail: "").code)
    }

    @Test("the error of the long form of a declared extra field names the near field")
    func longFormOfAGroupFieldNamesTheNearField() async throws {
        let response = try await response(Self.longFormMutation)

        #expect(
            response.firstCorrection?.contains(#"Did you mean "\#(CompositionGroups.pinField)""#) == true,
            "correction was: \(response.firstCorrection ?? "none")")
    }

    @Test("the short name of a declared extra field runs its package field")
    func shortNameOfAGroupFieldRuns() async throws {
        _ = try await response(Self.shortFormMutation)

        #expect(
            probe.current.runs.map(\.document)
                == [#"mutation { pin: pinNote(input: { id: "n1" }) { id } }"#])
    }

    // MARK: - A verb of tools.sessions

    /// Runs a snippet with the `sessions` tool mounted over an empty directory.
    ///
    /// - Parameter code: The snippet.
    /// - Returns: The output of `runCode`.
    /// - Throws: A fault of the tool or of the mount.
    private static func runSessions(_ code: String) async throws -> String {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())
        let multiTool = MultiTool(registry: try MultiTool.Builder(mode: .open).withSessions(tool).buildRegistry())
        return try await multiTool.call(arguments: RunCodeArguments(code: code))
    }

    @Test(
        "the long form of a verb of tools.sessions is an unknown name",
        arguments: ["listSessions", "showSession", "tagSession", "forkSession", "searchSessions"])
    func longFormOfASessionsVerbIsUnknown(_ name: String) async throws {
        let output = try await Self.runSessions("return await tools.sessions.\(name)({});")

        #expect(output.contains(UnknownToolHint.missingPathPhrase), "output was: \(output)")
    }

    @Test(
        "a verb synonym of the session table calls its verb in tools.sessions",
        arguments: ["allSessions", "checkSession", "findSessions"])
    func verbSynonymOfASessionsVerbIsCalled(_ name: String) async throws {
        let output = try await Self.runSessions("return await tools.sessions.\(name)({});")

        #expect(!output.contains(UnknownToolHint.missingPathPhrase), "output was: \(output)")
    }
}
