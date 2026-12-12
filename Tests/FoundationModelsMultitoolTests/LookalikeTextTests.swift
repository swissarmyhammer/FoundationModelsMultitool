// `LookalikeTextTests` — two texts that are canonically equivalent and not the
// same bytes are two texts at each check (card ^1g46jpr).
//
// `String ==`, a `Set<String>` and a `[String: X]` dictionary of Swift call
// such texts equal: U+037E and `;`, the Kelvin sign U+212A and `K`, and an e
// acute in one scalar and in two. The shell, git, a file system and a rule of
// a host can compare the bytes. So a check that compares them as Swift does
// can decide about one text while the other one runs.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// A tool with a parameter whose name holds a `K`.
private struct KeyedTool: Tool {
    @Generable
    struct Arguments {
        var apiKey: String
    }

    let name = "keyed"
    let description = "Takes a key."

    func call(arguments: Arguments) async throws -> String {
        arguments.apiKey
    }
}

/// A tool with the same parameter inside a list of objects.
private struct NestedKeyedTool: Tool {
    @Generable
    struct Option {
        var apiKey: String
    }

    @Generable
    struct Arguments {
        var options: [Option]
    }

    let name = "nestedKeyed"
    let description = "Takes keys."

    func call(arguments: Arguments) async throws -> String {
        arguments.options.map(\.apiKey).joined()
    }
}

