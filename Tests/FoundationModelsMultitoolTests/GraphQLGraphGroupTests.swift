// `GraphQLGraphGroupTests` — the `git` and the `environment` groups of the
// unified GraphQL namespace (step 3, the first half; card
// 01M9B5X64DK068DCEC7DGYHW6Q).
//
// Each one is a group of the form `graph` and no model tool. `environment` has
// no changes; `git` has a change feed (card `^dc0cpe0`). The capability gives it
// as a group only: its `graphQLEndpoints` stay as they are. No test reads a
// clock or waits for time to pass.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the groups `git` and `environment`.
@Suite("GraphQLGraphGroupTests", .ownsTemporaryDirectories)
struct GraphQLGraphGroupTests {

    /// One capability that gives a group of the form `graph`.
    enum Case: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The git capability and its group `git`.
        case git

        /// The environment capability and its group `environment`.
        case environment

        /// The name of each temporary folder of a test. Thus a leaked folder
        /// is traceable to this suite.
        private static let testDirectoryName = "GraphQLGraphGroupTests"

        /// The noun table that the group check reads for the environment
        /// group, which has no table of its own (the coordinator, 2026-12-08,
        /// Q6).
        private static let variableNoun = NounAliasTable(singular: "variable", plural: "variables")

        /// The name of the case in the test report.
        var testDescription: String {
            rawValue
        }

        /// The capability of the case.
        var capability: any Capability {
            switch self {
            case .git:
                GitCapability(root: TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName))
            case .environment:
                EnvironmentCapability()
            }
        }

        /// The noun table that the group check reads.
        var noun: NounAliasTable {
            switch self {
            case .git:
                GitNames.commit
            case .environment:
                Self.variableNoun
            }
        }
    }

    /// Gives the one group of the capability of a case.
    ///
    /// - Parameter testCase: The case.
    /// - Returns: The group.
    /// - Throws: An error when the capability gives no group.
    private static func group(of testCase: Case) throws -> GraphQLCatalogGroup {
        try #require(testCase.capability.graphQLGroups.first)
    }

    /// The capability gives one group, with the name of the case.
    @Test("the capability gives its one group", arguments: Case.allCases)
    func theCapabilityGivesItsGroup(_ testCase: Case) {
        #expect(testCase.capability.graphQLGroups.map(\.name) == [testCase.rawValue])
    }

    /// The capability gives the group only: it gives no tool.
    @Test("the capability gives no tool", arguments: Case.allCases)
    func theCapabilityGivesNoTool(_ testCase: Case) {
        #expect(testCase.capability.tools.isEmpty)
    }

    /// The group has a field of the same name for each root query field of its
    /// endpoint: the standard field `cursor` of a group with changes, and the
    /// other fields.
    @Test("the group has a field for each root query field", arguments: Case.allCases)
    func theGroupHasEachRootQueryField(_ testCase: Case) throws {
        let group = try Self.group(of: testCase)
        let rootFields = try #require(try buildSchema(source: group.sdl).queryType?.fields().keys)

        #expect(
            group.standardFields.query.merging(group.extraFields.query) { first, _ in first }
                == Dictionary(uniqueKeysWithValues: rootFields.map { ($0, $0) }))
    }

    /// The group check finds no problem: the group is a graph, so it needs no
    /// standard field; `git` has changes, and has its `cursor` and its feed.
    @Test("the group check finds no problem", arguments: Case.allCases)
    func theGroupCheckFindsNoProblem(_ testCase: Case) async throws {
        let problems = await GraphQLCatalogGroupConformance.problems(
            group: try Self.group(of: testCase), tool: NoOperationTool(), noun: testCase.noun, columns: [])

        #expect(problems.isEmpty, "problems: \(problems)")
    }
}
