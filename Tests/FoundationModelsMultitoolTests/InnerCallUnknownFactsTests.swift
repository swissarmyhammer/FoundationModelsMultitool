// `InnerCallUnknownFactsTests` — a call inside a `runCode` snippet whose facts
// are not known gets each fact, so that each rule of a person selects it (card
// ^7m8teby). The rule gate fails closed for an unresolved operation: the
// decision of the user, 2026-12-07.
//
// Each case runs a snippet through the check of the host before each call
// (`MultiTool.Builder.withInnerCallCheck(_:)`), as a snippet of ACPAgent does,
// with a deny rule of a person (`PersonRule`). The tools are a tool of a host
// of no known kind, an MCP tool with no hints, an MCP tool that says that it
// does not only read, and an MCP tool that says that it only reads. The MCP
// server runs on an in-memory transport. No
// case waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import MCP
import MCPTestServer
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the facts of a call inside a snippet whose kind is not known.
@Suite("InnerCallUnknownFactsTests")
struct InnerCallUnknownFactsTests {
    /// The name of the MCP server of the tests.
    static let serverName = "scripted"

    /// The name of the MCP tool that says that it does not only read.
    static let claimsChangeToolName = "lookup"

    /// The name of the MCP tool that says that it only reads.
    static let claimsReadToolName = "peekOnly"

    /// The folder of the read rule: an absolute path, as Rules reads a folder.
    static let secretFolder = "/work/secrets/"

    /// An absolute path in the folder of the read rule.
    static let secretPath = secretFolder + "key.txt"

    /// The rule "never read files under secrets/".
    static let readSecrets = PersonRule(actions: [.read], folders: [secretFolder])

    /// The rule "never delete".
    static let neverDelete = PersonRule(actions: [.delete])

    /// The call of the tool of no known kind, with a path in the folder of the read rule.
    static let unknownKindCall =
        #"tools.\#(UnknownKindTool.group).\#(UnknownKindTool.toolName)({ path: "\#(secretPath)" })"#

    /// The call of the MCP tool with no hints, with a text in the folder of the read rule.
    static let noHintsCall =
        #"tools.\#(serverName).\#(ScriptedServer.echoToolName)({ \#(ScriptedServer.echoTextArgument): "\#(secretPath)" })"#

    /// The call of the MCP tool with `readOnlyHint: false`, with a text in the folder of the read rule.
    static let claimsChangeCall =
        #"tools.\#(serverName).\#(claimsChangeToolName)({ \#(ScriptedServer.echoTextArgument): "\#(secretPath)" })"#

    /// The call of the MCP tool with `readOnlyHint: true`, with a text in the folder of the read rule.
    static let claimsReadCall =
        #"tools.\#(serverName).\#(claimsReadToolName)({ \#(ScriptedServer.echoTextArgument): "\#(secretPath)" })"#

    /// One call of a snippet and the rule that must select it.
    struct RuleCase: Sendable, CustomTestStringConvertible {
        /// The kind of the tool of the call, for the name of the case.
        let kind: String

        /// The call in the snippet.
        let call: String

        /// The rule that must select the call.
        let rule: PersonRule

        /// The name of the case.
        var testDescription: String { "\(kind), \(rule)" }
    }

    /// Each tool whose facts are not known, or not all known, under each rule.
    static let cases = [
        RuleCase(kind: "a tool of no known kind", call: unknownKindCall, rule: readSecrets),
        RuleCase(kind: "a tool of no known kind", call: unknownKindCall, rule: neverDelete),
        RuleCase(kind: "an MCP tool with no hints", call: noHintsCall, rule: readSecrets),
        RuleCase(kind: "an MCP tool with no hints", call: noHintsCall, rule: neverDelete),
        RuleCase(kind: "an MCP tool with readOnlyHint false", call: claimsChangeCall, rule: readSecrets),
        RuleCase(kind: "an MCP tool with readOnlyHint true", call: claimsReadCall, rule: readSecrets),
    ]

    /// An echo MCP tool with a name and hints.
    ///
    /// - Parameters:
    ///   - name: The name of the tool.
    ///   - annotations: The hints of the tool.
    /// - Returns: The scripted tool.
    static func hintedEcho(named name: String, annotations: MCP.Tool.Annotations) -> ScriptedTool {
        let echo = ScriptedServer.echoTool(named: name)
        return ScriptedTool(
            definition: MCP.Tool(
                name: name, description: ScriptedServer.echoToolDescription, inputSchema: echo.definition.inputSchema,
                annotations: annotations),
            handler: echo.handler)
    }

    /// Runs one call in a snippet, with the check of a rule.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - rule: The rule of the check of the host.
    /// - Returns: `ran` when the call ran, else the text of its error.
    /// - Throws: An error of the connect, of the build or of the snippet.
    static func run(_ call: String, under rule: PersonRule) async throws -> String {
        let (scripted, server) = try await MCPTestSupport.connectedMCPServer(
            serving: [
                ScriptedServer.echoTool(),
                hintedEcho(named: claimsChangeToolName, annotations: MCP.Tool.Annotations(readOnlyHint: false)),
                hintedEcho(named: claimsReadToolName, annotations: MCP.Tool.Annotations(readOnlyHint: true)),
            ], name: serverName)
        let registry = try await MultiTool.Builder(mode: .open)
            .addGroup(named: UnknownKindTool.group, [UnknownKindTool()])
            .withMCP(servers: [server])
            .withInnerCallCheck(rule.check)
            .buildRegistry()
        let output = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(
                code: "try { await \(call); return \"ran\"; } catch (error) { return String(error); }"))
        withExtendedLifetime(scripted) {}
        return output
    }

    @Test("a rule of a person selects a call inside runCode whose facts are not known", arguments: cases)
    func aRuleSelectsTheCall(_ ruleCase: RuleCase) async throws {
        let output = try await Self.run(ruleCase.call, under: ruleCase.rule)

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }
}

/// A tool of a host of no known kind: not a built-in verb, not a tool of one
/// operation, not an MCP tool and not a GraphQL tool. Nothing tells what a
/// call of it does.
private struct UnknownKindTool: FoundationModels.Tool {
    /// The group that the host adds the tool under.
    static let group = "probe"

    /// The name of the tool, which is its verb in the group.
    static let toolName = "peek"

    /// The arguments of the tool: one path.
    @Generable
    struct Arguments {
        /// The path to look at.
        @Guide(description: "The path to look at.")
        let path: String
    }

    /// The name of the tool: ``toolName``.
    let name = toolName

    /// The description of the tool.
    let description = "Looks at a path."

    /// Gives an empty answer.
    ///
    /// - Parameter arguments: The path.
    /// - Returns: An empty text.
    func call(arguments: Arguments) async throws -> String {
        ""
    }
}
