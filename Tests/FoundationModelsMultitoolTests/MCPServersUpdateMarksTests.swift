// `MCPServersUpdateMarksTests` — the mark of `updateMCPServer` depends on its
// input (card 01M9D64HP589KXNNB66RV2GCC5, the coordinator's decision (b)):
// through `GraphQLGate`, an input that selects exactly one operation of the
// field gives the check only that operation and its facts, and each other
// input fails closed to the whole set of the field.
//
// A tag of a server carries only the fact `change`: the card counts that as
// 0 judge calls. Rules owns the field check and its judge, so this suite
// proves the facts that the check gets; it runs no judge.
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

    /// Gives the operations that the gate gives the check for one update of
    /// the server `github`.
    ///
    /// - Parameter input: The fields of the input after `id`, in GraphQL.
    /// - Returns: The operations of the work of the field.
    private static func operations(of input: String) async throws -> [GraphQLFieldOperation] {
        try await GateFieldWork.operations(
            of: #"mutation { updateMCPServer(input: {id: "github", \#(input)}) { id } }"#,
            on: MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage())))
    }

    @Test("a tag-only update carries read and change only")
    func aTagOnlyUpdateCarriesReadAndChangeOnly() async throws {
        let facts = try await Self.operations(of: #"addTags: ["a"]"#).flatMap(\.facts)

        #expect(facts == [.read, .change])
    }

    @Test("a tag-only update is tag mcp server")
    func aTagOnlyUpdateIsTheTag() async throws {
        #expect(try await Self.operations(of: #"addTags: ["a"]"#).map(\.op) == [TagMCPServer.opString])
    }

    @Test("an untag-only update carries read and change only")
    func anUntagOnlyUpdateCarriesReadAndChangeOnly() async throws {
        let facts = try await Self.operations(of: #"removeTags: ["a"]"#).flatMap(\.facts)

        #expect(facts == [.read, .change])
    }

    @Test("an untag-only update is untag mcp server")
    func anUntagOnlyUpdateIsTheUntag() async throws {
        #expect(try await Self.operations(of: #"removeTags: ["a"]"#).map(\.op) == [UntagMCPServer.opString])
    }

    @Test("enabled true is enable mcp server")
    func enabledTrueIsTheEnable() async throws {
        #expect(try await Self.operations(of: "enabled: true").map(\.op) == [EnableMCPServer.opString])
    }

    @Test("enabled true carries read, change and network")
    func enabledTrueCarriesReadChangeAndNetwork() async throws {
        #expect(Set(try await Self.operations(of: "enabled: true").flatMap(\.facts)) == [.read, .change, .network])
    }

    @Test("enabled false is disable mcp server")
    func enabledFalseIsTheDisable() async throws {
        #expect(try await Self.operations(of: "enabled: false").map(\.op) == [DisableMCPServer.opString])
    }

    @Test("enabled false carries read, change and network")
    func enabledFalseCarriesReadChangeAndNetwork() async throws {
        #expect(Set(try await Self.operations(of: "enabled: false").flatMap(\.facts)) == [.read, .change, .network])
    }

    @Test(
        "each other input carries the whole set of the field",
        arguments: [
            "",
            "enabled: null",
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
