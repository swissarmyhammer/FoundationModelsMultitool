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
    ///
    /// They are the filters of the list. The contract wants the one query text
    /// there, and ^5aq3yh1 removes the `SessionFilter` object and these names.
    private static let oneSided = Set(
        listFilterNames.keys.filter { $0 != "agent" }.map { name in
            GraphQLCatalogOneSidedName(name, onlyIn: .tool, reason: "SessionFilter has it until ^5aq3yh1")
        } + [
            GraphQLCatalogOneSidedName("filter", onlyIn: .endpoint, reason: "SessionFilter goes away with ^5aq3yh1"),
            GraphQLCatalogOneSidedName(cursorName, onlyIn: .tool, reason: "the pages of the endpoint are sessionPage"),
        ])

    /// The parameter of `list sessions` that names a page, and not a filter.
    private static let cursorName = "cursor"

    /// Each filter of `list sessions`, with its name in the `SessionFilter`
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
            "updateSession", "tagSession", "untagSession", "forkSession", "addShare", "updateShare",
            "removeShare",
        ].map { GraphQLCatalogOwnAccess($0, reason: "an external client changes the sessions that it owns") }
            + ["removeSession"].map {
                GraphQLCatalogOwnAccess($0, reason: "an external client archives the sessions that it can see")
            }
            + ["sendMessage", "replyMessage"].map {
                GraphQLCatalogOwnAccess($0, reason: "an external client sends to the sessions that it owns")
            })

    /// The one problem that stays until the list takes the query text
    /// (^5aq3yh1).
    ///
    /// The contract says that no noun has a filter of its own: the `filter` of a
    /// list is the one query text. Our endpoint still has a `SessionFilter`
    /// object, which is the exception. A one-sided name is for each operation of
    /// the noun, and `addSession` has `agent` too, so `agent` is here and not in
    /// ``oneSided``. ``theFilterHasEachParameter()`` compares the object with the
    /// parameters of the tool until it goes away.
    private static let filterObjectProblem =
        "The parameter agent of list sessions has no argument of the same name in Query.sessions."

    /// The problems of the page check of Extras dec6769 that stay until
    /// `Query.sessions` gives a `SessionPage` with `first` and `after` (card
    /// 01M98A8HVE0Z6WPPV6E1FF5WEC, X9 of 01M98APTVSZE603RZFE4RAPJZJ). The
    /// change breaks TestudoApp, which reads `sessions` and `sessionPage`. Only
    /// these exact texts are known: each other problem fails the test, and the
    /// known issue fails when the page comes.
    private static let pageProblems: Set = [
        "The field Query.sessions has no argument first.",
        "The field Query.sessions has no argument after.",
        "The field Query.sessions does not give a non-null SessionPage.",
        "The parameter limit of list sessions has no alias first.",
        "The argument after of Query.sessions has no alias cursor.",
        "The argument first of Query.sessions has no alias limit.",
    ]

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

        #expect(problems.filter { $0 != Self.filterObjectProblem && !Self.pageProblems.contains($0) } == [])
        withKnownIssue("Query.sessions gives no page yet: card 01M98A8HVE0Z6WPPV6E1FF5WEC") {
            #expect(problems.filter(Self.pageProblems.contains) == [])
        }
    }

    /// `read inbox` is a name that the catalog contract does not have (rule
    /// 5: a message is a noun, and there is no `read inbox`). It stays until
    /// `edit message` can mark some messages read: card
    /// 01M98NHYXFFSG17Z78911DP6EW, which waits for the `markRead(_:of:)` of the
    /// Router and Extras (decision of the coordinator, 2026-12-07, option A).
    @Test("read inbox is a stated name outside the contract, until edit message comes")
    func readInboxIsAStatedName() throws {
        let opStrings = try SessionsTool(directory: InMemorySessionDirectory()).operationDescriptors.map(\.opString)

        withKnownIssue("read inbox stays until card 01M98NHYXFFSG17Z78911DP6EW") {
            #expect(!opStrings.contains("read inbox"))
        }
    }

    @Test("the filter of the endpoint has each filter of list sessions, and no more")
    func theFilterHasEachParameter() throws {
        let directory = InMemorySessionDirectory()
        let list = try #require(
            SessionsTool(directory: directory).operationDescriptors.first { $0.opString == ListSessions.opString })
        let schema = try buildSchema(source: SessionsGraph.endpoint(of: directory).schema)
        let filter = try #require(schema.getType(name: "SessionFilter") as? GraphQLInputObjectType)

        #expect(Set(list.parameters.map(\.name)) == Set(Self.listFilterNames.keys).union([Self.cursorName]))
        #expect(try Set(filter.fields().keys) == Set(Self.listFilterNames.values))
    }
}
