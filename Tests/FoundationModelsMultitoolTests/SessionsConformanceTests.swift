// `SessionsConformanceTests` — the group `sessions` and the `sessions` tool
// conform to the group check of the noun `session` (TestudoApp D250), and
// `read inbox` is a stated name outside the contract (^5w4gapn removes it).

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

        #expect(problems.withoutMarkProblems == [])
    }

    /// `read inbox` is a name that the catalog contract does not have (rule
    /// 5: a message is a noun, and there is no `read inbox`). It stays, and the
    /// known issue stays with it, for this reason: the coordinator decided on
    /// card 01M98NHYXFFSG17Z78911DP6EW (2026-12-08, D1) that `read inbox` is an
    /// alias of the message read until ACPAgent and TestudoApp have moved to
    /// `Query.messages` and `updateMessage`, and that its removal then has its
    /// own card: ^5w4gapn. The tool also has no op to mark some messages (the
    /// hold on new tool operations of 2026-12-08), so `read inbox` is the one
    /// way of the tool to read and mark its inbox. The known issue goes with
    /// ^5w4gapn.
    @Test("read inbox is a stated name outside the contract")
    func readInboxIsAStatedName() throws {
        let opStrings = try SessionsTool(directory: InMemorySessionDirectory()).operationDescriptors.map(\.opString)

        withKnownIssue("read inbox stays until ^5w4gapn, after ACPAgent and TestudoApp moved to messages") {
            #expect(!opStrings.contains("read inbox"))
        }
    }
}
