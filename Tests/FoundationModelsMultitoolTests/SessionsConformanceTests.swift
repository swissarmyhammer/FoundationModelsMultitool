// `SessionsConformanceTests` — the `sessions` tool and the `sessions` GraphQL
// endpoint conform to the catalog contract of the noun `session` (TestudoApp
// D250).

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// The conformance test of the noun `session`.
@Suite("SessionsConformanceTests")
struct SessionsConformanceTests {
    /// The names that only the tool or only the endpoint has.
    private static let oneSided = Set(
        listFilterNames.keys.filter { $0 != "agent" }.map { name in
            GraphQLCatalogOneSidedName(name, onlyIn: .tool, reason: "the endpoint has it in the filter object")
        } + [
            GraphQLCatalogOneSidedName("filter", onlyIn: .endpoint, reason: "the tool has each filter as a parameter")
        ])

    /// Each parameter of `list sessions`, with its name in the `SessionFilter`
    /// of the endpoint.
    private static let listFilterNames = [
        "cwd": "cwd", "agent": "agentId", "tag": "tag", "kind": "kind", "state": "state", "parent": "parentId",
        "startedBy": "startedById", "includeRecorded": "includeRecorded", "limit": "limit",
    ]

    /// The mutations with their own access rule for an external client.
    ///
    /// The tests of the mutations (`SessionsGraphMutationTests` and
    /// `SessionsGraphShareTests`) prove the rules.
    private static let ownAccess = Set(
        [
            "updateSession", "tagSession", "untagSession", "renameSession", "pinSession", "unpinSession", "forkSession",
            "shareSession", "updateSessionShare", "stopSharingSession",
        ].map { GraphQLCatalogOwnAccess($0, reason: "an external client changes the sessions that it owns") }
            + ["removeSession", "archiveSession", "unarchiveSession"].map {
                GraphQLCatalogOwnAccess($0, reason: "an external client archives the sessions that it can see")
            }
            + ["sendMessage", "replyMessage"].map {
                GraphQLCatalogOwnAccess($0, reason: "an external client sends to the sessions that it owns")
            })

    /// The one problem that the check gives for a correct shape.
    ///
    /// The contract gives the filters of the list to `Query.sessions`, and the
    /// endpoint has them in its `filter` object. The check reads only the
    /// arguments, and a statement of a one-sided name is for each operation.
    /// `addSession` has an `agent` too, so `agent` cannot have a statement.
    /// ``theFilterHasEachParameter()`` compares the filter object.
    private static let filterObjectProblem =
        "The parameter agent of list sessions has no argument of the same name in Query.sessions."

    @Test("the tool and the endpoint conform to the catalog contract of the noun session")
    func theNounConforms() async throws {
        // The check sends each mutation of `ownAccess`, so this directory is
        // only for this test.
        let directory = SessionsToolFixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let problems = await GraphQLCatalogConformance.problems(
            tool: tool, endpoint: SessionsGraph.endpoint(of: directory), rules: SessionsGraph.rules,
            noun: SessionNames.session, columns: [], oneSided: Self.oneSided, hostMakesKey: true,
            ownAccess: Self.ownAccess)

        #expect(problems.filter { $0 != Self.filterObjectProblem } == [])
    }

    @Test("the filter of the endpoint has each parameter of list sessions, and no more")
    func theFilterHasEachParameter() throws {
        let directory = InMemorySessionDirectory()
        let list = try #require(
            SessionsTool(directory: directory).operationDescriptors.first { $0.opString == ListSessions.opString })
        let schema = try buildSchema(source: SessionsGraph.endpoint(of: directory).schema)
        let filter = try #require(schema.getType(name: "SessionFilter") as? GraphQLInputObjectType)

        #expect(Set(list.parameters.map(\.name)) == Set(Self.listFilterNames.keys))
        #expect(try Set(filter.fields().keys) == Set(Self.listFilterNames.values))
    }
}
