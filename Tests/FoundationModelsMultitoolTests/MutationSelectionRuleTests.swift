// `MutationSelectionRuleTests` — a mutation gives no data that a rule on a
// read protects (card ^xybq31d): the content decides, not the door.
//
// - The selection of the object that a mutation returns meets the read of that
//   object, as the selection of a query does. A denied read refuses the whole
//   document before the mutation runs. A caller that can change and cannot read
//   selects only `id`.
// - `add share` runs `read session` and `read message`, because the link of a share gives the
//   transcript.
//
// Each case uses `PersonRule`, as the rule gate of a host selects a call, and
// tells if the change ran.

import Foundation
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the rules on the data that a mutation returns.
@Suite("MutationSelectionRuleTests", .ownsTemporaryDirectories)
struct MutationSelectionRuleTests {
    /// The name of each temporary folder of a test.
    private static let testDirectoryName = "MutationSelectionRuleTests"

    /// The title of the session that a case changes.
    private static let title = "Heliotrope plan"

    /// The title that a change gives the session.
    private static let newTitle = "New plan"

    /// The tag that the session has.
    private static let oldTag = "old"

    /// The tag that a change gives the session.
    private static let newTag = "new"

    /// A rule that selects no call of a case.
    private static let otherRule = PersonRule(commands: ["rebuild external session index"])

    /// Runs a document of one group on the composed schema, under a rule.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - group: The real group of an endpoint.
    ///   - session: The session of the call.
    ///   - rule: The rule.
    /// - Returns: The JSON text of the response.
    /// - Throws: A fault of the composition or of the call.
    private static func response(
        to document: String, of group: GraphQLCatalogGroup, session: String, under rule: PersonRule
    ) async throws -> String {
        let gate = ComposedGraphQLGate(
            checks: [rule.fieldCheck], isChildRun: false, sessionGroups: nil, folderCheck: nil)
        let endpoint = try ComposedGraphQLEndpoint(groups: [group], gate: gate).with(session: session, gate: gate)
        return try await asRootModel {
            try await endpoint.execute(query: document, variables: [:], operationName: nil, viewer: nil)
        }
    }

    /// The code of the first error of a response.
    ///
    /// - Parameter json: The response.
    /// - Returns: The code, or `nil` for a response with no error.
    /// - Throws: A response that is not JSON.
    private static func firstCode(of json: String) throws -> String? {
        try JSONDecoder().decode(ComposedGraphQLPrePassTests.Response.self, from: Data(json.utf8)).firstCode
    }

    // MARK: - The sessions

    /// The sessions of one case.
    struct Sessions: Sendable {
        /// The directory of the sessions.
        let directory: InMemorySessionDirectory

        /// The `sessions` tool.
        let tool: SessionsTool

        /// The sharer of the sessions.
        let sharer: RecordingSessionSharer

        /// The session that a case changes. It has a title and a tag.
        let target: ULID

        /// Another session, which no case changes.
        let other: ULID

        /// Calls the tool `graphql` of a session with a rule.
        ///
        /// - Parameters:
        ///   - selection: The selection below the mutation group `sessions`,
        ///     with `$target` and `$other` for the ids.
        ///   - rule: The rule.
        /// - Returns: The JSON text of the response.
        /// - Throws: A fault of the mount or of the call.
        func change(_ selection: String, under rule: PersonRule) async throws -> String {
            try await change(selection, checkedBy: rule.fieldCheck)
        }

        /// Calls the tool `graphql` of a session with a field check.
        ///
        /// - Parameters:
        ///   - selection: The selection below the mutation group `sessions`.
        ///   - check: The field check.
        /// - Returns: The JSON text of the response.
        /// - Throws: A fault of the mount or of the call.
        func change(_ selection: String, checkedBy check: any GraphQLFieldCheck) async throws -> String {
            let registry = try MultiTool.Builder(mode: .open)
                .withSessions(tool)
                .withGraphQLFieldChecks([check])
                .buildRegistry()
            let graphQL = try #require(
                try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
            let document = "mutation { sessions { \(selection) } }"
                .replacingOccurrences(of: "$target", with: target.ulidString)
                .replacingOccurrences(of: "$other", with: other.ulidString)
            return try await asRootModel { try await graphQL.call(arguments: GraphQLArguments(query: document)) }
        }

