// `MCPServersUpdateMarksTests` — the mark of `updateMCPServer` depends on its
// input (card 01M9D64HP589KXNNB66RV2GCC5, the coordinator's decision (b)):
// through `GraphQLGate`, an input that selects exactly one operation of the
// field gives the check only that operation and its facts, and each other
// input fails closed to the whole set of the field.
//
// A tag of a server carries only the fact `change`, so a check that judges
// only a call with more facts than `change` makes no judge call for it.
//
// The gate reads the schema and the marks of the endpoint and runs no field,
// so no case changes a server.

import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the input-dependent mark of `updateMCPServer`.
@Suite("MCPServersUpdateMarksTests")
struct MCPServersUpdateMarksTests {
    /// The operations of `updateMCPServer`: the whole set of the field.
    private static let union: Set<String> = [
        EditMCPServer.opString, EnableMCPServer.opString, DisableMCPServer.opString, TagMCPServer.opString,
        UntagMCPServer.opString,
    ]

    /// Gives the operations that the gate gives the check for the one root
    /// field of a document. The `sessions` cases use it too.
    ///
    /// - Parameters:
    ///   - document: The document, with one root field.
    ///   - endpoint: The endpoint.
    /// - Returns: The operations of the work of the field.
    static func operations(of document: String, on endpoint: any GraphQLEndpoint) async throws
        -> [GraphQLFieldOperation]
    {
        let check = ComposedGraphQLPrePassTests.RecordingCheck()
        let denial = await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: endpoint, viewer: nil, checks: [check])
        try #require(denial == nil)
        return try #require(check.works.first).operations
    }

    /// Gives the operations that the gate gives the check for one update of
    /// the server `github`.
    ///
    /// - Parameter input: The fields of the input after `id`, in GraphQL.
    /// - Returns: The operations of the work of the field.
    private static func operations(of input: String) async throws -> [GraphQLFieldOperation] {
        try await operations(
            of: #"mutation { updateMCPServer(input: {id: "github", \#(input)}) { id } }"#,
            on: MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage())))
    }

    @Test("a tag-only update carries change only, so it makes no judge call")
    func aTagOnlyUpdateCarriesChangeOnly() async throws {
        let facts = try await Self.operations(of: #"addTags: ["a"]"#).flatMap(\.facts)

        #expect(facts == [.change])
    }

    @Test("a tag-only update is tag mcp server")
    func aTagOnlyUpdateIsTheTag() async throws {
        #expect(try await Self.operations(of: #"addTags: ["a"]"#).map(\.op) == [TagMCPServer.opString])
    }

    @Test("an untag-only update carries change only")
    func anUntagOnlyUpdateCarriesChangeOnly() async throws {
        let facts = try await Self.operations(of: #"removeTags: ["a"]"#).flatMap(\.facts)

        #expect(facts == [.change])
    }

    @Test("an untag-only update is untag mcp server")
    func anUntagOnlyUpdateIsTheUntag() async throws {
        #expect(try await Self.operations(of: #"removeTags: ["a"]"#).map(\.op) == [UntagMCPServer.opString])
    }

    @Test("enabled true is enable mcp server")
    func enabledTrueIsTheEnable() async throws {
        #expect(try await Self.operations(of: "enabled: true").map(\.op) == [EnableMCPServer.opString])
    }

    @Test("enabled true carries network")
    func enabledTrueCarriesNetwork() async throws {
        #expect(try await Self.operations(of: "enabled: true").flatMap(\.facts).contains(.network))
    }

    @Test("enabled false is disable mcp server")
    func enabledFalseIsTheDisable() async throws {
        #expect(try await Self.operations(of: "enabled: false").map(\.op) == [DisableMCPServer.opString])
    }

    @Test(
        "each other input carries the whole set of the field",
        arguments: [
            #"url: "https://example.com/mcp""#,
            #"command: "/bin/other""#,
            #"env: [{name: "A", value: "1"}]"#,
            #"headers: [{name: "A", value: "1"}]"#,
            #"newName: "other""#,
            #"addTags: ["a"], url: "https://example.com/mcp""#,
            #"addTags: ["a"], removeTags: ["b"]"#,
            #"addTags: ["a"], enabled: true"#,
        ])
    func eachOtherInputCarriesTheUnion(_ input: String) async throws {
        #expect(Set(try await Self.operations(of: input).map(\.op)) == Self.union)
    }
}
