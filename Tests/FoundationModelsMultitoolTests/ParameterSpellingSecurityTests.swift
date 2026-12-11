// `ParameterSpellingSecurityTests` — a spelling of a parameter does not go
// past a check (card ^cwftyje).
//
// The check of the host (`MultiTool.Builder.withInnerCallCheck(_:)`) gets the
// arguments after the reader of the spellings, so it reads the same keys that
// the tool runs with. The check of a secret value reads each key that the
// caller wrote, before the reader.
//
// No case reads a clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests that no spelling of a parameter goes past the check of the host or
/// the refusal of a secret value.
@Suite("ParameterSpellingSecurityTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct ParameterSpellingSecurityTests {

    // MARK: - A path in two spellings

    /// The file that the check of the host denies.
    private static let deniedFile = "denied.txt"

    /// The text of the denied file. No answer may hold it.
    private static let deniedText = "the text of the denied file"

    /// The file that the check of the host allows.
    private static let openFile = "open.txt"

    /// The arguments that the check of the host got, as JSON.
    private final class Seen: Sendable {
        /// The arguments of each call, in order.
        let arguments = Mutex<[String]>([])
    }

    /// Runs a snippet in a registry with the files, and a check of the host
    /// that denies each call whose arguments name ``deniedFile``.
    ///
    /// - Parameter code: The snippet.
    /// - Returns: The answer of `runCode`, and the arguments that the check
    ///   got.
    /// - Throws: An error of the folder or of the run.
    private static func run(_ code: String) async throws -> (output: String, seen: [String]) {
        let root = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "spelling-rule"))
        try Data(deniedText.utf8).write(to: root.appendingPathComponent(deniedFile))
        try Data("open\n".utf8).write(to: root.appendingPathComponent(openFile))
        let builder = try MultiTool.Builder(mode: .open)
            .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
        return try await run(code, in: builder) { $0.contains(deniedFile) }
    }

    /// Runs a snippet in a registry with a check of the host that records the
    /// arguments of each question.
    ///
    /// - Parameters:
    ///   - code: The snippet.
    ///   - builder: The builder of the registry, with its tools.
    ///   - denies: Whether the check denies the call with these arguments.
    /// - Returns: The answer of `runCode`, and the arguments that the check
    ///   got.
    /// - Throws: An error of the registry or of the run.
    private static func run(
        _ code: String, in builder: MultiTool.Builder, denying denies: @escaping @Sendable (String) -> Bool
    ) async throws -> (output: String, seen: [String]) {
        let seen = Seen()
        let registry = try builder
            .withInnerCallCheck { call in
                seen.arguments.withLock { $0.append(call.argumentsJSON) }
                return denies(call.argumentsJSON)
                    ? .deny(code: "RULE_DENIED", message: "The call is denied.") : .allow
            }
            .buildRegistry()
        let output = try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
        return (output, seen.arguments.withLock { $0 })
    }

    /// The calls of a read whose path has a value in one spelling only: the
    /// name is blank, or the alias is.
    static let blankBesideTheDeniedPath = [
        #"{ path: "", file: "denied.txt" }"#, #"{ path: null, filePath: "denied.txt" }"#,
        #"{ file: " ", path: "denied.txt" }"#, #"{ PATH: "denied.txt", path: "" }"#,
    ]

    @Test("the check of the host reads the path that the tool reads", arguments: blankBesideTheDeniedPath)
    func theCheckReadsThePathOfTheTool(_ arguments: String) async throws {
        let (output, seen) = try await Self.run("return await tools.files.read(\(arguments));")

        #expect(try Self.writtenFields(of: seen) == [["path": "denied.txt"] as NSDictionary], "seen: \(seen)")
        #expect(output.contains("RULE_DENIED"), "output: \(output)")
        #expect(!output.contains(Self.deniedText), "output: \(output)")
    }

    /// The calls of a read that give two different paths.
    static let twoPaths = [
        #"{ path: "open.txt", file: "denied.txt" }"#, #"{ path: "denied.txt", file: "open.txt" }"#,
        #"{ file: "open.txt", filePath: "denied.txt" }"#,
    ]

    @Test("a read with two different paths reads no file", arguments: twoPaths)
    func twoPathsReadNoFile(_ arguments: String) async throws {
        let (output, seen) = try await Self.run("return await tools.files.read(\(arguments));")

        #expect(seen.isEmpty, "seen: \(seen)")
        #expect(output.contains("with different values"), "output: \(output)")
        #expect(!output.contains(Self.deniedText), "output: \(output)")
    }

    @Test("files.exists asks the check about the path that it reads")
    func existsAsksAboutThePathThatItReads() async throws {
        let (output, seen) = try await Self.run(
            #"return String(await tools.files.exists({ path: "", file: "open.txt" }));"#)

        #expect(output.contains("true"), "output: \(output)")
        #expect(try Self.writtenFields(of: seen).first == ["path": "."] as NSDictionary, "seen: \(seen)")
    }

    // MARK: - An alias of a parameter of an operation

    /// The names of the parameters of each question of the check, with the
    /// text of each one.
    ///
    /// - Parameter seen: The arguments that the check got, as JSON.
    /// - Returns: For each question, its fields.
    /// - Throws: When the arguments of a question are no JSON object.
    private static func fields(of seen: [String]) throws -> [[String: Any]] {
        try seen.map { json in
            try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        }
    }

    /// The arguments of each question as the caller wrote them: with no list of the files that the call touches
    /// (`ReadReach.pathsKey`).
    ///
    /// - Parameter seen: The arguments that the check got, as JSON.
    /// - Returns: For each question, its fields.
    /// - Throws: When the arguments of a question are no JSON object.
    private static func writtenFields(of seen: [String]) throws -> [NSDictionary] {
        try fields(of: seen).map { question in
            question.filter { $0.key != ReadReach.pathsKey } as NSDictionary
        }
    }

    /// `includeTrashed` is an alias of the `trashed` that `search sessions`
    /// declares (card ^vmvcvjt). A rule of the host about the Trash must find
    /// it.
    @Test("the check of the host reads the trashed flag of a search that the call gives as includeTrashed")
    func theCheckReadsTheNameOfAParameterOfAnOperation() async throws {
        let builder = MultiTool.Builder(mode: .open)
            .withSessions(try SessionsTool(directory: InMemorySessionDirectory()))

        let (output, seen) = try await Self.run(
            #"return await tools.sessions.search({ query: "abc", includeTrashed: true });"#,
            in: builder
        ) { _ in true }

        let questions = try Self.fields(of: seen)
        #expect(
            questions.map { $0 as NSDictionary } == [["query": "abc", "trashed": true] as NSDictionary],
            "seen: \(seen), output: \(output)")
    }

    /// `sessionId` is an alias of the `id` that `read session` declares.
    /// `abc` is no session id, so the check gets it as `sessionReference`, not
    /// as the `id` of a session (card ^rcafsch). The first question is the one
    /// about the read: the check denies it, so it gets no other.
    @Test("the check of the host gets a name that is no session id as sessionReference")
    func theCheckGetsANameThatIsNoIDAsAReference() async throws {
        let builder = MultiTool.Builder(mode: .open)
            .withSessions(try SessionsTool(directory: InMemorySessionDirectory()))

        let (output, seen) = try await Self.run(
            #"return await tools.sessions.read({ sessionId: "abc" });"#, in: builder
        ) { _ in true }

        let questions = try Self.fields(of: seen)
        #expect(
            questions.map { $0 as? [String: String] } == [["sessionReference": "abc"]],
            "seen: \(seen), output: \(output)")
    }

    /// A search reads files that its arguments do not name, so the check gets
    /// the call a second time, with those files (`ReadReach`). The two
    /// questions have the names of the parameters, and the files under
    /// `readPaths`: the first one the folder that the call names.
    @Test("each of the two questions about a read of an operation has the names of its parameters")
    func theSecondQuestionHasTheNamesOfTheParameters() async throws {
        let root = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "spelling-reach"))
        try Data("\(Self.deniedText)\n".utf8).write(to: root.appendingPathComponent(Self.openFile))
        let files = try FilesTool(root: root, deniedPaths: .none)
        let builder = MultiTool.Builder(mode: .open).withOperationTool(noun: files.name, tool: files)

        let (output, seen) = try await Self.run(
            #"return await tools.files.search({ regex: "denied", dir: "." });"#, in: builder
        ) { _ in false }

        let questions = try Self.fields(of: seen)
        #expect(
            questions.map { Set($0.keys) }
                == Array(repeating: ["pattern", "path", ReadReach.pathsKey], count: 2),
            "seen: \(seen), output: \(output)")
    }

    // MARK: - A secret key

    /// The fixtures of the refusal of a secret value by the `mcpServers` tool.
    private typealias Fixtures = MCPServersToolSecretRefusalTests

    /// A list that gives one secret value, as JSON.
    private static let secretList = #"[{"name": "Authorization", "value": "\#(Fixtures.token)"}]"#

    /// The two spellings of a field of a secret value in one add: one with no
    /// value, and one with the secret.
    static let secretSpellings = [
        ("headerSecrets", #""""#, "HeaderSecrets"), ("headerSecrets", "null", "header_secrets"),
        ("HEADER_SECRET", "[]", "headerSecrets"), ("envSecrets", #"" ""#, "Env_Secrets"),
        ("env_secret", "null", "envSecrets"),
    ]

    /// The payload of an add that gives a secret value beside a blank
    /// spelling of its field.
    ///
    /// - Parameters:
    ///   - blankKey: The key with no value.
    ///   - blank: Its value, as JSON.
    ///   - givenKey: The key with the secret value.
    /// - Returns: The payload as JSON.
    private static func add(_ blankKey: String, _ blank: String, _ givenKey: String) -> String {
        """
        {"op": "add mcp server", "id": "\(Fixtures.remoteName)", "url": "\(Fixtures.remoteURL)",
         "\(blankKey)": \(blank), "\(givenKey)": \(secretList)}
        """
    }

    /// Checks that an answer is the refusal of a secret value, and that
    /// nothing changed.
    ///
    /// - Parameters:
    ///   - answer: The answer.
    ///   - setup: The setup of the call.
    private static func expectRefusal(_ answer: String, of setup: Fixtures.Setup) {
        #expect(answer.contains(Fixtures.refusalCode), "answer: \(answer)")
        #expect(!answer.contains(Fixtures.token), "answer: \(answer)")
        #expect(setup.approvals.value == 0)
    }

    @Test("a blank spelling of a secret key hides no secret value in a direct call", arguments: secretSpellings)
    func aDirectCallRefusesTheSecret(_ blankKey: String, _ blank: String, _ givenKey: String) async throws {
        let setup = try Fixtures.Setup()
        let payload = try GeneratedContent(json: Self.add(blankKey, blank, givenKey))

        Self.expectRefusal(try await setup.tool.call(arguments: payload), of: setup)
        Self.expectRefusal(try await setup.tool.perform(payload), of: setup)
    }

    @Test("a blank spelling of a secret key hides no secret value in code mode", arguments: secretSpellings)
    func codeModeRefusesTheSecret(_ blankKey: String, _ blank: String, _ givenKey: String) async throws {
        let setup = try Fixtures.Setup()
        let code = "return await tools.mcpServers.add(\(Self.add(blankKey, blank, givenKey)));"

        let answer = try await setup.runCodeTool.call(arguments: RunCodeArguments(code: code))

        Self.expectRefusal(answer, of: setup)
    }

    /// The two spellings of the query of a GraphQL tool of a host: one with
    /// no value, and one with a document that gives a secret value.
    static let querySpellings = [("query", #""""#, "Query"), ("query", "null", "QUERY"), ("Query", #"" ""#, "query")]

    /// The tool of the host gets the arguments after the reader of the
    /// spellings, and the refusal of this package reads the same arguments.
    @Test("a blank spelling of the query of a GraphQL tool of a host hides no secret value", arguments: querySpellings)
    func aHostGraphQLToolRefusesTheSecret(_ blankKey: String, _ blank: String, _ givenKey: String) async throws {
        let setup = try MCPSecretValueRefusalTests.Setup()
        let check = MCPSecretValueHostCheckTests.RecordingHostCheck()
        let tool = GraphQLTool(
            name: "servers", description: "The MCP servers.", endpoint: setup.graph, checks: [check], nameHints: [:])
        let tools = try MultiTool.Builder(mode: .open)
            .addTool(tool)
            .withInnerCallCheck(check.innerCallCheck)
            .withGraphQLFieldChecks([check])
            .buildRegistry().makeSessionTools(selection: nil)
        let runCode = try #require(tools.compactMap { $0 as? MultiTool }.first)
        let document = String(
            decoding: try JSONEncoder().encode(MCPSecretValueRefusalTests.Change.addHeader.endpointDocument),
            as: UTF8.self)
        let code = """
            try { return await tools.servers({ \(blankKey): \(blank), \(givenKey): \(document) }); } \
            catch (error) { return String(error); }
            """

        let answer = try await KeepingNoticeSink.withSession { _ in
            try await runCode.call(arguments: RunCodeArguments(code: code))
        }

        #expect(answer.contains(Fixtures.refusalCode), "answer: \(answer)")
        #expect(!check.seen.contains { $0.contains(Fixtures.token) }, "the check received: \(check.seen)")
        #expect(setup.keychain.isEmpty)
    }

    @Test("a built-in verb with a secret key and a path in two spellings shows the check no secret")
    func theCheckSeesNoSecretBesideTwoSpellings() async throws {
        let (_, seen) = try await Self.run(
            #"return await tools.files.read({ path: null, file: "open.txt", Header_Secrets: "\#(Fixtures.token)" });"#)

        let first = try #require(seen.first)
        #expect(first.contains(#""path":"open.txt""#), "seen: \(seen)")
        #expect(first.contains(SecretArgumentPaths.mark), "seen: \(seen)")
        #expect(!seen.joined().contains(Fixtures.token), "seen: \(seen)")
    }

    /// The verb `files.write`.
    ///
    /// - Parameter name: The name of the verb.
    /// - Returns: The verb of `tools.files`.
    /// - Throws: When the registry has no such verb.
    private static func filesVerb(_ name: String) throws -> any Tool {
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(
                root: TestSupport.makeTemporaryDirectory(named: "spelling-verb"), deniedPaths: .none,
                folderWatch: .testProcessWatcher)
            .buildRegistry()
        return try #require(registry.tools["files.\(name)"])
    }

    @Test("the refusal of a conflict has no value of the call")
    func theConflictHasNoValue() throws {
        let write = try Self.filesVerb("write")
        let content = try GeneratedContent(json: #"{"path": "a.txt", "content": "s3cret-1", "text": "s3cret-2"}"#)

        let error = #expect(throws: ToolInvokerError.self) {
            try ToolInvoker.renamingArguments(content, for: write)
        }

        #expect(!String(reflecting: error).contains("s3cret"), "error: \(String(reflecting: error))")
    }
}