/// Behavioral tests for the compare of texts that look the same.
@Suite("LookalikeTextTests", .ownsTemporaryDirectories)
struct LookalikeTextTests {
    /// Two texts that Swift calls equal and whose bytes are not equal.
    struct Pair: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let plain: String
        let lookalike: String
    }

    /// The three pairs of the card.
    static let pairs = [
        Pair(testDescription: "semicolon and Greek question mark", plain: "a;b", lookalike: "a\u{37E}b"),
        Pair(testDescription: "K and the Kelvin sign", plain: "aKb", lookalike: "a\u{212A}b"),
        Pair(testDescription: "e acute composed and decomposed", plain: "a\u{E9}b", lookalike: "ae\u{301}b"),
    ]

    @Test("each pair is equal for Swift and not equal in its bytes", arguments: pairs)
    func eachPairLooksTheSame(_ pair: Pair) {
        #expect(pair.plain == pair.lookalike)
        #expect(!pair.plain.utf8.elementsEqual(pair.lookalike.utf8))
    }

    // MARK: - One response key for two arguments

    /// The refusal of a document on a schema with one field that takes a text.
    private static func conflict(in document: String) throws -> ResponseKeyConflict? {
        let schema = try buildSchema(source: "type Query { run(command: String): String }")
        return ResponseKeyConflict.first(in: try GraphQLDocumentLimits.parse(document), on: schema)
    }

    @Test("one response key with two arguments that look the same is a conflict", arguments: pairs)
    func twoArgumentsThatLookTheSameAreTwoMeanings(_ pair: Pair) throws {
        let document = "{ s: run(command: \"\(pair.plain)\") s: run(command: \"\(pair.lookalike)\") }"

        #expect(try Self.conflict(in: document)?.responseKey == "s")
    }

    @Test("one response key with the same bytes two times is no conflict", arguments: pairs)
    func theSameBytesTwoTimesAreOneMeaning(_ pair: Pair) throws {
        let document = "{ s: run(command: \"\(pair.lookalike)\") s: run(command: \"\(pair.lookalike)\") }"

        #expect(try Self.conflict(in: document) == nil)
    }

    // MARK: - The order of the caller

    /// The refusal of a document on a schema with a field that takes two texts and an input object.
    private static func orderConflict(in document: String) throws -> ResponseKeyConflict? {
        let schema = try buildSchema(
            source: """
                type Query { run(first: String, second: String, with: With, list: [String]): String }
                input With { x: String, y: String }
                """)
        return ResponseKeyConflict.first(in: try GraphQLDocumentLimits.parse(document), on: schema)
    }

    @Test(
        "one response key with the inside of a value in another order is a conflict",
        arguments: [
            #"{ s: run(with: {x: "echo", y: "rm"}) s: run(with: {y: "rm", x: "echo"}) }"#,
            #"{ s: run(list: ["echo", "rm"]) s: run(list: ["rm", "echo"]) }"#,
        ])
    func anotherOrderInAValueIsAnotherMeaning(_ document: String) throws {
        #expect(try Self.orderConflict(in: document)?.responseKey == "s")
    }

    @Test("one response key with the same arguments in another order is no conflict: a name binds an argument")
    func anotherOrderOfTheArgumentsIsOneMeaning() throws {
        let document = #"{ s: run(first: "echo", second: "rm") s: run(second: "rm", first: "echo") }"#

        #expect(try Self.orderConflict(in: document) == nil)
    }

    @Test("the composed schema asks the check about each of two fields whose object fields have another order")
    func eachOfTwoReorderedFieldsIsChecked() async throws {
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage(), connections: MCPServersCatalogTests.RecordingConnections())
        let schema = try ComposedGraphQLSchema(groups: [MCPServersGraph.endpoint(of: registry).catalogGroup])
        let check = ComposedGraphQLPrePassTests.RecordingCheck()
        let document = """
            mutation { mcpServers {
              a: add(input: {id: "echo", command: "/bin/rm"}) { id }
              b: add(input: {command: "/bin/rm", id: "echo"}) { id }
            } }
            """

        let response = try await schema.execute(
            query: document, viewer: ComposedGraphQLPrePassTests.person, session: nil,
            gate: .rootRun(checks: [check]))

        #expect(check.works.count == 2, "checked: \(check.works.map(\.argumentTexts)), response: \(response)")
    }

    // MARK: - The files that a call reaches

    @Test("the second question of a read names each of two files whose paths look the same", arguments: pairs)
    func eachReachedFileIsAsked(_ pair: Pair) async throws {
        let paths = ["/no-such-folder/\(pair.plain)", "/no-such-folder/\(pair.lookalike)"]
        let asked = Mutex<[[UInt8]]>([])
        let questions = ReadQuestions()
        questions.add { reached in asked.withLock { all in all = reached.map { path in Array(path.utf8) } } }

        try await ReadReach.asking(questions) { ReadReach.note(paths) }

        let bytes = asked.withLock { $0 }
        #expect(Set(bytes) == Set(paths.map { path in Array(path.utf8) }), "asked: \(bytes)")
    }

    // MARK: - The session of a check

    /// A session id with a `K`, which the Kelvin sign looks the same as.
    private static let session = "01J0000000000000000000000K"

    /// The same id with the Kelvin sign.
    private static let lookalikeSession = "01J0000000000000000000000\u{212A}"

    @Test("a call that names a session two times, one time with a look-alike, proves no session")
    func twoSessionNamesThatLookTheSameProveNone() {
        let checked = SessionCheckArguments.ofToolCall(
            "read session",
            argumentsJSON: "{\"id\":\"\(Self.session)\",\"session\":\"\(Self.lookalikeSession)\"}", caller: nil)

        #expect(checked.contains(SessionCheckArguments.referenceKey), "checked: \(checked)")
    }

    @Test("a check whose session is a look-alike of the written one has another session")
    func aLookalikeSessionIsAnotherSession() {
        #expect(
            SessionCheckArguments.changesTheSession(
                "{\"id\":\"\(Self.session)\"}", of: "{\"id\":\"\(Self.lookalikeSession)\"}"))
    }

    // MARK: - Folders

    @Test("a folder whose name looks like the root is not in the root", arguments: pairs)
    func aLookalikeFolderIsOutsideTheRoot(_ pair: Pair) {
        #expect(!PathContainment.path("/w/\(pair.lookalike)/file", isContainedBy: "/w/\(pair.plain)"))
        #expect(PathContainment.path("/w/\(pair.plain)/file", isContainedBy: "/w/\(pair.plain)"))
    }

    @Test("an export to a folder whose name looks like the session folder is refused or stays in it", arguments: pairs)
    func anExportStaysInTheSessionFolder(_ pair: Pair) {
        let folder = URL(fileURLWithPath: "/w/\(pair.plain)", isDirectory: true)

        let file = try? SessionsToolInput.exportFile("../\(pair.lookalike)/x.md", in: folder, defaultName: "a.md")

        let isInFolder = file.map { file in
            file.path(percentEncoded: false).utf8.starts(with: folder.path(percentEncoded: false).utf8)
        }
        #expect(isInFolder != false, "file: \(file?.path(percentEncoded: false) ?? "refused")")
    }

    // MARK: - The names of the environment, of a command and of a branch

    @Test("a name or a prefix that looks like a variable names no variable", arguments: pairs)
    func aLookalikeNameGivesNoVariable(_ pair: Pair) async throws {
        let variables = [pair.plain: "value"]
        let verb = Variables(context: EnvironmentContext(variables: { variables }))

        let named = try await verb.call(arguments: VariablesArguments(name: pair.lookalike, prefix: nil))
        let listed = try await verb.call(arguments: VariablesArguments(name: nil, prefix: pair.lookalike))

        #expect(named.variables.isEmpty && listed.variables.isEmpty)
    }

    @Test("an id that looks like the id of a shell command names no command", arguments: pairs)
    func aLookalikeCommandIDNamesNoCommand(_ pair: Pair) async throws {
        let scratch = TestSupport.makeTemporaryDirectory(named: "LookalikeTextTests")
        let state = try ShellState(preferredDirectory: scratch.appendingPathComponent(".shell"))
        _ = try await state.startCommand("true", commandID: pair.plain, holdingRunToken: pair.plain + "-run")

        #expect(await state.record(commandID: pair.lookalike) == nil)
        #expect(await state.records(heldBy: pair.lookalike + "-run").isEmpty)
        #expect(await state.record(commandID: pair.plain) != nil)
    }

    @Test("a name that looks like a branch gives no branch", arguments: pairs)
    func aLookalikeBranchNameGivesNoBranch(_ pair: Pair) async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        try repository.createBranch(named: pair.plain)

        let reply = try await GraphQLReply.run(
            "{ branch(name: \"\(pair.lookalike)\") { name } }", on: GitGraph(root: repository.workDirectory, deniedPaths: .none))

        #expect(reply.data?["branch"] is NSNull, "data: \(String(describing: reply.data))")
    }

    @Test("an id that looks like the id of a cut text reads no text", arguments: pairs)
    func aLookalikeFullTextIDReadsNothing(_ pair: Pair) {
        let store = FullTextStore()
        store.keep(FullTextStore.Source(id: pair.plain, text: "text", offset: 0))

        #expect(store.text(withID: pair.lookalike) == nil)
        #expect(store.text(withID: pair.plain) == "text")
    }

    // MARK: - The lists and the root of git

    @Test("a status with two files whose paths look the same names each one", arguments: pairs)
    func aStatusNamesEachFile(_ pair: Pair) {
        let status = GitStatus(
            staged: [pair.plain], unstaged: [pair.lookalike], untracked: [], renamed: [],
            oldPathsOfRenamedFiles: [:], branch: nil)

        #expect(status.allFiles.count == 2, "files: \(status.allFiles)")
    }

    @Test("a path of the repository in a folder that looks like the root is not below the root")
    func aLookalikeFolderOfTheRepositoryIsOutsideTheRoot() throws {
        let work = URL(fileURLWithPath: "/no-such-folder/work", isDirectory: true)
        let location = try #require(
            GitRepositoryLocation(workDirectory: work, root: work.appendingPathComponent("aKb", isDirectory: true)))

        #expect(location.rootRelativePath(fromRepositoryPath: "a\u{212A}b/secret.txt") == nil)
        #expect(location.rootRelativePath(fromRepositoryPath: "aKb/open.txt") == "open.txt")
    }

    @Test(
        "a root folder with an accent holds the files that git lists in it",
        arguments: ["caf\u{E9}", "cafe\u{301}"])
    func anAccentedRootHoldsItsFiles(_ folder: String) throws {
        let repository = try TemporaryGitRepository()
        try repository.write("text\n", to: "\(folder)/a.txt")
        try repository.commit(message: "one")
        let root = repository.workDirectory.appendingPathComponent(folder, isDirectory: true)
        let location = try #require(GitRepositoryLocation(workDirectory: repository.workDirectory, root: root))

        let listed = try LibGit2Repository(discoveringFrom: repository.workDirectory).listedFiles()
        let ofDisk = location.repositoryPath(ofFile: root.appendingPathComponent("a.txt"))

        #expect(listed.compactMap(location.rootRelativePath(fromRepositoryPath:)) == ["a.txt"], "listed: \(listed)")
        #expect(
            ofDisk.flatMap(location.rootRelativePath(fromRepositoryPath:)) == "a.txt",
            "of the disk: \(ofDisk ?? "none")")
    }

    @Test("a root whose repository cannot be listed holds only its own spelling")
    func aRootThatCannotBeListedKeepsItsBytes() throws {
        let work = TestSupport.makeTemporaryDirectory(named: "LookalikeTextTests")
        let root = work.appendingPathComponent(Self.decomposed, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let location = try #require(GitRepositoryLocation(workDirectory: work, root: root))

        #expect(location.rootRelativePath(fromRepositoryPath: "\(Self.composed)/secret.txt") == nil)
        #expect(location.rootRelativePath(fromRepositoryPath: "\(Self.decomposed)/open.txt") == "open.txt")
    }

    /// An e acute composed and decomposed.
    private static let composed = "caf\u{E9}"
    private static let decomposed = "cafe\u{301}"

    @Test("with the two spellings of a folder in the index, a decomposed root holds only its own spelling")
    func aDecomposedRootDoesNotHoldItsPrecomposedSibling() throws {
        let repository = try TemporaryGitRepository()
        try repository.stageEntry(at: "\(Self.decomposed)/open.txt", holding: "open\n")
        try repository.stageEntry(at: "\(Self.composed)/secret.txt", holding: "secret\n")
        let root = repository.workDirectory.appendingPathComponent(Self.decomposed, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let location = try #require(GitRepositoryLocation(workDirectory: repository.workDirectory, root: root))

        #expect(location.rootRelativePath(fromRepositoryPath: "\(Self.composed)/secret.txt") == nil)
        #expect(location.rootRelativePath(fromRepositoryPath: "\(Self.decomposed)/open.txt") == "open.txt")
    }

    @Test("the pages of a git status name each of two files whose paths look the same")
    func eachLookalikeFileIsOnAPage() async throws {
        let repository = try TemporaryGitRepository()
        try repository.write("text\n", to: "a.txt")
        try repository.commit(message: "one")
        try repository.stageEntry(at: "\(Self.composed).txt", holding: "one\n")
        try repository.stageEntry(at: "\(Self.decomposed).txt", holding: "two\n")
        let graph = GitGraph(root: repository.workDirectory, deniedPaths: .none)
        var paths: [[UInt8]] = []
        var after = ""

        // One item for each page, so that a page ends between the two.
        for _ in 0..<2 {
            let reply = try await GraphQLReply.run(
                "{ status { files(first: 1\(after)) { items { path } nextCursor } } }", on: graph)
            let files = (reply.data?["status"] as? [String: Any])?["files"] as? [String: Any]
            let items = files?["items"] as? [[String: Any]] ?? []
            paths += items.compactMap { item in (item["path"] as? String).map { path in Array(path.utf8) } }
            guard let cursor = files?["nextCursor"] as? String else {
                break
            }
            after = ", after: \"\(cursor)\""
        }

        let expected = ["\(Self.composed).txt", "\(Self.decomposed).txt"].map { path in Array(path.utf8) }
        #expect(Set(paths) == Set(expected), "paths: \(paths)")
    }

    @Test("arguments that are too deep and have a key that is not ASCII are refused, with no deep walk")
    func tooDeepArgumentsWithSuchAKeyAreRefused() throws {
        let depth = GraphQLDocumentLimits.mostJSONDepth + 1
        let json = "{\"options\":" + String(repeating: "[", count: depth) + "{\"api\u{212A}ey\":1}"
            + String(repeating: "]", count: depth) + "}"
        let content = try GeneratedContent(json: json)

        #expect(throws: JSONTextRefusal.overLimit) {
            try ToolInvoker.renamingArguments(content, for: NestedKeyedTool())
        }
    }

    @Test("a branch whose name looks like the branch is another branch", arguments: pairs)
    func aLookalikeBranchIsACandidate(_ pair: Pair) {
        let names = [pair.plain, pair.lookalike, pair.lookalike + "/other"]

        let candidates = LibGit2Repository.candidates(among: names, forBranch: pair.plain)
        let ofSibling = LibGit2Repository.candidates(among: names, forBranch: pair.plain + "/mine")

        #expect(candidates.count == 2, "candidates: \(candidates)")
        #expect(ofSibling.count == 3, "candidates: \(ofSibling)")
    }

    // MARK: - Tags and the Trash

    @Test("a tag that looks like a tag of the session is refused", arguments: pairs)
    func aLookalikeTagIsRefused(_ pair: Pair) {
        #expect(throws: SessionsRefusal.self) {
            try SessionsToolInput.tags(["#" + pair.lookalike], of: [pair.plain])
        }
    }

    @Test("an id that looks like the trash id of a record deletes and restores nothing")
    func aLookalikeTrashIDChangesNothing() async throws {
        let entry = MCPServerEntry(name: "keeper", transport: .stdio(command: "/bin/keeper", args: [], env: [:]))
        let record = TrashedItem(
            trashID: Self.session, item: entry, index: 0, trashed: Date(timeIntervalSince1970: 0))
        let registry = MCPServerRegistry(
            storage: InMemoryMCPServerStorage(trash: [record]),
            connections: MCPServersCatalogTests.RecordingConnections())

        await #expect(throws: MCPServerRegistryError.notInTrash(Self.lookalikeSession)) {
            try await registry.emptyTrash(ids: [Self.lookalikeSession])
        }
        await #expect(throws: MCPServerRegistryError.notInTrash(Self.lookalikeSession)) {
            try await registry.restore(named: "keeper", trashID: Self.lookalikeSession)
        }
        #expect(try await registry.trashed().count == 1)
    }

    // MARK: - The arguments of a call

    @Test("a key that looks like a parameter gets the bytes of the parameter, which the check of the host reads")
    func aLookalikeKeyGetsTheNameOfTheParameter() throws {
        let content = GeneratedContent(properties: ["api\u{212A}ey": "x"])

        let renamed = try ToolInvoker.renamingArguments(content, for: KeyedTool())

        guard case .structure(let properties, let keys) = renamed.kind else {
            Issue.record("not an object: \(renamed.jsonString)")
            return
        }
        #expect(keys.map { Array($0.utf8) } == [Array("apiKey".utf8)])
        #expect(properties.keys.map { Array($0.utf8) } == [Array("apiKey".utf8)])
    }

    @Test("a nested key that looks like a parameter gets the bytes of the parameter")
    func aNestedLookalikeKeyGetsTheNameOfTheParameter() throws {
        let content = try GeneratedContent(json: "{\"options\":[{\"api\u{212A}ey\":\"x\"}]}")

        let renamed = try ToolInvoker.renamingArguments(content, for: NestedKeyedTool())

        #expect(
            renamed.jsonString.utf8.contains("\"apiKey\"".utf8), "renamed: \(renamed.jsonString)")
    }

    @Test("a snippet object with two keys that look the same is refused", arguments: pairs)
    func aSnippetObjectWithTwoLookalikeKeysIsRefused(_ pair: Pair) async {
        await #expect(throws: (any Error).self) {
            try await JSCInterpreter().run(
                code: "return {\"\(pair.plain)\": 1, \"\(pair.lookalike)\": 2};", installing: [])
        }
    }

    // MARK: - The keys of a JSON text

    @Test("two keys of one object that look the same are a duplicate key", arguments: pairs)
    func keysThatLookTheSameAreRefused(_ pair: Pair) {
        let text = "{\"\(pair.plain)\":null,\"\(pair.lookalike)\":\"x\"}"

        #expect(JSONTextCheck.refusal(ofJSONText: text) == .duplicateKey)
    }
}
