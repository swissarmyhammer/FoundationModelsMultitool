// `SessionsAliasTests` — the aliases of the `sessions` tool (TestudoApp D250):
// each alias of a parameter and each alias of a verb works in the tool. The
// `sessions` GraphQL endpoint is strict (Extras SHARED-SURFACES, "GraphQL is
// strict"): it refuses each such alias with a correction that names the real
// name.
//
// Each case uses its own `InMemorySessionDirectory` with a fixed clock.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the aliases of ``SessionsTool``, and for the
/// corrections of ``SessionsGraph`` for the same names.
@Suite("SessionsAliasTests", .ownsTemporaryDirectories)
struct SessionsAliasTests {

    // MARK: - Fixtures

    /// The fixtures of the `sessions` tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The client of each document.
    private static let clientViewer = GraphQLViewer.testClient

    /// The text of a document that becomes the id of the session of the case,
    /// as a string literal.
    private static let idPlaceholder = "SESSION_ID"

    /// The tool, its endpoint and one registered session, for one case.
    private struct Setup {
        /// The registered session.
        let session = Fixtures.summary(title: "Fix the parser")

        /// The directory.
        let directory = Fixtures.directoryWithLauncher()

        /// The tool.
        let tool: SessionsTool

        /// Makes a setup.
        ///
        /// - Throws: What the initializer of the tool throws.
        init() throws {
            directory.register(session)
            tool = try SessionsTool(directory: directory)
        }

        /// The id of the registered session.
        var id: String {
            session.id.ulidString
        }

