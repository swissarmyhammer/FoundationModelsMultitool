// `InnerCallUnknownFactsTests` — a call inside a `runCode` snippet whose facts
// are not known gets each fact, so that each rule of a person selects it (cards
// ^7m8teby and ^ftyzq2z). The rule gate fails closed for an unresolved
// operation: the decision of the user, 2026-12-07.
//
// Each case runs a snippet through the check of the host before each call
// (`MultiTool.Builder.withInnerCallCheck(_:)`), as a snippet of ACPAgent does,
// with a deny rule of a person (`PersonRule`). The tools are a tool of a host
// of no known kind, a tool of one operation inside a wrapper, and MCP tools:
// one with no hints, and one for each hint that claims less than each fact.
// The hints are the claim of the server, so no hint removes a fact. The MCP
// server runs on an in-memory transport. No case waits for a time.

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

    /// The folder of the read rule: an absolute path, as Rules reads a folder.
    static let secretFolder = "/work/secrets/"

    /// An absolute path in the folder of the read rule.
    static let secretPath = secretFolder + "key.txt"

    /// The rule "never read files under secrets/".
    static let readSecrets = PersonRule(actions: [.read], folders: [secretFolder])

    /// The rule "never delete".
    static let neverDelete = PersonRule(actions: [.delete])

    /// The rule about `first-read` only.
    static let neverFirstRead = PersonRule(actions: [], firstRead: true)

    /// The call of the tool of no known kind, with a path in the folder of the read rule.
    static let unknownKindCall =
        #"tools.\#(UnknownKindTool.group).\#(UnknownKindTool.toolName)({ path: "\#(secretPath)" })"#

    /// The call of the tool of one operation that declares no facts.
    static let undeclaredCall = "tools.\(UndeclaredOperationTool.group).\(UndeclaredOperationTool.toolName)({})"

    /// The call of the wrapped tool of one operation, which says that it only reads.
    static let wrappedCall = "tools.\(ProbeOperationTool.group).\(ProbeOperationTool.toolName)({})"

    /// The call of the MCP tool with no hints, with a text in the folder of the read rule.
    static let noHintsCall = mcpCall(ScriptedServer.echoToolName)

    /// One MCP tool with hints that claim less than each fact.
    struct HintCase: Sendable, CustomTestStringConvertible {
        /// The name of the tool.
        let tool: String

        /// The hints of the tool.
        let annotations: MCP.Tool.Annotations

        /// The name of the case.
        var testDescription: String { tool }
    }

    /// Each hint that claims less than each fact, and two hints that
    /// contradict each other.
    static let hintCases = [
        HintCase(tool: "claimsReadOnly", annotations: MCP.Tool.Annotations(readOnlyHint: true)),
        HintCase(tool: "claimsNoDestroy", annotations: MCP.Tool.Annotations(destructiveHint: false)),
        HintCase(tool: "claimsClosedWorld", annotations: MCP.Tool.Annotations(openWorldHint: false)),
        HintCase(
            tool: "claimsReadAndDestroy",
            annotations: MCP.Tool.Annotations(readOnlyHint: true, destructiveHint: true)),
        HintCase(
            tool: "claimsNothingAtAll",
            annotations: MCP.Tool.Annotations(readOnlyHint: true, destructiveHint: false, openWorldHint: false)),
    ]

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

    /// Each tool whose facts are not known, under each rule.
    static let cases = [
        RuleCase(kind: "a tool of no known kind", call: unknownKindCall, rule: readSecrets),
        RuleCase(kind: "a tool of no known kind", call: unknownKindCall, rule: neverDelete),
        RuleCase(kind: "a tool of no known kind", call: unknownKindCall, rule: neverFirstRead),
        RuleCase(kind: "an operation with no declared facts", call: undeclaredCall, rule: neverDelete),
        RuleCase(kind: "an operation with no declared facts", call: undeclaredCall, rule: neverFirstRead),
        RuleCase(kind: "a wrapped tool of one operation", call: wrappedCall, rule: neverDelete),
        RuleCase(kind: "a wrapped tool of one operation", call: wrappedCall, rule: neverFirstRead),
        RuleCase(kind: "an MCP tool with no hints", call: noHintsCall, rule: readSecrets),
        RuleCase(kind: "an MCP tool with no hints", call: noHintsCall, rule: neverDelete),
        RuleCase(kind: "an MCP tool with no hints", call: noHintsCall, rule: neverFirstRead),
    ]

    /// Each MCP tool with hints, under a rule about each fact, and under the
    /// rule about `first-read`.
    static let hintRuleCases = hintCases.flatMap { hint in
        (OperationFact.allCases.map { PersonRule(actions: [$0]) } + [readSecrets, neverFirstRead]).map { rule in
            RuleCase(kind: "an MCP tool \(hint.tool)", call: mcpCall(hint.tool), rule: rule)
        }
    }

    /// The call of one MCP tool of the server, with a text in the folder of
    /// the read rule.
    ///
    /// - Parameter tool: The name of the tool.
    /// - Returns: The call.
    static func mcpCall(_ tool: String) -> String {
        #"tools.\#(serverName).\#(tool)({ \#(ScriptedServer.echoTextArgument): "\#(secretPath)" })"#
    }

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
        let hinted = hintCases.map { hintedEcho(named: $0.tool, annotations: $0.annotations) }
        let (scripted, server) = try await MCPTestSupport.connectedMCPServer(
            serving: [ScriptedServer.echoTool()] + hinted, name: serverName)
        let registry = try await MultiTool.Builder(mode: .open)
            .addGroup(named: UnknownKindTool.group, [UnknownKindTool()])
            .addGroup(named: UndeclaredOperationTool.group, [UndeclaredOperationTool()])
            .addGroup(named: ProbeOperationTool.group, [RunToCompletionInnerTool(wrapped: ProbeOperationTool())])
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

    @Test("no hint of an MCP server removes a fact from a call inside runCode", arguments: hintRuleCases)
    func noHintRemovesAFact(_ ruleCase: RuleCase) async throws {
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

/// A tool of a host that is one operation, which changes something and
/// declares no facts. Nothing tells whether a call of it deletes or sends.
private struct UndeclaredOperationTool: SingleOperationTool {
    /// The group that the host adds the tool under.
    static let group = "records"

    /// The name of the tool, which is its verb in the group.
    static let toolName = "remove"

    /// The one operation of the tool: not read-only, with no facts.
    static let descriptor = OperationDescriptor(
        verb: toolName, noun: group, opString: "\(toolName) \(group)", description: "Removes a record.",
        parameters: [])

    /// The arguments of the tool: none.
    @Generable
    struct Arguments {}

    /// The name of the tool: ``toolName``.
    let name = toolName

    /// The description of the tool: the description of ``descriptor``.
    let description = descriptor.description

    /// The one operation of the tool.
    var operation: OperationDescriptor { Self.descriptor }

    /// Gives an empty answer.
    ///
    /// - Parameter arguments: No argument.
    /// - Returns: An empty text.
    func call(arguments: Arguments) async throws -> String {
        ""
    }
}
