// `GraphQLFieldMarksCoverageTests` — the field marks of each GraphQL group of
// the package: `sessions`, `mcpServers`, `files`, `snapshots`, `git` and
// `environment`. Each root field and each feed of a group has a mark, so the
// gate never gives a mutation of a group to `checkUnresolved`, and each
// mutation has the facts of the operations whose work it does.
//
// The marks read only the schema and the declarations of the operations, so
// no case needs a session, a server or a repository.

import Foundation
import FoundationModelsExtras
import FoundationModelsHooks
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the field marks of each group of the package.
@Suite("GraphQLFieldMarksCoverageTests", .ownsTemporaryDirectories)
struct GraphQLFieldMarksCoverageTests {
    /// A group of the package.
    enum Group: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The `sessions` endpoint. It has no group yet, so its marks are the
        /// marks of the endpoint.
        case sessions

        /// The `mcpServers` group.
        case mcpServers

        /// The `files` group.
        case files

        /// The `snapshots` group.
        case snapshots

        /// The `git` group.
        case git

        /// The `environment` group.
        case environment

        /// The name of the case in the test report.
        var testDescription: String { rawValue }
    }

    /// The name of each temporary folder of a test.
    private static let testDirectoryName = "GraphQLFieldMarksCoverageTests"

    /// Gives the endpoint of a group, the marks of the group (the marks of its
    /// catalog group, or of the endpoint for `sessions`), and its catalog
    /// group.
    ///
    /// - Parameter group: The group.
    /// - Returns: The endpoint, the marks and the catalog group.
    static func endpoint(
        _ group: Group
    ) -> (endpoint: any GraphQLEndpoint, marks: GraphQLFieldMarks, catalogGroup: GraphQLCatalogGroup) {
        switch group {
        case .sessions:
            let sessions = SessionsGraph.endpoint(of: InMemorySessionDirectory(now: { Date(timeIntervalSince1970: 0) }))
            return (sessions, sessions.fieldMarks, sessions.catalogGroup)
        case .mcpServers:
            let servers = MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage()))
            return (servers, servers.catalogGroup.fieldMarks, servers.catalogGroup)
        case .files:
            let files = FilesGraphTests.Setup().graph
            return (files, files.catalogGroup.fieldMarks, files.catalogGroup)
        case .snapshots:
            let snapshots = SnapshotsGraph(
                store: SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: testDirectoryName)),
                sessionKey: { _ in nil })
            return (snapshots, snapshots.catalogGroup.fieldMarks, snapshots.catalogGroup)
        case .git:
            let git = GitGraph(root: TestSupport.makeTemporaryDirectory(named: testDirectoryName), deniedPaths: .none)
            return (git, git.catalogGroup.fieldMarks, git.catalogGroup)
        case .environment:
            let environment = EnvironmentGraph()
            return (environment, environment.catalogGroup.fieldMarks, environment.catalogGroup)
        }
    }

    /// Gives the coordinate of each root field of an endpoint, for example
    /// `Mutation.trashSession`.
    ///
    /// - Parameters:
    ///   - endpoint: The endpoint.
    ///   - roots: The root types to read. The default is each root type.
    /// - Returns: The coordinates, sorted.
    /// - Throws: The error of a schema that does not build.
    private static func rootFields(
        of endpoint: any GraphQLEndpoint, roots: Set<String> = ["Query", "Mutation", "Subscription"]
    ) throws -> [String] {
        let schema = try buildSchema(source: endpoint.schema)
        let types = [schema.queryType, schema.mutationType, schema.subscriptionType].compactMap { $0 }
        return try types.filter { roots.contains($0.name) }.flatMap { type in
            try type.fields().keys.map { name in "\(type.name).\(name)" }
        }.sorted()
    }

    /// The separate check of the feeds that the coordinator asked for. The
    /// table of the marks (``rootFieldMarks``) checks each root field too.
    @Test("each feed of each group has a mark", arguments: Group.allCases)
    func eachFeedHasAMark(_ group: Group) throws {
        let (endpoint, marks, _) = Self.endpoint(group)

        let unmarked = try Self.rootFields(of: endpoint, roots: ["Subscription"]).filter { marks[$0] == nil }

        #expect(unmarked == [])
    }

    @Test("the graph group check finds no problem in git and environment", arguments: [Group.git, .environment])
    func eachGraphGroupConforms(_ group: Group) async throws {
        let catalogGroup = try #require(Self.graphGroup(group))

        #expect(await GraphQLCatalogGroupConformance.problems(graphGroup: catalogGroup) == [])
    }

    /// Gives the catalog group of a group of the form `graph`.
    ///
    /// - Parameter group: The group: `git` or `environment`.
    /// - Returns: The catalog group, or `nil` for a group of another form.
    private static func graphGroup(_ group: Group) -> GraphQLCatalogGroup? {
        switch group {
        case .git: GitGraph(root: TestSupport.makeTemporaryDirectory(named: testDirectoryName), deniedPaths: .none).catalogGroup
        case .environment: EnvironmentGraph().catalogGroup
        case .sessions, .mcpServers, .files, .snapshots: nil
        }
    }

    @Test("the mcpServers group gives the marks of its endpoint")
    func theServersGroupGivesTheMarksOfItsEndpoint() {
        let servers = MCPServersGraph.endpoint(of: MCPServerRegistry(storage: InMemoryMCPServerStorage()))

        #expect(servers.catalogGroup.fieldMarks == servers.fieldMarks)
    }

    // MARK: - What a model may change in each group

    /// The end of a line of a mutation that a model and a child run can
    /// change (`GraphQLCatalogGroupConformance.modelChanges(of:)`).
    private static let openToEachRun = "; a child run can too."

    /// Gives the line of `GraphQLCatalogGroupConformance.modelChanges(of:)`
    /// for a mutation that a model and a child run can change.
    ///
    /// - Parameters:
    ///   - field: The name of the mutation, for example `addFile`.
    ///   - group: The group.
    ///   - operations: The op strings of the operations of the mark, the main
    ///     operation first.
    /// - Returns: The line.
    private static func openChange(_ field: String, in group: Group, _ operations: String) -> String {
        "A model may change Mutation.\(field) in the group \(group.rawValue) (\(operations))\(openToEachRun)"
    }

    /// Gives the one line of a group with no mutation that is open to a model.
    ///
    /// - Parameter group: The group.
    /// - Returns: The line.
    private static func noChange(in group: Group) -> String {
        "No mutation of the group \(group.rawValue) is open to a model."
    }

    /// What a model may change in each group: the behavior of `main` before
    /// 2026-12-09, when a model and a child run could run each mutation of
    /// each group through `graphql` (/tmp/sah-shared/model-change-rule.md).
    static let modelChanges: [Group: [String]] = [
        .files: [
            openChange("addFile", in: .files, "write file"), openChange("addFolder", in: .files, "write file"),
            openChange("patchFiles", in: .files, "edit file"),
            openChange("removeFile", in: .files, "trash file, edit file"),
            openChange("removeFolder", in: .files, "trash file, edit file"),
            openChange("trashFile", in: .files, "trash file"),
            openChange("updateFile", in: .files, "edit file"),
        ],
        .snapshots: [
            openChange("rollbackSnapshot", in: .snapshots, "rollback snapshot"),
            openChange("rollbackTimeline", in: .snapshots, "rollback snapshot"),
            openChange("takeSnapshot", in: .snapshots, "take snapshot"),
        ],
        .sessions: [
            openChange("addSession", in: .sessions, "add session"),
            openChange("addShare", in: .sessions, "add share, show share, read session, read message"),
            openChange("continueExternalSession", in: .sessions, "continue external session, read external session"),
            openChange("emptyTrash", in: .sessions, "empty trash"),
            openChange("forkSession", in: .sessions, "fork session, read session, read message"),
            openChange("rebuildExternalSessionIndex", in: .sessions, "rebuild external session index"),
            openChange("removeShare", in: .sessions, "remove share"),
            openChange("replyMessage", in: .sessions, "reply message"),
            openChange("restoreSession", in: .sessions, "restore session"),
            openChange("sendMessage", in: .sessions, "send message"),
            openChange("startSession", in: .sessions, "add session"),
            openChange("tagSession", in: .sessions, "tag session"),
            openChange("trashSession", in: .sessions, "trash session"),
            openChange("untagSession", in: .sessions, "untag session"),
            openChange("updateMessage", in: .sessions, "read inbox"),
            openChange("updateSession", in: .sessions, "edit session, tag session, untag session"),
            openChange("updateShare", in: .sessions, "edit share, show share"),
        ],
        .mcpServers: [
            openChange("addMCPServer", in: .mcpServers, "add mcp server"),
            openChange("emptyTrash", in: .mcpServers, "empty trash"),
            openChange("restoreMCPServer", in: .mcpServers, "restore mcp server"),
            openChange("trashMCPServer", in: .mcpServers, "trash mcp server"),
            openChange(
                "updateMCPServer", in: .mcpServers,
                "edit mcp server, enable mcp server, disable mcp server, tag mcp server, untag mcp server"),
        ],
        .git: [noChange(in: .git)],
        .environment: [noChange(in: .environment)],
    ]

    @Test(
        "a model and a child run may change each mutation of each group, as before 2026-12-09",
        arguments: Group.allCases)
    func whatAModelMayChange(_ group: Group) {
        let catalogGroup = Self.endpoint(group).catalogGroup

        #expect(GraphQLCatalogGroupConformance.modelChanges(of: catalogGroup) == Self.modelChanges[group])
    }

    // MARK: - The operations and the facts of each root field

    /// The operations and the facts of the mark of one root field.
    struct RootFieldMark: Sendable, CustomTestStringConvertible {
        /// The group of the field.
        let group: Group

        /// The coordinate of the field, for example `Mutation.tagSession`.
        let coordinate: String

        /// The op strings of the operations of the mark, the main operation
        /// first. None for a read with no operation.
        let operations: [String]

        /// The facts of the operations.
        let facts: Set<OperationFact>

        /// The name of the case in the test report.
        var testDescription: String { "\(group.rawValue) \(coordinate)" }
    }

    /// Makes the marks of the root fields of a group.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - marks: The operations and the facts, by the coordinate of the field.
    /// - Returns: The marks.
    private static func marks(
        of group: Group, _ marks: [String: ([String], Set<OperationFact>)]
    ) -> [RootFieldMark] {
        marks.sorted { $0.key < $1.key }.map { coordinate, mark in
            RootFieldMark(group: group, coordinate: coordinate, operations: mark.0, facts: mark.1)
        }
    }

    /// A read with no operation.
    private static let noOperation: ([String], Set<OperationFact>) = ([], [])

    /// One read operation.
    ///
    /// - Parameter opString: The op string.
    /// - Returns: The operation and its fact.
    private static func read(_ opString: String) -> ([String], Set<OperationFact>) {
        ([opString], [.read])
    }

    /// The marks of the root fields of `sessions`.
    static let sessionsMarks = marks(
        of: .sessions,
        [
            "Query.sessions": read("list sessions"),
            "Query.pinnedSessions": read("list sessions"), "Query.recentSessions": read("list sessions"),
            "Query.unreadableFolders": read("list sessions"), "Query.searchSessions": read("search sessions"),
            "Query.session": read("show session"), "Query.share": (["show share"], [.read, .network]),
            "Query.inbox": read("read inbox"), "Query.message": read("read message"),
            "Query.messages": (["read session", "read inbox", "read message"], [.read]),
            "Query.cursor": noOperation,
            "Query.externalSessions": read("list external sessions"),
            "Query.externalSessionCounts": read("count external sessions"),
            "Mutation.addSession": (["add session"], [.read, .change, .delegate]),
            "Mutation.startSession": (["add session"], [.read, .change, .delegate]),
            "Mutation.updateSession": (["edit session", "tag session", "untag session"], [.read, .change]),
            "Mutation.tagSession": (["tag session"], [.read, .change]),
            "Mutation.untagSession": (["untag session"], [.read, .change]),
            "Mutation.trashSession": (["trash session"], [.read, .change]),
            "Mutation.restoreSession": (["restore session"], [.read, .change]),
            "Mutation.emptyTrash": (["empty trash"], [.read, .change, .delete]),
            "Mutation.forkSession": (["fork session", "read session", "read message"], [.read, .change, .delegate]),
            "Mutation.sendMessage": (["send message"], [.read, .change, .send, .delegate]),
            "Mutation.replyMessage": (["reply message"], [.read, .change, .send, .delegate]),
            "Mutation.updateMessage": (["read inbox"], [.read, .change]),
            "Mutation.addShare": (
                ["add share", "show share", "read session", "read message"], [.read, .change, .send, .network]),
            "Mutation.updateShare": (["edit share", "show share"], [.read, .change, .send, .network]),
            "Mutation.removeShare": (["remove share"], [.read, .change, .delete, .network]),
            "Mutation.continueExternalSession": (
                ["continue external session", "read external session"], [.read, .change, .delegate]),
            "Mutation.rebuildExternalSessionIndex": (["rebuild external session index"], [.change, .delete]),
            "Subscription.changes": read("list sessions"),
            "Subscription.externalSessionChanges": read("list external sessions"),
            "Subscription.externalSessionUpdates": read("read external session"),
        ])

    /// The marks of the root fields of `mcpServers`.
    static let serversMarks = marks(
        of: .mcpServers,
        [
            "Query.mcpServers": read("list mcp servers"), "Query.mcpServer": read("show mcp server"),
            "Query.searchMCPServers": read("search mcp servers"), "Query.diagnostics": read("list diagnostics"),
            "Query.cursor": noOperation,
            "Mutation.addMCPServer": (["add mcp server"], Set(OperationFact.allCases)),
            "Mutation.updateMCPServer": (
                ["edit mcp server", "enable mcp server", "disable mcp server", "tag mcp server", "untag mcp server"],
                Set(OperationFact.allCases)
            ),
            "Mutation.trashMCPServer": (["trash mcp server"], [.read, .change, .network]),
            "Mutation.restoreMCPServer": (["restore mcp server"], Set(OperationFact.allCases)),
            "Mutation.emptyTrash": (["empty trash"], [.read, .change, .delete]),
            "Subscription.changes": read("list mcp servers"),
        ])

    /// The marks of the root fields of `files`.
    static let filesMarks = marks(
        of: .files,
        [
            "Query.files": read("list files"), "Query.file": read("list files"), "Query.diffs": read("list files"),
            "Query.diff": read("list files"), "Query.search": read("search files"), "Query.glob": read("search files"),
            "Query.grep": read("search files"), "Query.cursor": noOperation,
            "Mutation.addFile": (["write file"], [.read, .change]),
            "Mutation.updateFile": (["edit file"], [.read, .change, .delete]),
            "Mutation.removeFile": (["trash file", "edit file"], [.read, .change, .delete]),
            "Mutation.patchFiles": (["edit file"], [.read, .change, .delete]),
            "Mutation.addFolder": (["write file"], [.read, .change]),
            "Mutation.removeFolder": (["trash file", "edit file"], [.read, .change, .delete]),
            "Mutation.trashFile": (["trash file"], [.read, .change]),
            "Subscription.changes": read("list files"),
        ])

    /// The marks of the root fields of `snapshots`.
    static let snapshotsMarks = marks(
        of: .snapshots,
        [
            "Query.checkpoints": read("list snapshots"), "Query.checkpoint": read("list snapshots"),
            "Query.snapshots": read("list snapshots"), "Query.snapshot": read("list snapshots"),
            "Query.cursor": noOperation,
            "Mutation.takeSnapshot": (["take snapshot"], [.read, .change]),
            "Mutation.rollbackSnapshot": (["rollback snapshot"], [.read, .change, .delete]),
            "Mutation.rollbackTimeline": (["rollback snapshot"], [.read, .change, .delete]),
            "Subscription.changes": read("list snapshots"),
        ])

    /// The marks of the root fields of `git`: each one runs the read of the
    /// verb of a snippet that does the same work.
    static let gitMarks = marks(
        of: .git,
        [
            "Query.status": read("status git"), "Query.branches": read("branches git"),
            "Query.branch": read("branches git"), "Query.commit": read("commit git"),
            "Query.commits": read("log git"), "Query.changes": read("changes git"),
            "Query.blame": read("blame git"), "Query.diff": read("diff git"),
        ])

    /// The marks of the root fields of `environment`: each one runs the read
    /// of the verb of a snippet that does the same work.
    static let environmentMarks = marks(
        of: .environment,
        [
            "Query.now": read("now environment"), "Query.os": read("os environment"),
            "Query.variables": read("variables environment"),
        ])

    /// The marks of each root field of each group.
    static let rootFieldMarks =
        sessionsMarks + serversMarks + filesMarks + snapshotsMarks + gitMarks + environmentMarks

    @Test("each root field has the operations of its mark", arguments: rootFieldMarks)
    func eachRootFieldHasItsOperations(_ field: RootFieldMark) {
        let mark = Self.endpoint(field.group).marks[field.coordinate]

        #expect(mark?.operations.map(\.op) == field.operations)
    }

    @Test("each root field has the facts of its operations", arguments: rootFieldMarks)
    func eachRootFieldHasItsFacts(_ field: RootFieldMark) {
        let mark = Self.endpoint(field.group).marks[field.coordinate]

        #expect(Set(mark?.operations.flatMap(\.facts) ?? []) == field.facts)
    }

    @Test("the table of the marks names each root field of each group", arguments: Group.allCases)
    func theTableNamesEachRootField(_ group: Group) throws {
        let named = Self.rootFieldMarks.filter { $0.group == group }.map(\.coordinate).sorted()

        #expect(try Self.rootFields(of: Self.endpoint(group).endpoint) == named)
    }

    // MARK: - No mutation is an unmarked mutation

    /// Gives a literal of an input type: the required fields of an input
    /// object, the first value of an enum, one item of a list, and a plain
    /// value of a scalar.
    ///
    /// - Parameter type: The input type.
    /// - Returns: The literal, in GraphQL syntax.
    /// - Throws: The error of an input object whose fields do not build.
    private static func literal(of type: any GraphQLInputType) throws -> String {
        switch type {
        case let nonNull as GraphQLNonNull:
            return try literal(of: try #require(nonNull.ofType as? any GraphQLInputType))
        case let list as GraphQLList:
            return "[\(try literal(of: try #require(list.ofType as? any GraphQLInputType)))]"
        case let object as GraphQLInputObjectType:
            let required = try object.fields().filter { $0.value.type is GraphQLNonNull }.sorted { $0.key < $1.key }
            let fields = try required.map { name, field in "\(name): \(try literal(of: field.type))" }
            return "{ \(fields.joined(separator: ", ")) }"
        case let enumType as GraphQLEnumType:
            return try #require(enumType.values.first?.name)
        case let scalar as GraphQLScalarType:
            return scalarLiterals[scalar.name] ?? #""x""#
        default:
            Issue.record("The input type \(type) has no literal.")
            return ""
        }
    }

    /// The literal of each scalar that is not a text.
    private static let scalarLiterals = ["Int": "1", "Float": "1.0", "Boolean": "true"]

    /// Gives a document that runs one mutation with each required argument,
    /// and selects `__typename` when the field gives no leaf (a scalar or an
    /// enum).
    ///
    /// - Parameters:
    ///   - coordinate: The coordinate of the mutation, for example
    ///     `Mutation.tagSession`.
    ///   - endpoint: The endpoint.
    /// - Returns: The document.
    /// - Throws: The error of a schema that does not build.
    private static func document(of coordinate: String, on endpoint: any GraphQLEndpoint) throws -> String {
        let schema = try buildSchema(source: endpoint.schema)
        let name = String(coordinate.dropFirst("Mutation.".count))
        let mutation = try #require(schema.mutationType)
        let field = try #require(try mutation.fields()[name])
        let arguments = try field.args.filter { $0.value.type is GraphQLNonNull }.map { name, argument in
            "\(name): \(try literal(of: argument.type))"
        }
        let argumentText = arguments.isEmpty ? "" : "(\(arguments.joined(separator: ", ")))"
        let selection = getNamedType(type: field.type) is any GraphQLLeafType ? "" : " { __typename }"
        return "mutation { \(name)\(argumentText)\(selection) }"
    }

    @Test(
        "each mutation of each group runs through the gate, and none is an unmarked mutation",
        arguments: rootFieldMarks.filter { $0.coordinate.hasPrefix("Mutation.") })
    func eachMutationIsMarked(_ field: RootFieldMark) async throws {
        let endpoint = Self.endpoint(field.group).endpoint
        let document = try Self.document(of: field.coordinate, on: endpoint)
        try FileContentMarksTests.requireValid(document, on: endpoint)

        let denial = await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: endpoint,
            schema: GraphQLGateSchema(endpoint: endpoint), viewer: nil, checks: [],
            isChildRun: false, refusesUnknownCaller: false, nameHints: [:])

        #expect(denial == nil, "denial: \(String(describing: denial))")
    }

    // MARK: - The work that the gate gives to a check

    /// A check that denies each field that runs an operation. The code of the
    /// denial is the facts of the field, sorted and joined with a comma, and
    /// the message is the arguments of the field, so that a case reads the
    /// work that the gate gives.
    struct EchoingCheck: GraphQLFieldCheck {
        /// Denies the field with its facts and its arguments.
        ///
        /// - Parameter work: The field and its operations.
        /// - Returns: The denial.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            let facts = Set(work.operations.flatMap(\.facts)).map(\.rawValue).sorted()
            return GraphQLFieldDenial(code: facts.joined(separator: ","), message: work.argumentsJSON)
        }
    }

    /// Runs the gate on a document with ``EchoingCheck``.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - group: The group of the endpoint.
    /// - Returns: The denial, or `nil` when no field runs an operation.
    private static func work(of document: String, in group: Group) async -> GraphQLFieldDenial? {
        await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: endpoint(group).endpoint,
            schema: GraphQLGateSchema(endpoint: endpoint(group).endpoint), viewer: nil,
            checks: [EchoingCheck()], isChildRun: false, refusesUnknownCaller: false, nameHints: [:])
    }

    @Test(
        "a rename, a pin and a tag of a session have the facts read and change only",
        arguments: [
            #"mutation { updateSession(input: { id: "s", title: "t" }) { id } }"#,
            #"mutation { updateSession(input: { id: "s", pinned: true }) { id } }"#,
            #"mutation { tagSession(input: { id: "s", tags: ["a"] }) { id } }"#,
        ])
    func aPlainEditOfASessionIsAReadAndAChangeOnly(_ document: String) async {
        let facts = await Self.work(of: document, in: .sessions)?.code.split(separator: ",")

        #expect(Set(facts ?? []) == [Substring(OperationFact.read.rawValue), Substring(OperationFact.change.rawValue)])
    }

    @Test("an edit of the url of an MCP server has the fact network")
    func anEditThatContactsAServerHasNetwork() async {
        let document = #"mutation { updateMCPServer(input: { id: "a", url: "https://a.test" }) { id } }"#

        let facts = await Self.work(of: document, in: .mcpServers)?.code.split(separator: ",")

        #expect(facts?.contains(Substring(OperationFact.network.rawValue)) == true)
    }

    @Test(
        "a search and a page give limit and cursor with their names in the tool",
        arguments: [
            #"{ searchSessions(query: "a", first: 2, after: "c") { nextCursor } }"#,
            #"{ externalSessions(first: 2, after: "c") { nextCursor } }"#,
            #"{ sessions(first: 2, after: "c") { nextCursor } }"#,
            #"{ recentSessions(first: 2, after: "c") { nextCursor } }"#,
        ])
    func aSearchGivesTheNamesOfTheTool(_ document: String) async throws {
        let arguments = try #require(await Self.work(of: document, in: .sessions)?.message)

        #expect(arguments.contains(#""limit":2"#) && arguments.contains(#""cursor":"c""#))
    }

    @Test(
        "the text of a hit of a search of one session gives that session as the id of read session",
        arguments: [
            #"{ searchSessions(query: "a", session: "s1") { items { hits { snippet } } } }"#,
            #"{ searchSessions(query: "a", session: "s1") { items { hits { terms } } } }"#,
        ])
    func theTextOfAHitGivesTheSessionId(_ document: String) async throws {
        let arguments = try #require(await Self.work(of: document, in: .sessions)?.message)

        #expect(arguments.contains(#""id":"s1""#))
    }

    @Test("messages gives its sessionId as the id of read session")
    func theMessagesOfASessionGiveTheSessionId() async throws {
        let document = #"{ messages(sessionId: "s1") { total } }"#

        let arguments = try #require(await Self.work(of: document, in: .sessions)?.message)

        #expect(arguments.contains(#""id":"s1""#))
    }

    @Test("startSession gives the agent and the folder of add session with their names in the tool")
    func startSessionGivesTheNamesOfTheTool() async throws {
        let document = #"mutation { startSession(input: { agentId: "a", cwd: "w", message: "m" }) { id } }"#

        let arguments = try #require(await Self.work(of: document, in: .sessions)?.message)

        #expect(arguments.contains(#""agent":"a""#) && arguments.contains(#""folder":"w""#))
    }
}