        /// The summary of ``target`` now.
        ///
        /// - Returns: The summary.
        /// - Throws: A fault of the directory.
        func summary() async throws -> SessionSummary {
            try await SessionsToolFixtures.summary(of: target, in: directory)
        }
    }

    /// Runs work as a caller session with two other sessions.
    ///
    /// - Parameter body: The work.
    /// - Returns: What the work gave.
    /// - Throws: A fault of the mount or of the work.
    private static func inSessions<Result>(_ body: (Sessions) async throws -> Result) async throws -> Result {
        let folder = TestSupport.makeTemporaryDirectory(named: testDirectoryName)
        let directory = InMemorySessionDirectory(now: { SessionsToolFixtures.fixedDate })
        let target = SessionsToolFixtures.summary(tags: [oldTag], title: title)
        let other = SessionsToolFixtures.summary()
        directory.register(target)
        directory.register(other)
        return try await SessionsToolFixtures.asCaller(in: directory, folder: folder) { _ in
            let sharer = RecordingSessionSharer()
            let tool = try SessionsTool(directory: directory, sharer: sharer)
            return try await body(
                Sessions(directory: directory, tool: tool, sharer: sharer, target: target.id, other: other.id))
        }
    }

    /// One mutation that returns a session.
    struct SessionChange: Sendable, CustomTestStringConvertible {
        /// The mutation field with its input.
        let call: String

        /// A selection of the returned session that has content.
        let content: String

        /// The mutation that must run before ``call`` can run, or `nil`.
        var before: String?

        /// Tells if the change ran, from the summary of the session.
        let ran: @Sendable (SessionSummary) -> Bool

        /// The name of the case in the test report.
        var testDescription: String { "\(call) \(content)" }
    }

    /// The trash of the target, which a restore needs.
    private static let trashTarget = #"trash(input: { id: "$target" }) { id }"#

