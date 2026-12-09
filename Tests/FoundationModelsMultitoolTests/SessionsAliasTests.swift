// `SessionsAliasTests` — the aliases of the `sessions` tool and of the
// `sessions` GraphQL endpoint are the same (TestudoApp D250): each alias of a
// parameter and each alias of a verb works in the tool and in the endpoint.
//
// Each case uses its own `InMemorySessionDirectory` with a fixed clock.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the shared aliases of ``SessionsTool`` and
/// ``SessionsGraph``.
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

    /// One operation of the tool, and the position of the endpoint that takes
    /// the same parameters.
    struct ParameterCase: Sendable, CustomTestStringConvertible {
        /// The op string.
        let op: String

        /// The position of the endpoint.
        let scope: AliasScope

        /// The name in the endpoint of each parameter that has a different
        /// name there.
        var renamed: [String: String] = [:]

        /// The parameters that this position of the endpoint does not have.
        var absent: Set<String> = []

        /// The name of the case in the test report.
        var testDescription: String { "\(op) and \(scope)" }
    }

    /// The endpoint names of the filters of `list sessions`.
    private static let filterNames = ["agent": "agentId", "parent": "parentId", "startedBy": "startedById"]

    /// The operations that a query, a subscription or a field of a session
    /// does, each with its position.
    private static let queryCases = [
        ParameterCase(
            op: "list sessions", scope: .inputField(type: "SessionFilter", coordinate: "Query.sessions"),
            renamed: filterNames, absent: ["cursor"]),
        ParameterCase(
            op: "list sessions", scope: .inputField(type: "SessionFilter", coordinate: "Query.sessionPage"),
            renamed: filterNames, absent: ["cursor"]),
        ParameterCase(op: "show session", scope: .argument(coordinate: "Query.session")),
        ParameterCase(
            op: "search sessions", scope: .argument(coordinate: "Query.searchSessions"),
            renamed: ["limit": "first", "cursor": "after"]),
        ParameterCase(op: "export session", scope: .argument(coordinate: "Session.export")),
        ParameterCase(op: "read session", scope: .argument(coordinate: "Session.messages"), absent: ["cursor"]),
        ParameterCase(
            op: "list external sessions", scope: .argument(coordinate: "Query.externalSessions"),
            renamed: ["limit": "first", "cursor": "after"]),
        ParameterCase(op: "count external sessions", scope: .argument(coordinate: "Query.externalSessionCounts")),
        ParameterCase(
            op: "read external session", scope: .argument(coordinate: "Subscription.externalSessionUpdates"),
            absent: ["cursor"]),
    ]

    /// The input fields of each mutation that have a different name in the
    /// tool, by the name of the mutation, then by the name in the tool.
    private static let renamedInputFields = [
        "startSession": ["agent": "agentId", "folder": "cwd"],
    ]

    /// The operations that a mutation does, each with the input object of the
    /// mutation. `updateMessage` has no operation of the tool (a mark as read
    /// is only in the endpoint), so its input is in ``endpointParameterCases``.
    private static let mutationCases = SessionsGraphMutation.all.compactMap { mutation in
        mutation.toolOpString.map { op in
            ParameterCase(
                op: op,
                scope: .inputField(type: mutation.inputName, coordinate: "Mutation.\(mutation.name)"),
                renamed: renamedInputFields[mutation.name] ?? [:])
        }
    }

    /// Each case of the parameters.
    static let parameterCases = queryCases + mutationCases

    /// The aliases of the parameters of each operation, by the op string,
    /// then by the name in the tool. A parameter that is not here has no
    /// alias.
    ///
    /// The tool and the endpoint read one table. Thus the aliases are text
    /// here: a comparison of only the two sides does not find an alias that
    /// goes out of the table.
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

    @Test("the tool and the endpoint accept each name of each parameter", arguments: parameterCases)
    func theTwoSidesAcceptEachParameterName(_ parameterCase: ParameterCase) throws {
        let expected = try #require(Self.parameterAliases[parameterCase.op])
        let operation = try #require(
            try Setup().tool.operationDescriptors.first { $0.opString == parameterCase.op })

        #expect(Set(expected.keys).isSubset(of: operation.parameters.map(\.name)))
        for parameter in operation.parameters {
            let names = (expected[parameter.name] ?? []).union([parameter.name])
            let field = parameterCase.renamed[parameter.name] ?? parameter.name
            let endpointAliases = SessionsGraph.rules.aliases.aliases(of: field, in: parameterCase.scope)

            #expect(Set([parameter.name] + parameter.aliases) == names, "tool: \(parameter.name)")
            if !parameterCase.absent.contains(parameter.name) {
                #expect(Set([field] + endpointAliases) == names, "endpoint: \(field)")
            }
        }
    }

    /// One argument or input field of the endpoint at a position that no
    /// operation of the tool has.
    struct EndpointParameterCase: Sendable, CustomTestStringConvertible {
        /// The name.
        let name: String

        /// The position.
        let scope: AliasScope

        /// The aliases.
        let aliases: Set<String>

        /// The name of the case in the test report.
        var testDescription: String { "\(name) in \(scope)" }
    }

    /// The arguments and the input fields at the positions that no operation
    /// of the tool has, each with its aliases.
    static let endpointParameterCases = [
        EndpointParameterCase(
            name: "fromSession", scope: .inputField(type: "SendMessageInput", coordinate: "Mutation.sendMessage"),
            aliases: ["fromSessionId", "from_session"]),
        EndpointParameterCase(name: "sessionId", scope: .argument(coordinate: "Query.inbox"), aliases: ["id", "session"]),
        EndpointParameterCase(
            name: "sessionId",
            scope: .inputField(type: "UpdateMessageInput", coordinate: "Mutation.updateMessage"),
            aliases: ["sessionID", "session"]),
        EndpointParameterCase(
            name: "session", scope: .argument(coordinate: "Query.searchSessions"),
            aliases: ["sessionId", "sessionID"]),
        EndpointParameterCase(
            name: "after", scope: .argument(coordinate: "Query.searchSessions"), aliases: ["cursor"]),
        EndpointParameterCase(name: "after", scope: .argument(coordinate: "Query.sessionPage"), aliases: ["cursor"]),
        EndpointParameterCase(name: "after", scope: .argument(coordinate: "Subscription.changes"), aliases: ["since"]),
        EndpointParameterCase(
            name: "after", scope: .argument(coordinate: "Query.externalSessions"), aliases: ["cursor"]),
        EndpointParameterCase(
            name: "folder", scope: .argument(coordinate: "Subscription.externalSessionChanges"), aliases: ["cwd"]),
    ]

    @Test("the endpoint accepts each name at the positions that only it has", arguments: endpointParameterCases)
    func theEndpointAcceptsItsOwnParameterNames(_ parameterCase: EndpointParameterCase) {
        let aliases = SessionsGraph.rules.aliases.aliases(of: parameterCase.name, in: parameterCase.scope)

        #expect(Set(aliases) == parameterCase.aliases)
    }

    @Test(
        "each alias of the id of a session works in the tool and in the endpoint",
        arguments: ["sessionId", "sessionID", "session"])
    func eachAliasOfTheIDWorks(_ alias: String) async throws {
        let setup = try Setup()

        let expected = try await setup.call("show session", [("id", setup.id)])
        let answer = try await setup.call("show session", [(alias, setup.id)])
        let query = try await setup.run("{ session(\(alias): \(Self.idPlaceholder)) { id } }")
        let mutation = try await setup.run(
            "mutation { updateSession(input: {\(alias): \(Self.idPlaceholder), pinned: true}) { id } }")

        #expect(answer == expected)
        #expect(try query.object("session")["id"] as? String == setup.id)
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

    @Test("the filter of the sessions takes the names of the tool in the endpoint")
    func theEndpointFilterTakesTheNamesOfTheTool() async throws {
        let setup = try Setup()

        let reply = try await setup.run("{ sessions(filter: {agent: \"\(Fixtures.agentID)\"}) { id } }")

        #expect(try reply.list("sessions").map { $0["id"] as? String } == [setup.id])
        #expect(reply.rewrote("agent", to: "agentId"), "rewrites: \(reply.rewrites)")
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

    /// One document that writes the endpoint name of a verb of the tool.
    struct FieldCase: Sendable, CustomTestStringConvertible {
        /// The name that the document writes.
        let alias: String

        /// The field that the name reaches.
        let field: String

        /// The document.
        let document: String

        /// The codes of the response. A host with no searcher, exporter or
        /// sharer refuses the work with the code of the field.
        var codes: [String] = []

        /// The name of the case in the test report.
        var testDescription: String { "\(alias) to \(field)" }
    }

    /// The endpoint names of each verb alias of the tool, and `showSession`:
    /// the verb `show` is not in the name of its field. A mutation takes a
    /// verb alias alone, and with the noun. `find` has its own test.
    static let fieldCases = [
        FieldCase(alias: "allSessions", field: "sessions", document: "{ allSessions { id } }"),
        FieldCase(
            alias: "checkSession", field: "session", document: "{ checkSession(id: \(idPlaceholder)) { id } }"),
        FieldCase(alias: "showSession", field: "session", document: "{ showSession(id: \(idPlaceholder)) { id } }"),
        FieldCase(alias: "getSession", field: "session", document: "{ getSession(id: \(idPlaceholder)) { id } }"),
        FieldCase(
            alias: "grepSessions", field: "searchSessions",
            document: "{ grepSessions(query: \"parser\") { nextCursor } }", codes: ["MISSING_SEARCHER"]),
        FieldCase(
            alias: "saveSession", field: "export", document: "{ session(id: \(idPlaceholder)) { saveSession } }",
            codes: ["MISSING_EXPORTER"]),
        FieldCase(
            alias: "branch", field: "forkSession",
            document: "mutation { branch(input: {id: \(idPlaceholder)}) { id } }"),
        FieldCase(
            alias: "branchSession", field: "forkSession",
            document: "mutation { branchSession(input: {id: \(idPlaceholder)}) { id } }"),
        FieldCase(
            alias: "createShare", field: "addShare",
            document: "mutation { createShare(input: {id: \(idPlaceholder)}) { id } }",
            codes: ["SHARING_UNAVAILABLE"]),
        FieldCase(
            alias: "refresh", field: "updateShare",
            document: "mutation { refresh(input: {id: \(idPlaceholder)}) { id } }",
            codes: ["SHARING_UNAVAILABLE"]),
        FieldCase(
            alias: "refreshShare", field: "updateShare",
            document: "mutation { refreshShare(input: {id: \(idPlaceholder)}) { id } }",
            codes: ["SHARING_UNAVAILABLE"]),
        FieldCase(
            alias: "renameSession", field: "updateSession",
            document: "mutation { renameSession(input: {id: \(idPlaceholder), title: \"new\"}) { id } }"),
    ]

    @Test("the endpoint takes each verb alias of the tool", arguments: fieldCases)
    func theEndpointTakesEachVerbAlias(_ fieldCase: FieldCase) async throws {
        let reply = try await Setup().run(fieldCase.document)

        #expect(reply.codes == fieldCase.codes, "errors: \(reply.messages)")
        #expect(reply.rewrote(fieldCase.alias, to: fieldCase.field), "rewrites: \(reply.rewrites)")
    }

    @Test("pagedSessions and sessionsPage are aliases of sessionPage", arguments: ["pagedSessions", "sessionsPage"])
    func theNamesOfTheSessionPage(_ name: String) async throws {
        let setup = try Setup()

        let reply = try await setup.run("{ \(name) { sessions { id } } }")
        let page = try reply.object(name)

        #expect((page["sessions"] as? [[String: Any]])?.map { $0["id"] as? String } == [setup.id])
        #expect(reply.rewrote(name, to: "sessionPage"), "rewrites: \(reply.rewrites)")
    }

    /// `find` is the universal alias of a search (catalog contract): the tool
    /// and the endpoint search the transcripts.
    @Test("find is the search in the tool and in the endpoint")
    func findKeepsItsTwoMeanings() async throws {
        let setup = try Setup()

        let search = try await setup.call("search sessions", [("query", "parser")])
        let find = try await setup.call("find sessions", [("query", "parser")])
        let reply = try await setup.run("{ findSessions(query: \"parser\") { nextCursor } }")

        #expect(find == search)
        #expect(reply.rewrote("findSessions", to: "searchSessions"), "rewrites: \(reply.rewrites)")
    }
}
