// `SessionsConformanceTests` — the group `sessions` and the `sessions` tool
// conform to the group check of the noun `session` (TestudoApp D250).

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

        #expect(problems == [])
    }
}
