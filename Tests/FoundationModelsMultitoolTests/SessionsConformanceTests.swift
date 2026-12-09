// `SessionsConformanceTests` — the group `sessions` and the `sessions` tool
// conform to the group check of the noun `session` (TestudoApp D250), and
// `read inbox` is a stated name outside the contract.

import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// The conformance test of the noun `session`.
@Suite("SessionsConformanceTests")
struct SessionsConformanceTests {
    @Test("the group sessions and the tool conform to the group check")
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
