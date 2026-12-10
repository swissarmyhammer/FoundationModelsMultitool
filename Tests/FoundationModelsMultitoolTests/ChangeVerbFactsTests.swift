// `ChangeVerbFactsTests` — the facts of the change verbs `disable`, `trash`,
// `restore`, `tag` and `untag mcp server`, `edit`, `tag` and `untag session`,
// and `export session` (card 01M9DXHAE179Q5SSB8XS5NWJNH; `trash` and `restore`:
// card 01M9ED4VFJ0KM7KCRCAACVYDW9).
//
// A rule gate decides from the facts of an operation. Each verb declares its
// facts in its `@Operation`, so the facts have one source: the gate of a model
// call (`OperationLookup` of Extras), the check of a call inside a `runCode`
// snippet (`InnerCallCheck`, in `ToolInvoker`), and the gate of a field of
// the group in the composed endpoint (`ComposedGraphQLGate`) read the same
// declaration. A deny rule on `change` stops each verb through each path.
//
// `export session` writes a file, and no field of a group runs it: it is a
// verb of the tool only.
//
// Each check of the cases denies each call that changes something, so no
// verb runs and no case needs a session. No case reads a clock or waits for a
// time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the facts of the change verbs of the `mcpServers`
/// and `sessions` tools, through each gate.
@Suite("ChangeVerbFactsTests")
struct ChangeVerbFactsTests {
    /// The denial of the deny rule on `change`.
    private static let denial = ComposedGraphQLPrePassTests.denial

    /// The MCP server of the cases.
    private static let serverName = "github"

    /// The session of the cases: a valid id that the directory does not
    /// hold, because a denied call does not run.
    private static let sessionID = "01HZZZZZZZZZZZZZZZZZZZZZZZ"

    /// The tag that a case adds or removes.
    private static let tag = "a"

    /// The new title of the case of `edit session`.
    private static let title = "t"

    /// The fixed time of the directory, so that no case reads a clock.
    private static let fixedDate = Date(timeIntervalSince1970: 0)

    /// The facts of each verb of the cases but `disable`, `trash` and
    /// `restore mcp server`: each one changes something and shows data in its
    /// answer, and none deletes, uses the network, sends or delegates.
    static let changeFacts: [OperationFact] = [.read, .change]

    /// The facts of `disable mcp server`: it changes the setting, and it
    /// closes the connection of the server in each running session, which can
    /// be a network connection (card 01M9E6Q03JVVMP8C6NMQHFCKJM). `trash mcp
    /// server` closes it too (card 01M9ED4VFJ0KM7KCRCAACVYDW9), so it has the
    /// same facts.
    static let disableFacts: [OperationFact] = [.read, .change, .network]

    /// The facts of `restore mcp server`: it puts back a server that is on,
    /// and so it can start the program of that server, which can do each
    /// thing (card ^cw9cwjp).
    static let restoreFacts = OperationFact.allCases

    // MARK: - The cases

    /// The tool of a verb.
    enum Noun: String, Sendable {
        /// The `mcpServers` tool.
        case mcpServers

        /// The `sessions` tool.
        case sessions
    }

    /// One verb, as a model calls it through its tool.
    struct ToolCase: Sendable, CustomTestStringConvertible {
        /// The declared op of the verb.
        let op: String

        /// The tool of the verb.
        let noun: Noun

        /// The name of the verb in a snippet, for example `disable`.
        let verb: String

        /// The arguments of the call after the op, as the members of a JSON
        /// object.
        let members: String

        /// The declared facts of the verb.
        var facts: [OperationFact] = ChangeVerbFactsTests.changeFacts

        /// The name of the case in the test report.
        var testDescription: String { op }

        /// The arguments of a call of the tool, with the op.
        var payloadJSON: String {
            #"{"op": "\#(op)", \#(members)}"#
        }

        /// The snippet that calls the verb one time, and gives the text of
        /// the error when the call fails.
        var snippet: String {
            "try { await tools.\(noun.rawValue).\(verb)({\(members)}); return \"ran\"; } "
                + "catch (error) { return \"denied: \" + String(error); }"
        }
    }

