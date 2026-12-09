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
    /// The parameter of `list sessions` that names a page, and not a filter.
    private static let cursorName = "cursor"

    /// Each filter of `list sessions`, with its name in the `SessionFilter`
    /// of the endpoint.
    private static let listFilterNames = [
        "cwd": "cwd", "agent": "agentId", "tag": "tag", "kind": "kind", "state": "state", "parent": "parentId",
        "startedBy": "startedById", "includeRecorded": "includeRecorded", "limit": "limit",
    ]

    @Test("the group sessions and the tool conform to the group check")
    func theGroupConforms() async throws {
        let tool = try SessionsTool(directory: SessionsToolFixtures.directoryWithLauncher())
        let group = try #require(tool.graphQLGroups.first)

        let problems = await GraphQLCatalogGroupConformance.problems(
            group: group, tool: tool, noun: SessionNames.session, columns: SessionsGraph.catalogColumns,
            hostMakesKey: true)

        let known = Self.groupListProblems.union(Self.groupSearchProblems)
        #expect(problems.filter { !known.contains($0) } == [])
        withKnownIssue("Query.sessions gives no page yet: card 01M98A8HVE0Z6WPPV6E1FF5WEC") {
            #expect(problems.filter(Self.groupListProblems.contains) == [])
        }
        withKnownIssue("searchSessions has the old search arguments: card ^tkp74wr Part B") {
            #expect(problems.filter(Self.groupSearchProblems.contains) == [])
        }
    }

    /// The problems of the group check on the standard field `list` that stay
    /// until `Query.sessions` gives a `SessionPage` with `first` and `after`
    /// (card 01M98A8HVE0Z6WPPV6E1FF5WEC). The change breaks TestudoApp, which
    /// reads `sessions`. Only these exact texts are known.
    private static let groupListProblems: Set = [
        "The field list of the group sessions (Query.sessions) has no argument first.",
        "The field list of the group sessions (Query.sessions) has no argument after.",
        "The field Query.sessions does not give a non-null SessionPage.",
    ]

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