        /// Calls one operation of the tool.
        ///
        /// - Parameters:
        ///   - op: The op string.
        ///   - fields: The fields.
        /// - Returns: The answer.
        /// - Throws: What the tool throws.
        func call(_ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)]) async throws -> String {
            try await tool.call(arguments: Fixtures.payload(op, fields))
        }

        /// Runs a document on the endpoint as ``clientViewer``.
        ///
        /// - Parameter document: The document, with ``idPlaceholder`` for the
        ///   id of the registered session.
        /// - Returns: The response.
        /// - Throws: What the endpoint throws.
        func run(_ document: String) async throws -> GraphQLReply {
            try await GraphQLReply.run(
                document.replacingOccurrences(of: idPlaceholder, with: "\"\(id)\""), viewer: clientViewer,
                on: SessionsGraph.endpoint(of: directory))
        }
    }

    // MARK: - The parameters

    /// The op strings of the operations of the tool whose parameters the
    /// cases name: each query of the endpoint, and each mutation that does
    /// the work of an operation of the tool.
    static let parameterCases = [
        "list sessions", "show session", "search sessions", "export session", "read session",
        "list external sessions", "count external sessions", "read external session",
    ] + SessionsGraphMutation.all.compactMap(\.toolOpString)

    /// The aliases of the parameters of each operation, by the op string,
    /// then by the name in the tool. A parameter that is not here has no
    /// alias.
    ///
    /// The aliases are text here: a comparison with the table does not find
    /// an alias that goes out of the table.
    private static let parameterAliases: [String: [String: Set<String>]] = [
        "list sessions": [
            "agent": ["agentId"], "parent": ["parentId"], "startedBy": ["startedById"], "cursor": ["after"],
        ],
        "show session": ["id": ["sessionId", "sessionID", "session"]],
        "read session": [
            "id": ["sessionId", "sessionID", "session"], "entry": ["entryId", "entryID"],
            "thoughts": ["includeThoughts"], "cursor": ["after"],
        ],
        "search sessions": [
            "query": ["text", "q"], "folder": ["cwd"], "archived": ["includeArchived"], "limit": ["first"],
            "cursor": ["after"],
        ],
        "export session": [
            "id": ["sessionId", "sessionID", "session"], "thoughts": ["includeThoughts"],
            "path": ["file", "fileName", "filePath", "pathname"],
            "replace": ["overwrite"],
        ],
        "add session": [
            "agent": ["agentId"], "folder": ["cwd"], "message": ["firstMessage", "prompt", "text"], "title": ["name"],
        ],
        "edit session": [
            "id": ["sessionId", "sessionID", "session"], "title": ["name"],
        ],
        "tag session": ["id": ["sessionId", "sessionID", "session"]],
        "untag session": ["id": ["sessionId", "sessionID", "session"]],
        "trash session": ["id": ["sessionId", "sessionID", "session"]],
        "restore session": ["id": ["sessionId", "sessionID", "session"]],
        "empty trash": ["ids": ["id"]],
        "fork session": ["id": ["sessionId", "sessionID", "session"], "message": ["firstPrompt", "prompt", "text"]],
        "send message": ["to": ["address", "target", "recipient"], "message": ["text", "content", "body"]],
        "reply message": ["inReplyTo": ["messageId", "replyTo"], "message": ["text", "content", "body"]],
        "show share": ["id": ["sessionId", "sessionID", "session"]],
        "add share": [
            "id": ["sessionId", "sessionID", "session"], "thoughts": ["includeThoughts"], "toolOutput": ["includeToolOutput"],
            "anyoneWithLink": ["anyone", "public"],
        ],
        "edit share": [
            "id": ["sessionId", "sessionID", "session"], "thoughts": ["includeThoughts"], "toolOutput": ["includeToolOutput"],
            "anyoneWithLink": ["anyone", "public"],
        ],
        "remove share": ["id": ["sessionId", "sessionID", "session"]],
        "list external sessions": [
            "source": ["agent", "from"], "folder": ["cwd"], "automated": ["includeAutomated"], "limit": ["first"],
            "cursor": ["after"],
        ],
        "count external sessions": ["source": ["agent", "from"], "folder": ["cwd"]],
        "read external session": [
            "source": ["agent", "from"], "id": ["sourceId", "sourceID"], "fromTurn": ["from_turn", "start"],
            "turns": ["count"], "limit": ["first"], "entry": ["entryId", "entryID"], "cursor": ["after"],
        ],
        "continue external session": [
            "source": ["agent", "from"], "id": ["sourceId", "sourceID"], "folder": ["cwd"], "name": ["title"],
        ],
        "rebuild external session index": ["source": ["agent", "from"]],
    ]

    @Test("the tool accepts each name of each parameter", arguments: parameterCases)
    func theToolAcceptsEachParameterName(_ op: String) throws {
        let expected = try #require(Self.parameterAliases[op])
        let operation = try #require(try Setup().tool.operationDescriptors.first { $0.opString == op })

        #expect(Set(expected.keys).isSubset(of: operation.parameters.map(\.name)))
        for parameter in operation.parameters {
            let names = (expected[parameter.name] ?? []).union([parameter.name])

            #expect(Set([parameter.name] + parameter.aliases) == names, "tool: \(parameter.name)")
        }
    }

    /// One document that writes an alias of the tool for an argument or an
    /// input field of the endpoint, and the real name that the correction
    /// gives.
    struct ArgumentCase: Sendable, CustomTestStringConvertible {
        /// The document.
        let document: String

        /// The real name of the argument or of the input field.
        let name: String

        /// The name of the case in the test report.
        var testDescription: String { document }
    }

    /// An alias of the tool at each kind of position of the endpoint: an
    /// argument, an input field, and an argument that only the endpoint has.
    static let argumentCases = [
        ArgumentCase(document: "{ session(sessionId: \(idPlaceholder)) { id } }", name: "id"),
        ArgumentCase(
            document: "mutation { updateSession(input: {session: \(idPlaceholder), pinned: true}) { id } }",
            name: "id"),
        ArgumentCase(document: "{ sessions(limit: 1) { items { id } } }", name: GraphQLPage.firstArgument),
        ArgumentCase(document: "{ inbox(id: \(idPlaceholder)) { __typename } }", name: "sessionId"),
    ]

    @Test(
        "the endpoint refuses an alias of the tool with a correction that names the real name",
        arguments: argumentCases)
    func theEndpointRefusesAnAliasOfTheTool(_ argumentCase: ArgumentCase) async throws {
        let reply = try await Setup().run(argumentCase.document)

        #expect(reply.refusesWrongName(correctingTo: argumentCase.name), "errors: \(reply.messages)")
    }

    @Test("each alias of the id of a session works in the tool", arguments: ["sessionId", "sessionID", "session"])
    func eachAliasOfTheIDWorks(_ alias: String) async throws {
        let setup = try Setup()

        let expected = try await setup.call("show session", [("id", setup.id)])
        let answer = try await setup.call("show session", [(alias, setup.id)])

        #expect(answer == expected)
    }

    @Test("the endpoint takes the id of a session by its real name")
    func theEndpointTakesTheID() async throws {
        let setup = try Setup()

        let query = try await setup.run("{ session(id: \(Self.idPlaceholder)) { id } }")

        #expect(try query.object("session")["id"] as? String == setup.id)
    }

    @Test("a mutation of the endpoint takes the id of a session by its real name")
    func theEndpointTakesTheIDInAMutation() async throws {
        let setup = try Setup()

        let mutation = try await setup.run(
            "mutation { updateSession(input: {id: \(Self.idPlaceholder), pinned: true}) { id } }")

        #expect(try mutation.object("updateSession")["id"] as? String == setup.id)
    }

    @Test("the filter of the sessions takes the names of the endpoint in the tool")
    func theToolFilterTakesTheNamesOfTheEndpoint() async throws {
        let setup = try Setup()

        let expected = try await setup.call("list sessions", [])
        let match = try await setup.call("list sessions", [("agentId", Fixtures.agentID)])
        let noMatch = try await setup.call("list sessions", [("agentId", "absent")])

        #expect(match == expected)
        #expect(noMatch != expected, "answer: \(noMatch)")
    }

    // MARK: - A call with no op

    /// One call with no `op`, and the operation that it runs.
    struct InferenceCase: Sendable, CustomTestStringConvertible {
        /// The fields of the call that are text.
        var texts: [String: String] = [:]

        /// The fields of the call that are numbers.
        var numbers: [String: Int] = [:]

        /// The op string of the operation.
        let op: String

        /// Each field of the call.
        var fields: [(String, any ConvertibleToGeneratedContent)] {
            let textFields: [(String, any ConvertibleToGeneratedContent)] = texts.map { ($0.key, $0.value) }
            return textFields + numbers.map { ($0.key, $0.value) }
        }

        /// The name of the case in the test report.
        var testDescription: String { "\(fields.map(\.0).sorted()) to \(op)" }
    }

    /// Calls with no `op` whose keys fit one operation only while the
    /// aliases of that operation are not on each operation of the noun.
    static let inferenceCases = [
        InferenceCase(texts: ["firstMessage": "Fix it."], op: AddSession.opString),
        InferenceCase(texts: ["firstPrompt": "Fix it."], op: ForkSession.opString),
        InferenceCase(numbers: ["first": 1], op: ListExternalSessions.opString),
        InferenceCase(texts: ["cwd": "/work/project"], numbers: ["first": 1], op: ListExternalSessions.opString),
        InferenceCase(texts: ["folder": "/work/project"], numbers: ["first": 1], op: ListExternalSessions.opString),
        InferenceCase(texts: ["folder": "/work/project"], numbers: ["limit": 1], op: ListExternalSessions.opString),
        InferenceCase(texts: ["agent": "codex"], numbers: ["first": 1], op: ListExternalSessions.opString),
        InferenceCase(
            texts: ["agent": "codex", "cwd": "/work/project"], numbers: ["first": 1],
            op: ListExternalSessions.opString),
        InferenceCase(
            texts: ["agent": "codex", "folder": "/work/project"], numbers: ["first": 1],
            op: ListExternalSessions.opString),
        InferenceCase(
            texts: ["agent": "codex", "folder": "/work/project"], numbers: ["limit": 1],
            op: ListExternalSessions.opString),
    ]

    /// Runs a call in a new directory, as a caller session.
    ///
    /// The answer of a start and of a fork has a new id. Thus the result is
    /// the part of the answer before the first digit, which tells the
    /// operation.
    ///
    /// - Parameter fields: The fields of the call, with or with no `op`.
    /// - Returns: The answer, to its first digit.
    /// - Throws: What the tool throws.
    private static func answer(to fields: [(String, any ConvertibleToGeneratedContent)]) async throws -> String {
        let setup = try Setup()
        let payload = GeneratedContent(properties: fields, uniquingKeysWith: { _, new in new })
        let answer = try await Fixtures.asCaller(in: setup.directory) { _ in
            try await setup.tool.call(arguments: payload)
        }
        return String(answer.prefix { !$0.isNumber })
    }

    /// Expects that a call with no `op` gives the answer of the call that
    /// names the operation.
    ///
    /// - Parameters:
    ///   - inferenceCase: The call and its operation.
    ///   - sourceLocation: The position of a failure. The default is the
    ///     position of the caller.
    /// - Throws: What the tool throws.
    private static func expectInference(
        of inferenceCase: InferenceCase, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let named = try await answer(to: [("op", inferenceCase.op)] + inferenceCase.fields)
        let inferred = try await answer(to: inferenceCase.fields)

        #expect(!named.isEmpty, sourceLocation: sourceLocation)
        #expect(inferred == named, sourceLocation: sourceLocation)
    }

    @Test("a call with no op runs the same operation as the call that names it", arguments: inferenceCases)
    func aCallWithNoOpRunsItsOperation(_ inferenceCase: InferenceCase) async throws {
        try await Self.expectInference(of: inferenceCase)
    }

    @Test("a call with no op, a message and a folder runs add session", arguments: ["folder", "cwd"])
    func aCallWithNoOpTakesTheFolderOfAStart(_ name: String) async throws {
        try await Self.expectInference(
            of: InferenceCase(texts: ["message": "Fix it.", name: "/work/project"], op: AddSession.opString))
    }

    // MARK: - The verbs

    @Test("get session and check session are aliases of show session", arguments: ["get session", "check session"])
    func theReadVerbsOfOneSession(_ op: String) async throws {
        let setup = try Setup()

        let expected = try await setup.call("show session", [("id", setup.id)])

        #expect(expected.contains("Title: \"Fix the parser\""), "answer: \(expected)")
        #expect(try await setup.call(op, [("id", setup.id)]) == expected)
    }

    @Test("all sessions is an alias of list sessions")
    func allSessionsGivesTheList() async throws {
        let setup = try Setup()

        let expected = try await setup.call("list sessions", [])

        #expect(expected.contains(setup.id), "answer: \(expected)")
        #expect(try await setup.call("all sessions", []) == expected)
    }

    /// One document that writes a name of a verb of the tool for a field of
    /// the endpoint.
    struct FieldCase: Sendable, CustomTestStringConvertible {
        /// The name that the document writes.
        let alias: String

        /// The real field that the correction names.
        let field: String

        /// The document.
        let document: String

        /// The name of the case in the test report.
        var testDescription: String { "\(alias) to \(field)" }
    }

    /// The names of each verb alias of the tool with the noun, the old long
    /// names of the general query verbs, and `showSession`: the verb `show`
    /// is not in the name of its field. `find` has its own test.
    static let fieldCases = [
        FieldCase(alias: "listSessions", field: "sessions", document: "{ listSessions { items { id } } }"),
        FieldCase(alias: "allSessions", field: "sessions", document: "{ allSessions { items { id } } }"),
        FieldCase(
            alias: "checkSession", field: "session", document: "{ checkSession(id: \(idPlaceholder)) { id } }"),
        FieldCase(alias: "showSession", field: "session", document: "{ showSession(id: \(idPlaceholder)) { id } }"),
        FieldCase(alias: "getSession", field: "session", document: "{ getSession(id: \(idPlaceholder)) { id } }"),
        FieldCase(
            alias: "grepSessions", field: "searchSessions",
            document: "{ grepSessions(query: \"parser\") { nextCursor } }"),
        FieldCase(
            alias: "saveSession", field: "export", document: "{ session(id: \(idPlaceholder)) { saveSession } }"),
        FieldCase(
            alias: "branch", field: "forkSession",
            document: "mutation { branch(input: {id: \(idPlaceholder)}) { id } }"),
        FieldCase(
            alias: "branchSession", field: "forkSession",
            document: "mutation { branchSession(input: {id: \(idPlaceholder)}) { id } }"),
        FieldCase(
            alias: "createShare", field: "addShare",
            document: "mutation { createShare(input: {id: \(idPlaceholder)}) { id } }"),
        FieldCase(
            alias: "refresh", field: "updateShare",
            document: "mutation { refresh(input: {id: \(idPlaceholder)}) { id } }"),
        FieldCase(
            alias: "refreshShare", field: "updateShare",
            document: "mutation { refreshShare(input: {id: \(idPlaceholder)}) { id } }"),
        FieldCase(
            alias: "renameSession", field: "updateSession",
            document: "mutation { renameSession(input: {id: \(idPlaceholder), title: \"new\"}) { id } }"),
        FieldCase(
            alias: "deleteSession", field: "trashSession",
            document: "mutation { deleteSession(input: {id: \(idPlaceholder)}) { id } }"),
    ]

    @Test(
        "the endpoint refuses each verb alias of the tool with a correction that names its field",
        arguments: fieldCases)
    func theEndpointRefusesEachVerbAlias(_ fieldCase: FieldCase) async throws {
        let reply = try await Setup().run(fieldCase.document)

        #expect(reply.refusesWrongName(correctingTo: fieldCase.field), "errors: \(reply.messages)")
    }

    /// `find` is the universal alias of a search (catalog contract) in the
    /// tool: `find sessions` searches the transcripts.
    @Test("find sessions is the search in the tool")
    func findSessionsIsTheSearchInTheTool() async throws {
        let setup = try Setup()

        let search = try await setup.call("search sessions", [("query", "parser")])
        let find = try await setup.call("find sessions", [("query", "parser")])

        #expect(find == search)
    }

    /// The endpoint is strict: `findSessions` is no field, and the correction
    /// names the search.
    @Test("findSessions is refused by the endpoint with a correction that names searchSessions")
    func findSessionsIsRefusedByTheEndpoint() async throws {
        let reply = try await Setup().run("{ findSessions(query: \"parser\") { nextCursor } }")

        #expect(reply.refusesWrongName(correctingTo: "searchSessions"), "errors: \(reply.messages)")
    }
}
