// `RuleGateHoleTests` — five calls that a deny rule of a person did not see
// (card ^cw9cwjp):
//
// - `add`, `edit`, `enable` and `restore mcp server` can start a program that
//   the model names, so each one has each fact, at the tool and at the
//   GraphQL field.
// - The sandbox globals `status`, `cancel`, `notify`, `progress` and
//   `fullText` pass the check of the host, as each `tools.*` call does.
// - `elicit()` and each of its helpers read (the answer) and send (the
//   question).
// - `send message`, `reply message` and `empty trash` change something, and
//   `empty trash` also deletes.
// - A GraphQL query on an endpoint of a host that uses the network has the
//   fact `network`.
//
// Each case runs a snippet through the check of the host before each call
// (`MultiTool.Builder.withInnerCallCheck(_:)`), or a document through
// `GraphQLGate`, with a deny rule of a person. A denied call does not run. No
// case waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the calls that a deny rule did not see.
@Suite("RuleGateHoleTests", .ownsTemporaryDirectories)
struct RuleGateHoleTests {
    /// The MCP server of the cases.
    private static let serverName = "probe"

    /// One call of a snippet and the fact of a rule that must select it.
    struct FactCase: Sendable, CustomTestStringConvertible {
        /// The call in the snippet.
        let call: String

        /// The fact of the rule.
        let fact: OperationFact

        /// The name of the case.
        var testDescription: String { "\(call), actions [\(fact.rawValue)]" }
    }

    /// Each of `calls` under a rule about each of `facts`.
    ///
    /// - Parameters:
    ///   - calls: The calls.
    ///   - facts: The facts.
    /// - Returns: The cases.
    private static func cases(_ calls: [String], under facts: [OperationFact]) -> [FactCase] {
        calls.flatMap { call in facts.map { FactCase(call: call, fact: $0) } }
    }

    /// A snippet that makes one call, and gives `ran` or the text of its error.
    ///
    /// - Parameter call: The call.
    /// - Returns: The snippet.
    private static func snippet(_ call: String) -> String {
        "try { await \(call); return \"ran\"; } catch (error) { return String(error); }"
    }

    /// Runs one call in a snippet over the operation tools of the package,
    /// with the check of a rule.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - rule: The rule of the check of the host.
    /// - Returns: The result of the snippet.
    /// - Throws: An error of the build or of the snippet.
    private static func run(_ call: String, under rule: PersonRule) async throws -> String {
        let registry = try NounVerbCallFixtures.makeBuilder()
            .withInnerCallCheck(rule.check)
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: snippet(call)))
    }

    // MARK: - The MCP servers

    /// Each fact that the old facts of the four operations did not have.
    private static let dangerousFacts: [OperationFact] = [.delete, .send, .delegate]

    /// Each verb that can start a program that the model names.
    static let serverCases = cases(
        [
            #"tools.mcpServers.add({ id: "\#(serverName)", command: "/usr/bin/true" })"#,
            #"tools.mcpServers.edit({ id: "\#(serverName)", command: "/usr/bin/true" })"#,
            #"tools.mcpServers.enable({ id: "\#(serverName)" })"#,
            #"tools.mcpServers.restore({ id: "\#(serverName)" })"#,
        ], under: dangerousFacts)

    @Test("a change that can start a program has each fact at the tool", arguments: serverCases)
    func aServerChangeHasEachFact(_ factCase: FactCase) async throws {
        let output = try await Self.run(factCase.call, under: PersonRule(actions: [factCase.fact]))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    /// Each field of the endpoint that can start a program that the model names.
    static let serverFieldCases = cases(
        [
            #"mutation { addMCPServer(input: {id: "\#(serverName)", command: "/usr/bin/true"}) { id } }"#,
            #"mutation { updateMCPServer(input: {id: "\#(serverName)", command: "/usr/bin/true"}) { id } }"#,
            #"mutation { updateMCPServer(input: {id: "\#(serverName)", enabled: true}) { id } }"#,
            #"mutation { restoreMCPServer(input: {id: "\#(serverName)"}) { id } }"#,
        ], under: dangerousFacts)

    /// A check of the GraphQL gate with the deny rule of a person about one
    /// fact: it denies each field that runs an operation with the fact.
    private struct FactFieldCheck: GraphQLFieldCheck {
        /// The fact of the rule.
        let fact: OperationFact

        /// Denies a field whose operations have ``fact``.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            work.operations.contains { $0.facts.contains(fact) }
                ? GraphQLFieldDenial(code: PersonRule.deniedCode, message: PersonRule.deniedMessage) : nil
        }
    }

    @Test("a change that can start a program has each fact at the GraphQL field", arguments: serverFieldCases)
    func aServerFieldHasEachFact(_ factCase: FactCase) async {
        let graph = MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage()))

        let denial = await GraphQLGate.check(
            query: factCase.call, variables: [:], operationName: nil, endpoint: graph, viewer: nil,
            checks: [FactFieldCheck(fact: factCase.fact)])

        #expect(denial?.code == PersonRule.deniedCode, "denial: \(String(describing: denial))")
    }

    // MARK: - The questions

    /// Each global that asks the person a question.
    static let questionCases = cases(
        [
            #"elicit("q")"#,
            #"elicit.confirm("q")"#,
            #"elicit.choose("q", ["a", "b"])"#,
            #"elicit.chooseMany("q", ["a", "b"])"#,
            #"elicit.askText("q")"#,
            #"elicit.askNumber("q")"#,
        ], under: [.read, .send])

    /// The run has no session, so a question that passes the check gets
    /// `no session context` and reaches nobody.
    @Test("each question global reads and sends", arguments: questionCases)
    func aQuestionReadsAndSends(_ factCase: FactCase) async throws {
        let output = try await Self.run(factCase.call, under: PersonRule(actions: [factCase.fact]))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    /// A question with a url makes the device of the person send a request to
    /// that address, with the text that the model put in it.
    @Test("a question with a url uses the network")
    func aQuestionWithAURLUsesTheNetwork() async throws {
        let output = try await Self.run(
            #"elicit({ message: "q", url: "https://example.com/" })"#, under: PersonRule(actions: [.network]))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    @Test("a question with no url does not use the network")
    func aQuestionWithNoURLUsesNoNetwork() async throws {
        let output = try await Self.run(#"elicit("q")"#, under: PersonRule(actions: [.network]))

        #expect(!output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    // MARK: - The messages and the Trash

    /// Each send of a message, under a rule about a change, and each empty of
    /// a Trash, under a rule about a change and a rule about a delete.
    static let changeCases =
        cases(
            [
                #"tools.sessions.sendMessage({ to: "@nobody", message: "hi" })"#,
                #"tools.sessions.replyMessage({ inReplyTo: "x", message: "hi" })"#,
            ], under: [.change])
        + cases(["tools.sessions.emptyTrash({})", "tools.mcpServers.emptyTrash({})"], under: [.change, .delete])

    @Test("a message and an empty of a Trash change something", arguments: changeCases)
    func aMessageAndAnEmptyChange(_ factCase: FactCase) async throws {
        let output = try await Self.run(factCase.call, under: PersonRule(actions: [factCase.fact]))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }
}