    /// Each verb of the card, through its tool.
    static let toolCases = [
        ToolCase(
            op: DisableMCPServer.opString, noun: .mcpServers, verb: DisableMCPServer.verb,
            members: #""id": "\#(serverName)""#, facts: disableFacts),
        ToolCase(
            op: TrashMCPServer.opString, noun: .mcpServers, verb: TrashMCPServer.verb,
            members: #""id": "\#(serverName)""#, facts: disableFacts),
        ToolCase(
            op: RestoreMCPServer.opString, noun: .mcpServers, verb: RestoreMCPServer.verb,
            members: #""id": "\#(serverName)""#, facts: restoreFacts),
        ToolCase(
            op: TagMCPServer.opString, noun: .mcpServers, verb: TagMCPServer.verb,
            members: #""id": "\#(serverName)", "tags": ["\#(tag)"]"#),
        ToolCase(
            op: UntagMCPServer.opString, noun: .mcpServers, verb: UntagMCPServer.verb,
            members: #""id": "\#(serverName)", "tags": ["\#(tag)"]"#),
        ToolCase(
            op: EditSession.opString, noun: .sessions, verb: EditSession.verb,
            members: #""id": "\#(sessionID)", "title": "\#(title)""#),
        ToolCase(
            op: TagSession.opString, noun: .sessions, verb: TagSession.verb,
            members: #""id": "\#(sessionID)", "tags": ["\#(tag)"]"#),
        ToolCase(
            op: UntagSession.opString, noun: .sessions, verb: UntagSession.verb,
            members: #""id": "\#(sessionID)", "tags": ["\#(tag)"]"#),
        ToolCase(
            op: ExportSession.opString, noun: .sessions, verb: ExportSession.verb,
            members: #""id": "\#(sessionID)""#),
    ]

    /// One verb, as a field of a group in the composed endpoint runs it.
    struct FieldCase: Sendable, CustomTestStringConvertible {
        /// The declared op of the verb.
        let op: String

        /// The document that runs the verb.
        let document: String

        /// The declared facts of the verb.
        var facts: [OperationFact] = ChangeVerbFactsTests.changeFacts

        /// The name of the case in the test report.
        var testDescription: String { op }
    }

    /// Each verb of the card that a field of a group runs. The input of
    /// `mcpServers { update }` with only `enabled` false is `disable mcp
    /// server`, and so on; `sessions { update }` with a title gets the whole
    /// set of its field, whose main operation is `edit session`.
    static let fieldCases = [
        FieldCase(
            op: DisableMCPServer.opString,
            document: #"mutation { mcpServers { update(input: {id: "\#(serverName)", enabled: false}) { id } } }"#,
            facts: disableFacts),
        FieldCase(
            op: TrashMCPServer.opString,
            document: #"mutation { mcpServers { trash(input: {id: "\#(serverName)"}) { id } } }"#,
            facts: disableFacts),
        FieldCase(
            op: RestoreMCPServer.opString,
            document: #"mutation { mcpServers { restore(input: {id: "\#(serverName)"}) { id } } }"#,
            facts: restoreFacts),
        FieldCase(
            op: TagMCPServer.opString,
            document: """
                mutation { mcpServers { update(input: {id: "\(serverName)", addTags: ["\(tag)"]}) { id } } }
                """),
        FieldCase(
            op: UntagMCPServer.opString,
            document: """
                mutation { mcpServers { update(input: {id: "\(serverName)", removeTags: ["\(tag)"]}) { id } } }
                """),
        FieldCase(
            op: EditSession.opString,
            document: #"mutation { sessions { update(input: {id: "\#(sessionID)", title: "\#(title)"}) { id } } }"#),
        FieldCase(
            op: TagSession.opString,
            document: #"mutation { sessions { tag(input: {id: "\#(sessionID)", tags: ["\#(tag)"]}) { id } } }"#),
        FieldCase(
            op: UntagSession.opString,
            document: #"mutation { sessions { untag(input: {id: "\#(sessionID)", tags: ["\#(tag)"]}) { id } } }"#),
    ]

    // MARK: - The setup

    /// The two tools over one registry of MCP servers and one directory of
    /// sessions.
    private struct Setup {
        /// The registry, which holds ``serverName``.
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage([
                MCPServerEntry(
                    name: ChangeVerbFactsTests.serverName,
                    transport: .stdio(command: "/bin/\(ChangeVerbFactsTests.serverName)", args: [], env: [:]))
            ]))

        /// The directory, with a fixed time.
        let directory = InMemorySessionDirectory(now: { ChangeVerbFactsTests.fixedDate })

        /// The `mcpServers` tool. The user refuses each approval.
        let mcpServers: MCPServersTool

        /// The `sessions` tool.
        let sessions: SessionsTool

        /// Makes the tools.
        ///
        /// - Throws: An error of the build of a tool.
        init() throws {
            mcpServers = try MCPServersTool(registry: registry) { _ in false }
            sessions = try SessionsTool(directory: directory)
        }

        /// The tool of a noun.
        ///
        /// - Parameter noun: The noun.
        /// - Returns: The tool.
        func tool(of noun: Noun) -> any OperationDescribing {
            switch noun {
            case .mcpServers:
                return mcpServers
            case .sessions:
                return sessions
            }
        }

        /// The `runCode` tool over both tools, each under its own noun, with
        /// a check that denies each call that changes something.
        ///
        /// - Returns: The tool.
        /// - Throws: An error of the build of the registry.
        func runCode() throws -> MultiTool {
            let registry = try MultiTool.Builder(mode: .open)
                .withOperationTool(noun: Noun.mcpServers.rawValue, tool: mcpServers)
                .withOperationTool(noun: Noun.sessions.rawValue, tool: sessions)
                .withInnerCallCheck { call in
                    call.facts.contains(.change)
                        ? .deny(code: ChangeVerbFactsTests.denial.code, message: ChangeVerbFactsTests.denial.message)
                        : .allow
                }
                .buildRegistry()
            return MultiTool(registry: registry)
        }

        /// The composed endpoint over the groups of both tools, for
        /// the session of the calls of `ComposedGraphQLPrePassTests`, through
        /// a gate with one check.
        ///
        /// - Parameter check: The check of the gate.
        /// - Returns: The endpoint.
        /// - Throws: An error of the build of the endpoint.
        func composed(checking check: any GraphQLFieldCheck) throws -> ComposedGraphQLEndpoint {
            try ComposedGraphQLEndpoint(
                groups: [
                    MCPServersGraph.endpoint(of: registry).catalogGroup,
                    SessionsGraph.endpoint(of: directory).catalogGroup,
                ], gate: .rootRunWithNoHostRule
            ).with(
                session: ComposedGraphQLPrePassTests.session,
                gate: .rootRun(checks: [check]))
        }
    }

    /// A deny rule on one fact: it denies each field whose operations have
    /// that fact.
    private struct FactDenyingCheck: GraphQLFieldCheck {
        /// The fact that the rule denies.
        let fact: OperationFact

        /// Denies a field when one of its operations has ``fact``.
        ///
        /// - Parameter work: The field and its operations.
        /// - Returns: The denial, or `nil`.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            work.operations.contains { operation in operation.facts.contains(fact) } ? ChangeVerbFactsTests.denial : nil
        }
    }

    /// The operation that the gate of a model call finds for one call of a
    /// tool (`OperationLookup` of Extras, as the rule gate of a host asks it).
    ///
    /// - Parameter toolCase: The case.
    /// - Returns: The descriptor of the operation.
    /// - Throws: An error when the arguments do not parse, or the lookup
    ///   finds no operation.
    private static func lookedUpOperation(of toolCase: ToolCase) throws -> OperationDescriptor {
        let tool = try Setup().tool(of: toolCase.noun)
        let lookup = OperationLookup(tools: [tool])
        let answer = lookup.operation(tool: tool.name, arguments: try GeneratedContent(json: toolCase.payloadJSON))
        return try #require(answer.descriptor, "answer: \(answer)")
    }

    // MARK: - The tool

    /// The gate of a model call finds the declared verb of a call of the
    /// tool.
    ///
    /// - Parameter toolCase: The verb.
    @Test("the gate of a model call finds the verb of the call", arguments: toolCases)
    func theGateFindsTheVerb(_ toolCase: ToolCase) throws {
        #expect(try Self.lookedUpOperation(of: toolCase).opString == toolCase.op)
    }

    /// The gate of a model call sees the declared facts of the verb, with
    /// `change`.
    ///
    /// - Parameter toolCase: The verb.
    @Test("the gate of a model call sees the facts of the verb", arguments: toolCases)
    func theGateOfAModelCallSeesChange(_ toolCase: ToolCase) throws {
        #expect(try Self.lookedUpOperation(of: toolCase).facts == toolCase.facts)
    }

    /// The verb declares the fact `change`, so the fact does not come from
    /// the fallback of Extras for an operation that declares no facts.
    ///
    /// - Parameter toolCase: The verb.
    @Test("the verb declares its facts, so the gate does not guess them", arguments: toolCases)
    func theVerbDeclaresItsFacts(_ toolCase: ToolCase) throws {
        #expect(try Self.lookedUpOperation(of: toolCase).declaredFacts == toolCase.facts)
    }

    /// A deny rule on `change` stops the verb when a `runCode` snippet calls
    /// it, and the snippet gets the code and the message of the denial.
    ///
    /// - Parameter toolCase: The verb.
    @Test("a deny rule on change stops the verb in a runCode snippet", arguments: toolCases)
    func aDenyRuleOnChangeStopsTheSnippetCall(_ toolCase: ToolCase) async throws {
        let tool = try Setup().runCode()

        let output = try await tool.call(arguments: RunCodeArguments(code: toolCase.snippet))

        #expect(output.contains("\(Self.denial.code): \(Self.denial.message)"), "output: \(output)")
    }

    // MARK: - The field of the group

    /// The gate of the field of the group sees the verb with its declared
    /// facts, with `change`.
    ///
    /// - Parameter fieldCase: The verb and its field.
    @Test("the gate of the field of the group sees the facts of the verb", arguments: fieldCases)
    func theGateOfTheFieldSeesChange(_ fieldCase: FieldCase) async throws {
        let check = ComposedGraphQLPrePassTests.RecordingCheck(denial: Self.denial)

        _ = try await ComposedGraphQLReleaseTests.run(fieldCase.document, on: try Setup().composed(checking: check))

        let operations = try #require(check.works.first).operations
        let verb = try #require(operations.first { operation in operation.op == fieldCase.op }, "\(operations)")
        #expect(verb.facts == fieldCase.facts)
    }

    /// A deny rule on `change` stops the field of the group that runs the
    /// verb.
    ///
    /// - Parameter fieldCase: The verb and its field.
    @Test("a deny rule on change stops the field of the group", arguments: fieldCases)
    func aDenyRuleOnChangeStopsTheField(_ fieldCase: FieldCase) async throws {
        let endpoint = try Setup().composed(checking: FactDenyingCheck(fact: .change))

        let response = try await ComposedGraphQLReleaseTests.run(fieldCase.document, on: endpoint)

        #expect(response.firstCode == Self.denial.code)
    }

    /// No mark of the `sessions` endpoint names `export session`: the verb
    /// writes a file, and only the tool runs it.
    @Test("no field of the sessions endpoint runs export session: it is a verb of the tool only")
    func noFieldRunsExportSession() {
        let marks = SessionsGraph.endpointFieldMarks
        let ops = marks.coordinates.compactMap { coordinate in marks[coordinate] }.flatMap(\.operations).map(\.op)

        #expect(!ops.contains(ExportSession.opString))
    }
}
