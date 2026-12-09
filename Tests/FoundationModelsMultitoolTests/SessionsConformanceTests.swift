// `SessionsConformanceTests` — the `sessions` tool and the `sessions` GraphQL
// endpoint conform to the catalog contract of the noun `session` (TestudoApp
// D250).

import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The conformance test of the noun `session`.
@Suite("SessionsConformanceTests")
struct SessionsConformanceTests {
    /// The names that only the tool or only the endpoint has.
    ///
    /// They are the flat filters of `list sessions` and the `filter` of
    /// `Query.sessions`. The contract wants the one query text in each, and
    /// ^5aq3yh1 removes the flat filters from the tool.
    private static let oneSided = Set(
        flatFilters.filter { $0 != "agent" }.map { name in
            GraphQLCatalogOneSidedName(name, onlyIn: .tool, reason: "list sessions has it until ^5aq3yh1")
        } + [
            GraphQLCatalogOneSidedName("filter", onlyIn: .endpoint, reason: "list sessions takes it with ^5aq3yh1")
        ])

    /// The flat filters of `list sessions`. `Query.sessions` has none of
    /// them: its `filter` is the one query text.
    private static let flatFilters = ["cwd", "agent", "tag", "kind", "state", "parent", "startedBy", "includeRecorded"]

    /// The one problem that stays until the tool takes the query text
    /// (^5aq3yh1).
    ///
    /// The contract says that no noun has a filter of its own: the `filter` of a
    /// list is the one query text. `list sessions` still has flat filters. A
    /// one-sided name is for each operation of the noun, and `addSession` has
    /// `agent` too, so `agent` is here and not in ``oneSided``.
    private static let filterObjectProblem =
        "The parameter agent of list sessions has no argument of the same name in Query.sessions."

    /// The problem of the filter check of Extras 67aeb60 (K2) that stays
    /// until `list sessions` takes the query text `filter` (card
    /// 01M974KAJK61GNCH94T5AQ3YH1). Only this exact text is known: each
    /// other problem fails the test, and the known issue fails when the
    /// filter comes.
    private static let filterProblems: Set = [
        "The operation list sessions has no parameter filter."
    ]

    /// The problem of the page check that stays on the tool side: `limit` of
    /// `list sessions` takes no alias `first`, because a call with no `op` and
    /// only `first` runs `list external sessions` (the inference cases of
    /// `SessionsAliasTests`). The tool page card 01M988B2M8R3ZCWRV2Z9W21DQJ
    /// decides it. Only this exact text is known.
    private static let toolPageProblems: Set = [
        "The parameter limit of list sessions has no alias first."
    ]

    @Test("the tool and the endpoint conform to the catalog contract of the noun session")
    func theNounConforms() async throws {
        let directory = SessionsToolFixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let problems = await GraphQLCatalogConformance.problems(
            tool: tool, endpoint: SessionsGraph.endpoint(of: directory), rules: SessionsGraph.rules,
            noun: SessionNames.session, columns: [.trash], oneSided: Self.oneSided, hostMakesKey: true)

        let known = Self.filterProblems.union(Self.toolPageProblems)
        #expect(problems.filter { $0 != Self.filterObjectProblem && !known.contains($0) } == [])
        withKnownIssue("list sessions: no filter yet, card 01M974KAJK61GNCH94T5AQ3YH1") {
            #expect(problems.filter(Self.filterProblems.contains) == [])
        }
        withKnownIssue("list sessions: limit takes no first, card 01M988B2M8R3ZCWRV2Z9W21DQJ") {
            #expect(problems.filter(Self.toolPageProblems.contains) == [])
        }
    }

    @Test("the group sessions and the tool conform to the group check, beside the old check")
    func theGroupConforms() async throws {
        let tool = try SessionsTool(directory: SessionsToolFixtures.directoryWithLauncher())
        let group = try #require(tool.graphQLGroups.first)

        let problems = await GraphQLCatalogGroupConformance.problems(
            group: group, tool: tool, noun: SessionNames.session, columns: SessionsGraph.catalogColumns,
            hostMakesKey: true)

        #expect(problems.filter { !Self.groupSearchProblems.contains($0) } == [])
        withKnownIssue("searchSessions has the old search arguments: card ^tkp74wr Part B") {
            #expect(problems.filter(Self.groupSearchProblems.contains) == [])
        }
    }

    /// The problems of the group check on the standard field `search` that
    /// stay until `searchSessions` takes the standard arguments and gives the
    /// standard page (^tkp74wr Part B, which waits for ACPAgent). An optional
    /// `filter` and a field `items` are additive, but the search files do not
    /// change before that card. The default 10 of `first` in place of 20 is a
    /// break. Only these exact texts are known.
    private static let groupSearchProblems: Set = [
        "The field search of the group sessions (Query.searchSessions) has no argument filter.",
        "The argument first of Query.searchSessions is not Int = 10.",
        "The field items of SessionSearchConnection is not a non-null list of non-null items.",
    ]

    /// `read inbox` is a name that the catalog contract does not have (rule
    /// 5: a message is a noun, and there is no `read inbox`). It stays: it is
    /// the one way of the tool to read and mark its inbox, because a mark of
    /// some messages is only the `updateMessage` mutation of the endpoint (the
    /// user, 2026-12-08). Card 01M98NHYXFFSG17Z78911DP6EW.
    @Test("read inbox is a stated name outside the contract")
    func readInboxIsAStatedName() throws {
        let opStrings = try SessionsTool(directory: InMemorySessionDirectory()).operationDescriptors.map(\.opString)

        withKnownIssue("read inbox stays until card 01M98NHYXFFSG17Z78911DP6EW") {
            #expect(!opStrings.contains("read inbox"))
        }
    }
}