    /// Each mutation that changes the target and returns it.
    static let sessionChanges = [
        SessionChange(
            call: #"update(input: { id: "$target", title: "New plan" })"#, content: "{ title }",
            ran: { $0.title == newTitle }),
        SessionChange(
            call: #"update(input: { id: "$target", title: "New plan" })"#, content: "{ id cwd }",
            ran: { $0.title == newTitle }),
        SessionChange(
            call: #"update(input: { id: "$target", title: "New plan" })"#, content: "{ id ... on Session { n: title } }",
            ran: { $0.title == newTitle }),
        SessionChange(
            call: #"tag(input: { id: "$target", tags: ["new"] })"#, content: "{ tags }",
            ran: { $0.tags.contains(newTag) }),
        SessionChange(
            call: #"untag(input: { id: "$target", tags: ["old"] })"#, content: "{ title }",
            ran: { !$0.tags.contains(oldTag) }),
        SessionChange(
            call: #"trash(input: { id: "$target" })"#, content: "{ title }", ran: { $0.state == .trashed }),
        SessionChange(
            call: #"restore(input: { id: "$target" })"#, content: "{ title }", before: trashTarget,
            ran: { $0.state != .trashed }),
    ]

    @Test("a rule on show session refuses a change that returns content, and nothing changes", arguments: sessionChanges)
    func aDeniedReadRefusesTheChange(_ change: SessionChange) async throws {
        try await Self.inSessions { sessions in
            if let before = change.before {
                _ = try await sessions.change(before, under: Self.otherRule)
            }
            let rule = PersonRule(commands: ["show session"])

            let json = try await sessions.change("\(change.call) \(change.content)", under: rule)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
            #expect(!json.contains(Self.title), "response: \(json)")
            #expect(try await !change.ran(sessions.summary()))
        }
    }

    @Test("a caller that can change and cannot read selects only the id", arguments: sessionChanges)
    func theIDNeedsNoRead(_ change: SessionChange) async throws {
        try await Self.inSessions { sessions in
            if let before = change.before {
                _ = try await sessions.change(before, under: Self.otherRule)
            }
            let rule = PersonRule(commands: ["show session"])

            let json = try await sessions.change("\(change.call) { __typename id }", under: rule)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
            #expect(try await change.ran(sessions.summary()))
        }
    }

    @Test("with a rule on another operation, a change returns its content", arguments: sessionChanges)
    func withNoRuleTheContentComes(_ change: SessionChange) async throws {
        try await Self.inSessions { sessions in
            if let before = change.before {
                _ = try await sessions.change(before, under: Self.otherRule)
            }

            let json = try await sessions.change("\(change.call) \(change.content)", under: Self.otherRule)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
            #expect(try await change.ran(sessions.summary()))
        }
    }

    @Test("a rule on show session refuses a new session that returns content")
    func aDeniedReadRefusesAnAdd() async throws {
        try await Self.inSessions { sessions in
            let rule = PersonRule(commands: ["show session"])

            let json = try await sessions.change(#"add(input: { message: "hi" }) { title }"#, under: rule)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
        }
    }

    @Test("a show session rule of the changed session refuses the change")
    func aRuleOfTheChangedSessionRefuses() async throws {
        try await Self.inSessions { sessions in
            let rule = PersonRule(commands: ["show session"], sessions: [sessions.target.ulidString])

            let json = try await sessions.change(
                #"update(input: { id: "$target", title: "New plan" }) { title }"#, under: rule)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
            #expect(try await sessions.summary().title == Self.title)
        }
    }

    @Test("a show session rule of another session lets the change return its content")
    func aRuleOfAnotherSessionLetsTheChangeRun() async throws {
        try await Self.inSessions { sessions in
            let rule = PersonRule(commands: ["show session"], sessions: [sessions.other.ulidString])

            let json = try await sessions.change(
                #"update(input: { id: "$target", title: "New plan" }) { title }"#, under: rule)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
        }
    }

    // MARK: - The share

    /// The mutation that shares the target.
    private static let shareTarget = #"addShare(input: { id: "$target" }) { id }"#

    /// The reads of the transcript that a share gives with its link, as a
    /// fork gives it.
    static let transcriptReads = ["read session", "read message"]

    @Test("a rule on a read of the transcript refuses add share, and no share is made", arguments: transcriptReads)
    func aTranscriptRuleRefusesAddShare(_ read: String) async throws {
        try await Self.inSessions { sessions in
            let rule = PersonRule(commands: [read])

            let json = try await sessions.change(Self.shareTarget, under: rule)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
            #expect(await sessions.sharer.calls.isEmpty)
        }
    }

    @Test(
        "a rule on a read of the transcript of one session refuses add share of it, and no share is made",
        arguments: transcriptReads)
    func aTranscriptRuleOfTheSessionRefusesAddShare(_ read: String) async throws {
        try await Self.inSessions { sessions in
            let rule = PersonRule(commands: [read], sessions: [sessions.target.ulidString])

            let json = try await sessions.change(Self.shareTarget, under: rule)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
            #expect(await sessions.sharer.calls.isEmpty)
        }
    }

    @Test(
        "a rule on a read of the transcript of another session lets add share run",
        arguments: transcriptReads)
    func aTranscriptRuleOfAnotherSessionLetsAddShareRun(_ read: String) async throws {
        try await Self.inSessions { sessions in
            let rule = PersonRule(commands: [read], sessions: [sessions.other.ulidString])

            let json = try await sessions.change(Self.shareTarget, under: rule)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
        }
    }

    @Test("the read message check of add share gets the session as its sessionId, and no message id")
    func theReadMessageCheckOfAddShareNamesTheSession() async throws {
        try await Self.inSessions { sessions in
            let check = ComposedGraphQLPrePassTests.RecordingCheck()

            _ = try await sessions.change(Self.shareTarget, checkedBy: check)

            let read = try #require(check.works.first { $0.operation.op == "read message" })
            let arguments = ArgumentsObject.object(of: read.argumentsJSON)
            #expect(arguments["sessionId"] as? String == sessions.target.ulidString, "\(read.argumentsJSON)")
            #expect(arguments["id"] == nil, "\(read.argumentsJSON)")
        }
    }

    /// The two paths of a call of the tool.
    typealias Path = SessionsSecondDoorRuleTests.Path

    @Test(
        "a rule on a read of the transcript refuses add share of the tool, and no share is made",
        arguments: transcriptReads, Path.allCases)
    func aTranscriptRuleRefusesAddShareOfTheTool(_ read: String, _ path: Path) async throws {
        try await Self.inSessions { sessions in
            let rule = PersonRule(commands: [read])
            let call = SessionsSecondDoorRuleTests.Call(
                op: "add share", verb: "addShare", arguments: ["id": sessions.target.ulidString])

            let answer = try await SessionsSecondDoorRuleTests.answer(
                to: call, on: path, checkedBy: rule.check, of: sessions.tool)

            #expect(answer.contains(PersonRule.deniedCode), "answer: \(answer)")
            #expect(await sessions.sharer.calls.isEmpty)
        }
    }

    @Test("a rule on show share refuses a remove of a share that returns the share, and the share stays")
    func aDeniedReadRefusesTheRemoveOfAShare() async throws {
        try await Self.inSessions { sessions in
            _ = try await sessions.change(Self.shareTarget, under: Self.otherRule)
            let rule = PersonRule(commands: ["show share"])

            let json = try await sessions.change(
                #"removeShare(input: { id: "$target" }) { share { url } }"#, under: rule)

            #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
            #expect(await sessions.sharer.shares[sessions.target] != nil)
        }
    }

    @Test("a rule on show share lets a remove of a share return the ids")
    func theIDsOfARemovedShareNeedNoRead() async throws {
        try await Self.inSessions { sessions in
            _ = try await sessions.change(Self.shareTarget, under: Self.otherRule)
            let rule = PersonRule(commands: ["show share"])

            let json = try await sessions.change(
                #"removeShare(input: { id: "$target" }) { id share { id } }"#, under: rule)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
            #expect(await sessions.sharer.shares[sessions.target] == nil)
        }
    }

    @Test("a show share rule of another session lets a remove of a share return the share")
    func aShareRuleOfAnotherSessionLetsTheRemoveRun() async throws {
        try await Self.inSessions { sessions in
            _ = try await sessions.change(Self.shareTarget, under: Self.otherRule)
            let rule = PersonRule(commands: ["show share"], sessions: [sessions.other.ulidString])

            let json = try await sessions.change(
                #"removeShare(input: { id: "$target" }) { share { url } }"#, under: rule)

            #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
        }
    }

    // MARK: - The files

    /// The file that is in the folder of a case.
    private static let file = "notes.txt"

    /// The text of ``file``.
    private static let fileText = "old text\n"

    /// One mutation of the group `files`.
    struct FileChange: Sendable, CustomTestStringConvertible {
        /// The mutation field with its input.
        let call: String

        /// A selection of the returned object that has data of a file.
        let content: String

        /// The same selection with only ids.
        let ids: String

        /// The name of the file that the change makes, changes or removes.
        let path: String

        /// The text of the file after the change, or `nil` for no file.
        let after: String?

        /// The name of the case in the test report.
        var testDescription: String { "\(call) \(content)" }
    }

    /// Each mutation of the files that returns a file.
    static let fileChanges = [
        FileChange(
            call: #"add(input: { id: "new.txt", content: "x" })"#, content: "{ size }", ids: "{ id }",
            path: "new.txt", after: "x"),
        FileChange(
            call: #"update(input: { id: "notes.txt", content: "x" })"#, content: "{ name }", ids: "{ id }",
            path: file, after: "x"),
        FileChange(
            call: #"removeFile(input: { path: "notes.txt" })"#, content: "{ file { kind } }", ids: "{ id file { id } }",
            path: file, after: nil),
    ]

    /// Runs one mutation of the files under a rule on `list files`.
    ///
    /// - Parameters:
    ///   - change: The mutation.
    ///   - selection: The selection of its result.
    /// - Returns: The response, and the text of the file of the change after
    ///   the call, or `nil` for no file.
    /// - Throws: A fault of the folder or of the call.
    private static func run(_ change: FileChange, selecting selection: String) async throws -> (
        json: String, text: String?
    ) {
        let setup = FilesGraphTests.Setup()
        let before = setup.root.appendingPathComponent(file)
        try fileText.write(to: before, atomically: true, encoding: .utf8)

        let json = try await response(
            to: "mutation { files { \(change.call) \(selection) } }", of: setup.graph.catalogGroup,
            session: ULID().ulidString, under: PersonRule(commands: ["list files"]))

        let changed = setup.root.appendingPathComponent(change.path)
        return (json, try? String(contentsOf: changed, encoding: .utf8))
    }

    @Test("a rule on list files refuses a change that returns data of a file, and nothing changes", arguments: fileChanges)
    func aDeniedReadRefusesTheFileChange(_ change: FileChange) async throws {
        let result = try await Self.run(change, selecting: change.content)

        #expect(try Self.firstCode(of: result.json) == PersonRule.deniedCode, "response: \(result.json)")
        #expect(result.text == (change.path == Self.file ? Self.fileText : nil))
    }

    @Test("a caller that cannot list files changes a file and selects only the id", arguments: fileChanges)
    func theIDOfAFileNeedsNoRead(_ change: FileChange) async throws {
        let result = try await Self.run(change, selecting: change.ids)

        #expect(try Self.firstCode(of: result.json) == nil, "response: \(result.json)")
        #expect(result.text == change.after)
    }

    // MARK: - The MCP servers

    /// The mutation that adds a server, with no selection.
    private static let addServer = #"mutation { mcpServers { add(input: { id: "local", command: "/bin/x" }) "#

    @Test("a rule on show mcp server refuses an add that returns the server, and no server is added")
    func aDeniedReadRefusesAnAddOfAServer() async throws {
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage())
        let graph = MCPServersGraph.endpoint(of: registry)

        let json = try await Self.response(
            to: "\(Self.addServer){ command } } }", of: graph.catalogGroup, session: ULID().ulidString,
            under: PersonRule(commands: ["show mcp server"]))

        #expect(try Self.firstCode(of: json) == PersonRule.deniedCode, "response: \(json)")
        #expect(try await registry.list().isEmpty)
    }

    @Test("a caller that cannot show an MCP server adds one and selects only the id")
    func theIDOfAServerNeedsNoRead() async throws {
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage())
        let graph = MCPServersGraph.endpoint(of: registry)

        let json = try await Self.response(
            to: "\(Self.addServer){ id } } }", of: graph.catalogGroup, session: ULID().ulidString,
            under: PersonRule(commands: ["show mcp server"]))

        #expect(try Self.firstCode(of: json) == nil, "response: \(json)")
        #expect(try await registry.list().count == 1)
    }

    // MARK: - The snapshots

    /// Takes a snapshot of a changed work folder under a rule on the list of
    /// the snapshots.
    ///
    /// - Parameter selection: The selection of the snapshot.
    /// - Returns: The response, and the number of checkpoints after the call.
    /// - Throws: A fault of the repository, of the store or of the call.
    private static func takeSnapshot(selecting selection: String) async throws -> (json: String, count: Int) {
        let fixture = try ReadReachRuleTests.Fixture()
        let snapshots = try await ReadReachRuleTests.Snapshots(on: fixture)
        try fixture.repository.write("four\n", to: ReadReachRuleTests.openFile)
        let sessionID = snapshots.session.sessionID
        let sessionKey = snapshots.session.sessionKey
        let graph = SnapshotsGraph(store: snapshots.store, sessionKey: { _ in sessionKey })

        let json = try await response(
            to: #"mutation { snapshots { takeSnapshot(input: { sessionId: "\#(sessionID)" }) \#(selection) } }"#,
            of: graph.catalogGroup, session: sessionID, under: PersonRule(commands: ["list snapshots"]))

        return (json, try await snapshots.checkpointCount())
    }

    @Test("a rule on the list of the snapshots refuses a take that returns the snapshot, and takes none")
    func aDeniedReadRefusesATake() async throws {
        let result = try await Self.takeSnapshot(selecting: "{ files }")

        #expect(try Self.firstCode(of: result.json) == PersonRule.deniedCode, "response: \(result.json)")
        #expect(result.count == 0)
    }

    @Test("a caller that cannot list the snapshots takes one and selects only the id")
    func theIDOfASnapshotNeedsNoRead() async throws {
        let result = try await Self.takeSnapshot(selecting: "{ id }")

        #expect(try Self.firstCode(of: result.json) == nil, "response: \(result.json)")
        #expect(result.count == 1)
    }
}
